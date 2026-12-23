import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../dialogs.dart';
import '../net.dart';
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
    if (!mounted) return;
    if (text == null) {
      app.setRemoteStatus('⚠️ 剪貼簿是空的');
      return;
    }
    _ip.text = text;
    _ip.selection = TextSelection.collapsed(offset: _ip.text.length);
    app.setRemoteStatus('📋 已從剪貼簿貼上');
  }

  Future<void> _openRdp() async {
    final dlg = await app.openRemoteRdp();
    if (dlg != null && mounted) await showAppDialog(context, dlg);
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
      keyboardType: TextInputType.url,
      onSubmitted: (_) => app.fetchRemoteList(_ip.text),
      decoration: const InputDecoration(
        labelText: '中繼 IP',
        hintText: '100.x.y.z 或 100.x.y.z:8080',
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
                  Row(
                    children: [
                      pasteBtn,
                      const SizedBox(width: 8),
                      Expanded(child: fetchBtn),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          const HintText('可貼 100.x.y.z，不需要 http://；兩端須在同一個 Tailscale 帳號'),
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
      onChanged: (v) => app.selectRemote(v),
    );

    final wakeBtn = FilledButton.icon(
      onPressed: app.remoteBusy ? null : () => app.wakeRemote(_ip.text),
      icon: const Icon(Icons.power_settings_new_rounded, size: 18),
      label: const Text('開 機'),
    );
    final checkBtn = FilledButton.tonalIcon(
      onPressed: app.remoteBusy ? null : () => app.checkRemote(_ip.text),
      icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
      label: const Text('檢查'),
    );
    final rdpBtn = FilledButton.tonalIcon(
      onPressed: _openRdp,
      icon: const Icon(Icons.desktop_windows_rounded, size: 18),
      label: const Text('遠端桌面'),
    );

    return M3Card(
      title: '選擇電腦',
      icon: Icons.desktop_windows_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth >= 660) {
                return Row(
                  children: [
                    Expanded(flex: 4, child: dropdown),
                    const SizedBox(width: 10),
                    wakeBtn,
                    const SizedBox(width: 8),
                    checkBtn,
                    const SizedBox(width: 8),
                    rdpBtn,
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
                    children: [wakeBtn, checkBtn, rdpBtn],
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
        ? '1. 兩端登入同一個 Tailscale 帳號，狀態為「已連線」。\n'
              '2. 中繼端（手機或常開電腦）先「啟動中繼服務」。\n'
              '3. 「取得電腦清單」→ 選電腦 →「開 機」；送出後每 3 秒偵測，最多等 60 秒。\n'
              '4. 「遠端桌面」用 Windows 內建 mstsc 連線，需先開啟遠端桌面功能。\n'
              '5. 每台電腦可各自指定 .rdp 檔：選電腦後在「RDP 檔」按「瀏覽…」，\n'
              '　 之後按「遠端桌面」即以該檔（含帳號／設定）連線。\n\n'
              '喚醒成功率：休眠 S4／關機 S5 用有線最穩；睡眠 S0 多半叫不醒。'
        : '1. 兩端登入同一個 Tailscale 帳號，狀態為「已連線」。\n'
              '2. 中繼端（手機或常開電腦）先「啟動中繼服務」。\n'
              '3. 「取得電腦清單」→ 選電腦 →「開 機」；送出後每 3 秒偵測，最多等 60 秒。\n'
              '4. 「遠端桌面」會開啟 Microsoft Remote Desktop（需先安裝），被控電腦需開啟遠端桌面功能。\n'
              '5. 中繼端每台電腦的「RDP 位址」可填 Tailscale IP 或 MagicDNS，留空則用區網 IP。\n\n'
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
