import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wolrelay/src/app_state.dart';
import 'package:wolrelay/src/models.dart';
import 'package:wolrelay/src/rdp.dart';
import 'package:wolrelay/src/store.dart';

class _TestStore extends ConfigStore {
  @override
  Future<void> save(AppConfig cfg) async {}
}

class _LoopbackController extends AppState {
  _LoopbackController({required super.rdpReady}) : super(store: _TestStore());

  final launched = <String?>[];

  @override
  Future<AppDialog?> openRemoteRdp() async {
    launched.add(selectedName);
    return null;
  }
}

// 與 testWidgets 分開執行，以免 Flutter 的模擬 HTTP 用戶端攔截本機請求。
void main() {
  test('本機 HTTP 清單、離線、模擬喚醒到 TCP 就緒，中文與特殊字元名稱一致', () async {
    const name = '客廳 A&B+1';
    final relay = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => relay.close(force: true));
    final desktop = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(desktop.close);
    final accepted = Completer<void>();
    desktop.listen((socket) {
      socket.destroy();
      if (!accepted.isCompleted) accepted.complete();
    });
    final address = '127.0.0.1:${relay.port}';
    final endpoint = '127.0.0.1:${desktop.port}';
    final requests = <(String, String?)>[];
    relay.listen((request) {
      final uri = request.uri;
      requests.add((uri.path, uri.queryParameters['name']));
      request.response.headers.contentType = ContentType.text;
      request.response.write(switch (uri.path) {
        '/computers' => '$name|00:11:22:33:44:55|127.0.0.1|$endpoint\r\n',
        '/check' => 'offline\r\n',
        '/wol' => 'name=$name\r\nsent=4 packets\r\n',
        _ => '',
      });
      request.response.close();
    });
    final probes = <String>[];
    final app = _LoopbackController(
      rdpReady: (target) async {
        probes.add(target.address);
        if (probes.length == 1) return false; // 模擬尚未開機。
        expect(target.address, endpoint);
        return rdpReachable(target);
      },
    );
    addTearDown(app.dispose);
    await app.fetchRemoteList(address);
    expect(app.selectedName, name, reason: app.remoteStatus);
    await app.quickConnect(address).timeout(const Duration(seconds: 12));
    expect(requests, [('/computers', null), ('/check', name), ('/wol', name)]);
    expect(probes, [endpoint, endpoint]);
    expect(app.launched, [name]);
    await accepted.future.timeout(const Duration(seconds: 2));
  });
}
