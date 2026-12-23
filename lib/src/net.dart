import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'models.dart';

class MacFormatException implements Exception {
  final String message;
  MacFormatException(this.message);
  @override
  String toString() => message;
}

List<int> parseMac(String input) {
  final clean = input.replaceAll(RegExp(r'[-:.\s]'), '').toLowerCase();
  if (clean.isEmpty) throw MacFormatException('MAC 是空的');
  if (clean.length != 12) {
    throw MacFormatException(
      'MAC 格式錯誤：需要 12 個十六進位字元（現在 ${clean.length} 個），'
      '例如 28-92-00-60-C5-FC',
    );
  }
  final out = <int>[];
  for (var i = 0; i < 6; i++) {
    final part = clean.substring(i * 2, i * 2 + 2);
    final v = int.tryParse(part, radix: 16);
    if (v == null) {
      throw MacFormatException('MAC 含有非十六進位字元：「$part」');
    }
    out.add(v);
  }
  return out;
}

String formatMac(List<int> mac) =>
    mac.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');

List<int> buildWolPacket(List<int> mac) {
  final pkt = <int>[];
  for (var i = 0; i < 6; i++) {
    pkt.add(0xFF);
  }
  for (var i = 0; i < 16; i++) {
    pkt.addAll(mac);
  }
  return pkt;
}

String _two(int b) => b.toRadixString(16).padLeft(2, '0').toUpperCase();

final RegExp _ipv4Re = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

bool isIpv4(String s) => _ipv4Re.hasMatch(s);

List<String> wolTargets({
  String? ip,
  String? localIp,
  bool extraPorts = false,
}) {
  final out = <String>['255.255.255.255:9'];
  if (localIp != null && isIpv4(localIp)) {
    final parts = localIp.split('.');
    if (parts.length == 4) out.add('${parts[0]}.${parts[1]}.${parts[2]}.255:9');
  }
  final t = (ip ?? '').trim();
  if (isIpv4(t)) out.add('$t:9');
  if (extraPorts) {
    for (final x in List<String>.of(out)) {
      out.add('${x.substring(0, x.lastIndexOf(':'))}:7');
    }
  }
  final dedup = <String>[];
  for (final x in out) {
    if (!dedup.contains(x)) dedup.add(x);
  }
  return dedup;
}

class WolResult {
  String mac = '';
  int packetLength = 0;
  String hexPreview = '';
  List<String> targets = [];
  int sent = 0;
  final int rounds;
  final List<String> errors = [];

  WolResult(this.rounds);
  bool get ok => sent > 0;
}

