import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../dialogs.dart';
import '../net.dart';
import '../tailscale_widgets.dart';
import '../theme.dart';
import '../widgets.dart';

class RemotePage extends StatefulWidget {
  final AppState app;

  const RemotePage({super.key, required this.app});

  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> {
  late final TextEditingController _ip;
  late final TextEditingController _rdp;
  int _seenRdpRevision = -1;

  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    _ip = TextEditingController(text: app.defaultRelayIp);
    _rdp = TextEditingController(text: app.rdpFile);
    _seenRdpRevision = app.rdpFieldRevision;
    app.addListener(_onAppChanged);
  }

  @override
  void dispose() {
    app.removeListener(_onAppChanged);
    _ip.dispose();
    _rdp.dispose();
    super.dispose();
  }

  void _onAppChanged() {
    if (app.rdpFieldRevision != _seenRdpRevision) {
      _seenRdpRevision = app.rdpFieldRevision;
      final text = app.rdpFile;
      if (_rdp.text != text) {
        _rdp.text = text;
      }
    }
  }

  Future<void> _paste() async {
    final text = await readClipboard();
    if (!mounted || app.remoteBusy) return;
    if (text == null) {
      app.setRemoteStatus('⚠️ 剪貼簿是空的');
      return;
    }
    _setAddress(text, '已貼上中繼位址');
  }

  void _setAddress(String address, String message) {
    _ip.value = TextEditingValue(
      text: address,
      selection: TextSelection.collapsed(offset: address.length),
    );
    app.relayAddressChanged(address);
    app.setRemoteStatus('$message，請按「取得電腦清單」');
  }

  Future<void> _openRdp() async {
    final dlg = await app.openRemoteRdp();
    if (dlg != null && mounted) await showAppDialog(context, dlg);
  }

  Future<void> _shutdown() async {
    final name = app.selectedName;
    if (name == null) {
      app.setRemoteStatus('⚠️ 請先按「取得電腦清單」並選擇一台電腦');
      return;
    }
    final ok = await showConfirmDialog(
      context,
      title: '立即關閉電腦？',
      message:
          '將透過 Windows 中繼端立即關閉「$name」。\n'
          '尚未儲存的工作可能會遺失。\n\n'
          '中繼端帳號也必須具備目標電腦的遠端關機權限。\n'
          '只有 Windows 中繼端支援遠端關機。',
      confirmLabel: '立即關機',
      danger: true,
    );
    if (!ok || !mounted) return;
    await app.shutdownRemote(_ip.text);
  }

