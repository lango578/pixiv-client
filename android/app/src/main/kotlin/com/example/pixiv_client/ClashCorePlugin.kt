package com.example.pixiv_client

import android.app.Activity
import android.content.Context
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/**
 * 内置 mihomo (Clash Meta) 内核桥。
 *
 * 1. 从 APK 的 jniLibs 取出 libmihomo.so（Android 会解压到 nativeLibraryDir）
 * 2. 复制到 app 私有 filesDir 并 chmod 700（必须是可执行路径）
 * 3. 写入订阅 YAML 配置到 filesDir/config.yaml
 * 4. ProcessBuilder 启动：mihomo -d <dir> -f config.yaml
 * 5. 内核监听 127.0.0.1:7890（mixed-port）
 */
class ClashCorePlugin : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var context: Context? = null
    private var events: EventChannel.EventSink? = null
    private var process: Process? = null
    @Volatile private var running = false

    fun configure(engine: FlutterEngine, ctx: Context) {
        context = ctx.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(this)
        EventChannel(engine.dartExecutor.binaryMessenger, LOG_EVENTS)
            .setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isRunning" -> result.success(running && process?.isAlive == true)
            "start" -> {
                val cfg = call.argument<String>("config") ?: ""
                val port = call.argument<Int>("mixedPort") ?: 7890
                try {
                    result.success(startCore(cfg, port))
                } catch (e: Throwable) {
                    Log.e(TAG, "start failed", e)
                    emit("start error: ${e.message}")
                    result.success(false)
                }
            }
            "stop" -> {
                stopCore()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun startCore(configYaml: String, mixedPort: Int): Boolean {
        val ctx = context ?: return false
        if (running) stopCore()

        val workDir = File(ctx.filesDir, "mihomo")
        if (!workDir.exists()) workDir.mkdirs()

        // 1. 取得可执行内核：优先 nativeLibraryDir 的 libmihomo.so
        val exe = File(workDir, "mihomo")
        val fromLib = File(ctx.applicationInfo.nativeLibraryDir, "libmihomo.so")
        if (fromLib.exists()) {
            fromLib.copyTo(exe, overwrite = true)
        } else if (!exe.exists()) {
            emit("内核文件缺失: ${fromLib.absolutePath}")
            return false
        }
        exe.setExecutable(true, false)

        // 2. 写配置（强制 mixed-port，避免订阅里的端口与 App 不一致）
        val fixed = forceMixedPort(configYaml, mixedPort)
        val cfgFile = File(workDir, "config.yaml")
        FileOutputStream(cfgFile).use { it.write(fixed.toByteArray()) }

        // 3. 启动内核
        val pb = ProcessBuilder(exe.absolutePath, "-d", workDir.absolutePath,
            "-f", cfgFile.absolutePath)
        pb.directory(workDir)
        pb.redirectErrorStream(true)
        val p = pb.start()
        process = p
        running = true

        // 4. 把内核日志推给 Dart
        Thread {
            try {
                p.inputStream.bufferedReader().forEachLine { line ->
                    Log.i(TAG, line)
                    emit(line)
                }
            } catch (_: Throwable) {
            } finally {
                running = false
            }
        }.apply { isDaemon = true }.start()

        // 5. 等端口就绪（最多 6 秒）
        val ok = waitForPort("127.0.0.1", mixedPort, 6000)
        emit(if (ok) "core ready on $mixedPort" else "core started but port not ready")
        return ok
    }

    private fun forceMixedPort(yaml: String, port: Int): String {
        val lines = yaml.lines()
        val out = StringBuilder()
        var hasMixed = false
        for (line in lines) {
            val t = line.trimStart()
            when {
                t.startsWith("mixed-port:") -> { out.appendLine("mixed-port: $port"); hasMixed = true }
                t.startsWith("port:") && !t.startsWith("port-range") -> { /* 丢弃旧 http port */ }
                t.startsWith("socks-port:") -> { /* 丢弃旧 socks port */ }
                else -> out.appendLine(line)
            }
        }
        if (!hasMixed) out.insert(0, "mixed-port: $port\n")
        return out.toString()
    }

    private fun waitForPort(host: String, port: Int, timeoutMs: Long): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            try {
                java.net.Socket().use { s ->
                    s.connect(java.net.InetSocketAddress(host, port), 400)
                    return true
                }
            } catch (_: Throwable) {
                Thread.sleep(200)
            }
        }
        return false
    }

    private fun stopCore() {
        running = false
        try { process?.destroy() } catch (_: Throwable) {}
        try { process?.waitFor() } catch (_: Throwable) {}
        process = null
        emit("core stopped")
    }

    private fun emit(msg: String) {
        events?.success(msg)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    companion object {
        private const val TAG = "ClashCore"
        const val CHANNEL = "com.example.pixiv_client/clash"
        const val LOG_EVENTS = "com.example.pixiv_client/clash/log"
    }
}
