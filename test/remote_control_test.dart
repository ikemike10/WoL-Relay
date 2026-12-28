import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wolrelay/src/app_state.dart';
import 'package:wolrelay/src/models.dart';
import 'package:wolrelay/src/net.dart';
import 'package:wolrelay/src/store.dart';

const _relay = 'relay.example';
const _computer = 'PC|00:11:22:33:44:55|192.168.1.2|pc.example:3389\n';
const _sent = HttpResult('200', 'name=PC\r\nsent=8 packets\r\n');

class _MemoryStore extends ConfigStore {
  String saved = '';

  @override
  Future<void> save(AppConfig cfg) async => saved = cfg.toJsonString();
}

AppState _controller(Future<HttpResult> Function(String) request) {
  final app =
      AppState(
          store: _MemoryStore(),
          relayGet: (_, path) => request(path),
          rdpReady: (_) async => false,
        )
        ..remoteNames = ['PC']
        ..selectedName = 'PC'
        ..remoteRdp = {'PC': 'pc.example:3389'};
  addTearDown(app.dispose);
  return app;
}

void main() {
  test('檢查狀態只在中繼端明確回報 offline 時顯示離線', () async {
    var reply = const HttpResult('200', 'offline\r\n');
    final app = _controller((_) async => reply);
    await app.checkRemote(_relay);
    expect(app.remoteStatus, contains('離線'));
    reply = const HttpResult('200', 'online\n');
    await app.checkRemote(_relay);
    expect(app.remoteStatus, contains('已上線'));
    for (final error in const [
      HttpResult('404', 'not found'),
      HttpResult('500', 'error'),
      HttpResult('200', '<html>login</html>'),
      HttpResult('200', ''),
    ]) {
      reply = error;
      await app.checkRemote(_relay);
      expect(app.remoteStatus, startsWith('❌'), reason: error.code);
      expect(app.remoteBusy, isFalse);
    }
  });

  for (final quick in [false, true]) {
    testWidgets('${quick ? '一鍵連線' : '手動開機'}：零封包或無效回應不能顯示已送出或繼續等待', (
      tester,
    ) async {
      var wake = _sent;
      final requests = <String>[];
      final app = _controller((path) async {
        requests.add(path);
        return path.startsWith('/wol?')
            ? wake
            : const HttpResult('200', 'offline');
      });
      for (final body in [
        'name=PC\nsent=0 packets\n',
        'sent= 0 packets\r\n',
        '<html>login</html>',
        'sent=unknown packets',
        '',
      ]) {
        requests.clear();
        wake = HttpResult('200', body);
        final run = quick ? app.quickConnect(_relay) : app.wakeRemote(_relay);
        await tester.pump();
        expect(app.remoteStatus, startsWith('❌'), reason: body);
        expect(app.remoteBusy, isFalse);
        expect(app.polling, isFalse);
        await run;
        await tester.pump(const Duration(seconds: 6));
        expect(requests, [if (quick) '/check?name=PC', '/wol?name=PC']);
      }
    });
  }

  testWidgets('手動開機：慢速檢查不重疊，60 秒到期後忽略遲到的上線回應', (tester) async {
    final pending = Completer<HttpResult>();
    var checks = 0;
    final app = _controller((path) async {
      if (path.startsWith('/wol?')) return _sent;
      checks++;
      return pending.future;
    });
    final run = app.wakeRemote(_relay);
    await tester.pump();
    expect(app.polling, isTrue);
    await tester.pump(const Duration(seconds: 60));
    expect(checks, 1);
    expect(app.remoteBusy, isFalse);
    expect(app.polling, isFalse);
    expect(app.remoteStatus, contains('60 秒'));
    final status = app.remoteStatus;
    pending.complete(const HttpResult('200', 'online'));
    await tester.pump();
    await run;
    expect(app.remoteStatus, status);
  });

  testWidgets('手動開機：正常上線後停止輪詢', (tester) async {
    var checks = 0;
    final app = _controller((path) async {
      if (path.startsWith('/wol?')) return _sent;
      return HttpResult('200', ++checks == 1 ? 'offline' : 'online');
    });
    final run = app.wakeRemote(_relay);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await run;
    expect(app.remoteStatus, contains('已上線'));
    expect(app.remoteBusy, isFalse);
    await tester.pump(const Duration(seconds: 60));
    expect(checks, 2);
  });

  testWidgets('輪詢暫時斷線後可恢復，期間不重送開機指令', (tester) async {
    var wakes = 0;
    var checks = 0;
    final app = _controller((path) async {
      if (path.startsWith('/wol?')) {
        wakes++;
        return _sent;
      }
      return ++checks == 1
          ? const HttpResult('ERR', '連線逾時')
          : const HttpResult('200', 'online');
    });
    final run = app.wakeRemote(_relay);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(app.remoteStatus, contains('連線逾時'));
    expect(app.polling, isTrue);
    await tester.pump(const Duration(seconds: 3));
    await run;
    expect(app.remoteStatus, contains('已上線'));
    expect(wakes, 1);
    expect(checks, 2);
  });

  testWidgets('手動開機：關閉控制端後不再送出查詢', (tester) async {
    final requests = <String>[];
    final app = AppState(
      relayGet: (_, path) async {
        requests.add(path);
        return path.startsWith('/wol?')
            ? _sent
            : const HttpResult('200', 'online');
      },
    )..selectedName = 'PC';
    final run = app.wakeRemote(_relay);
    await tester.pump();
    app.dispose();
    await tester.pump(const Duration(seconds: 3));
    await run;
    expect(requests, ['/wol?name=PC']);
  });

  test('不同中繼端的同名電腦各自綁定 RDP 檔，重啟及清除後仍分開', () async {
    final store = _MemoryStore();
    AppState create() {
      final app = AppState(
        store: store,
        relayGet: (_, _) async => const HttpResult('200', _computer),
      );
      addTearDown(app.dispose);
      return app;
    }

    final app = create();
    app.cfg = AppConfig.fromJson({
      'last_relay_ip': _relay,
      'rdp_files': {'PC': 'home.rdp'},
    });
    await app.fetchRemoteList(_relay);
    expect(app.rdpFile, 'home.rdp');
    await app.fetchRemoteList('office.example');
    expect(app.rdpFile, isEmpty);
    await app.pickRdpFile('office.rdp');
    final restored = create()..cfg = AppConfig.fromJsonString(store.saved);
    await restored.fetchRemoteList('office.example');
    expect(restored.rdpFile, 'office.rdp');
    await restored.fetchRemoteList('http://RELAY.example:8080/');
    expect(restored.rdpFile, 'home.rdp');
    await restored.clearRdpFile();
    await restored.fetchRemoteList('office.example');
    expect(restored.rdpFile, 'office.rdp');
    await restored.fetchRemoteList(_relay);
    expect(restored.rdpFile, isEmpty);
  });

  test('重新取得同一份清單時保留仍存在的選擇，移除後才改選第一台', () async {
    var body = '${_computer}Work|11:22:33:44:55:66|192.168.1.3|\n';
    final app = _controller((_) async => HttpResult('200', body));
    await app.fetchRemoteList(_relay);
    app.selectRemote('Work');
    await app.fetchRemoteList(_relay);
    expect(app.selectedName, 'Work');
    body = _computer;
    await app.fetchRemoteList(_relay);
    expect(app.selectedName, 'PC');
  });

  test('中繼端擋下會破壞清單欄位或換行的內容', () async {
    final app = AppState(store: _MemoryStore());
    addTearDown(app.dispose);
    for (final (name, ip, rdp) in [
      ('PC|房間', '192.168.1.2', ''),
      ('PC', '192.168.1.2|其他', ''),
      ('PC', '192.168.1.2', 'pc.example\n其他'),
    ]) {
      final saved = await app.saveComputer(
        name: name,
        mac: '00:11:22:33:44:55',
        ip: ip,
        rdp: rdp,
      );
      expect(saved, isNull);
      expect(app.cfg.computers, isEmpty);
    }
  });

  test('控制端略過欄位錯位的電腦，同時保留三欄舊版清單', () async {
    const body =
        'PC|房間|00:11:22:33:44:55|192.168.1.2|pc.example\n'
        'Work|11:22:33:44:55:66|192.168.1.3\n';
    final app = _controller((_) async => const HttpResult('200', body));
    await app.fetchRemoteList(_relay);
    expect(app.remoteNames, ['Work']);
    expect(app.remoteRdp, {'Work': '192.168.1.3'});
  });
}
