import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'native.dart';
import 'net.dart';
import 'quick_connect.dart';
import 'rdp.dart';
import 'relay_server.dart';
import 'store.dart';
import 'tailscale.dart';
import 'update.dart';

String baseName(String path) => path.replaceAll('\\', '/').split('/').last;

class AppState extends ChangeNotifier {
  AppState({
    ConfigStore? store,
    this._relayGet = relayHttpGet,
    this._rdpReady = rdpReachable,
  }) : _store = store ?? ConfigStore();

  final ConfigStore _store;
  final Future<HttpResult> Function(String, String) _relayGet;
  final Future<bool> Function(RdpEndpoint) _rdpReady;
  final RelayServer _server = RelayServer();

  AppConfig cfg = AppConfig();

  // ---------------- 環境 ----------------
  String? lanIp;
  TsInfo ts = const TsInfo(TsStatus.unavailable);
  Future<void>? _tsRefresh;
  UpdateInfo? availableUpdate;
  Future<void>? _updateCheck;
  DateTime? _lastUpdateCheck;
  bool updateInstalling = false;
  double updateProgress = 0;
  String? updateError;
  String? _dismissedUpdateTag;
  bool _disposed = false;
  bool get refreshingTs => _tsRefresh != null;
  bool get checkingUpdate => _updateCheck != null;
  bool get updateDismissed => availableUpdate?.tag == _dismissedUpdateTag;

  // ---------------- 中繼端 ----------------
  int port = 8080;
  String relayStatus = '等待操作…';
  bool _nativeRunning = false;
  Timer? _ticker;
  bool _checkingNative = false;

  // 掃描
  bool scanning = false;
  int scanDone = 0;
  int scanTotal = 254;
  List<ScanRow> scanRows = [];
  String scanLabel = '';

  // Android 原生狀態
  bool bubbleEnabled = true;
  bool canDrawOverlays = true;
  bool hasNotifPermission = true;

  // Windows 開機自啟動
  bool autostartEnabled = false;

  // ---------------- 控制端 ----------------
  List<String> remoteNames = [];
  Map<String, String> remoteRdp = {};
  String? selectedName;
  String rdpFile = '';
  int rdpFieldRevision = 0;
  String remoteStatus = '尚未取得清單';
  String? _listRelay;
  String? _requestRelay;
  int _requestId = 0;
  bool remoteBusy = false;
  Completer<void>? _wake;
  Timer? _pollTimer;
  bool get polling => _pollTimer != null;
  QuickConnect? _quick;
  bool get connecting => _quick != null;
  int get connectSeconds => _quick?.elapsed ?? 0;
  bool connectTimedOut = false;

  bool get isAndroid => Platform.isAndroid;
  bool get isWindows => Platform.isWindows;

  bool get relayRunning =>
      Platform.isAndroid ? _nativeRunning : _server.running;

  int get portNumber => port;

  String get scanHint => Platform.isWindows
      ? '找出同網段的電腦（Windows 可讀 ARP，會顯示 MAC）'
      : '找出同網段的電腦（Android 10+ 多數讀不到 ARP，MAC 需手動輸入）';

