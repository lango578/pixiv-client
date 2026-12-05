package com.example.pixiv_client

import android.net.TrafficStats
import android.os.Process
import androidx.annotation.NonNull
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Dart <-> 原生流量统计桥接。
 *
 * 用 TrafficStats 读取当前 UID 的累计收发字节。该值是进程/UID 级累计量，
 * 包含 App 的全部网络收发（内置代理流量是其中主要部分），作为本机用量的近似。
 */
class TrafficPlugin : MethodChannel.MethodCallHandler {
    fun configure(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(this)
    }

    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: MethodChannel.Result) {
        when (call.method) {
            "getAppTraffic" -> {
                val uid = Process.myUid()
                val rx = TrafficStats.getUidRxBytes(uid).coerceAtLeast(0)
                val tx = TrafficStats.getUidTxBytes(uid).coerceAtLeast(0)
                result.success(mapOf("rx" to rx, "tx" to tx))
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        const val CHANNEL = "com.example.pixiv_client/traffic"
    }
}
