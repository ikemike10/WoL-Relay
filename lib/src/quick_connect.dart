import 'dart:async';
import 'dart:io';

import 'net.dart';
import 'rdp.dart';

/// 一次操作固定使用同一台中繼、目標電腦和 RDP 位址，最多請求一次 WoL。
class QuickConnect {
  QuickConnect({
    required this.name,
    required this.relay,
    required this.address,
    required this.file,
    required this.onProgress,
    required this.get,
    required this.ready,
  });

  static const limit = 120;
  final String name;
  final String relay;
  final String address;
  final String file;
  final void Function(String) onProgress;
  final Future<HttpResult> Function(String, String) get;
  final Future<bool> Function(RdpEndpoint) ready;

  final _result = Completer<bool>();
  final _clock = Stopwatch();
  Timer? _ticker;
  Timer? _retry;
  late final RdpEndpoint _target;
  late String status = '⏳ 正在檢查 $name 的遠端桌面…';
  int elapsed = 0;
  bool timedOut = false;

  Future<bool> start() {
    _clock.start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      elapsed = timer.tick;
      if (_active) onProgress(status);
    });
    onProgress(status);
    unawaited(_check(first: true));
    return _result.future;
  }

  // 延遲回來的 HTTP 或 TCP 結果不能在取消或逾時之後再喚醒或啟動 RDP。
  bool get _active {
    if (_result.isCompleted) return false;
    if (elapsed >= limit || _clock.elapsed.inSeconds >= limit) {
      timedOut = true;
      _finish('⚠️ 等待 $limit 秒仍無法連線，請確認 $name 的遠端桌面、位址與網路後重試');
      return false;
    }
    return true;
  }

  void cancel() => _finish('已取消一鍵連線');

  void _finish(String message, {bool connect = false}) {
    if (_result.isCompleted) return;
    _ticker?.cancel();
    _retry?.cancel();
    _clock.stop();
    status = message;
    _result.complete(connect);
  }

  Future<void> _check({bool first = false}) async {
    try {
      if (first) {
        _target = file.isEmpty
            ? RdpEndpoint.parse(address)
            : await RdpEndpoint.fromFile(file);
      }
      if (!_active) return;
      final reachable = await ready(_target);
      if (!_active) return;
      if (reachable) {
        _finish('🖥 正在開啟 $name 的遠端桌面…', connect: true);
        return;
      }
      if (first) await _wakeIfOffline();
      if (_active) {
        _retry = Timer(const Duration(seconds: 3), _check);
      }
    } on FormatException catch (e) {
      _finish('⚠️ ${e.message}');
    } on FileSystemException {
      _finish('❌ 無法讀取 RDP 檔，請確認檔案與權限');
    } catch (_) {
      _finish('❌ 無法確認遠端桌面狀態，請檢查連線後重試');
    }
  }

  Future<void> _wakeIfOffline() async {
    final query = 'name=${Uri.encodeQueryComponent(name)}';
    onProgress(status = '⏳ 正在向中繼端確認 $name 是否上線…');
    final check = await get(relay, '/check?$query');
    if (!_active || !_relayOk(check)) return;
    if (check.trimmed == 'online') {
      onProgress(status = '⏳ $name 已上線，等待遠端桌面就緒…');
      return;
    }
    if (check.trimmed != 'offline') {
      _finish('❌ 無法辨識中繼端的電腦狀態，未送出開機指令');
      return;
    }
    onProgress(status = '📡 $name 離線，正在發送開機指令…');
    final wake = await get(relay, '/wol?$query');
    if (!_active || !_relayOk(wake)) return;
    if (RegExp(r'^sent=0\b', multiLine: true).hasMatch(wake.body)) {
      _finish('❌ 中繼端未送出開機封包，請檢查 MAC 與網路設定');
      return;
    }
    onProgress(status = '📡 已送出開機指令，等待 $name 的遠端桌面就緒…');
  }

  bool _relayOk(HttpResult result) {
    if (result.ok) return true;
    _finish(switch (result.code) {
      '404' => '❌ 中繼端找不到這台電腦，請重新取得清單',
      'ERR' => '❌ ${result.body}',
      _ => '❌ 中繼端回應：${result.code}',
    });
    return false;
  }
}
