import 'dart:io';

import 'package:flutter/services.dart';

/// 與 Android 原生（MainActivity.kt）溝通的橋樑；Windows 直接以系統指令處理。
class Native {
  static const MethodChannel _ch = MethodChannel('wolrelay/native');

  static bool get isAndroid => Platform.isAndroid;

  static Future<T?> _invoke<T>(String method, [dynamic args]) async {
    if (!isAndroid) return null;
    try {
      return await _ch.invokeMethod<T>(method, args);
    } catch (_) {
      return null;
    }
  }

  // ---------------- Android 原生 ----------------
  static Future<Map?> tailscaleStatus() => _invoke<Map>('tailscaleStatus');

  static Future<bool> openTailscale() async =>
      await _invoke<bool>('openTailscale') ?? false;

  static Future<bool> installUpdate(String path) async {
    if (isAndroid) {
      return await _invoke<bool>('installApk', {'path': path}) ?? false;
    }
    if (Platform.isWindows) {
      try {
        await Process.start(path, const [], mode: ProcessStartMode.detached);
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  static Future<void> syncComputers(String json) async {
    await _invoke('syncComputers', {'json': json});
  }

  /// 回傳 null 代表成功；否則為錯誤訊息（例如埠被占用）。
  static Future<String?> startRelayService() async {
    final err = await _invoke<String>('startRelayService');
    if (err == null) return '原生服務無回應';
    return err.isEmpty ? null : err;
  }

  static Future<void> stopRelayService() async {
    await _invoke('stopRelayService');
  }

  static Future<bool> isRelayServiceRunning() async =>
      (await _invoke<bool>('isRelayServiceRunning')) ?? false;

  static Future<bool> canDrawOverlays() async =>
      (await _invoke<bool>('canDrawOverlays')) ?? true;

  static Future<void> requestOverlayPermission() async {
    await _invoke('requestOverlayPermission');
  }

  static Future<bool> isBubbleEnabled() async =>
      (await _invoke<bool>('isBubbleEnabled')) ?? true;

  static Future<void> setBubbleEnabled(bool enabled) async {
    await _invoke('setBubbleEnabled', {'enabled': enabled});
  }

  static Future<bool> hasNotificationPermission() async =>
      (await _invoke<bool>('hasNotificationPermission')) ?? true;

  static Future<bool> requestNotificationPermission() async =>
      (await _invoke<bool>('requestNotificationPermission')) ?? false;

  static Future<void> openNotificationSettings() async {
    await _invoke('openNotificationSettings');
  }

  static Future<String> openRdp(String hostPort) async {
    final r = await _invoke<String>('openRdp', {'host': hostPort});
    return r ?? 'error:無法開啟遠端桌面';
  }

  // ---------------- 兩端通用 ----------------
  static Future<bool> openUrl(String url) async {
    if (isAndroid) {
      return (await _invoke<bool>('openUrl', {'url': url})) ?? false;
    }
    if (Platform.isWindows) {
      try {
        await Process.start('rundll32', [
          'url.dll,FileProtocolHandler',
          url,
        ], mode: ProcessStartMode.detached);
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// Windows 檔案選擇對話框（回傳 .rdp 完整路徑，取消回 null）。
  static Future<String?> pickRdpFileWindows() async {
    const ps = r'''
Add-Type -AssemblyName System.Windows.Forms | Out-Null
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Title = '選擇遠端桌面連線檔（.rdp）'
$d.Filter = '遠端桌面連線檔 (*.rdp)|*.rdp|所有檔案 (*.*)|*.*'
$d.CheckFileExists = $true
if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { [Console]::Out.Write($d.FileName) }
''';
    try {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-WindowStyle',
        'Hidden',
        '-Command',
        ps,
      ]);
      final path = (r.stdout as String).trim();
      return path.isEmpty ? null : path;
    } catch (_) {
      return null;
    }
  }
}
