import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../dialogs.dart';
import '../models.dart';
import '../tailscale.dart';
import '../tailscale_widgets.dart';
import '../theme.dart';
import '../widgets.dart';

class RelayPage extends StatefulWidget {
  final AppState app;

  const RelayPage({super.key, required this.app});

  @override
  State<RelayPage> createState() => _RelayPageState();
}

class _RelayPageState extends State<RelayPage> {
  final _name = TextEditingController();
  final _mac = TextEditingController();
  final _ip = TextEditingController();
  final _rdp = TextEditingController();
  String? _selectedName;

  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final list = app.cfg.computers;
      if (list.isNotEmpty) _fillFrom(list.first);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _mac.dispose();
    _ip.dispose();
    _rdp.dispose();
    super.dispose();
  }

  void _fillFrom(ComputerEntry e) {
    setState(() {
      _selectedName = e.name;
      _name.text = e.name;
      _mac.text = e.mac;
      _ip.text = e.ip;
      _rdp.text = e.rdp;
    });
  }

  void _clearForm() {
    setState(() {
      _selectedName = null;
      _name.clear();
      _mac.clear();
      _ip.clear();
      _rdp.clear();
    });
  }

  Future<void> _pickRdpDevice() async {
    final peer = await pickTailscalePeer(context, app, forRdp: true);
    if (!mounted || peer == null) return;
    if (_name.text.trim().isEmpty) _name.text = peer.name;
    _rdp.text = peer.ip;
    app.setRelayStatusLocal('已帶入 ${peer.name} 的 RDP 位址，請確認區網 IP 和 MAC 後儲存');
  }

  ComputerEntry? _selectedEntry() {
    final sel = _selectedName;
    if (sel == null) return null;
    for (final c in app.cfg.computers) {
      if (c.name == sel) return c;
    }
    return null;
  }

  void _applyScanRow(ScanRow row) {
    setState(() {
      _selectedName = null;
      _name.text = 'PC-${row.ip.split('.').last}';
      _ip.text = row.ip;
      final hasMac = row.mac.trim().isNotEmpty && row.mac.trim() != '—';
      _mac.text = hasMac ? row.mac.trim() : '';
      _rdp.text = '';
    });
    app.noteScanRowApplied(row);
  }

  Future<void> _onStart() async {
    if (app.isAndroid && app.cfg.computers.isEmpty) {
      app.setRelayStatusLocal('⚠️ 請先新增至少一台電腦');
      return;
    }
    if (app.isAndroid && !app.hasNotifPermission) {
      if (!mounted) return;
      final go = await showConfirmDialog(
        context,
        title: '需要通知權限',
        message:
            '中繼服務要常駐背景，必須顯示一個常駐通知。\n'
            '請在接下來的對話框中按「允許」，中繼服務才不會被系統回收。',
        confirmLabel: '下一步',
      );
      if (!go) return;
      final granted = await app.requestNotificationPermission();
      final err = await app.startRelay();
      if (!mounted) return;
      if (err != null) {
        await _showStartError(err);
      } else if (!granted) {
        app.setRelayStatusLocal('⚠️ 未取得通知權限，中繼服務仍會啟動，但系統可能隨時回收');
      }
      return;
    }
    final err = await app.startRelay();
    if (err != null && mounted) await _showStartError(err);
  }

  Future<void> _showStartError(String err) async {
    await showAppDialog(
      context,
      AppDialog(
        title: '無法啟動中繼服務（埠 ${app.port}）',
        message: '$err\n\n可能是埠被占用，或防火牆封鎖。',
      ),
    );
  }

  Future<void> _onBubbleChanged(bool value) async {
    final needPermission = await app.toggleBubble(value);
    if (!needPermission || !mounted) return;
    final go = await showConfirmDialog(
      context,
      title: '需要懸浮窗權限',
      message:
          '懸浮視窗要有「顯示在其他應用程式上層」權限，才能常駐小視窗、'
          '降低中繼服務被系統回收的機率。\n\n請在下一個設定畫面中，對「WoL Relay」選擇「允許」。',
      confirmLabel: '去設定',
    );
    if (go) {
      await app.requestOverlayPermission();
    } else {
      await app.toggleBubble(false);
    }
  }

  Future<void> _onSave() async {
    final saved = await app.saveComputer(
      name: _name.text,
      mac: _mac.text,
      ip: _ip.text,
      rdp: _rdp.text,
    );
    if (saved == null || !mounted) return;
    for (final c in app.cfg.computers) {
      if (c.name == saved) {
        _fillFrom(c);
        break;
      }
    }
  }

  Future<void> _onDelete() async {
    final entry = _selectedEntry();
    if (entry == null) {
      app.setRelayStatusLocal('⚠️ 請先選擇要刪除的電腦');
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: 'WoL Relay',
      message: '確定刪除「${entry.name}」？',
      confirmLabel: '刪除',
      danger: true,
    );
    if (!ok) return;
    await app.deleteComputer(entry.name);
    if (!mounted) return;
    if (app.cfg.computers.isNotEmpty) {
      _fillFrom(app.cfg.computers.first);
    } else {
      _clearForm();
    }
  }

  Future<void> _onCheck() async {
    final entry = _selectedEntry();
    if (entry == null) {
      app.setRelayStatusLocal('⚠️ 請先選擇一台電腦');
      return;
    }
    await app.checkSelected(entry);
  }

  Future<void> _onPacketTest() async {
    final entry = _selectedEntry();
    if (entry == null) {
      app.setRelayStatusLocal('⚠️ 請先選擇一台電腦');
      return;
    }
    final dlg = await app.packetTest(entry);
    if (dlg != null && mounted) await showAppDialog(context, dlg);
  }

  Future<void> _onMacHelp() async {
    await showAppDialog(
      context,
      const AppDialog(
        title: 'MAC 位址怎麼查？',
        message:
            '方法一（最簡單）：\n在 Windows 電腦按 Win+R → 輸入 cmd → 輸入 ipconfig /all '
            '→ 找「實體位址」，格式像 28-92-00-60-C5-FC。\n\n'
            '方法二：\n登入路由器管理頁（例如 192.168.50.1），找「DHCP 用戶端清單」或「已連線裝置」，'
            'IP 旁邊就是 MAC。\n\n'
            '為什麼掃描抓不到 MAC？\nAndroid 10 以上系統禁止 App 讀取 ARP 表，這是系統安全限制，'
            '不是程式問題。MAC 只需填一次，之後會記住。',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 860;
                    if (wide) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildServiceCard(),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 3, child: _buildListCard()),
                              const SizedBox(width: 14),
                              Expanded(flex: 2, child: _buildScanCard()),
                            ],
                          ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildServiceCard(),
                        const SizedBox(height: 14),
                        _buildListCard(),
                        const SizedBox(height: 14),
                        _buildScanCard(),
                      ],
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 14),
              child: StatusPill(text: app.relayStatus),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 中繼服務卡
  // ---------------------------------------------------------------------------
  Widget _buildServiceCard() {
    final running = app.relayRunning;
    return M3Card(
      title: '中繼服務',
      icon: Icons.power_settings_new_rounded,
      trailing: app.isWindows
          ? const HintText('埠號 8080｜首次啟動若防火牆詢問，請按「允許存取」')
          : const HintText('埠號 8080'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StateChip(
                text: running ? '● 執行中' : '● 未啟動',
                tone: running ? Tone.ok : Tone.none,
              ),
              HintText('本機區網 IP：${app.lanIp ?? '未偵測到'}'),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: running ? null : _onStart,
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('啟動中繼服務'),
              ),
              FilledButton.tonalIcon(
                onPressed: running ? () => app.stopRelay() : null,
                icon: const Icon(Icons.stop_rounded, size: 20),
                label: const Text('停止服務'),
              ),
              if (app.isWindows) _buildAutostart(),
            ],
          ),
          const Divider(height: 22, color: M3.divider),
          TailscaleBar(app: app),
          if (app.isAndroid) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Switch(
                  value: app.bubbleEnabled && app.canDrawOverlays,
                  onChanged: _onBubbleChanged,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '懸浮視窗（常駐小視窗，降低被系統回收的機率；可拖曳、點一下回 App）',
                    style: TextStyle(fontSize: 13, color: M3.onSurface),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (app.bubbleEnabled && !app.canDrawOverlays)
                  FilledButton.tonalIcon(
                    onPressed: () => app.requestOverlayPermission(),
                    icon: const Icon(Icons.layers_rounded, size: 18),
                    label: const Text('授予懸浮窗權限'),
                  ),
                if (!app.hasNotifPermission) ...[
                  OutlinedButton.icon(
                    onPressed: () => app.openNotificationSettings(),
                    icon: const Icon(
                      Icons.notifications_active_outlined,
                      size: 18,
                    ),
                    label: const Text('開啟通知權限設定'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final granted = await app.requestNotificationPermission();
                      if (!granted && mounted) {
                        app.setRelayStatusLocal(
                          '⚠️ 未取得通知權限，中繼服務仍會啟動，但系統可能隨時回收',
                        );
                      }
                    },
                    icon: const Icon(Icons.notifications_rounded, size: 18),
                    label: const Text('允許通知權限'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            const HintText(
              '💡 小米／OPPO／三星等手機請將本機與 Tailscale 設為「不受電池最佳化限制」，'
              '中繼才不會被省電關掉。',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAutostart() {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final err = await app.setAutostart(!app.autostartEnabled);
        if (err != null && mounted) {
          await showAppDialog(
            context,
            AppDialog(title: 'WoL Relay', message: '設定開機啟動失敗：\n$err'),
          );
        }
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: app.autostartEnabled,
            onChanged: (v) async {
              final err = await app.setAutostart(v ?? false);
              if (err != null && mounted) {
                await showAppDialog(
                  context,
                  AppDialog(title: 'WoL Relay', message: '設定開機啟動失敗：\n$err'),
                );
              }
            },
          ),
          const Text(
            'Windows 開機時自動啟動',
            style: TextStyle(fontSize: 13, color: M3.onSurface),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 電腦清單卡
  // ---------------------------------------------------------------------------
  Widget _buildListCard() {
    final list = app.cfg.computers;
    final rows = list.map((c) => [c.name, c.mac, c.ip, c.rdp]).toList();
    final selIndex = list.indexWhere((c) => c.name == _selectedName);
    final hasSel = _selectedName != null && selIndex >= 0;

    return M3Card(
      title: '電腦清單',
      icon: Icons.grid_view_rounded,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          M3Dropdown<String>(
            value: hasSel ? _selectedName : null,
            hint: list.isEmpty ? '尚無電腦，請在下方新增' : '選擇要編輯的電腦',
            items: [
              for (final c in list)
                DropdownMenuItem<String>(
                  value: c.name,
                  child: Text(c.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (name) {
              if (name == null) return;
              for (final c in list) {
                if (c.name == name) {
                  _fillFrom(c);
                  break;
                }
              }
            },
          ),
          const SizedBox(height: 10),
          SimpleTable(
            headers: const ['名稱', 'MAC', 'IP', 'RDP 位址'],
            flex: const [3, 4, 3, 4],
            rows: rows,
            selectedIndex: hasSel ? selIndex : null,
            onTap: (i) => _fillFrom(list[i]),
            tableHeight: 132,
            emptyText: '尚未新增電腦',
          ),
          if (list.isNotEmpty ||
              (app.isWindows && app.ts.status == TsStatus.connected))
            Wrap(
              children: [
                if (list.isNotEmpty)
                  TextButton.icon(
                    onPressed: _clearForm,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('新增電腦'),
                  ),
                if (app.isWindows && app.ts.status == TsStatus.connected)
                  TextButton.icon(
                    onPressed: app.refreshingTs ? null : _pickRdpDevice,
                    icon: const Icon(Icons.devices_rounded, size: 18),
                    label: const Text('從 Tailscale 帶入 RDP'),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final twoCol = c.maxWidth >= 520;
              final w = twoCol ? (c.maxWidth - 12) / 2 : c.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: '名稱',
                        hintText: '例：客廳電腦',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _ip,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: '區網 IP',
                        hintText: '例：192.168.68.92',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _mac,
                      decoration: const InputDecoration(
                        labelText: 'MAC',
                        hintText: '例 28-92-00-60-C5-FC',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: _rdp,
                      decoration: const InputDecoration(
                        labelText: 'RDP 位址（選填）',
                        hintText: '留空用 IP 連線',
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _onSave,
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('儲存'),
              ),
              OutlinedButton.icon(
                onPressed: _onDelete,
                style: OutlinedButton.styleFrom(
                  foregroundColor: M3.err,
                  side: const BorderSide(color: Color(0xFFE3AAA5)),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('刪除'),
              ),
              FilledButton.tonalIcon(
                onPressed: _onCheck,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text('檢查在線'),
              ),
              OutlinedButton.icon(
                onPressed: _onPacketTest,
                icon: const Icon(Icons.send_rounded, size: 17),
                label: const Text('封包測試'),
              ),
              TextButton.icon(
                onPressed: _onMacHelp,
                icon: const Icon(Icons.help_outline_rounded, size: 18),
                label: const Text('MAC 位址怎麼查？'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 區網掃描卡
  // ---------------------------------------------------------------------------
  Widget _buildScanCard() {
    final rows = app.scanRows
        .map((r) => [r.ip, r.mac.isEmpty ? '—' : r.mac, r.kind])
        .toList();
    final progress = app.scanning
        ? app.scanDone / app.scanTotal
        : (app.scanRows.isNotEmpty ? 1.0 : 0.0);

    return M3Card(
      title: '區網掃描',
      icon: Icons.search_rounded,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HintText(app.scanHint),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: app.scanning ? null : () => app.startScan(),
            icon: Icon(
              app.scanning ? Icons.hourglass_top_rounded : Icons.search_rounded,
              size: 18,
            ),
            label: Text(app.scanning ? '掃描中…' : '開始掃描'),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: progress),
          ),
          const SizedBox(height: 8),
          if (app.scanLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                app.scanLabel,
                style: TextStyle(
                  fontSize: 12,
                  color: app.scanLabel.startsWith('✅')
                      ? M3.ok
                      : M3.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          SimpleTable(
            headers: const ['IP', 'MAC', '類型'],
            flex: const [3, 4, 3],
            rows: rows,
            onTap: (i) => _applyScanRow(app.scanRows[i]),
            tableHeight: 150,
            emptyText: app.scanning ? '掃描中，請稍候…' : '尚無掃描結果',
          ),
        ],
      ),
    );
  }
}
