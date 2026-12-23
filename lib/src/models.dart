import 'dart:convert';

class ComputerEntry {
  String name;
  String mac;
  String ip;
  String rdp;

  ComputerEntry({
    required this.name,
    required this.mac,
    required this.ip,
    this.rdp = '',
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'mac': mac,
    'ip': ip,
    'rdp': rdp,
  };

  factory ComputerEntry.fromJson(Map<String, dynamic> j) => ComputerEntry(
    name: (j['name'] ?? '').toString(),
    mac: (j['mac'] ?? '').toString(),
    ip: (j['ip'] ?? '').toString(),
    rdp: (j['rdp'] ?? '').toString(),
  );
}

class AppConfig {
  List<ComputerEntry> computers = [];
  String lastRelayIp = '';
  String rdpFile = '';
  Map<String, String> rdpFiles = {};

  AppConfig();

  /// 舊版 Windows 的 config.json 格式（snake_case，相容沿用）。
  Map<String, dynamic> toJson() => {
    'computers': computers.map((c) => c.toJson()).toList(),
    'last_relay_ip': lastRelayIp,
    'rdp_file': rdpFile,
    'rdp_files': rdpFiles,
  };

  factory AppConfig.fromJson(Map<String, dynamic> j) {
    final cfg = AppConfig();
    final list = j['computers'];
    if (list is List) {
      for (final c in list) {
        if (c is Map) {
          cfg.computers.add(
            ComputerEntry.fromJson(Map<String, dynamic>.from(c)),
          );
        }
      }
    }
    cfg.lastRelayIp = (j['last_relay_ip'] ?? '').toString();
    cfg.rdpFile = (j['rdp_file'] ?? '').toString();
    final rf = j['rdp_files'];
    if (rf is Map) {
      rf.forEach((k, v) {
        final key = k.toString();
        final val = v.toString();
        if (key.trim().isNotEmpty && val.trim().isNotEmpty) {
          cfg.rdpFiles[key] = val;
        }
      });
    }
    return cfg;
  }

  String toJsonString() => jsonEncode(toJson());

  factory AppConfig.fromJsonString(String s) {
    try {
      final data = jsonDecode(s);
      if (data is Map) {
        return AppConfig.fromJson(Map<String, dynamic>.from(data));
      }
    } catch (_) {}
    return AppConfig();
  }
}

class ScanRow {
  final String ip;
  final String mac;
  final String kind;
  final bool online;

  const ScanRow({
    required this.ip,
    required this.mac,
    required this.kind,
    required this.online,
  });
}

class TsInfo {
  final String? ip;
  final String? dns;
  final bool online;

  const TsInfo({this.ip, this.dns, this.online = false});

  static const none = TsInfo();
}

/// 對話框請求（由狀態層回傳，UI 負責顯示）。
class AppDialog {
  final String title;
  final String message;
  final bool rdpInstall;
  final String? copyText;

  const AppDialog({
    required this.title,
    required this.message,
    this.rdpInstall = false,
    this.copyText,
  });
}
