package com.example.pixiv_client

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.annotation.NonNull
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.Locale

/**
 * 通知栏常驻实时网速前台服务。
 *
 * Dart 侧通过 MethodChannel `com.example.pixiv_client/speed_notify` 控制：
 * - start: 申请 Android 13+ 通知权限（如缺）后以前台服务常驻；
 * - updateSpeed: 更新通知内容为当前下行/上行速度；
 * - stop: 移除通知并停止服务。
 */
class SpeedNotificationService : Service() {

    companion object : MethodChannel.MethodCallHandler {
        private const val TAG = "SpeedNotify"
        private const val CHANNEL_ID = "pixiv_speed_notify"
        private const val NOTIFICATION_ID = 1002

        @Volatile
        private var instance: SpeedNotificationService? = null
        private var activityRef: WeakReference<MainActivity>? = null

        /** 与 TrafficPlugin/VpnPlugin 一致，由 MainActivity.configureFlutterEngine 调用。 */
        fun configure(engine: FlutterEngine, activity: MainActivity) {
            activityRef = WeakReference(activity)
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler(this)
        }

        override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: MethodChannel.Result) {
            val activity = activityRef?.get()
            val ctx = activity?.applicationContext
            if (activity == null || ctx == null) {
                result.error("NO_ACTIVITY", "MainActivity 不可用", null)
                return
            }
            when (call.method) {
                "start" -> {
                    // 缺 POST_NOTIFICATIONS 时只提示去设置页开启，不打断用户申请权限。
                    val hasNotification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        ContextCompat.checkSelfPermission(
                            ctx,
                            Manifest.permission.POST_NOTIFICATIONS,
                        ) == PackageManager.PERMISSION_GRANTED
                    } else {
                        true
                    }
                    if (!hasNotification) {
                        result.success(false)
                        return
                    }
                    doStart(ctx, result)
                }
                "stop" -> {
                    ctx.stopService(Intent(ctx, SpeedNotificationService::class.java))
                    result.success(true)
                }
                "updateSpeed" -> {
                    val rx = call.argument<Number>("rxSpeed")?.toDouble() ?: 0.0
                    val tx = call.argument<Number>("txSpeed")?.toDouble() ?: 0.0
                    instance?.updateSpeed(rx, tx)
                    result.success(instance != null)
                }
                else -> result.notImplemented()
            }
        }

        private fun doStart(ctx: Context, result: MethodChannel.Result) {
            try {
                ContextCompat.startForegroundService(
                    ctx,
                    Intent(ctx, SpeedNotificationService::class.java),
                )
                result.success(true)
            } catch (e: Throwable) {
                Log.e(TAG, "启动网速通知服务失败: ${e.message}")
                result.error("START_FAILED", e.message, null)
            }
        }

        const val CHANNEL = "com.example.pixiv_client/speed_notify"
    }

    @Volatile
    private var foregroundStarted = false

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!foregroundStarted) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    buildNotification(0.0, 0.0),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                @Suppress("DEPRECATION")
                startForeground(NOTIFICATION_ID, buildNotification(0.0, 0.0))
            }
            foregroundStarted = true
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        if (foregroundStarted) {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        foregroundStarted = false
        instance = null
        super.onDestroy()
    }

    /** 由 MethodChannel updateSpeed 调用；通知内容原地更新，不重复 startForeground。 */
    fun updateSpeed(rxBytesPerSec: Double, txBytesPerSec: Double) {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, buildNotification(rxBytesPerSec, txBytesPerSec))
    }

    private fun buildNotification(rxBytesPerSec: Double, txBytesPerSec: Double): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Pixiv 实时网速",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "常驻显示当前下行 / 上行速度"
                setSound(null, null)
                enableVibration(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val text = if (rxBytesPerSec == 0.0 && txBytesPerSec == 0.0) {
            "下行 0 B/s · 上行 0 B/s"
        } else {
            "↓ ${formatSpeed(rxBytesPerSec)}  ↑ ${formatSpeed(txBytesPerSec)}"
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Pixiv 实时网速")
            .setContentText(text)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()
    }

    private fun formatSpeed(bytesPerSec: Double): String {
        val value = if (bytesPerSec.isFinite() && bytesPerSec > 0.0) bytesPerSec else 0.0
        return when {
            value < 1024.0 -> "${value.toLong()} B/s"
            value < 1024.0 * 1024.0 ->
                "${String.format(Locale.US, "%.1f", value / 1024.0)} KB/s"
            else ->
                "${String.format(Locale.US, "%.1f", value / (1024.0 * 1024.0))} MB/s"
        }
    }
}
