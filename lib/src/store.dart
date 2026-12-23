import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// 設定儲存：
/// - Windows：%APPDATA%\WolRelay\config.json（與舊版 Python 版相同路徑與格式）
/// - Android：SharedPreferences（key: config_json）
class ConfigStore {
  static const _prefsKey = 'wolrelay_config_v1';

  File? get _winFile {
    if (!Platform.isWindows) return null;
    final appData = Platform.environment['APPDATA'];
    final base = (appData != null && appData.isNotEmpty)
        ? Directory('$appData\\WolRelay')
        : Directory('${Platform.environment['USERPROFILE'] ?? '.'}\\WolRelay');
    return File('${base.path}\\config.json');
  }

  Future<AppConfig> load() async {
    if (Platform.isWindows) {
      final f = _winFile!;
      try {
        if (await f.exists()) {
          return AppConfig.fromJsonString(await f.readAsString());
        }
      } catch (_) {}
      return AppConfig();
    }
    try {
      final sp = await SharedPreferences.getInstance();
      final s = sp.getString(_prefsKey);
      if (s != null && s.isNotEmpty) return AppConfig.fromJsonString(s);
    } catch (_) {}
    return AppConfig();
  }

  Future<void> save(AppConfig cfg) async {
    final text = cfg.toJsonString();
    if (Platform.isWindows) {
      try {
        final f = _winFile!;
        if (!await f.parent.exists()) {
          await f.parent.create(recursive: true);
        }
        await f.writeAsString(text, flush: true);
      } catch (_) {}
      return;
    }
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsKey, text);
    } catch (_) {}
  }
}
