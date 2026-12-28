import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wolrelay/src/app_state.dart';
import 'package:wolrelay/src/models.dart';
import 'package:wolrelay/src/net.dart';
import 'package:wolrelay/src/pages/remote_page.dart';
import 'package:wolrelay/src/rdp.dart';
import 'package:wolrelay/src/theme.dart';

const _name = '書房 A&B';
const _relay = 'relay.ts.net:8080';

class _App extends AppState {
  _App({
    required super.rdpReady,
    required super.relayGet,
    this.isWindows = false,
  }) {
    cfg.lastRelayIp = _relay;
    remoteNames = [_name];
    remoteRdp = {_name: 'desktop.ts.net:3391'};
    selectedName = _name;
  }

  @override
  final bool isWindows;
  @override
  bool get isAndroid => !isWindows;

  int launches = 0;
  AppDialog? dialog;

  @override
  Future<AppDialog?> openRemoteRdp() async {
    launches++;
    return dialog;
  }
}

class _Relay {
  HttpResult check = const HttpResult('200', 'offline');
  HttpResult wol = const HttpResult('200', 'name=PC\nsent=8 packets\n');
  final requests = <String>[];

  Future<HttpResult> get(String ip, String path) async {
    requests.add('$ip$path');
    return path.startsWith('/check?') ? check : wol;
  }
}