  Future<void> _pickRdpFile() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: '遠端桌面連線檔 (*.rdp)', extensions: ['rdp']),
          XTypeGroup(label: '所有檔案 (*.*)'),
        ],
        confirmButtonText: '選擇',
      );
      if (file == null) return;
      await app.pickRdpFile(file.path);
    } catch (e) {
      app.setRemoteStatus('❌ 無法開啟檔案選擇器：$e');
    }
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
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildConnectCard(),
                        const SizedBox(height: 14),
                        _buildSelectCard(),
                        const SizedBox(height: 14),
                        _buildHelpCard(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 14),
              child: StatusPill(text: app.remoteStatus),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 連線中繼端
  // ---------------------------------------------------------------------------
  Widget _buildConnectCard() {
    final ipField = TextField(
      controller: _ip,
      enabled: !app.remoteBusy,
      keyboardType: TextInputType.url,
      onChanged: app.relayAddressChanged,
      onSubmitted: (_) => app.fetchRemoteList(_ip.text),
      decoration: const InputDecoration(
        labelText: '中繼位址',
        hintText: 'IP 或 MagicDNS 名稱',
        prefixIcon: Icon(
          Icons.lan_rounded,
          size: 20,
          color: M3.onSurfaceVariant,
        ),
      ),
    );
    final pasteBtn = OutlinedButton.icon(
      onPressed: app.remoteBusy ? null : _paste,
      icon: const Icon(Icons.content_paste_rounded, size: 18),
      label: const Text('貼上'),
    );
    final fetchBtn = FilledButton.icon(
      onPressed: app.remoteBusy ? null : () => app.fetchRemoteList(_ip.text),
      icon: const Icon(Icons.refresh_rounded, size: 18),
      label: const Text('取得電腦清單'),
    );

    return M3Card(
      title: '連線中繼端',
      icon: Icons.wifi_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth >= 600) {
                return Row(
                  children: [
                    Expanded(child: ipField),
                    const SizedBox(width: 10),
                    pasteBtn,
                    const SizedBox(width: 8),
                    fetchBtn,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ipField,
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [pasteBtn, fetchBtn],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          const HintText('同一區網可直接填中繼端的區網 IP，預設埠號為 8080。'),
          const Divider(height: 22, color: M3.divider),
          TailscaleBar(
            app: app,
            onSelectRelay: (peer) => _setAddress(peer.ip, '已選擇 ${peer.name}'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 選擇電腦
  // ---------------------------------------------------------------------------
  Widget _buildSelectCard() {
    final names = app.remoteNames;
    final hasSel = app.selectedName != null && names.contains(app.selectedName);
    final dropdown = M3Dropdown<String>(
      value: hasSel ? app.selectedName : null,
      hint: names.isEmpty ? '請先取得電腦清單' : '選擇電腦',
      items: [
        for (final n in names)
          DropdownMenuItem<String>(
            value: n,
            child: Text(n, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: app.remoteBusy ? null : app.selectRemote,
    );

    final wakeBtn = FilledButton.icon(
      onPressed: app.remoteBusy || !hasSel
          ? null
          : () => app.wakeRemote(_ip.text),
      icon: const Icon(Icons.power_settings_new_rounded, size: 18),
      label: const Text('開 機'),
    );
    final checkBtn = FilledButton.tonalIcon(
      onPressed: app.remoteBusy || !hasSel
          ? null
          : () => app.checkRemote(_ip.text),
      icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
      label: const Text('檢查'),
    );
    final rdpBtn = FilledButton.tonalIcon(
      onPressed: _openRdp,
      icon: const Icon(Icons.desktop_windows_rounded, size: 18),
      label: const Text('遠端桌面'),
    );
    final shutdownBtn = FilledButton.icon(
      onPressed: app.remoteBusy || !hasSel ? null : _shutdown,
      style: FilledButton.styleFrom(
        backgroundColor: M3.err,
        foregroundColor: Colors.white,
      ),
      icon: const Icon(Icons.power_off_rounded, size: 18),
      label: const Text('關機'),
    );

    return M3Card(
      title: '選擇電腦',
      icon: Icons.desktop_windows_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth >= 900) {
                return Row(
                  children: [
                    Expanded(flex: 4, child: dropdown),
                    const SizedBox(width: 10),
                    wakeBtn,
                    const SizedBox(width: 8),
                    checkBtn,
                    const SizedBox(width: 8),
                    rdpBtn,
                    const SizedBox(width: 8),
                    shutdownBtn,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  dropdown,
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [wakeBtn, checkBtn, rdpBtn, shutdownBtn],
                  ),
                ],
              );
            },
          ),
          if (app.isWindows) ...[
            const SizedBox(height: 12),
            _buildRdpFileSection(),
          ],
          if (app.remoteBusy) ...[
            const SizedBox(height: 12),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(6)),
              child: LinearProgressIndicator(minHeight: 4),
            ),
            const SizedBox(height: 6),
            Text(
              app.polling ? '等待電腦上線中（每 3 秒偵測一次）…' : '處理中…',
              style: const TextStyle(fontSize: 12, color: M3.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRdpFileSection() {
    final field = TextField(
      controller: _rdp,
      onChanged: app.setRdpText,
      decoration: const InputDecoration(
        labelText: 'RDP 檔',
        hintText: '選填：指定 .rdp 檔（含帳號／設定），沒指定就用 IP 連線',
        prefixIcon: Icon(
          Icons.description_outlined,
          size: 19,
          color: M3.onSurfaceVariant,
        ),
      ),
    );
    final browseBtn = OutlinedButton.icon(
      onPressed: _pickRdpFile,
      icon: const Icon(Icons.folder_open_rounded, size: 18),
      label: const Text('瀏覽…'),
    );
    final clearBtn = TextButton.icon(
      onPressed: () => app.clearRdpFile(),
      icon: const Icon(Icons.close_rounded, size: 18),
      label: const Text('清除'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 560) {
              return Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 10),
                  browseBtn,
                  const SizedBox(width: 4),
                  clearBtn,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field,
                const SizedBox(height: 8),
                Row(children: [browseBtn, const SizedBox(width: 6), clearBtn]),
              ],
            );
          },
        ),
        const SizedBox(height: 6),
        const HintText('每台電腦可各自綁定 .rdp 檔：切到該台時會自動帶入，按「遠端桌面」即以該檔開啟'),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 說明
  // ---------------------------------------------------------------------------
  Widget _buildHelpCard() {
    final text = app.isWindows
        ? '1. 兩端連上同一區網，或使用可互通的 Tailscale 網路。\n'
              '2. 中繼端（手機或常開電腦）先「啟動中繼服務」。\n'
              '3. 「取得電腦清單」→ 選電腦 →「開 機」；送出後每 3 秒偵測，最多等 60 秒。\n'
              '4. 「遠端桌面」用 Windows 內建 mstsc 連線，需先開啟遠端桌面功能。\n'
              '5. 每台電腦可各自指定 .rdp 檔：選電腦後在「RDP 檔」按「瀏覽…」，\n'
              '　 之後按「遠端桌面」即以該檔（含帳號／設定）連線。\n\n'
              '「關機」會要求 Windows 中繼端立即關閉目標電腦，請先儲存工作。\n\n'
              '喚醒成功率：休眠 S4／關機 S5 用有線最穩；睡眠 S0 多半叫不醒。'
        : '1. 兩端連上同一區網，或使用可互通的 Tailscale 網路。\n'
              '2. 中繼端（手機或常開電腦）先「啟動中繼服務」。\n'
              '3. 「取得電腦清單」→ 選電腦 →「開 機」；送出後每 3 秒偵測，最多等 60 秒。\n'
              '4. 「遠端桌面」會開啟 Microsoft Remote Desktop（需先安裝），被控電腦需開啟遠端桌面功能。\n'
              '5. 中繼端每台電腦的「RDP 位址」可填 Tailscale IP 或 MagicDNS，留空則用區網 IP。\n\n'
              '「關機」只有 Windows 中繼端可用，會立即關閉目標電腦，請先儲存工作。\n\n'
              '喚醒成功率：休眠 S4／關機 S5 用有線最穩；睡眠 S0 多半叫不醒。';
    return M3Card(
      title: '說明',
      icon: Icons.info_outline_rounded,
      child: SelectableText(
        text,
        style: const TextStyle(
          fontSize: 13,
          height: 1.7,
          color: M3.onSurfaceVariant,
        ),
      ),
    );
  }
}