Future<WolResult> sendWol(
  String mac,
  String? ip, {
  int rounds = 4,
  bool extraPorts = false,
  String? localIp,
}) async {
  final r = WolResult(rounds);
  List<int> raw;
  try {
    raw = parseMac(mac);
  } on MacFormatException catch (e) {
    r.errors.add(e.message);
    return r;
  }
  r.mac = formatMac(raw);
  final pkt = buildWolPacket(raw);
  r.packetLength = pkt.length;
  r.hexPreview = pkt.take(12).map(_two).join(' ');
  r.targets = wolTargets(ip: ip, localIp: localIp, extraPorts: extraPorts);

  RawDatagramSocket? sock;
  try {
    sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    sock.broadcastEnabled = true;
    for (var round = 0; round < rounds; round++) {
      for (final target in r.targets) {
        final idx = target.lastIndexOf(':');
        final host = target.substring(0, idx);
        final port = int.tryParse(target.substring(idx + 1)) ?? 9;
        try {
          final n = sock.send(pkt, InternetAddress(host), port);
          if (n > 0) r.sent++;
        } catch (e) {
          r.errors.add('$target → ${e.runtimeType}');
        }
      }
      if (round < rounds - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
  } catch (e) {
    r.errors.add('${e.runtimeType}: $e');
  } finally {
    try {
      sock?.close();
    } catch (_) {}
  }
  return r;
}

// ---------------------------------------------------------------------------
// 網路工具
// ---------------------------------------------------------------------------

bool isTailscaleIp(String ip) {
  if (!isIpv4(ip)) return false;
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.any((x) => x == null)) return false;
  return p[0] == 100 && p[1]! >= 64 && p[1]! <= 127;
}

bool _isPrivateLan(String ip) {
  if (!isIpv4(ip) || isTailscaleIp(ip)) return false;
  final p = ip.split('.').map((x) => int.parse(x)).toList();
  if (p[0] == 192 && p[1] == 168) return true;
  if (p[0] == 10) return true;
  if (p[0] == 172 && p[1] >= 16 && p[1] <= 31) return true;
  return false;
}

bool _looksVirtualInterface(String name) {
  final n = name.toLowerCase();
  const bad = [
    'tailscale',
    'warp',
    'zerotier',
    'wireguard',
    'tun',
    'vpn',
    'loopback',
    'docker',
    'vethernet',
    'hyper-v',
    'vmware',
    'virtual',
    'bluetooth',
    'teredo',
    'isatap',
    'hamachi',
  ];
  return bad.any(n.contains);
}

int _lanInterfaceScore(String name) {
  final n = name.toLowerCase();
  if (n.contains('wlan') ||
      n.contains('wi-fi') ||
      n.contains('wifi') ||
      n.contains('wireless') ||
      n.contains('無線')) {
    return 3;
  }
  if (n.contains('ethernet') ||
      n.contains('乙太') ||
      n.contains('區域連線') ||
      n.startsWith('en') ||
      n.startsWith('eth')) {
    return 2;
  }
  return 1;
}

/// 取得本機主要區網 IPv4（優先 Wi-Fi／乙太網路的 192.168 / 10 / 172.16-31，
/// 排除 Tailscale、Cloudflare WARP 等虛擬網卡）。若只找得到虛擬網卡才退回用它的私有 IP。
Future<String?> localIpv4() async {
  try {
    final ifs = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    String? best;
    var bestScore = -1;
    for (final nif in ifs) {
      final virtual = _looksVirtualInterface(nif.name);
      for (final addr in nif.addresses) {
        final ip = addr.address;
        if (!_isPrivateLan(ip)) continue;
        final p = ip.split('.').map(int.parse).toList();
        final base = (p[0] == 192 && p[1] == 168) || p[0] == 10 ? 30 : 20;
        final score = base + (virtual ? -10 : _lanInterfaceScore(nif.name));
        if (score > bestScore) {
          bestScore = score;
          best = ip;
        }
      }
    }
    if (best != null) return best;
    String? fallback;
    for (final nif in ifs) {
      for (final addr in nif.addresses) {
        final ip = addr.address;
        if (!addr.isLoopback &&
            !isTailscaleIp(ip) &&
            !ip.startsWith('169.254.')) {
          fallback ??= ip;
        }
      }
    }
    return fallback;
  } catch (_) {
    return null;
  }
}

/// 偵測 Tailscale IP（100.64.0.0/10）。Windows 另嘗試 tailscale.exe status --json 取得 DNS 名稱。
Future<TsInfo> detectTailscale() async {
  String? ip;
  try {
    final ifs = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    for (final nif in ifs) {
      for (final a in nif.addresses) {
        if (isTailscaleIp(a.address)) {
          ip ??= a.address;
          // 偏好 tun/ts 介面
          final n = nif.name.toLowerCase();
          if (n.contains('tailscale') ||
              n.startsWith('tun') ||
              n.startsWith('ts')) {
            ip = a.address;
          }
        }
      }
    }
  } catch (_) {}

  String? dns;
  var online = ip != null;
  if (Platform.isWindows) {
    final candidates = [
      r'C:\Program Files\Tailscale\tailscale.exe',
      r'C:\Program Files (x86)\Tailscale\tailscale.exe',
      'tailscale',
    ];
    for (final exe in candidates) {
      try {
        final r = await Process.run(exe, [
          'status',
          '--json',
        ]).timeout(const Duration(seconds: 8));
        final data = jsonDecode(
          utf8.decode(r.stdout as List<int>, allowMalformed: true),
        );
        if (data is Map) {
          final me = data['Self'];
          if (me is Map) {
            ip ??= _firstIpv4FromList(me['TailscaleIPs']);
            final d = (me['DNSName'] ?? '').toString().trim();
            if (d.isNotEmpty) dns = d.replaceAll(RegExp(r'\.+$'), '');
          }
          online = data['BackendState'] == 'Running' && ip != null;
        }
        break;
      } catch (_) {
        continue;
      }
    }
  }
  return TsInfo(ip: ip, dns: dns, online: online);
}

String? _firstIpv4FromList(dynamic list) {
  if (list is List) {
    for (final x in list) {
      final s = x.toString();
      if (isIpv4(s)) return s;
    }
  }
  return null;
}

/// ping 目標主機是否在線。
Future<bool> pingHost(String ip, {int timeoutMs = 1000}) async {
  final target = ip.trim();
  if (target.isEmpty) return false;
  try {
    if (Platform.isWindows) {
      final r = await Process.run('ping', [
        '-n',
        '1',
        '-w',
        '$timeoutMs',
        target,
      ]).timeout(Duration(milliseconds: timeoutMs + 3000));
      return r.exitCode == 0;
    }
    final r = await Process.run('/system/bin/ping', [
      '-c',
      '1',
      '-W',
      '1',
      target,
    ]).timeout(const Duration(seconds: 3));
    if (r.exitCode == 0) return true;
  } catch (_) {
    // Android 某些裝置禁止 ping，改用 TCP 探測
  }
  if (!Platform.isWindows) {
    for (final port in const [3389, 445, 139, 80]) {
      try {
        final s = await Socket.connect(
          target,
          port,
          timeout: Duration(milliseconds: timeoutMs),
        );
        s.destroy();
        return true;
      } catch (_) {}
    }
  }
  return false;
}

class HttpResult {
  final String code;
  final String body;
  const HttpResult(this.code, this.body);
  bool get isErr => code == 'ERR';
  bool get ok => code == '200';
  String get trimmed => body.trim();
}

/// HTTP GET 到中繼端。失敗時 code = 'ERR'、body = 原因。
Future<HttpResult> relayHttpGet(String ipInput, String path) async {
  var raw = ipInput.trim();
  raw = raw.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
  raw = raw.split('/').first;
  String host;
  var port = 8080;
  final m = RegExp(r'^(.*):(\d{1,5})$').firstMatch(raw);
  if (m != null) {
    host = m.group(1)!;
    port = int.parse(m.group(2)!);
  } else {
    host = raw;
  }
  if (host.isEmpty) return const HttpResult('ERR', 'IP 是空的');

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final uri = Uri.parse('http://$host:$port$path');
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 5));
    final resp = await req.close().timeout(const Duration(seconds: 5));
    final body = await resp
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 5));
    client.close(force: true);
    return HttpResult('${resp.statusCode}', body);
  } on TimeoutException {
    client.close(force: true);
    return HttpResult(
      'ERR',
      '連線逾時（$host:$port）\n請確認遙控端的 Tailscale 已開啟，且中繼服務正在執行',
    );
  } on SocketException catch (e) {
    client.close(force: true);
    final code = e.osError?.errorCode;
    if (code == 111 || code == 10061) {
      return HttpResult('ERR', '無法連線 $host:$port\n中繼端的「啟動中繼服務」可能沒開');
    }
    if (code == 7 || code == 11001) {
      return HttpResult('ERR', '找不到位址：$host\n請確認 Tailscale IP 正確（100.x.y.z）');
    }
    return HttpResult('ERR', '連線失敗：${e.message}（$host:$port）');
  } catch (e) {
    client.close(force: true);
    return HttpResult('ERR', '${e.runtimeType}：$e');
  }
}

