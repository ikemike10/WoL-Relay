import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wolrelay/src/app_state.dart';
import 'package:wolrelay/src/models.dart';
import 'package:wolrelay/src/net.dart';
import 'package:wolrelay/src/relay_server.dart';
import 'package:wolrelay/src/store.dart';
import 'package:wolrelay/src/tailscale.dart';

class _MemoryStore extends ConfigStore {
  String? savedIp;

  @override
  Future<void> save(AppConfig cfg) async => savedIp = cfg.lastRelayIp;
}

void main() {
  test('Tailscale IPv4 範圍與無效位址', () {
    expect(isTailscaleIp('100.64.0.0'), isTrue);
    expect(isTailscaleIp('100.127.255.255'), isTrue);
    expect(isTailscaleIp('100.63.255.255'), isFalse);
    expect(isTailscaleIp('100.90.300.2'), isFalse);
    expect(isTailscaleIp('100.100.0.999'), isFalse);
  });

  test('解析 CLI：保留中文、在線優先、略過本機、重複與無效裝置', () {
    final info = parseTailscaleStatus('''{
      "BackendState":"Running",
      "Self":{"Online":true,"DNSName":"home.example.ts.net.","TailscaleIPs":["::1","100.64.0.1"]},
      "Peer":{
        "a":{"Online":false,"DNSName":"alpha.example.ts.net.","TailscaleIPs":["100.64.0.2"]},
        "b":{"Online":true,"HostName":"客廳電腦","TailscaleIPs":["::1","100.64.0.3"]},
        "c":{"TailscaleIPs":["100.64.0.1"]},
        "d":{"TailscaleIPs":["100.64.0.3"]},
        "e":{"TailscaleIPs":["100.128.0.2","::1",null]},
        "f":null
      }
    }''');
    expect(info.status, TsStatus.connected);
    expect(info.ip, '100.64.0.1');
    expect(info.dns, 'home.example.ts.net');
    expect(info.peers.map((p) => p.name), ['客廳電腦', 'alpha']);
    expect(info.peers.first.ip, '100.64.0.3');
    expect(info.peers.last.online, isFalse);
  });

  test('停止、登入過期、待核准與離線時不顯示殘留 IP 或裝置', () {
    for (final entry in const {
      'NeedsLogin': TsStatus.needsLogin,
      'NeedsMachineAuth': TsStatus.needsApproval,
      'Starting': TsStatus.starting,
      'Stopped': TsStatus.stopped,
      'Running': TsStatus.offline,
      'NoState': TsStatus.unavailable,
    }.entries) {
      final info = parseTailscaleStatus(
        jsonEncode({
          'BackendState': entry.key,
          'Self': {
            'Online': false,
            'TailscaleIPs': ['100.64.0.1'],
          },
          'Peer': {
            'a': {
              'TailscaleIPs': ['100.64.0.2'],
            },
          },
        }),
      );
      expect(info.status, entry.value);
      expect(info.ip, isNull);
      expect(info.peers, isEmpty);
    }
    expect(
      parseTailscaleStatus('{"BackendState":"Running"}').status,
      TsStatus.noIpv4,
    );
    expect(
      parseTailscaleStatus(
        '{"BackendState":"Running","TailscaleIPs":["100.64.0.1"]}',
      ).ip,
      '100.64.0.1',
    );
  });

  test('Android 區分未安裝、無 VPN、偵測到 VPN 與讀取失敗', () {
    expect(androidTailscaleStatus(null).status, TsStatus.unavailable);
    expect(
      androidTailscaleStatus({'installed': false}).status,
      TsStatus.notFound,
    );
    expect(
      androidTailscaleStatus({
        'installed': true,
        'vpnAddresses': ['10.0.0.9'],
      }).status,
      TsStatus.stopped,
    );
    final info = androidTailscaleStatus({
      'installed': true,
      'vpnAddresses': ['::1', '100.64.0.4'],
    });
    expect(info.status, TsStatus.detected);
    expect(info.ip, '100.64.0.4');
    expect(info.peers, isEmpty);
  });

  test('切換中繼時清除舊清單，只記住成功讀取的位址', () async {
    final store = _MemoryStore();
    final app = AppState(store: store);
    addTearDown(app.dispose);
    expect(app.defaultRelayIp, isEmpty);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final address = '127.0.0.1:${server.port}';
    var body = 'PC|00:11:22:33:44:55|192.168.1.2|100.64.0.3\n';
    server.listen((req) {
      req.response.write(body);
      req.response.close();
    });
    app.cfg.rdpFiles['PC'] = 'PC.rdp';
    await app.fetchRemoteList('http://$address/');
    expect(app.selectedName, 'PC');
    expect(app.rdpFile, 'PC.rdp');
    expect(app.remoteRdp['PC'], '100.64.0.3');
    expect(store.savedIp, address);
    app.relayAddressChanged('100.64.0.5');
    expect(app.selectedName, isNull);
    expect(app.remoteNames, isEmpty);
    expect(app.remoteRdp, isEmpty);
    expect(app.rdpFile, isEmpty);
    expect(app.cfg.rdpFiles['PC'], 'PC.rdp');
    body = '<html>Not a relay</html>';
    await app.fetchRemoteList('localhost:${server.port}');
    expect(app.remoteStatus, contains('回應格式不符'));
    expect(app.defaultRelayIp, address);
    expect(store.savedIp, address);
  });

  test('Windows 中繼的關機端點會依名稱呼叫回呼', () async {
    final relay = RelayServer();
    addTearDown(relay.stop);
    final target = ComputerEntry(
      name: '客廳電腦',
      mac: '00:11:22:33:44:55',
      ip: '192.168.1.20',
    );
    ComputerEntry? called;
    final err = await relay.start(
      computers: () => [target],
      localIp: () => '192.168.1.2',
      onWol: (_) {},
      onShutdown: (entry) async {
        called = entry;
        return null;
      },
      port: 0,
    );
    expect(err, isNull);
    final match = RegExp(r':(\d+)$').firstMatch(relay.bindSummary);
    expect(match, isNotNull);
    final port = int.parse(match!.group(1)!);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.getUrl(
      Uri.parse(
        'http://127.0.0.1:$port/shutdown?name=${Uri.encodeQueryComponent(target.name)}',
      ),
    );
    final response = await request.close();
    final body = await response.transform(const Utf8Decoder()).join();
    expect(response.statusCode, 200);
    expect(body, contains('shutdown requested: ${target.name}'));
    expect(called, same(target));
  });
}
