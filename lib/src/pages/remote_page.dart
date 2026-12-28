import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../dialogs.dart';
import '../net.dart';
import '../quick_connect.dart';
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

  Future<void> _quickConnect() async {
    FocusScope.of(context).unfocus();
    final dlg = await app.quickConnect(_ip.text);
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

    final connectBtn = app.connecting
        ? OutlinedButton.icon(
            onPressed: app.cancelQuickConnect,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('取消連線'),
          )
        : FilledButton.icon(
            onPressed: app.remoteBusy || !hasSel ? null : _quickConnect,
            icon: Icon(
              app.connectTimedOut ? Icons.refresh_rounded : Icons.bolt_rounded,
              size: 20,
            ),
            label: Text(app.connectTimedOut ? '重試連線' : '一鍵連線'),
          );
    final wakeBtn = FilledButton.tonalIcon(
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
      onPressed: app.remoteBusy ? null : _openRdp,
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
              if (c.maxWidth >= 900 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 16) {
                return Row(
                  children: [
                    Expanded(flex: 4, child: dropdown),
                    const SizedBox(width: 10),
                    connectBtn,
                    const SizedBox(width: 8),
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
                  connectBtn,
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [wakeBtn, checkBtn, rdpBtn, shutdownBtn],
                  ),
                ],
              );
            },
          ),
          if (app.connecting) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: app.connectSeconds / QuickConnect.limit,
              semanticsLabel: '等待遠端桌面',
            ),
            const SizedBox(height: 6),
            HintText('已等候 ${app.connectSeconds} 秒 / ${QuickConnect.limit} 秒'),
          ],
          if (app.isWindows) ...[
            const SizedBox(height: 12),
            _buildRdpFileSection(),
          ],
          if (app.remoteBusy && !app.connecting) ...[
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
      enabled: !app.remoteBusy,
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
      onPressed: app.remoteBusy ? null : _pickRdpFile,
      icon: const Icon(Icons.folder_open_rounded, size: 18),
      label: const Text('瀏覽…'),
    );
    final clearBtn = TextButton.icon(
      onPressed: app.remoteBusy ? null : app.clearRdpFile,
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
    final client = app.isWindows
        ? 'Windows 使用內建的遠端桌面。指定 .rdp 檔後，會優先使用檔案中的連線位址。'
        : '請先安裝 Microsoft 遠端桌面用戶端，等待期間請保持此 App 在前景。';
    final text =
        '1. 在常開裝置啟動中繼服務，透過區網或 Tailscale 連線。\n'
        '2. 取得清單並選擇電腦。按「一鍵連線」會在離線時喚醒電腦，等遠端桌面可連線後自動開啟。\n'
        '3. 最多等待 ${QuickConnect.limit} 秒。取消會停止自動連線，已送出的開機指令仍會生效。\n'
        '4. 目標電腦需啟用遠端桌面，RDP 位址可填 Tailscale IP 或 MagicDNS，留空使用區網 IP。$client\n\n'
        '只要喚醒可按「開機」，只要開啟用戶端可按「遠端桌面」。\n'
        '「關機」需要 Windows 中繼端，會立即關閉目標電腦，請先儲存工作。';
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