void main() {
  test('RDP 位址支援 MagicDNS、自訂埠和 IPv6，拒絕無效值', () {
    expect(RdpEndpoint.parse('rdp://pc.ts.net/').address, 'pc.ts.net:3389');
    expect(RdpEndpoint.parse('100.64.1.2:4444').address, '100.64.1.2:4444');
    expect(RdpEndpoint.parse('[::1]:3391').host, '::1');
    expect(RdpEndpoint.parse('::1').address, '[::1]:3389');
    for (final value in ['', 'pc:0', 'pc:65536', 'pc:abc', 'a b', 'pc&x=1']) {
      expect(() => RdpEndpoint.parse(value), throwsFormatException);
    }
  });

  test('由控制端實際連到指定的本機 TCP 測試服務', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(listener.close);
    final accepted = listener.first;
    final target = RdpEndpoint.parse('127.0.0.1:${listener.port}');
    expect(await rdpReachable(target), isTrue);
    (await accepted).destroy();
  });

  test('錯誤的 IPv4 位址或多餘路徑不應觸發連線或喚醒', () async {
    final relay = _Relay();
    var probes = 0;
    final app = _App(
      relayGet: relay.get,
      rdpReady: (_) async {
        probes++;
        return true;
      },
    );
    addTearDown(app.dispose);
    for (final address in [
      '192.168.1.999',
      '192.168.1.2/24',
      'rdp://pc/other',
    ]) {
      app.remoteRdp[_name] = address;
      await app.quickConnect(_relay);
      expect(probes, 0, reason: address);
      expect(app.launches, 0);
      expect(app.remoteBusy, isFalse);
      expect(app.remoteStatus, startsWith('⚠️'));
    }
    expect(relay.requests, isEmpty);
  });

  test('切換電腦會取消進行中的探測，舊目標可達時也不啟動 RDP', () async {
    final pending = Completer<bool>();
    final relay = _Relay();
    final app = _App(relayGet: relay.get, rdpReady: (_) => pending.future);
    addTearDown(app.dispose);
    app.remoteNames.add('另一台');
    final run = app.quickConnect(_relay);
    app.selectRemote('另一台');
    pending.complete(true);
    await run;
    expect(app.selectedName, '另一台');
    expect(app.remoteBusy, isFalse);
    expect(app.launches, 0);
    expect(relay.requests, isEmpty);
  });

  test('Windows 從 UTF-16LE 及 UTF-8 的 .rdp 讀取實際目標，保留原檔', () async {
    final dir = await Directory.systemTemp.createTemp('wolrelay-rdp-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/test.rdp');
    const content =
        '\ufefffull address:s:work.ts.net\r\nserver port:i:3395\r\n';
    final bytes = [
      for (final n in content.codeUnits) ...[n & 255, n >> 8],
    ];
    await file.writeAsBytes(bytes);
    final targets = <String>[];
    final relay = _Relay();
    final app = _App(
      isWindows: true,
      relayGet: relay.get,
      rdpReady: (endpoint) async {
        targets.add(endpoint.address);
        return true;
      },
    )..rdpFile = file.path;
    addTearDown(app.dispose);
    await app.quickConnect(_relay);
    expect(targets, ['work.ts.net:3395']);
    expect(app.launches, 1);
    expect(await file.readAsBytes(), bytes);
    await file.writeAsString('server port:i:3389\nfull address:s:pc:4321');
    expect((await RdpEndpoint.fromFile(file.path)).address, 'pc:4321');
    await file.writeAsString('screen mode id:i:2\n');
    await app.quickConnect(_relay);
    expect(app.remoteStatus, contains('沒有目標位址'));
    expect(app.launches, 1);
    expect(relay.requests, isEmpty);
  });

  test('RDP 已就緒就直接開啟，沿用既有安裝提示，不要求喚醒', () async {
    final relay = _Relay();
    final app = _App(
      relayGet: relay.get,
      rdpReady: (_) async => true,
    )..dialog = const AppDialog(title: '安裝', message: '開啟商店', rdpInstall: true);
    addTearDown(app.dispose);
    expect(await app.quickConnect(_relay), same(app.dialog));
    expect(app.launches, 1);
    expect(relay.requests, isEmpty);
    expect(app.remoteBusy, isFalse);
  });

  for (final online in [true, false]) {
    testWidgets('電腦${online ? '在線，略過 WoL' : '離線，只送一次 WoL'}，等 RDP 可用再開啟一次', (
      tester,
    ) async {
      final relay = _Relay()
        ..check = HttpResult('200', online ? 'online' : 'offline');
      final probes = <String>[];
      final app = _App(
        relayGet: relay.get,
        rdpReady: (target) async {
          probes.add(target.address);
          return probes.length == 3;
        },
      );
      addTearDown(app.dispose);
      final run = app.quickConnect(_relay);
      await app.quickConnect(_relay);
      await tester.pump();
      expect(app.remoteBusy, isTrue);
      expect(app.remoteStatus, contains(online ? '已上線' : '已送出開機指令'));
      await tester.pump(const Duration(seconds: 3));
      expect(app.launches, 0);
      expect(app.connectSeconds, 3);
      await tester.pump(const Duration(seconds: 3));
      await run;
      final param = 'name=${Uri.encodeQueryComponent(_name)}';
      expect(relay.requests, [
        '$_relay/check?$param',
        if (!online) '$_relay/wol?$param',
      ]);
      expect(probes, List.filled(3, 'desktop.ts.net:3391'));
      expect(app.launches, 1);
      expect(app.remoteBusy, isFalse);
    });
  }

  test('中繼異常或查無電腦不誤送 WoL，封包數為零不等待', () async {
    final relay = _Relay();
    final app = _App(relayGet: relay.get, rdpReady: (_) async => false);
    addTearDown(app.dispose);
    for (final error in const [
      HttpResult('ERR', '連線逾時'),
      HttpResult('404', ''),
      HttpResult('200', '<html>'),
    ]) {
      relay.check = error;
      await app.quickConnect(_relay);
      expect(app.remoteBusy, isFalse);
      expect(app.remoteStatus, startsWith('❌'));
    }
    expect(relay.requests.every((s) => s.contains('/check?')), isTrue);
    relay.check = const HttpResult('200', 'offline');
    relay.wol = const HttpResult('200', 'name=PC\nsent=0 packets\n');
    await app.quickConnect(_relay);
    expect(app.remoteStatus, contains('未送出開機封包'));
    expect(app.launches, 0);
  });

  test('取消等待中的狀態查詢，舊回應不會再喚醒或干擾新連線', () async {
    final pending = Completer<HttpResult>();
    var requests = 0;
    var ready = false;
    final app = _App(
      relayGet: (_, _) {
        requests++;
        return pending.future;
      },
      rdpReady: (_) async => ready,
    );
    addTearDown(app.dispose);
    final run = app.quickConnect(_relay);
    await Future<void>.value();
    expect(requests, 1);
    app.cancelQuickConnect();
    await run;
    expect(app.remoteBusy, isFalse);
    ready = true;
    await app.quickConnect(_relay);
    pending.complete(const HttpResult('200', 'offline'));
    await Future<void>.value();
    expect(requests, 1);
    expect(app.launches, 1);
  });

  testWidgets('120 秒逾時可重試，遲到的連線與已銷毀的狀態不會開啟桌面', (tester) async {
    final probe = Completer<bool>();
    final app = _App(relayGet: _Relay().get, rdpReady: (_) => probe.future);
    final run = app.quickConnect(_relay);
    await tester.pump(const Duration(seconds: 120));
    await run;
    expect(app.connectTimedOut, isTrue);
    expect(app.remoteBusy, isFalse);
    final retry = app.quickConnect(_relay);
    app.dispose();
    probe.complete(true);
    await tester.pump();
    await retry;
    expect(app.launches, 0);
  });

  for (final width in [320.0, 1100.0]) {
    testWidgets('一鍵連線可取消、顯示進度、逾時重試（$width）', (tester) async {
      var ready = false;
      final relay = _Relay();
      final app = _App(
        isWindows: width > 900,
        relayGet: relay.get,
        rdpReady: (_) async => ready,
      );
      addTearDown(app.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(Size(width, 720));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildM3Theme(),
          home: Scaffold(body: RemotePage(app: app)),
        ),
      );
      Future<void> tap(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await tester.pump();
      }

      await tap('一鍵連線');
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('已等候 2 秒 / 120 秒'), findsOneWidget);
      await tap('取消連線');
      await tester.pump(const Duration(seconds: 4));
      expect(app.remoteStatus, contains('已取消'));
      expect(app.launches, 0);
      await tap('一鍵連線');
      await tester.pump(const Duration(seconds: 120));
      expect(app.remoteStatus, contains('120 秒'));
      ready = true;
      await tap('重試連線');
      expect(app.launches, 1);
      expect(find.text('一鍵連線'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
