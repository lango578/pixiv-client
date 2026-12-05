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
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile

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

    // 现代 AGP 默认把 .so 压缩在 APK 内（extractNativeLibs=false），
    // nativeLibraryDir 为空，需直接从 base.apk 解压出可执行文件。
    private fun extractCoreFromApk(ctx: Context, dest: File): Boolean {
        return try {
            val apkPath = ctx.applicationInfo.sourceDir
            val abis = mutableListOf<String>()
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.LOLLIPOP) {
                android.os.Build.SUPPORTED_ABIS.forEach { abis.add(it) }
            }
            abis.add("arm64-v8a")
            abis.add("x86_64")
            ZipFile(apkPath).use { zf ->
                for (abi in abis) {
                    val entryName = "lib/$abi/libmihomo.so"
                    val entry = zf.getEntry(entryName) ?: continue
                    zf.getInputStream(entry).use { input ->
                        FileOutputStream(dest).use { output ->
                            input.copyTo(output)
                        }
                    }
                    emit("内核 ABI: $abi")
                    return true
                }
            }
            false
        } catch (e: Throwable) {
            emit("APK 解压内核失败: ${e.message}")
            false
        }
    }

    private fun startCore(configYaml: String, mixedPort: Int): Boolean {
        val ctx = context ?: return false
        if (running) stopCore()

        val workDir = File(ctx.filesDir, "mihomo")
        if (!workDir.exists()) workDir.mkdirs()

        // 1. 取得可执行内核
        //    真机关键修复：nativeLibraryDir 里的 .so 由系统解压，自带执行权限且所在目录允许 exec。
        //    旧逻辑把它复制到 filesDir/mihomo 再 setExecutable——部分真机 setExecutable 静默失败、
        //    filesDir 的 SELinux 上下文不允许执行 → ProcessBuilder 抛 error=13 Permission denied。
        //    现在：nativeLibraryDir 存在就"直接执行原文件"，不复制。
        val fromLib = File(ctx.applicationInfo.nativeLibraryDir, "libmihomo.so")
        val exe: File
        if (fromLib.exists() && fromLib.canExecute()) {
            emit("内核来源: nativeLibraryDir（直接执行）")
            exe = fromLib
        } else {
            val cached = File(workDir, "mihomo")
            when {
                fromLib.exists() -> {
                    // 存在但暂不可执行：仍优先用系统文件，后面统一 chmod 兜底
                    emit("内核来源: nativeLibraryDir（权限待修复）")
                    exe = fromLib
                }
                extractCoreFromApk(ctx, cached) -> {
                    emit("内核来源: APK 解压")
                    exe = cached
                }
                cached.exists() -> {
                    emit("内核来源: 已缓存")
                    exe = cached
                }
                else -> {
                    emit("内核文件缺失，无法启动")
                    return false
                }
            }
        }

        // 2. 执行权限兜底：setExecutable + 底层 Os.chmod(0755)，并输出诊断到日志中心
        if (!exe.canExecute()) {
            emit("内核无执行权限，尝试修复: ${exe.absolutePath}")
            val ok = exe.setExecutable(true, false)
            emit("setExecutable 返回: $ok")
            try {
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.LOLLIPOP) {
                    android.system.Os.chmod(exe.absolutePath, 493) // 0755
                    emit("Os.chmod 0755 完成")
                }
            } catch (e: Throwable) {
                emit("Os.chmod 失败: ${e.message}")
            }
        }
        emit("内核最终路径: ${exe.absolutePath} canExecute=${exe.canExecute()}")

        // 2. 写配置（强制 mixed-port，避免订阅里的端口与 App 不一致）
        val fixed = forceMixedPort(configYaml, mixedPort)
        val cfgFile = File(workDir, "config.yaml")
        FileOutputStream(cfgFile).use { it.write(fixed.toByteArray()) }
        emit("配置字节数: ${fixed.toByteArray().size}, 含 mixed-port: ${fixed.contains("mixed-port:")}, 含 proxies: ${fixed.contains("proxies:")}, 含 proxy-groups: ${fixed.contains("proxy-groups:")}")
        emit("配置文件: ${cfgFile.absolutePath}")

        // 3. 启动内核
        val pb = ProcessBuilder(exe.absolutePath, "-d", workDir.absolutePath,
            "-f", cfgFile.absolutePath)
        pb.directory(workDir)
        pb.environment()["LD_LIBRARY_PATH"] = listOf(
            exe.parentFile?.absolutePath.orEmpty(),
            pb.environment()["LD_LIBRARY_PATH"].orEmpty()
        ).filter { it.isNotBlank() }.joinToString(File.pathSeparator)
        pb.redirectErrorStream(true)
        val p = try {
            pb.start()
        } catch (e: Throwable) {
            emit("内核进程启动失败: ${e.javaClass.simpleName}: ${e.message}")
            return false
        }
        process = p
        running = true
        emit("内核进程已启动")

        // 4. 把内核日志推给 Dart。早期输出先入队，启动同步诊断阶段优先 emit，
        //    这样即使进程秒退也能看到自己的错误输出。
        val earlyLines = LinkedBlockingQueue<String>()
        Thread {
            try {
                p.inputStream.bufferedReader().forEachLine { line ->
                    earlyLines.offer(line)
                    emit(line)
                }
            } catch (e: Throwable) {
                emit("内核日志读取异常: ${e.message}")
            } finally {
                // 只有“当前进程”真的退出时才清 running：
                // 旧逻辑在日志流 EOF 时无条件 running=false，进程秒退会让状态立刻失真；
                // 同时避免旧进程退出误清掉后来启动的新进程状态。
                if (!p.isAlive && process === p) running = false
            }
        }.apply { isDaemon = true }.start()

        // 5. 启动后短等待，抓第一批内核自身日志；这是判断“秒退原因”的关键证据。
        try { Thread.sleep(300) } catch (_: InterruptedException) { Thread.currentThread().interrupt() }
        emit("内核进程存活(300ms): ${p.isAlive}")
        drainEarlyLines(earlyLines, 8)

        // 6. 等端口就绪（第一阶段最多 6 秒）
        var ok = waitForPort("127.0.0.1", mixedPort, 6000, p)
        if (!ok && p.isAlive) {
            // 真机慢启动兜底：进程还活着就再给 6 秒，总共 12 秒。
            emit("端口首轮 6 秒未就绪但内核仍存活，继续等待 6 秒")
            ok = waitForPort("127.0.0.1", mixedPort, 6000, p)
        }

        if (!ok) {
            if (p.isAlive) emit("core started but port not ready（内核仍存活，已等待 12 秒）")
            else emit("core exited before port ready")
            reportProcessExit(p, earlyLines)
        } else {
            emit("端口就绪, 内核进程存活=${p.isAlive}")
            emit("core ready on $mixedPort")
        }
        return ok
    }

    private fun drainEarlyLines(
        queue: LinkedBlockingQueue<String>,
        max: Int,
        waitMs: Long = 50
    ): Boolean {
        var n = 0
        while (max <= 0 || n < max) {
            val line = queue.poll(waitMs, TimeUnit.MILLISECONDS)
            if (line == null) break
            emit("内核早期输出: $line")
            n++
        }
        return n > 0
    }

    private fun reportProcessExit(p: Process, queue: LinkedBlockingQueue<String>) {
        if (p.isAlive) {
            emit("内核退出诊断: 进程仍存活，无 exitCode")
            return
        }
        val exit = try { p.exitValue() } catch (e: Throwable) { -999 }
        emit("内核退出诊断: exitCode=$exit")
        // 只从队列取后台线程已读到的行，绝不再对同一个 inputStream 二次 readText——
        // 那会和后台 forEachLine 竞争读取，导致输出丢失或抛 Stream closed。
        val hadEarly = drainEarlyLines(queue, 0, 300)
        if (!hadEarly) {
            emit("内核退出诊断: 未捕获到内核输出（可能在动态链接/SELinux 阶段即退出，或输出未被 EventSink 消费）")
        }
    }

    // 订阅内容来自远端，交给内核前必须做白名单过滤：
    // 只保留代理节点与分流所需的最小键，剥离外部控制/局域网监听/危险脚本等面。
    // 不含 dns：订阅里的 dns 常依赖 GeoIP MMDB（需联网下载），
    // 剥离后用系统默认 DNS，避免内核启动被外网下载卡住。
    private val SAFE_TOP_KEYS = setOf(
        "proxies", "proxy-groups", "rules",
        "mode", "log-level", "ip-cidr"
    )
    private val DANGEROUS_KEYWORDS = listOf(
        "external-controller", "external-ui", "allow-lan", "bind-address",
        "secret", "cors", "interface-name", "script", "geoip", "geosite",
        "profile", "experimental", "sniffer", "host", "authentication"
    )

    // 把 select 组 proxies 列表里的「自动选择」(url-test) 提到首位：
    // 内核启动即并发测所有节点、直接选最快可用的，跳过 hk1 这类时通时断的坏节点。
    // 不要用「故障转移」置顶——它按列表顺序逐个试，会每次先撞第一个坏节点再超时切换。
    private fun putAutoFirst(line: String): String {
        val start = line.indexOf("proxies: [")
        if (start < 0) return line
        val from = start + "proxies: [".length
        val end = line.indexOf(']', from)
        if (end < 0) return line
        val items = line.substring(from, end)
            .split(',')
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != "自动选择" }
            .toMutableList()
        if (items.isEmpty()) return line
        items.add(0, "自动选择")
        return line.substring(0, from) + items.joinToString(", ") + line.substring(end)
    }

    private fun forceMixedPort(yaml: String, port: Int): String {
        // 占位节点（server: 0.0.0.0）必须剔除：内核 url-test 会把它当"最快"选中，
        // 导致所有流量 dial 0.0.0.0:443 失败（首页一直加载不出来的真正原因）。
        val badNames = mutableSetOf<String>()
        // 订阅里节点名可能用单引号或双引号，两种都要匹配
        val nameRegex = Regex("name:\\s*['\"]([^'\"]+)['\"]")
        for (line in yaml.lines()) {
            if (line.contains("server: 0.0.0.0") || line.contains("server: '0.0.0.0'")) {
                nameRegex.find(line)?.groupValues?.get(1)?.let { badNames.add(it) }
            }
        }
        emit("剔除占位节点: ${badNames.size} 个")

        val out = StringBuilder()
        out.appendLine("# 由 Pixiv Client 生成，已做安全过滤")
        out.appendLine("mixed-port: $port")
        out.appendLine("allow-lan: false")
        out.appendLine("bind-address: '127.0.0.1'")

        var safeSection = false
        for (line in yaml.lines()) {
            val trimmed = line.trimStart()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue
            if (!line.startsWith(" ") && !line.startsWith("\t")) {
                val key = trimmed.substringBefore(":").trim()
                safeSection = SAFE_TOP_KEYS.contains(key)
                    && !DANGEROUS_KEYWORDS.any { key.contains(it, ignoreCase = true) }
                if (safeSection) out.appendLine(trimmed)
                continue
            }
            if (!safeSection) continue
            // 缩进子行也可能是危险 key（如 proxies 段里注入 external-controller），
            // 必须同样按冒号前的 key 过滤。只匹配 key、不做整行子串匹配：
            // vless/trojan 节点里的 Host header、含 "host"/"profile" 子串的
            // server/sni/名称都是合法配置，整行子串匹配会误删。
            val childKey = trimmed.substringBefore(":").trim()
            if (DANGEROUS_KEYWORDS.any { childKey.contains(it, ignoreCase = true) }) continue
            var outLine = line
            // 删掉 proxies 段里的占位节点整行（单引号或双引号）
            if (badNames.any {
                outLine.contains("name: '$it'") || outLine.contains("name: \"$it\"")
            }) continue
            // 从 proxy-group 的 proxies 列表里删掉占位节点名（单引号或双引号）
            for (bad in badNames) {
                for (q in listOf("'", "\"")) {
                    val n = "$q$bad$q"
                    outLine = outLine.replace("$n, ", "")
                        .replace(", $n", "")
                        .replace(n, "")
                }
            }
            // 探测 URL 保留订阅原值（如 http://www.gstatic.com/generate_204）。
            // 之前改成国内 IP 会拼成 http://www.223.5.5.5 这种无效地址，
            // 导致 url-test 判断所有节点失败、卡在默认坏节点上。
            // 只缩短探测间隔，让自动选路更快收敛。
            outLine = outLine.replace(Regex("interval:\\s*\\d+"), "interval: 120")
            // 主 select 组默认选第一项；把「自动选择」(url-test) 提到首位，
            // 内核启动即并发测速选最快可用节点，跳过时通时断的坏节点，
            // 避免首页/登录页撞上 hk1 这种节点导致一直加载失败。
            if (outLine.contains("name: 一元机场") && outLine.contains("type: select") &&
                outLine.contains("自动选择")) {
                outLine = putAutoFirst(outLine)
            }
            out.appendLine(outLine)
        }
        return out.toString()
    }

    private fun waitForPort(host: String, port: Int, timeoutMs: Long, p: Process? = null): Boolean {
        val started = System.nanoTime()
        val totalSeconds = (timeoutMs / 1000).coerceAtLeast(1L)
        var lastLoggedSecond = -1L
        while (true) {
            val elapsedMs = (System.nanoTime() - started) / 1_000_000L
            if (elapsedMs >= timeoutMs) break
            try {
                java.net.Socket().use { s ->
                    s.connect(java.net.InetSocketAddress(host, port), 400)
                    return true
                }
            } catch (_: Throwable) {
                // 端口不通时继续轮询；进程退出也只作为诊断，不提前 return，
                // 让 6 秒逐秒日志完整落地。
            }
            val elapsedSecond = ((System.nanoTime() - started) / 1_000_000_000L) + 1
            if (elapsedSecond != lastLoggedSecond) {
                lastLoggedSecond = elapsedSecond
                emit("等待端口 $host:$port ($elapsedSecond/$totalSeconds), 内核存活=${p?.isAlive ?: "unknown"}")
            }
            try { Thread.sleep(200) } catch (_: InterruptedException) { Thread.currentThread().interrupt(); break }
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
        Log.i(TAG, msg)
        // EventSink 只能在主线程调用：后台日志线程直接 success() 会让 Flutter 崩溃。
        // 统一 post 到主线程，并 try/catch 兜底，避免 Activity 销毁后 sink 失效抛错。
        try {
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                try { events?.success(msg) } catch (_: Throwable) {}
            }
        } catch (_: Throwable) {
            // 极端情况下连 post 都失败（进程退出中），只保留 logcat 证据
        }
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
