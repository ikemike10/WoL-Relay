import 'dart:convert';
import 'dart:io';

import 'net.dart' show isIpv4;

/// 從控制端確認實際連線位址，可能與中繼端用來喚醒的區網 IP 不同。
class RdpEndpoint {
  const RdpEndpoint._(this.host, this.port);

  final String host;
  final int port;

  String get address => host.contains(':') ? '[$host]:$port' : '$host:$port';

  factory RdpEndpoint.parse(String input, {int defaultPort = 3389}) {
    final raw = input
        .trim()
        .replaceFirst(RegExp(r'^(?:rdp|https?)://', caseSensitive: false), '')
        .replaceFirst(RegExp(r'/$'), '');
    final match = RegExp(r'^(?:\[([0-9a-fA-F:.]+)\]|([\w.-]+))(?::(\d{1,5}))?$')
        .firstMatch(raw);
    if (match == null) {
      if (InternetAddress.tryParse(raw)?.type == InternetAddressType.IPv6) {
        return RdpEndpoint._(raw, _validPort(defaultPort));
      }
      throw const FormatException('請確認電腦的 IP 或 RDP 位址');
    }
    final host = match[1] ?? match[2]!;
    if ((match[1] != null &&
            InternetAddress.tryParse(host)?.type != InternetAddressType.IPv6) ||
        (RegExp(r'^\d+(?:\.\d+)+$').hasMatch(host) && !isIpv4(host)) ||
        host.startsWith('.') ||
        host.startsWith('-') ||
        host.contains('..')) {
      throw const FormatException('RDP 主機名稱或位址無效');
    }
    final port = match[3] == null ? defaultPort : int.parse(match[3]!);
    return RdpEndpoint._(host, _validPort(port));
  }

  static int _validPort(int port) {
    if (port < 1 || port > 65535) {
      throw const FormatException('RDP 埠號必須介於 1 到 65535');
    }
    return port;
  }

  /// mstsc 通常儲存為 UTF-16LE。只取出連線目標，開啟時仍交給原本的 .rdp 檔。
  static Future<RdpEndpoint> fromFile(String path) async {
    final file = File(path);
    if (!path.toLowerCase().endsWith('.rdp') || !await file.exists()) {
      throw const FormatException('請重新選擇有效的 .rdp 檔，或清除後改用 IP 連線');
    }
    if (await file.length() > 1024 * 1024) {
      throw const FormatException('RDP 檔過大，請確認選擇的檔案');
    }
    final bytes = await file.readAsBytes();
    final wide =
        bytes.length >= 2 &&
        ((bytes[0] == 0xff && bytes[1] == 0xfe) || bytes[1] == 0);
    final text = wide
        ? String.fromCharCodes([
            for (var i = 0; i + 1 < bytes.length; i += 2)
              bytes[i] | (bytes[i + 1] << 8),
          ])
        : utf8.decode(bytes, allowMalformed: true);
    String? address;
    var port = 3389;
    for (final line in const LineSplitter().convert(text)) {
      final key = line.trim().toLowerCase();
      if (key.startsWith('full address:s:')) {
        address = line.trim().substring('full address:s:'.length).trim();
      } else if (key.startsWith('server port:i:')) {
        port = int.tryParse(key.substring('server port:i:'.length).trim()) ?? 0;
      }
    }
    if (address == null || address.isEmpty) {
      throw const FormatException('RDP 檔沒有目標位址，請改用「遠端桌面」或重新選擇檔案');
    }
    return RdpEndpoint.parse(address, defaultPort: port);
  }
}

/// 僅確認已選主機的 RDP 連接埠可建立 TCP 連線，登入由系統用戶端處理。
Future<bool> rdpReachable(RdpEndpoint endpoint) async {
  try {
    final socket = await Socket.connect(
      endpoint.host,
      endpoint.port,
      timeout: const Duration(seconds: 2),
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  }
}
