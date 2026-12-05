package com.example.pixiv_client

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import androidx.annotation.NonNull
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Dart <-> 原生 VPN 桥接。 */
class VpnPlugin : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var activity: Activity? = null
    private var events: EventChannel.EventSink? = null
    private val requestCode = 4242

    fun configure(engine: FlutterEngine, activity: Activity) {
        this.activity = activity
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(this)
        EventChannel(engine.dartExecutor.binaryMessenger, EVENTS)
            .setStreamHandler(this)
    }

    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: MethodChannel.Result) {
        when (call.method) {
            "isActive" -> result.success(PixivVpnService.isRunning)
            "start" -> {
                val host = call.argument<String>("host") ?: "127.0.0.1"
                val port = call.argument<Int>("port") ?: 10809
                val socks = call.argument<Boolean>("socks") ?: true
                startVpn(host, port, socks, result)
            }
            "stop" -> {
                activity?.stopService(Intent(activity, PixivVpnService::class.java).apply {
                    action = PixivVpnService.ACTION_STOP
                })
                emit("disconnected")
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun startVpn(host: String, port: Int, socks: Boolean, result: MethodChannel.Result) {
        val ctx = activity ?: run { result.success(false); return }
        val prepare = VpnService.prepare(ctx)
        if (prepare != null) {
            activity?.startActivityForResult(prepare, requestCode)
            result.success(false) // 用户需在授权后再次点击连接
            return
        }
        PixivVpnService.proxyHost = host
        PixivVpnService.proxyPort = port
        ctx.startForegroundService(Intent(ctx, PixivVpnService::class.java).apply {
            action = PixivVpnService.ACTION_START
            putExtra(PixivVpnService.EXTRA_HOST, host)
            putExtra(PixivVpnService.EXTRA_PORT, port)
            putExtra(PixivVpnService.EXTRA_SOCKS, socks)
        })
        emit("connected")
        result.success(true)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode != this.requestCode) return
        if (resultCode == Activity.RESULT_OK) emit("prepared")
    }

    private fun emit(status: String) {
        // EventSink 必须在主线程调用，否则 Flutter 引擎崩溃。
        try {
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                try { events?.success(status) } catch (_: Throwable) {}
            }
        } catch (_: Throwable) {}
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.events = events
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    companion object {
        const val CHANNEL = "com.example.pixiv_client/vpn"
        const val EVENTS = "com.example.pixiv_client/vpn/status"
    }
}