  String? get _startupCmdPath {
    if (!Platform.isWindows) return null;
    final appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) return null;
    return '$appData\\Microsoft\\Windows\\Start Menu\\Programs\\Startup'
        '\\WoLRelay_Relay.cmd';
  }

  // =========================================================================
  // 初始化
  // =========================================================================
  Future<void> init({String? startRdp, bool startRelay = false}) async {
    cfg = await _store.load();
    port = 8080;
    if (Platform.isWindows) {
      final p = _startupCmdPath;
      autostartEnabled = p != null && File(p).existsSync();
    }
    unawaited(refreshTailscale());
    unawaited(refreshUpdate());
    lanIp = await localIpv4();

    if (Platform.isAndroid) {
      await _syncNativeComputers();
      bubbleEnabled = await Native.isBubbleEnabled();
      canDrawOverlays = await Native.canDrawOverlays();
      hasNotifPermission = await Native.hasNotificationPermission();
      _nativeRunning = await Native.isRelayServiceRunning();
      _ticker = Timer.periodic(const Duration(seconds: 2), (_) {
        _checkNativeService();
      });
    }
    if (startRdp != null && startRdp.trim().isNotEmpty) {
      rdpFile = startRdp.trim();
      rdpFieldRevision++;
    }
    notifyListeners();
    if (startRelay && Platform.isWindows) {
      await startRelayServiceAuto();
    }
  }

  /// Windows `--relay` 開機自動啟動中繼（若清單為空仍啟動，等清單補上後即可用）。
  Future<void> startRelayServiceAuto() async {
    if (relayRunning) return;
    if (Platform.isAndroid) {
      if (cfg.computers.isEmpty) return;
    }
    await startRelay();
  }

  Future<void> _syncNativeComputers() async {
    if (!Platform.isAndroid) return;
    try {
      final json = jsonEncode(cfg.computers.map((c) => c.toJson()).toList());
      await Native.syncComputers(json);
    } catch (_) {}
  }

  Future<void> _persist() async {
    await _store.save(cfg);
    await _syncNativeComputers();
  }

  // 兩頁共用同一次查詢；不讓 CLI 阻塞首頁或 --relay 啟動。
  Future<void> refreshTailscale() {
    final pending = _tsRefresh;
    if (pending != null) return pending;
    final refresh = _loadTailscale();
    _tsRefresh = refresh;
    notifyListeners();
    return refresh;
  }

  Future<void> _loadTailscale() async {
    try {
      ts = await detectTailscale();
    } catch (_) {
      ts = const TsInfo(TsStatus.unavailable);
    } finally {
      _tsRefresh = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refreshUpdate({bool showError = false}) {
    final pending = _updateCheck;
    if (pending != null) return pending;
    final check = _loadUpdate(showError: showError);
    _updateCheck = check;
    notifyListeners();
    return check;
  }

  Future<void> _loadUpdate({required bool showError}) async {
    _lastUpdateCheck = DateTime.now();
    updateError = null;
    try {
      final found = await UpdateService.checkLatest();
      availableUpdate = found;
      if (found != null) _dismissedUpdateTag = null;
      if (found == null && showError) updateError = '目前已是最新版本';
    } catch (e) {
      if (showError) updateError = '無法檢查更新：$e';
    } finally {
      _updateCheck = null;
      if (!_disposed) notifyListeners();
    }
  }

  void dismissUpdate() {
    final update = availableUpdate;
    if (update == null) return;
    _dismissedUpdateTag = update.tag;
    notifyListeners();
  }

  Future<bool> installUpdate() async {
    final update = availableUpdate;
    if (update == null || updateInstalling) return false;
    final asset = update.assetFor(android: isAndroid, windows: isWindows);
    if (asset == null) {
      await Native.openUrl(update.pageUrl);
      return false;
    }
    updateInstalling = true;
    updateProgress = 0;
    updateError = null;
    notifyListeners();
    try {
      final file = await UpdateService.download(
        asset,
        onProgress: (received, total) {
          if (total > 0) updateProgress = received / total;
          if (!_disposed) notifyListeners();
        },
      );
      final opened = await Native.installUpdate(file.path);
      if (!opened) {
        updateError = '無法啟動安裝程式，已改為開啟下載頁';
        await Native.openUrl(update.pageUrl);
      }
      return opened;
    } catch (e) {
      updateError = '更新失敗：$e';
      return false;
    } finally {
      updateInstalling = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> onResume() async {
    unawaited(refreshTailscale());
    final lastUpdate = _lastUpdateCheck;
    if (lastUpdate == null ||
        DateTime.now().difference(lastUpdate) >= const Duration(hours: 6)) {
      unawaited(refreshUpdate());
    }
    lanIp = await localIpv4();
    if (Platform.isAndroid) {
      canDrawOverlays = await Native.canDrawOverlays();
      hasNotifPermission = await Native.hasNotificationPermission();
      final running = await Native.isRelayServiceRunning();
      if (running != _nativeRunning) {
        _nativeRunning = running;
        if (!running) relayStatus = '⏹ 服務已停止';
      }
      if (bubbleEnabled && canDrawOverlays && _nativeRunning) {
        await Native.setBubbleEnabled(true);
      }
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _checkNativeService() async {
    if (_checkingNative || !Platform.isAndroid) return;
    _checkingNative = true;
    try {
      final running = await Native.isRelayServiceRunning();
      if (running != _nativeRunning) {
        _nativeRunning = running;
        if (!running && !relayStatus.startsWith('❌')) {
          relayStatus = '⏹ 服務已停止';
        }
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _checkingNative = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _finishWake();
    _quick?.cancel();
    _quick = null;
    _ticker?.cancel();
    _server.stop();
    super.dispose();
  }

  Future<void> shutdown() async {
    _invalidateRequest();
    cancelQuickConnect();
    _finishWake();
    _ticker?.cancel();
    if (Platform.isAndroid) {
      try {
        await Native.stopRelayService();
      } catch (_) {}
    } else {
      await _server.stop();
    }
  }

  // =========================================================================
  // 中繼端：服務
  // =========================================================================
  Future<String?> startRelay() async {
    if (relayRunning) return null;
    if (Platform.isAndroid) {
      await _syncNativeComputers();
      final err = await Native.startRelayService();
      if (err == null) {
        _nativeRunning = true;
        relayStatus = '✅ 中繼服務已啟動，監聽埠 $port（下拉通知列可見常駐通知）';
        notifyListeners();
        return null;
      }
      relayStatus = '❌ 無法啟動服務：$err';
      notifyListeners();
      return err;
    }
    final err = await _server.start(
      computers: () => cfg.computers,
      localIp: () => lanIp,
      onWol: _onWolRequest,
      onShutdown: _shutdownTarget,
      port: port,
    );
    if (err == null) {
      relayStatus = '✅ 中繼服務已啟動，監聽 ${_server.bindSummary}';
      notifyListeners();
      return null;
    }
    relayStatus = '❌ 無法啟動服務：$err';
    notifyListeners();
    return err;
  }

  void _onWolRequest(ComputerEntry entry) {
    relayStatus = '📡 收到 /wol 請求：${entry.name}';
    notifyListeners();
  }

  Future<String?> _shutdownTarget(ComputerEntry entry) async {
    if (!Platform.isWindows) return 'Android 中繼不支援遠端關機';
    final host = entry.ip.trim();
    if (host.isEmpty) return '${entry.name} 未設定區網 IP';
    relayStatus = '⏻ 收到 /shutdown 請求：${entry.name}';
    notifyListeners();
    try {
      final result = await Process.run('shutdown.exe', [
        '/m',
        '\\\\$host',
        '/s',
        '/t',
        '0',
        '/f',
      ]).timeout(const Duration(seconds: 15));
      if (result.exitCode == 0) {
        relayStatus = '⏻ 已送出 ${entry.name} 的關機指令';
        notifyListeners();
        return null;
      }
      final output = '${result.stderr}\n${result.stdout}'.trim();
      final error = output.isEmpty
          ? 'Windows shutdown.exe 回傳錯誤碼 ${result.exitCode}'
          : output;
      relayStatus = '❌ 遠端關機失敗：$error';
      notifyListeners();
      return error;
    } on TimeoutException {
      const error = '遠端關機逾時，請確認目標電腦與權限設定';
      relayStatus = '❌ $error';
      notifyListeners();
      return error;
    } catch (e) {
      final error = '無法執行遠端關機：$e';
      relayStatus = '❌ $error';
      notifyListeners();
      return error;
    }
  }

  Future<void> stopRelay() async {
    if (Platform.isAndroid) {
      await Native.stopRelayService();
      _nativeRunning = false;
    } else {
      await _server.stop();
    }
    relayStatus = '⏹ 服務已停止';
    notifyListeners();
  }

  Future<void> copyTs() async {
    final ip = ts.ip;
    if (ip == null || ip.isEmpty) {
      relayStatus = '⚠️ 偵測不到 Tailscale IP，請先登入 Tailscale';
      notifyListeners();
      return;
    }
    await copyToClipboard(ip);
    relayStatus = '📋 已複製 $ip，請貼到控制端';
    notifyListeners();
  }

  // Android 懸浮視窗
  Future<bool> toggleBubble(bool value) async {
    bubbleEnabled = value;
    await Native.setBubbleEnabled(value);
    if (value) {
      canDrawOverlays = await Native.canDrawOverlays();
      if (canDrawOverlays) {
        relayStatus = '✅ 懸浮視窗已開啟（可拖曳移動，點一下開 App）';
      } else {
        relayStatus = '⚠️ 需要「懸浮窗」權限，請按「授予懸浮窗權限」';
      }
    } else {
      relayStatus = '懸浮視窗已關閉';
    }
    notifyListeners();
    return value && !canDrawOverlays;
  }

  Future<void> requestOverlayPermission() async {
    await Native.requestOverlayPermission();
  }

  Future<bool> requestNotificationPermission() async {
    final granted = await Native.requestNotificationPermission();
    hasNotifPermission = granted;
    notifyListeners();
    return granted;
  }

  Future<void> openNotificationSettings() async {
    await Native.openNotificationSettings();
  }

  Future<void> setRelayStatus(String text) async {
    relayStatus = text;
    notifyListeners();
  }

  // Windows 開機自啟動
  Future<String?> setAutostart(bool value) async {
    final path = _startupCmdPath;
    if (path == null) return '找不到啟動資料夾';
    try {
      final f = File(path);
      if (value) {
        if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
        final exe = Platform.resolvedExecutable;
        f.writeAsStringSync('@echo off\r\nstart "" "$exe" --relay\r\n');
        autostartEnabled = true;
        relayStatus = '✅ 已設定開機自動啟動中繼';
      } else {
        if (f.existsSync()) f.deleteSync();
        autostartEnabled = false;
        relayStatus = '已取消開機自動啟動';
      }
      notifyListeners();
      return null;
    } catch (e) {
      relayStatus = '❌ 設定開機啟動失敗：$e';
      notifyListeners();
      return '$e';
    }
  }

  // =========================================================================
  // 中繼端：電腦清單
  // =========================================================================
  /// 儲存（新增或依名稱更新）；成功回傳格式化後的名稱。
  Future<String?> saveComputer({
    required String name,
    required String mac,
    required String ip,
    required String rdp,
  }) async {
    final n = name.trim();
    if (n.isEmpty) {
      relayStatus = '⚠️ 請輸入電腦名稱';
      notifyListeners();
      return null;
    }
    final m = mac.trim();
    if (m.isEmpty) {
      relayStatus = '⚠️ 請輸入 MAC 位址';
      notifyListeners();
      return null;
    }
    String formatted;
    try {
      formatted = formatMac(parseMac(m));
    } on MacFormatException catch (e) {
      relayStatus = '⚠️ ${e.message}';
      notifyListeners();
      return null;
    }
    final entryIp = ip.trim();
    final entryRdp = rdp.trim();
    // /computers 以直線分欄、換行分筆，兩個平台都沒有跳脫字元。
    if ([n, entryIp, entryRdp].any(RegExp(r'[|\r\n]').hasMatch)) {
      setRelayStatusLocal('⚠️ 電腦名稱、IP 和 RDP 位址不能包含「|」或換行');
      return null;
    }
    var found = false;
    for (final c in cfg.computers) {
      if (c.name.toLowerCase() == n.toLowerCase()) {
        c.mac = formatted;
        c.ip = entryIp;
        c.rdp = entryRdp;
        found = true;
        break;
      }
    }
    if (!found) {
      cfg.computers.add(
        ComputerEntry(name: n, mac: formatted, ip: entryIp, rdp: entryRdp),
      );
    }
    await _persist();
    relayStatus = '✅ 已儲存：$n';
    notifyListeners();
    return n;
  }

  Future<void> deleteComputer(String name) async {
    cfg.computers.removeWhere(
      (c) => c.name.toLowerCase() == name.toLowerCase(),
    );
    await _persist();
    relayStatus = '已刪除：$name';
    notifyListeners();
  }

  void setRelayStatusLocal(String text) {
    relayStatus = text;
    notifyListeners();
  }

  void setRemoteStatus(String text) {
    remoteStatus = text;
    notifyListeners();
  }

  Future<void> checkSelected(ComputerEntry c) async {
    if (c.ip.trim().isEmpty) {
      relayStatus = '⚠️ ${c.name} 未設定 IP，無法偵測';
      notifyListeners();
      return;
    }
    relayStatus = '⏳ 檢查 ${c.name}（${c.ip}）…';
    notifyListeners();
    final ok = await pingHost(c.ip);
    relayStatus = ok
        ? '🟢 ${c.name} 已上線（ping ${c.ip}）'
        : '🔴 ${c.name} 離線（ping ${c.ip} 無回應）';
    notifyListeners();
  }

  Future<AppDialog?> packetTest(ComputerEntry c) async {
    if (c.mac.trim().isEmpty) {
      relayStatus = '⚠️ ${c.name} 沒有 MAC，無法產生魔術封包';
      notifyListeners();
      return null;
    }
    relayStatus = '📡 正在送出魔術封包給 ${c.name} …';
    notifyListeners();
    final r = await sendWol(
      c.mac,
      c.ip,
      rounds: 6,
      extraPorts: true,
      localIp: lanIp,
    );
    final online = c.ip.trim().isNotEmpty ? await pingHost(c.ip) : false;
    if (!r.ok) {
      relayStatus = '❌ 封包送出失敗';
      notifyListeners();
      return AppDialog(
        title: '❌ 封包送出失敗',
        message: '目標：${c.name}\nMAC：${c.mac}\n\n${r.errors.join('\n')}',
      );
    }
    final lines = <String>[
      '目標：${c.name}',
      'MAC：${r.mac}',
      '封包長度：${r.packetLength} bytes（正確為 102）',
      '內容前 12 bytes：${r.hexPreview} …',
      '（6 個 FF + MAC 重複 16 次）',
      '',
      '已送出：${r.sent} 個封包（共 ${r.rounds} 輪）',
      '目的地：',
      ...r.targets.map((t) => '  • $t'),
    ];
    if (r.errors.isNotEmpty) {
      lines.addAll(['', '部分失敗：', ...r.errors.map((e) => '  • $e')]);
    }
    lines.add('');
    if (online) {
      lines.addAll([
        'ℹ️ 電腦目前「在線」（ping 有回應）。',
        '代表封包已正確產生並送出，但電腦本來就開著，',
        '無法驗證「喚醒」。要驗證喚醒請先讓電腦進入',
        '睡眠／休眠／關機，再按「開機」。',
        '',
        '建議測「休眠」或「關機」：',
        '• 休眠 S4 → 有線可喚醒',
        '• 關機 S5 → 有線可喚醒（最穩）',
        '• 睡眠 S0 → 多半叫不醒（網卡不支援 S0ix 喚醒）',
      ]);
      relayStatus = '✅ 已送出 ${r.sent} 個封包（電腦在線，無法驗證喚醒）';
    } else {
      lines.addAll([
        'ℹ️ 電腦目前「離線」（ping 無回應）。',
        '若封包到達且 WoL 設定正確，約 10～30 秒內會開機。',
      ]);
      relayStatus = '✅ 已送出 ${r.sent} 個封包，等待電腦開機…';
    }
    notifyListeners();
    return AppDialog(title: '🧪 封包測試結果', message: lines.join('\n'));
  }

  // =========================================================================
  // 中繼端：區網掃描
  // =========================================================================
  Future<void> startScan() async {
    if (scanning) return;
    scanning = true;
    scanRows = [];
    scanDone = 0;
    scanTotal = 254;
    scanLabel = '掃描中… 0 / 254';
    notifyListeners();

    var ip = lanIp;
    if (ip == null || !isIpv4(ip) || isTailscaleIp(ip)) {
      ip = await localIpv4();
      lanIp = ip;
    }
    if (ip == null || !isIpv4(ip) || isTailscaleIp(ip)) {
      scanning = false;
      relayStatus = '❌ 無法取得區網 IP，請先連上家中 Wi-Fi 或確認網路已連線';
      notifyListeners();
      return;
    }
    try {
      final res = await scanLan(
        baseIp: ip,
        onProgress: (done, total) {
          scanDone = done;
          scanTotal = total;
          scanLabel = '掃描中… $done / $total';
          notifyListeners();
        },
      );
      scanning = false;
      scanRows = res.rows;
      scanLabel =
          '✅ 完成：找到 ${res.onlineCount} 台線上裝置'
          '（含 ARP 表共 ${res.rows.length} 筆）';
      if (res.rows.isNotEmpty) {
        relayStatus = '📝 點擊任一結果即可帶入欄位，再按「儲存」';
      }
      notifyListeners();
    } catch (e) {
      scanning = false;
      relayStatus = '❌ 掃描失敗：$e';
      notifyListeners();
    }
  }

  void noteScanRowApplied(ScanRow row) {
    final hasMac = row.mac.trim().isNotEmpty && row.mac.trim() != '—';
    if (hasMac) {
      relayStatus = '📝 已帶入 ${row.ip} / ${row.mac}，按「儲存」新增';
    } else {
      relayStatus = '⚠️ 名稱/IP 已帶入，但沒有 MAC，請手動輸入';
    }
    notifyListeners();
  }

  // =========================================================================
  // 控制端
  // =========================================================================
  String get defaultRelayIp => cfg.lastRelayIp;

  String cleanRelayIp(String input) {
    var raw = input.trim();
    raw = raw.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    raw = raw.split('/').first;
    return raw;
  }

  // 同一個位址也可能被取消後重新查詢。只有目前的請求能更新畫面或解除忙碌狀態。
  int _beginRequest(String relay, String message) {
    final id = ++_requestId;
    _requestRelay = relay;
    remoteBusy = true;
    setRemoteStatus(message);
    return id;
  }

  void _invalidateRequest() {
    if (_requestRelay == null) return;
    _requestId++;
    _requestRelay = null;
    remoteBusy = false;
  }

  void relayAddressChanged(String text) {
    final relay = _requestRelay ?? _listRelay;
    if (relay == null || relay == cleanRelayIp(text)) return;
    _invalidateRequest();
    cancelQuickConnect();
    _finishWake();
    connectTimedOut = false;
    _listRelay = null;
    remoteNames = [];
    remoteRdp = {};
    selectedName = null;
    rdpFile = '';
    rdpFieldRevision++;
    setRemoteStatus('中繼位址已變更，請重新取得電腦清單');
  }

  Future<void> fetchRemoteList(String ipText) async {
    if (remoteBusy || _disposed) return;
    connectTimedOut = false;
    relayAddressChanged(ipText);
    final ip = cleanRelayIp(ipText);
    if (ip.isEmpty) {
      remoteStatus = '⚠️ 請先輸入中繼端 IP';
      notifyListeners();
      return;
    }
    final request = _beginRequest(ip, '⏳ 取得電腦清單…');
    final r = await _relayGet(ip, '/computers');
    if (_disposed || request != _requestId) return;
    if (!r.ok) {
      _invalidateRequest();
      setRemoteStatus(r.isErr ? '❌ ${r.body}' : '❌ 伺服器回應：${r.code}');
      return;
    }
    final names = <String>[];
    final map = <String, String>{};
    for (final line in const LineSplitter().convert(r.body)) {
      if (line.trim().isEmpty) continue;
      final parts = line.split('|');
      if (parts.length != 3 && parts.length != 4) continue;
      final name = parts[0].trim();
      if (name.isEmpty || map.containsKey(name)) continue;
      names.add(name);
      final ipPart = parts[2].trim();
      final rdpPart = parts.length == 4 ? parts[3].trim() : '';
      map[name] = rdpPart.isNotEmpty ? rdpPart : ipPart;
    }
    if (names.isEmpty && r.trimmed.isNotEmpty) {
      _invalidateRequest();
      setRemoteStatus('❌ 回應格式不符，請確認選到執行 WoL Relay 的裝置');
      return;
    }
    if (cfg.lastRelayIp != ip) {
      cfg.rememberRelay(ip);
      await _persist();
      if (_disposed || request != _requestId) return;
    }
    _invalidateRequest();
    final keepSelection = _listRelay == ip && names.contains(selectedName);
    _listRelay = ip;
    remoteNames = names;
    remoteRdp = map;
    if (names.isEmpty) {
      selectedName = null;
      rdpFile = '';
      rdpFieldRevision++;
      remoteStatus = '⚠️ 中繼端尚未新增任何電腦';
    } else {
      if (!keepSelection) {
        selectedName = names.first;
        rdpFile = cfg.rdpFiles[selectedName] ?? '';
        rdpFieldRevision++;
      }
      remoteStatus = '✅ 已取得 ${names.length} 台電腦，選擇後按「一鍵連線」即可自動喚醒並開啟遠端桌面';
    }
    notifyListeners();
  }

  void selectRemote(String? name) {
    _invalidateRequest();
    cancelQuickConnect();
    _finishWake();
    connectTimedOut = false;
    selectedName = name;
    rdpFile = (name == null) ? '' : (cfg.rdpFiles[name] ?? '');
    rdpFieldRevision++;
    if (name != null) {
      if (rdpFile.isNotEmpty) {
        remoteStatus = '📄 $name 使用 ${baseName(rdpFile)}，按「遠端桌面」連線';
      } else {
        remoteStatus = '這台尚未指定 RDP 檔，將用 IP／RDP 位址連線';
      }
    }
    notifyListeners();
  }

  void setRdpText(String text) {
    cancelQuickConnect();
    rdpFile = text;
    if (connectTimedOut) {
      connectTimedOut = false;
      notifyListeners();
    }
  }

  Future<void> pickRdpFile(String? path) async {
    if (_disposed || remoteBusy || path == null || path.trim().isEmpty) return;
    connectTimedOut = false;
    rdpFile = path.trim();
    cfg.rdpFile = rdpFile;
    if (selectedName != null) cfg.rdpFiles[selectedName!] = rdpFile;
    rdpFieldRevision++;
    if (selectedName != null) {
      remoteStatus = '📄 已設定「$selectedName」使用 ${baseName(rdpFile)}';
    } else {
      remoteStatus = '📄 已選擇 RDP 檔：${baseName(rdpFile)}';
    }
    notifyListeners();
    await _persist();
  }

  Future<void> clearRdpFile() async {
    if (_disposed || remoteBusy) return;
    connectTimedOut = false;
    rdpFile = '';
    if (selectedName != null) cfg.rdpFiles.remove(selectedName);
    cfg.rdpFile = '';
    rdpFieldRevision++;
    if (selectedName != null) {
      remoteStatus = '已清除「$selectedName」的 RDP 檔，改用 IP 連線';
    } else {
      remoteStatus = '已清除 RDP 檔，改用電腦 IP 連線';
    }
    notifyListeners();
    await _persist();
  }

  Future<void> checkRemote(String ipText) async {
    if (remoteBusy || _disposed) return;
    connectTimedOut = false;
    relayAddressChanged(ipText);
    final ip = cleanRelayIp(ipText);
    final name = selectedName;
    if (ip.isEmpty || name == null) {
      remoteStatus = '⚠️ 請先輸入 IP、取得清單並選擇電腦';
      notifyListeners();
      return;
    }
    final request = _beginRequest(ip, '⏳ 檢查 $name 狀態…');
    final r = await _relayGet(
      ip,
      '/check?name=${Uri.encodeQueryComponent(name)}',
    );
    if (_disposed || request != _requestId) return;
    _invalidateRequest();
    remoteStatus =
        r.checkError ??
        (r.trimmed == 'online' ? '🟢 $name 已上線' : '🔴 $name 離線');
    notifyListeners();
  }

  void _finishWake([String? message]) {
    final wake = _wake;
    if (wake == null) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    _wake = null;
    remoteBusy = false;
    wake.complete();
    if (message != null && !_disposed) setRemoteStatus(message);
  }

  Future<void> wakeRemote(String ipText) async {
    if (remoteBusy || _disposed) return;
    connectTimedOut = false;
    relayAddressChanged(ipText);
    final ip = cleanRelayIp(ipText);
    final name = selectedName;
    if (ip.isEmpty) {
      remoteStatus = '⚠️ 請先輸入中繼端 IP';
      notifyListeners();
      return;
    }
    if (name == null) {
      remoteStatus = '⚠️ 請先按「取得電腦清單」並選擇一台電腦';
      notifyListeners();
      return;
    }
    final wake = _wake = Completer<void>();
    final query = 'name=${Uri.encodeQueryComponent(name)}';
    remoteBusy = true;
    setRemoteStatus('📡 發送開機指令給 $name …');
    final r = await _relayGet(ip, '/wol?$query');
    if (_wake != wake) return;
    final error = r.wakeError;
    if (error != null) {
      _finishWake(error);
      return;
    }

    // 等待時間含 HTTP 耗時；前一次檢查未回來時只計時，不發出重複請求。
    const interval = Duration(seconds: 3);
    var checking = false;
    _pollTimer = Timer.periodic(interval, (timer) async {
      final elapsed = timer.tick * interval.inSeconds;
      if (elapsed >= 60) {
        _finishWake('⚠️ 已等待 60 秒仍未確認上線，請檢查 WoL 設定或電腦 IP');
        return;
      }
      if (checking) return;
      checking = true;
      final result = await _relayGet(ip, '/check?$query');
      if (!timer.isActive) return;
      checking = false;
      final error = result.checkError;
      final seconds = timer.tick * interval.inSeconds;
      if (result.isErr) {
        setRemoteStatus('⚠️ ${result.body}，將繼續檢查（$seconds 秒 / 60 秒）');
      } else if (error != null) {
        _finishWake(error);
      } else if (result.trimmed == 'online') {
        _finishWake('✅ $name 已上線（等了約 $seconds 秒）');
      } else {
        setRemoteStatus('⏳ 開機中… 已等待 $seconds 秒 / 60 秒');
      }
    });
    setRemoteStatus('📡 開機指令已發送，等待 $name 上線…');
    await wake.future;
  }

  Future<void> shutdownRemote(String ipText) async {
    if (remoteBusy || _disposed) return;
    connectTimedOut = false;
    relayAddressChanged(ipText);
    final ip = cleanRelayIp(ipText);
    final name = selectedName;
    if (ip.isEmpty || name == null) {
      remoteStatus = '⚠️ 請先輸入 IP、取得清單並選擇一台電腦';
      notifyListeners();
      return;
    }
    final request = _beginRequest(ip, '⏳ 正在送出 $name 的關機指令…');
    final r = await _relayGet(
      ip,
      '/shutdown?name=${Uri.encodeQueryComponent(name)}',
    );
    if (_disposed || request != _requestId) return;
    _invalidateRequest();
    if (r.isErr) {
      remoteStatus = '❌ ${r.body}';
    } else if (r.code == '404') {
      remoteStatus = '❌ 中繼端找不到這台電腦，請重新取得清單';
    } else if (r.ok) {
      remoteStatus = '✅ 已送出 $name 的關機指令';
    } else {
      final body = r.trimmed;
      remoteStatus = body.isEmpty ? '❌ 伺服器回應：${r.code}' : '❌ $body';
    }
    notifyListeners();
  }

  Future<AppDialog?> quickConnect(String ipText) async {
    if (remoteBusy || _disposed) return null;
    relayAddressChanged(ipText);
    final ip = cleanRelayIp(ipText);
    final name = selectedName;
    if (ip.isEmpty || name == null || !remoteNames.contains(name)) {
      setRemoteStatus('⚠️ 請先取得清單並選擇一台電腦');
      return null;
    }
    final attempt = QuickConnect(
      name: name,
      relay: ip,
      address: remoteRdp[name] ?? '',
      file: isWindows ? rdpFile.trim() : '',
      onProgress: setRemoteStatus,
      get: _relayGet,
      ready: _rdpReady,
    );
    _quick = attempt;
    connectTimedOut = false;
    remoteBusy = true;
    final ready = await attempt.start();
    if (_disposed || _quick != attempt) return null;
    _quick = null;
    connectTimedOut = attempt.timedOut;
    remoteStatus = attempt.status;
    try {
      if (!ready) return null;
      notifyListeners();
      return await openRemoteRdp();
    } finally {
      remoteBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void cancelQuickConnect({String message = '已取消一鍵連線'}) {
    final attempt = _quick;
    if (attempt == null) return;
    _quick = null;
    attempt.cancel();
    remoteBusy = false;
    if (!_disposed) setRemoteStatus(message);
  }

  Future<AppDialog?> openRemoteRdp() async {
    if (connecting || _disposed) return null;
    connectTimedOut = false;
    final path = rdpFile.trim();
    if (isWindows && path.isNotEmpty) {
      if (!File(path).existsSync()) {
        remoteStatus = '❌ RDP 檔不存在';
        notifyListeners();
        return AppDialog(
          title: 'WoL Relay',
          message: '找不到 RDP 檔：\n$path\n\n請重新選擇或按「清除」。',
        );
      }
      cfg.rdpFile = path;
      if (selectedName != null) cfg.rdpFiles[selectedName!] = path;
      await _persist();
      if (_disposed) return null;
      try {
        await Process.start('mstsc', [path], mode: ProcessStartMode.detached);
        if (_disposed) return null;
        remoteStatus = '🖥 已用 RDP 檔開啟：${baseName(path)}';
        notifyListeners();
      } catch (e) {
        remoteStatus = '❌ 無法開啟遠端桌面：$e';
        notifyListeners();
        return AppDialog(title: 'WoL Relay', message: '無法開啟遠端桌面：\n$e');
      }
      return null;
    }

    final name = selectedName;
    if (name == null) {
      remoteStatus = '⚠️ 請先按「取得電腦清單」並選擇一台電腦';
      notifyListeners();
      return null;
    }
    final String host;
    try {
      host = RdpEndpoint.parse(remoteRdp[name] ?? '').address;
    } on FormatException catch (e) {
      setRemoteStatus('⚠️ ${e.message}');
      return null;
    }

    if (isWindows) {
      try {
        await Process.start('mstsc', [
          '/v:$host',
        ], mode: ProcessStartMode.detached);
        if (_disposed) return null;
        remoteStatus = '🖥 已開啟遠端桌面：$host';
        notifyListeners();
      } catch (e) {
        remoteStatus = '❌ 無法開啟遠端桌面：$e';
        notifyListeners();
        return AppDialog(title: 'WoL Relay', message: '無法開啟遠端桌面：\n$e');
      }
      return null;
    }

    final res = await Native.openRdp(host);
    if (_disposed) return null;
    if (res == 'ok') {
      remoteStatus = '🖥 正在開啟遠端桌面：$host';
      notifyListeners();
      return null;
    }
    if (res == 'need_install') {
      remoteStatus = '⚠️ 找不到遠端桌面 App，請先安裝 Microsoft Remote Desktop';
      notifyListeners();
      return AppDialog(
        title: '找不到遠端桌面 App',
        message:
            '請先安裝 Microsoft Remote Desktop（免費）。\n\n'
            '安裝後再按一次「遠端桌面」，就會自動連到：\n$host\n\n'
            '※ 被控電腦需已開啟「遠端桌面」功能（Windows 專業版以上），且 RDP 埠可連線。',
        rdpInstall: true,
        copyText: host,
      );
    }
    final msg = res.startsWith('error:') ? res.substring(6) : res;
    remoteStatus = '❌ 無法開啟遠端桌面：$msg';
    notifyListeners();
    return null;
  }

  void resetRemoteBusy() {
    _invalidateRequest();
    cancelQuickConnect();
    _finishWake();
    remoteBusy = false;
    notifyListeners();
  }
}