Future<Map<String, String>> readArpTable() async {
  final table = <String, String>{};
  try {
    if (Platform.isWindows) {
      final r = await Process.run('arp', [
        '-a',
      ]).timeout(const Duration(seconds: 8));
      var text = '';
      try {
        text = utf8.decode(r.stdout as List<int>, allowMalformed: true);
      } catch (_) {}
      if (text.trim().isEmpty && r.stdout is List<int>) {
        try {
          text = String.fromCharCodes(r.stdout as List<int>);
        } catch (_) {}
      }
      final re = RegExp(
        r'(\d{1,3}(?:\.\d{1,3}){3})\s+([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})',
      );
      for (final line in const LineSplitter().convert(text)) {
        final m = re.firstMatch(line);
        if (m != null) {
          table[m.group(1)!] = m.group(2)!.replaceAll('-', ':').toUpperCase();
        }
      }
    } else {
      final f = File('/proc/net/arp');
      if (await f.exists()) {
        final lines = await f.readAsLines();
        for (var i = 1; i < lines.length; i++) {
          final parts = lines[i].trim().split(RegExp(r'\s+'));
          if (parts.length < 4) continue;
          final mac = parts[3];
          if (mac == '00:00:00:00:00:00' || mac.isEmpty) continue;
          table[parts[0]] = mac.replaceAll('-', ':').toUpperCase();
        }
      }
    }
  } catch (_) {}
  return table;
}

