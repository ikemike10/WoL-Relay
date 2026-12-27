package com.example.wolrelay

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.widget.Toast
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.BindException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder

/**
 * Android 中繼前景服務：
 * - 常駐通知（讓行程不被系統隨意回收）
 * - 懸浮小視窗（降低被回收機率，點一下回 App）
 * - 內建 HTTP 中繼伺服器（埠 8080）：/computers、/check?name=、/wol?name=、/shutdown?name=
 *   （由原生 Kotlin 提供，App 被切到背景或開機自動啟動時也能運作）
 * - Android 不支援 /shutdown，會回覆 501，避免控制端誤以為已關機
 */
class RelayService : Service() {
    private var serverSocket: ServerSocket? = null
    private val handler = Handler(Looper.getMainLooper())

    @Volatile
    private var running = false

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                Prefs.setServiceRunning(applicationContext, false)
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_REFRESH -> {
                if (running) {
                    try {
                        startForegroundCompat()
                    } catch (_: Exception) {
                    }
                }
                return START_STICKY
            }
        }
        if (!running) startRelay()
        return START_STICKY
    }

    private fun startRelay() {
        running = true
        isRunning = true
        Prefs.setServiceRunning(applicationContext, true)
        try {
            startForegroundCompat()
        } catch (e: Exception) {
            // 即使系統不給前景服務，也要讓服務續跑，不要閃退
            e.printStackTrace()
        }
        if (Prefs.bubbleEnabled(this) && Overlay.canDraw(this)) {
            Overlay.show(this)
        }
        Thread { serve() }.start()
    }

    /** 監聽迴圈；若 socket 意外斷掉，每 3 秒自動重開，讓服務自己復原。 */
    private fun serve() {
        while (running) {
            try {
                closeSocketQuietly()
                val ss = ServerSocket()
                ss.reuseAddress = true
                ss.bind(InetSocketAddress("0.0.0.0", PORT), 50)
                serverSocket = ss
                handler.post {
                    Toast.makeText(this, "中繼服務監聽 $PORT", Toast.LENGTH_SHORT).show()
                }
                while (running && !ss.isClosed) {
                    val socket = ss.accept()
                    try {
                        socket.use { s ->
                            val reader = BufferedReader(InputStreamReader(s.getInputStream()))
                            val line = reader.readLine()
                            if (line != null) handleRequest(line, s)
                        }
                    } catch (_: Exception) {
                    }
                }
            } catch (_: BindException) {
                handler.post {
                    Toast.makeText(this, "埠 $PORT 已被使用，服務可能已在執行", Toast.LENGTH_LONG).show()
                }
                running = false
                isRunning = false
                Prefs.setServiceRunning(applicationContext, false)
                handler.post { stopSelf() }
                return
            } catch (e: Exception) {
                if (running) e.printStackTrace()
            }
            closeSocketQuietly()
            if (!running) return
            try {
                Thread.sleep(3000)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                return
            }
        }
    }

    private fun closeSocketQuietly() {
        try {
            val ss = serverSocket
            if (ss != null && !ss.isClosed) ss.close()
        } catch (_: Exception) {
        }
        serverSocket = null
    }

    // -------------------------------------------------------------------------
    // HTTP 處理
    // -------------------------------------------------------------------------

    private fun handleRequest(requestLine: String, socket: Socket) {
        // 例如：GET /wol?name=PC01 HTTP/1.1
        val tokens = requestLine.split(" ")
        var path = if (tokens.size > 1) tokens[1] else "/"
        var name: String? = null
        val q = path.indexOf('?')
        if (q >= 0) {
            for (kv in path.substring(q + 1).split("&")) {
                val eq = kv.indexOf('=')
                if (eq > 0 && kv.substring(0, eq) == "name") {
                    try {
                        name = URLDecoder.decode(kv.substring(eq + 1), "UTF-8")
                    } catch (_: Exception) {
                    }
                }
            }
            path = path.substring(0, q)
        }

        if (path == "/computers") {
            val sb = StringBuilder()
            for (e in Computers.load(applicationContext)) {
                sb.append(e.name).append('|').append(e.mac).append('|')
                    .append(e.ip).append('|').append(e.rdp).append('\n')
            }
            respondText(socket, 200, sb.toString())
            return
        }

        if (path == "/check") {
            if (name != null && name!!.trim().isNotEmpty()) {
                val t = Computers.find(applicationContext, name!!)
                if (t == null) {
                    respondText(socket, 404, "")
                    return
                }
                respondText(socket, 200, if (ping(t.ip)) "online" else "offline")
                return
            }
            val sb = StringBuilder()
            for (e in Computers.load(applicationContext)) {
                sb.append(e.name).append('|')
                    .append(if (ping(e.ip)) "online" else "offline").append('\n')
            }
            respondText(socket, 200, sb.toString())
            return
        }

        if (path == "/wol") {
            val list = Computers.load(applicationContext)
            val target: Computers.Entry? = if (name != null && name!!.trim().isNotEmpty()) {
                Computers.find(applicationContext, name!!)
            } else {
                list.firstOrNull()
            }
            if (target == null) {
                respondText(socket, 404, "")
                return
            }
            val r = WolSender.sendWol(
                macInput = target.mac,
                ip = target.ip,
                rounds = 4,
                localIp = localIpv4(),
            )
            val body = StringBuilder()
            body.append("name=").append(target.name).append('\n')
            body.append("mac=").append(r.mac).append('\n')
            body.append("sent=").append(r.sent).append(" packets\n")
            body.append("packet=").append(r.packetLength).append(" bytes\n")
            body.append("preview=").append(r.hexPreview).append(" ...\n")
            body.append("targets=").append(r.targets).append('\n')
            if (r.errors.isNotEmpty()) body.append("errors=").append(r.errors).append('\n')
            respondText(socket, 200, body.toString())
            handler.post {
                Toast.makeText(this, "WoL 已發送：${target.name}", Toast.LENGTH_SHORT).show()
            }
            return
        }

        if (path == "/shutdown") {
            respondText(socket, 501, "Android 中繼不支援遠端關機")
            return
        }

        respondText(socket, 404, "")
    }

    private fun respondText(socket: Socket, code: Int, body: String) {
        val data = body.toByteArray(Charsets.UTF_8)
        val reason = if (code == 200) "OK" else if (code == 404) "Not Found" else "Error"
        val head = "HTTP/1.1 $code $reason\r\n" +
            "Content-Type: text/plain; charset=utf-8\r\n" +
            "Content-Length: ${data.size}\r\n" +
            "Connection: close\r\n\r\n"
        try {
            val out = socket.getOutputStream()
            out.write(head.toByteArray(Charsets.US_ASCII))
            out.write(data)
            out.flush()
        } catch (_: Exception) {
        }
    }

    /** 由中繼手機在家庭網路內 ping 目標電腦。 */
    private fun ping(ip: String): Boolean {
        if (ip.trim().isEmpty()) return false
        return try {
            val p = Runtime.getRuntime().exec(arrayOf("/system/bin/ping", "-c", "1", "-W", "1", ip.trim()))
            p.waitFor() == 0
        } catch (_: Exception) {
            false
        }
    }

    // -------------------------------------------------------------------------
    // 通知
    // -------------------------------------------------------------------------

    @Suppress("DEPRECATION")
    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "WoL 中繼",
                NotificationManager.IMPORTANCE_LOW,
            )
            channel.description = "中繼服務常在背景，才能讓遙控端送到開機指令"
            val manager = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager
            manager?.createNotificationChannel(channel)
        }

        var piFlags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            piFlags = piFlags or PendingIntent.FLAG_IMMUTABLE
        }

        val openIntent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val openApp = PendingIntent.getActivity(this, 0, openIntent, piFlags)

        val stopIntent = Intent(this, RelayService::class.java).setAction(ACTION_STOP)
        val stopApp = PendingIntent.getService(this, 1, stopIntent, piFlags)

        val ip = tailscaleIpv4()
        val count = Computers.load(applicationContext).size
        val text = (if (ip != null) "Tailscale $ip　" else "") + "埠 $PORT · $count 台電腦"

        val builder: Notification.Builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }

        return builder
            .setContentTitle("WoL 中繼運行中")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentIntent(openApp)
            .setOngoing(true)
            .setShowWhen(false)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "停止服務",
                    stopApp,
                ).build(),
            )
            .build()
    }

    private fun startForegroundCompat() {
        val n = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    @Suppress("DEPRECATION")
    private fun stopForegroundCompat() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
    }

    // -------------------------------------------------------------------------
    // 網路工具
    // -------------------------------------------------------------------------

    private fun isTailscale(ip: String): Boolean {
        val p = ip.split(".").map { it.toIntOrNull() ?: return false }
        return p.size == 4 && p[0] == 100 && p[1] in 64..127
    }

    private fun tailscaleIpv4(): String? {
        return try {
            val ifs = NetworkInterface.getNetworkInterfaces() ?: return null
            for (nif in ifs) {
                if (!nif.isUp) continue
                for (addr in nif.inetAddresses) {
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val ip = addr.hostAddress ?: continue
                        if (isTailscale(ip)) return ip
                    }
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun localIpv4(): String? {
        var fallback: String? = null
        return try {
            val ifs = NetworkInterface.getNetworkInterfaces() ?: return null
            for (nif in ifs) {
                if (!nif.isUp || nif.isLoopback) continue
                for (addr in nif.inetAddresses) {
                    if (addr !is Inet4Address || addr.isLoopbackAddress) continue
                    val ip = addr.hostAddress ?: continue
                    if (isTailscale(ip) || ip.startsWith("169.254.")) continue
                    if (addr.isSiteLocalAddress) return ip
                    if (fallback == null) fallback = ip
                }
            }
            fallback
        } catch (_: Exception) {
            fallback
        }
    }

    // -------------------------------------------------------------------------
    // 生命週期
    // -------------------------------------------------------------------------

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        running = false
        isRunning = false
        Prefs.setServiceRunning(applicationContext, false)
        Overlay.hide(this)
        closeSocketQuietly()
        stopForegroundCompat()
        super.onDestroy()
    }

    companion object {
        const val ACTION_STOP = "com.example.wolrelay.STOP"
        const val ACTION_REFRESH = "com.example.wolrelay.REFRESH"
        const val PORT = 8080
        private const val CHANNEL_ID = "wol_relay_channel"
        private const val NOTIF_ID = 1

        @Volatile
        var isRunning: Boolean = false
    }
}

/** WoL 魔術封包（Android 中繼服務用）。 */
object WolSender {
    data class Result(
        val mac: String,
        val packetLength: Int,
        val hexPreview: String,
        val targets: List<String>,
        val sent: Int,
        val errors: List<String>,
    )

    private fun isIpv4(s: String): Boolean =
        Regex("^\\d{1,3}(\\.\\d{1,3}){3}$").matches(s)

    fun sendWol(
        macInput: String,
        ip: String?,
        rounds: Int = 4,
        extraPorts: Boolean = false,
        localIp: String? = null,
    ): Result {
        val clean = macInput.replace(Regex("[-:.\\s]"), "").lowercase()
        if (clean.length != 12) {
            return Result(macInput, 0, "", emptyList(), 0, listOf("MAC 格式錯誤"))
        }
        val mac = IntArray(6)
        for (i in 0 until 6) {
            val v = clean.substring(i * 2, i * 2 + 2).toIntOrNull(16)
                ?: return Result(macInput, 0, "", emptyList(), 0, listOf("MAC 含有非十六進位字元"))
            mac[i] = v
        }
        val macText = mac.joinToString(":") { it.toString(16).padStart(2, '0').uppercase() }

        val pkt = ByteArray(102)
        for (i in 0 until 6) pkt[i] = 0xFF.toByte()
        for (r in 0 until 16) {
            for (i in 0 until 6) pkt[6 + r * 6 + i] = mac[i].toByte()
        }
        val preview = (0 until 12).joinToString(" ") {
            (pkt[it].toInt() and 0xFF).toString(16).padStart(2, '0').uppercase()
        }

        val targets = ArrayList<String>()
        targets.add("255.255.255.255:9")
        if (localIp != null && isIpv4(localIp)) {
            targets.add(localIp.substringBeforeLast('.') + ".255:9")
        }
        val t = ip?.trim() ?: ""
        if (isIpv4(t)) targets.add("$t:9")
        if (extraPorts) {
            for (x in targets.toList()) targets.add(x.substringBeforeLast(':') + ":7")
        }
        val uniq = targets.distinct()

        var sent = 0
        val errors = ArrayList<String>()
        var sock: DatagramSocket? = null
        try {
            sock = DatagramSocket()
            sock.broadcast = true
            for (round in 0 until rounds) {
                for (target in uniq) {
                    val host = target.substringBeforeLast(':')
                    val port = target.substringAfterLast(':').toIntOrNull() ?: 9
                    try {
                        val addr = InetAddress.getByName(host)
                        val p = DatagramPacket(pkt, pkt.size, addr, port)
                        sock.send(p)
                        sent++
                    } catch (e: Exception) {
                        errors.add("$target → ${e.javaClass.simpleName}")
                    }
                }
                if (round < rounds - 1) {
                    try {
                        Thread.sleep(250)
                    } catch (_: InterruptedException) {
                    }
                }
            }
        } catch (e: Exception) {
            errors.add("${e.javaClass.simpleName}: ${e.message}")
        } finally {
            try {
                sock?.close()
            } catch (_: Exception) {
            }
        }
        return Result(macText, pkt.size, preview, uniq, sent, errors)
    }
}
