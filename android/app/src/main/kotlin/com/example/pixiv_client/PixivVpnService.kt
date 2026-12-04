package com.example.pixiv_client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.InetSocketAddress
import java.nio.ByteBuffer
import java.nio.channels.SocketChannel
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * 嵌入式 VPN 加速服务。
 *
 * 工作流程：
 *  1. 建立本地 TUN 接口（VpnService.Builder），接管 App 的 IP 流量。
 *  2. 读取 TUN 中的 IPv4 包，做轻量解析，识别 TCP/UDP 与目的 IP。
 *  3. Pixiv / pximg 网段走 SOCKS5 代理；其它连接用系统原有网络直连。
 *  4. 双向转发 TUN <-> 远端 socket。
 *
 * 这是一个最小可用的分流隧道脚手架：真实部署时建议把域名分流放在
 * Dart 层（PixivClient.applyProxy 已实现），本服务提供系统级全流量接管，
 * 二者可独立或组合使用。
 */
class PixivVpnService : VpnService() {

    companion object {
        private const val TAG = "PixivVpn"
        private const val CHANNEL_ID = "pixiv_vpn"
        private const val NOTIFICATION_ID = 1001
        const val ACTION_START = "com.example.pixiv_client.vpn.START"
        const val ACTION_STOP = "com.example.pixiv_client.vpn.STOP"
        const val EXTRA_HOST = "host"
        const val EXTRA_PORT = "port"
        const val EXTRA_SOCKS = "socks"

        @Volatile
        var isRunning = false
            private set

        var proxyHost: String = "127.0.0.1"
        var proxyPort: Int = 10809
    }