class LanScanResult {
  final List<ScanRow> rows;
  final int onlineCount;
  final int arpCount;
  const LanScanResult(this.rows, this.onlineCount, this.arpCount);
}

String kindOfPort(int port) {
  if (port == 445 || port == 139) return '🖥 Windows';
  if (port == 3389) return '🖥 遠端桌面';
  if (port == 80) return '🌐 網頁裝置';
  return '';
}

Future<int> _probeHost(String ip) async {
  for (final port in const [445, 3389, 139, 80]) {
    try {
      final s = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 350),
      );
      s.destroy();
      return port;
    } catch (_) {}
  }
  return 0;
}

/// 掃描同網段 1–254 的電腦（TCP 445/3389/139/80 + ARP 表）。
Future<LanScanResult> scanLan({
  required String baseIp,
  required void Function(int done, int total) onProgress,
}) async {
  final parts = baseIp.split('.');
  final base = '${parts[0]}.${parts[1]}.${parts[2]}.';
  final ips = [for (var i = 1; i <= 254; i++) '$base$i'];
  const total = 254;
  var done = 0;
  var next = 0;
  final found = <String, int>{};

  Future<void> worker() async {
    while (true) {
      final idx = next++;
      if (idx >= ips.length) return;
      final ip = ips[idx];
      final port = await _probeHost(ip);
      if (port > 0) found[ip] = port;
      done++;
      onProgress(done, total);
    }
  }

  final workers = <Future<void>>[];
  for (var i = 0; i < 64; i++) {
    workers.add(worker());
  }
  await Future.wait(workers);

  final arp = await readArpTable();
  int byIp(ScanRow a, ScanRow b) {
    final pa = a.ip.split('.').map(int.tryParse).toList();
    final pb = b.ip.split('.').map(int.tryParse).toList();
    for (var i = 0; i < 4; i++) {
      final x = pa[i] ?? 0;
      final y = pb[i] ?? 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  final rows = <ScanRow>[];
  final sortedFound = found.entries.toList()
    ..sort(
      (a, b) => byIp(
        ScanRow(ip: a.key, mac: '', kind: '', online: true),
        ScanRow(ip: b.key, mac: '', kind: '', online: true),
      ),
    );
  for (final e in sortedFound) {
    rows.add(
      ScanRow(
        ip: e.key,
        mac: arp[e.key] ?? '—',
        kind: kindOfPort(e.value),
        online: true,
      ),
    );
  }
  for (final e in arp.entries) {
    if (!found.containsKey(e.key)) {
      rows.add(ScanRow(ip: e.key, mac: e.value, kind: '❔ 未回應', online: false));
    }
  }
  return LanScanResult(rows, found.length, arp.length);
}

Future<void> copyToClipboard(String text) =>
    Clipboard.setData(ClipboardData(text: text));

Future<String?> readClipboard() async {
  try {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text?.trim();
    return (t == null || t.isEmpty) ? null : t;
  } catch (_) {
    return null;
  }
}
