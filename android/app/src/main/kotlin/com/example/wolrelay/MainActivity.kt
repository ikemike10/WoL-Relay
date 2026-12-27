package com.example.wolrelay

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.io.File

/**
 * Flutter 與 Android 原生功能的橋樑：
 * - 中繼前景服務（RelayService）：啟動／停止／狀態／同步電腦清單
 * - 懸浮窗（Overlay）與權限
 * - 通知權限（Android 13+）
 * - 開啟 URL、遠端桌面 App（RDP URI）
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingNotifResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "syncComputers" -> {
                    val json = call.argument<String>("json") ?: "[]"
                    Prefs.setComputersJson(applicationContext, json)
                    if (RelayService.isRunning) {
                        try {
                            startService(
                                Intent(this, RelayService::class.java)
                                    .setAction(RelayService.ACTION_REFRESH),
                            )
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }

                "startRelayService" -> {
                    if (RelayService.isRunning) {
                        result.success("")
                        return@setMethodCallHandler
                    }
                    val portErr = checkPortFree(RelayService.PORT)
                    if (portErr != null) {
                        result.success(portErr)
                        return@setMethodCallHandler
                    }
                    try {
                        val i = Intent(this, RelayService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(i)
                        } else {
                            startService(i)
                        }
                        result.success("")
                    } catch (e: Exception) {
                        result.success(e.message ?: "無法啟動前景服務")
                    }
                }

                "stopRelayService" -> {
                    try {
                        stopService(Intent(this, RelayService::class.java))
                    } catch (_: Exception) {
                    }
                    result.success(null)
                }

                "isRelayServiceRunning" -> result.success(RelayService.isRunning)

                "isBubbleEnabled" -> result.success(Prefs.bubbleEnabled(applicationContext))

                "setBubbleEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    Prefs.setBubbleEnabled(applicationContext, enabled)
                    if (enabled) {
                        if (RelayService.isRunning && Overlay.canDraw(this)) {
                            Overlay.show(this)
                        }
                    } else {
                        Overlay.hide(this)
                    }
                    result.success(null)
                }

                "canDrawOverlays" -> result.success(Overlay.canDraw(this))

                "requestOverlayPermission" -> {
                    try {
                        val i = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName"),
                        )
                        startActivity(i)
                    } catch (_: Exception) {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName"),
                                ),
                            )
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }

                "hasNotificationPermission" -> result.success(hasNotificationPermission())

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                        hasNotificationPermission()
                    ) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    try {
                        pendingNotifResult?.success(false)
                        pendingNotifResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_NOTIF,
                        )
                    } catch (e: Exception) {
                        pendingNotifResult = null
                        result.success(false)
                    }
                }

                "openNotificationSettings" -> {
                    try {
                        val i = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                    } catch (_: Exception) {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName"),
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }

                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    result.success(openUrl(url))
                }

                "tailscaleStatus" -> result.success(runCatching { tailscaleStatus() }.getOrNull())

                "openTailscale" -> {
                    val opened = runCatching {
                        val intent = packageManager.getLaunchIntentForPackage(TAILSCALE_PACKAGE)
                            ?: return@runCatching false
                        startActivity(intent)
                        true
                    }.getOrDefault(false)
                    result.success(opened)
                }

                "installApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    result.success(installApk(path))
                }

                "openRdp" -> {
                    val host = call.argument<String>("host") ?: ""
                    result.success(openRdp(host))
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIF) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            val pending = pendingNotifResult
            pendingNotifResult = null
            pending?.success(granted)
        }
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun checkPortFree(port: Int): String? {
        return try {
            ServerSocket().use { ss ->
                ss.reuseAddress = true
                ss.bind(InetSocketAddress("0.0.0.0", port))
            }
            null
        } catch (e: Exception) {
            "埠 $port 已被其他程式占用（${e.message ?: e.javaClass.simpleName}）"
        }
    }

    private fun tailscaleStatus(): Map<String, Any> {
        val installed = packageManager.getLaunchIntentForPackage(TAILSCALE_PACKAGE) != null
        if (!installed) return mapOf("installed" to false)
        val manager = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = manager.activeNetwork
        val addresses = if (network != null &&
            manager.getNetworkCapabilities(network)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        ) {
            manager.getLinkProperties(network)?.linkAddresses?.mapNotNull { it.address.hostAddress }.orEmpty()
        } else {
            emptyList()
        }
        return mapOf("installed" to true, "vpnAddresses" to addresses)
    }

    private fun openUrl(url: String): Boolean {
        if (url.isBlank()) return false
        return try {
            val i = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun installApk(path: String): Boolean {
        if (path.isBlank()) return false
        return try {
            val file = File(path)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun openRdp(host: String): String {
        if (host.isBlank()) return "error:沒有可連線的位址"
        // Microsoft Remote Desktop (Android) 支援的 rdp:// URI
        val uri = Uri.parse("rdp://full%20address=s:$host&audiomode=i:2")

        val direct = Intent(Intent.ACTION_VIEW, uri)
            .setPackage("com.microsoft.rdc.androidx")
        try {
            startActivity(direct)
            return "ok"
        } catch (_: Exception) {
        }

        return try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            "ok"
        } catch (_: ActivityNotFoundException) {
            "need_install"
        } catch (e: Exception) {
            "error:${e.message ?: e.javaClass.simpleName}"
        }
    }

    companion object {
        private const val TAILSCALE_PACKAGE = "com.tailscale.ipn"
        private const val CHANNEL = "wolrelay/native"
        private const val REQ_NOTIF = 1001
    }
}