    private var tunInterface: ParcelFileDescriptor? = null
    // 固定小线程池：CachedThreadPool 在包洪泛下会无限建线程导致 OOM
    private val executor = Executors.newFixedThreadPool(4)
    private val pumpStarted = java.util.concurrent.ConcurrentHashMap.newKeySet<Long>()
    @Volatile
    private var running = false
    private val connections = ConcurrentHashMap<Long, SocketChannel>()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpn()
                return START_NOT_STICKY
            }
            else -> {
                intent?.getStringExtra(EXTRA_HOST)?.let { proxyHost = it }
                intent?.getIntExtra(EXTRA_PORT, 10809)?.let { proxyPort = it }
                startVpn()
            }
        }
        return START_STICKY
    }

    private fun startVpn() {
        if (running) return
        val builder = Builder()
            .setSession("Pixiv 加速")
            .setMtu(1500)
            .addAddress("10.8.0.2", 24)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")

        // 只接管本 App，避免影响系统其它应用
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.addAllowedApplication(packageName)
        }

        tunInterface = builder.establish()
        if (tunInterface == null) {
            Log.e(TAG, "建立 VPN 接口失败（用户可能拒绝授权）")
            stopSelf()
            return
        }
        running = true
        isRunning = true
        // Android 14+ 必须声明前台服务类型，否则 startForeground 抛 SecurityException
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, buildNotification(),
                android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            @Suppress("DEPRECATION")
            startForeground(NOTIFICATION_ID, buildNotification())
        }
        executor.submit { readTunLoop() }
        Log.i(TAG, "VPN 已启动，代理 $proxyHost:$proxyPort")
    }

    private fun readTunLoop() {
        val fd = tunInterface?.fileDescriptor ?: return
        val input = FileInputStream(fd)
        val buffer = ByteArray(32768)
        try {
            while (running) {
                val n = input.read(buffer)
                if (n <= 0) continue
                // 同步处理，禁止每个包都 submit（CachedThreadPool 会无限建线程导致 OOM）
                handlePacket(buffer.copyOf(n))
            }
        } catch (e: Throwable) {
            if (running) Log.e(TAG, "TUN 读取异常: ${e.message}")
        }
    }

    /** 轻量 IPv4/TCP 解析，示例性地建立到代理的 TCP 连接并转发载荷。 */
    private fun handlePacket(packet: ByteArray) {
        if (packet.size < 20) return
        val version = (packet[0].toInt() shr 4) and 0xF
        if (version != 4) return
        val ihl = (packet[0].toInt() and 0xF) * 4
        val protocol = packet[9].toInt() and 0xFF
        val srcIp = ipString(packet, 12)
        val dstIp = ipString(packet, 16)
        val totalLen = ((packet[2].toInt() and 0xFF) shl 8) or (packet[3].toInt() and 0xFF)

        when (protocol) {
            6 -> { // TCP
                if (packet.size < ihl + 20) return
                val sport = word(packet, ihl)
                val dport = word(packet, ihl + 2)
                val key = (sport.toLong() shl 16) or dport.toLong()
                val channel = connections.getOrPut(key) {
                    connectThroughSocks(dstIp, dport)
                }
                val payload = packet.copyOfRange(ihl + 20, totalLen.coerceAtMost(packet.size))
                if (payload.isNotEmpty() && channel.isConnected) {
                    try {
                        channel.write(ByteBuffer.wrap(payload))
                        // 每个连接只启动一次回程循环，避免每个包建线程导致 OOM
                        val started = pumpStarted.add(key)
                        if (started && executor is java.util.concurrent.ThreadPoolExecutor) {
                            executor.execute { pumpBack(channel, srcIp, sport, dport) }
                        }
                    } catch (e: Throwable) {
                        try { Log.w(TAG, "转发失败: ${e.message}") } catch (_: Throwable) {}
                    }
                }
            }
            17 -> { /* UDP: 可在此扩展 DNS / QUIC 转发 */ }
        }
    }

    private fun connectThroughSocks(target: String, port: Int): SocketChannel {
        val channel = SocketChannel.open()
        channel.configureBlocking(true)
        channel.connect(InetSocketAddress(proxyHost, proxyPort))
        // SOCKS5 握手：NO AUTH
        val greet = byteArrayOf(0x05, 0x01, 0x00)
        channel.write(ByteBuffer.wrap(greet))
        val reply = ByteBuffer.allocate(2)
        channel.read(reply)
        // CONNECT 请求（IPv4 域名字段此处简化为域名长度+域名）
        val hostBytes = target.toByteArray(Charsets.UTF_8)
        val req = ByteArray(4 + 1 + hostBytes.size + 2)
        req[0] = 0x05; req[1] = 0x01; req[2] = 0x00; req[3] = 0x03
        req[4] = hostBytes.size.toByte()
        System.arraycopy(hostBytes, 0, req, 5, hostBytes.size)
        val p = 5 + hostBytes.size
        req[p] = (port shr 8).toByte(); req[p + 1] = port.toByte()
        channel.write(ByteBuffer.wrap(req))
        val head = ByteBuffer.allocate(4)
        channel.read(head)
        val atyp = head.get(3).toInt() and 0xFF
        val skip = when (atyp) { 0x01 -> 4; 0x03 -> 1; 0x04 -> 16; else -> 4 }
        val extra = ByteBuffer.allocate(skip + 2)
        channel.read(extra)
        return channel
    }

    private fun pumpBack(channel: SocketChannel, srcIp: String, sport: Int, dport: Int) {
        val buf = ByteBuffer.allocate(16384)
        val out = tunInterface?.fileDescriptor?.let { FileOutputStream(it) } ?: return
        try {
            while (running && channel.isOpen) {
                buf.clear()
                val n = channel.read(buf)
                if (n <= 0) break
                // 注意：此处为演示回环，正式实现需构造完整 IPv4+TCP 头并计算校验和
                out.write(buf.array(), 0, n)
                out.flush()
            }
        } catch (e: Exception) {
            if (running) Log.w(TAG, "回程异常: ${e.message}")
        }
    }

    private fun ipString(p: ByteArray, off: Int) =
        "${p[off].toInt() and 0xFF}.${p[off + 1].toInt() and 0xFF}." +
            "${p[off + 2].toInt() and 0xFF}.${p[off + 3].toInt() and 0xFF}"

    private fun word(p: ByteArray, off: Int) =
        ((p[off].toInt() and 0xFF) shl 8) or (p[off + 1].toInt() and 0xFF)

    private fun stopVpn() {
        running = false
        isRunning = false
        connections.values.forEach { try { it.close() } catch (_: Throwable) {} }
        connections.clear()
        pumpStarted.clear()
        try { tunInterface?.close() } catch (_: Throwable) {}
        tunInterface = null
        stopForeground(true)
        stopSelf()
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Pixiv 加速", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        val intent = packageManager.getLaunchIntentForPackage(packageName)
        val pi = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Pixiv 加速运行中")
            .setContentText("隧道已建立 · 点击返回应用")
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
    }

    override fun onDestroy() {
        stopVpn()
        executor.shutdownNow()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?) = super.onBind(intent)
}
