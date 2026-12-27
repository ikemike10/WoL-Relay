import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'native.dart';
import 'net.dart';

enum TsStatus {
  notFound('找不到應用程式'),
  unavailable('無法讀取狀態'),
  needsLogin('需要登入'),
  needsApproval('等待管理員核准'),
  stopped('未連線'),
  starting('連線中'),
  offline('目前離線'),
  noIpv4('未取得 IPv4'),
  detected('已偵測 VPN 位址'),
  connected('已連線');

  const TsStatus(this.label);
  final String label;
}

class TsPeer {
  final String name;
  final String ip;
  final bool online;

  const TsPeer(this.name, this.ip, {required this.online});
}

class TsInfo {
  final TsStatus status;
  final String? ip;
  final String? dns;
  final List<TsPeer> peers;

  const TsInfo(this.status, {this.ip, this.dns, this.peers = const []});
}

String? _firstIp(Object? ips) => ips is List
    ? ips.whereType<String>().where(isTailscaleIp).firstOrNull
    : null;

String _text(Object? value) => value is String ? value.trim() : '';

/// 只保留選取裝置需要的欄位，不將帳號、金鑰或整份狀態寫入設定。
TsInfo parseTailscaleStatus(String json) {
  final data = jsonDecode(json);
  if (data is! Map) return const TsInfo(TsStatus.unavailable);
  final state = switch (data['BackendState']) {
    'Running' => TsStatus.connected,
    'NeedsLogin' => TsStatus.needsLogin,
    'NeedsMachineAuth' => TsStatus.needsApproval,
    'Starting' => TsStatus.starting,
    'Stopped' => TsStatus.stopped,
    _ => TsStatus.unavailable,
  };
  // 停止或登出時，CLI 仍可能傳回上一次連線的 IP 與裝置。
  if (state != TsStatus.connected) return TsInfo(state);
  final me = data['Self'];
  final self = me is Map ? me : const {};
  if (self['Online'] == false) return const TsInfo(TsStatus.offline);
  final ip = _firstIp(self['TailscaleIPs']) ?? _firstIp(data['TailscaleIPs']);
  if (ip == null) return const TsInfo(TsStatus.noIpv4);
  final dns = _text(self['DNSName']).replaceFirst(RegExp(r'\.+$'), '');
  final peers = <TsPeer>[];
  final seen = {ip};
  final nodes = data['Peer'];
  if (nodes is Map) {
    for (final peer in nodes.values.whereType<Map>()) {
      final address = _firstIp(peer['TailscaleIPs']);
      if (address == null || !seen.add(address)) continue;
      var name = _text(peer['HostName']);
      if (name.isEmpty) name = _text(peer['DNSName']).split('.').first;
      name = name.replaceAll(RegExp(r'[|\r\n]'), ' ').trim();
      peers.add(
        TsPeer(
          name.isEmpty ? address : name,
          address,
          online: peer['Online'] == true,
        ),
      );
    }
  }
  peers.sort((a, b) {
    if (a.online != b.online) return a.online ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return TsInfo(state, ip: ip, dns: dns.isEmpty ? null : dns, peers: peers);
}

TsInfo androidTailscaleStatus(Map? data) {
  if (data == null) return const TsInfo(TsStatus.unavailable);
  if (data['installed'] == false) return const TsInfo(TsStatus.notFound);
  final ip = _firstIp(data['vpnAddresses']);
  // Android 只能觀察本機 VPN，無法從其他 App 讀出登入狀態。
  return ip == null
      ? const TsInfo(TsStatus.stopped)
      : TsInfo(TsStatus.detected, ip: ip);
}

Future<String?> _windowsExe(String name) async {
  final env = Platform.environment;
  final folders = {
    for (final key in ['ProgramFiles', 'ProgramFiles(x86)'])
      if (env[key] != null) '${env[key]}\\Tailscale',
    for (final dir in (env['PATH'] ?? '').split(';'))
      if (dir.toLowerCase().endsWith(r'\tailscale')) dir,
  };
  for (final dir in folders) {
    final file = File('$dir\\$name');
    if (file.isAbsolute && await file.exists()) return file.path;
  }
  return null;
}

Future<TsInfo> _readStatus(String exe) async {
  final process = await Process.start(exe, ['status', '--json']);
  final timeout = Timer(const Duration(seconds: 4), process.kill);
  try {
    final (output, _, _) = await (
      process.stdout.transform(utf8.decoder).join(),
      process.stderr.drain<void>(),
      process.exitCode,
    ).wait;
    // 部分版本在未登入時會回傳非零退出碼，仍可讀取 BackendState。
    return parseTailscaleStatus(output);
  } finally {
    timeout.cancel();
  }
}

Future<TsInfo> detectTailscale() async {
  if (Platform.isAndroid) {
    return androidTailscaleStatus(await Native.tailscaleStatus());
  }
  if (!Platform.isWindows) return const TsInfo(TsStatus.unavailable);
  final exe = await _windowsExe('tailscale.exe');
  if (exe != null) {
    try {
      return await _readStatus(exe);
    } catch (_) {
      // CLI 無回應時僅採用 Tailscale 網卡，避免把電信業者的 CGNAT 當成 VPN。
    }
  }
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  for (final adapter in interfaces) {
    if (!adapter.name.toLowerCase().contains('tailscale')) continue;
    for (final address in adapter.addresses) {
      if (isTailscaleIp(address.address)) {
        return TsInfo(TsStatus.detected, ip: address.address);
      }
    }
  }
  return TsInfo(
    exe == null && await _windowsExe('tailscale-ipn.exe') == null
        ? TsStatus.notFound
        : TsStatus.unavailable,
  );
}

Future<bool> openTailscale() async {
  if (Platform.isAndroid) return Native.openTailscale();
  if (!Platform.isWindows) return false;
  try {
    final exe = await _windowsExe('tailscale-ipn.exe');
    if (exe == null) return false;
    await Process.start(exe, const [], mode: ProcessStartMode.detached);
    return true;
  } on ProcessException {
    return false;
  }
}
