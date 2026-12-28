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
  final _otherRelayFiles = <String, Map<String, String>>{};

  AppConfig();

  /// 舊版的 rdp_files 屬於上次成功連線的中繼；其餘中繼各自保留綁定。
  void rememberRelay(String address) {
    String key(String value) =>
        value.toLowerCase().replaceFirst(RegExp(r':8080$'), '');
    final previous = key(lastRelayIp);
    final next = key(address);
    if (previous.isNotEmpty && previous != next) {
      if (rdpFiles.isNotEmpty) _otherRelayFiles[previous] = rdpFiles;
      rdpFiles = _otherRelayFiles.remove(next) ?? {};
      rdpFile = '';
    }
    lastRelayIp = address;
  }

  /// 舊版 Windows 的 config.json 格式（snake_case，相容沿用）。
  Map<String, dynamic> toJson() => {
    'computers': computers.map((c) => c.toJson()).toList(),
    'last_relay_ip': lastRelayIp,
    'rdp_file': rdpFile,
    'rdp_files': rdpFiles,
    if (_otherRelayFiles.isNotEmpty) 'other_relay_rdp_files': _otherRelayFiles,
  };

  static Map<String, String> _readFiles(Object? raw) {
    final files = <String, String>{};
    if (raw is Map) {
      raw.forEach((name, path) {
        if (name is String &&
            name.trim().isNotEmpty &&
            path is String &&
            path.trim().isNotEmpty) {
          files[name] = path;
        }
      });
    }
    return files;
  }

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
    cfg.rdpFiles = _readFiles(j['rdp_files']);
    final others = j['other_relay_rdp_files'];
    if (others is Map) {
      others.forEach((address, raw) {
        final files = _readFiles(raw);
        if (address is String && files.isNotEmpty) {
          cfg._otherRelayFiles[address] = files;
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
