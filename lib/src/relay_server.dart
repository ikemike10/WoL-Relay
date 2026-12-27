import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'net.dart';

/// Windows 版中繼 HTTP 服務（Android 版由原生 RelayService.kt 提供，開機也能常駐）。
/// 端點：/computers、/check?name=、/wol?name=、/shutdown?name=
class RelayServer {
  final List<HttpServer> _servers = [];
  int _port = 8080;

  bool get running => _servers.isNotEmpty;
  int get port => _port;

  /// 目前實際監聽的位址摘要（提供給狀態列顯示）。
  String get bindSummary {
    if (_servers.isEmpty) return '';
    final addrs = _servers
        .map((s) => '${s.address.address}:${s.port}')
        .toSet()
        .toList();
    if (addrs.length == 1) return addrs.first;
    return '${addrs.first} 等 ${addrs.length} 個位址（埠 $_port）';
  }

  Future<String?> start({
    required List<ComputerEntry> Function() computers,
    required String? Function() localIp,
    required void Function(ComputerEntry entry) onWol,
    required Future<String?> Function(ComputerEntry entry) onShutdown,
    int port = 8080,
  }) async {
    if (_servers.isNotEmpty) return null;
    _port = port;

    // 1) 先試 0.0.0.0（區網、Tailscale、loopback 全部介面都通）。
    try {
      final s = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _servers.add(s);
      s.listen(
        (req) => _handle(req, computers, localIp, onWol, onShutdown),
        onError: (_) {},
      );
      return null;
    } catch (e) {
      final firstErr = e is SocketException
          ? (e.osError?.message ?? e.message)
          : e.toString();

      // 2) Windows 若 0.0.0.0:8080 被只綁在 loopback 的其他程式（例如 Steam
      //    webhelper 佔用 127.0.0.1:8080）擋住，改綁定本機各非 loopback IPv4
      //    （Tailscale IP、Wi-Fi／乙太網路 IP 等），Tailscale 與區網仍可連線。
      if (Platform.isWindows) {
        final tried = <String>{};
        try {
          final ifs = await NetworkInterface.list(
            includeLoopback: false,
            type: InternetAddressType.IPv4,
          );
          for (final nif in ifs) {
            for (final addr in nif.addresses) {
              final ip = addr.address;
              if (ip.startsWith('169.254.') || !tried.add(ip)) continue;
              try {
                final s = await HttpServer.bind(InternetAddress(ip), port);
                _servers.add(s);
                s.listen(
                  (req) => _handle(req, computers, localIp, onWol, onShutdown),
                  onError: (_) {},
                );
              } catch (_) {}
            }
          }
        } catch (_) {}
        if (_servers.isNotEmpty) return null;
      }
      return firstErr;
    }
  }

  Future<void> stop() async {
    final list = List<HttpServer>.of(_servers);
    _servers.clear();
    for (final s in list) {
      try {
        await s.close(force: true);
      } catch (_) {}
    }
  }

  Future<void> _handle(
    HttpRequest req,
    List<ComputerEntry> Function() computers,
    String? Function() localIp,
    void Function(ComputerEntry) onWol,
    Future<String?> Function(ComputerEntry) onShutdown,
  ) async {
    try {
      final path = req.uri.path;
      final name = req.uri.queryParameters['name'];

      ComputerEntry? find(List<ComputerEntry> list) {
        if (name != null && name.trim().isNotEmpty) {
          final key = name.trim().toLowerCase();
          for (final c in list) {
            if (c.name.toLowerCase() == key) return c;
          }
          return null;
        }
        return list.isEmpty ? null : list.first;
      }

      if (path == '/computers') {
        final list = computers();
        final lines = list
            .map((c) => '${c.name}|${c.mac}|${c.ip}|${c.rdp}')
            .join('\n');
        await _send(req, 200, lines.isEmpty ? '' : '$lines\n');
        return;
      }

      if (path == '/check') {
        final list = computers();
        if (name != null && name.trim().isNotEmpty) {
          final t = find(list);
          if (t == null) {
            await _send(req, 404, 'not found');
            return;
          }
          final ok = await pingHost(t.ip);
          await _send(req, 200, ok ? 'online' : 'offline');
          return;
        }
        final sb = StringBuffer();
        for (final e in list) {
          final ok = await pingHost(e.ip);
          sb.writeln('${e.name}|${ok ? 'online' : 'offline'}');
        }
        await _send(req, 200, sb.toString());
        return;
      }

      if (path == '/wol') {
        final list = computers();
        final t = find(list);
        if (t == null) {
          await _send(req, 404, 'not found');
          return;
        }
        final r = await sendWol(t.mac, t.ip, rounds: 4, localIp: localIp());
        final b = StringBuffer()
          ..writeln('name=${t.name}')
          ..writeln('mac=${r.mac}')
          ..writeln('sent=${r.sent} packets')
          ..writeln('packet=${r.packetLength} bytes')
          ..writeln('preview=${r.hexPreview} ...')
          ..writeln('targets=${r.targets}');
        if (r.errors.isNotEmpty) b.writeln('errors=${r.errors}');
        await _send(req, 200, b.toString());
        try {
          onWol(t);
        } catch (_) {}
        return;
      }

      if (path == '/shutdown') {
        final target = find(computers());
        if (target == null) {
          await _send(req, 404, 'not found');
          return;
        }
        final error = await onShutdown(target);
        if (error != null && error.isNotEmpty) {
          await _send(req, 500, error);
        } else {
          await _send(req, 200, 'shutdown requested: ${target.name}');
        }
        return;
      }

      await _send(req, 404, 'not found');
    } catch (_) {
      try {
        await _send(req, 500, 'error');
      } catch (_) {}
    }
  }

  Future<void> _send(HttpRequest req, int code, String body) async {
    final bytes = utf8.encode(body);
    req.response.statusCode = code;
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/plain; charset=utf-8',
    );
    req.response.contentLength = bytes.length;
    req.response.add(bytes);
    await req.response.close();
  }
}
