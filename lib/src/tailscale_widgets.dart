import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'native.dart';
import 'net.dart';
import 'tailscale.dart';
import 'theme.dart';
import 'widgets.dart';

class TailscaleBar extends StatelessWidget {
  final AppState app;
  final ValueChanged<TsPeer>? onSelectRelay;

  const TailscaleBar({super.key, required this.app, this.onSelectRelay});

  Future<void> _launch(BuildContext context, bool download) async {
    if (!download && await openTailscale()) return;
    if (!context.mounted) return;
    if (!download) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('無法開啟 Tailscale，請確認是否已安裝'),
          action: SnackBarAction(
            label: '下載',
            onPressed: () => _launch(context, true),
          ),
        ),
      );
      return;
    }
    final ok = await Native.openUrl('https://tailscale.com/download');
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('請用瀏覽器開啟 https://tailscale.com/download')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = app.ts;
    final download = info.status == TsStatus.notFound;
    final loading = app.refreshingTs;
    final status = loading ? '正在更新…' : info.status.label;
    final color = loading || info.ip == null ? M3.onSurfaceVariant : M3.ok;
    final summary = Row(
      children: [
        Icon(Icons.vpn_lock_rounded, size: 19, color: color),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tailscale · $status',
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (info.ip != null) HintText('本機 ${info.ip}'),
              if (info.dns != null && onSelectRelay == null)
                HintText(info.dns!),
            ],
          ),
        ),
        _RefreshButton(app),
      ],
    );
    final actions = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (onSelectRelay == null && info.ip != null)
          FilledButton.tonalIcon(
            onPressed: loading ? null : app.copyTs,
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('複製 IP'),
          ),
        if (onSelectRelay != null &&
            app.isWindows &&
            info.status == TsStatus.connected)
          FilledButton.tonalIcon(
            onPressed: app.remoteBusy || loading
                ? null
                : () async {
                    final peer = await pickTailscalePeer(
                      context,
                      app,
                      forRdp: false,
                    );
                    if (context.mounted && peer != null) onSelectRelay!(peer);
                  },
            icon: const Icon(Icons.devices_rounded, size: 18),
            label: const Text('選擇中繼裝置'),
          ),
        TextButton.icon(
          onPressed: loading ? null : () => _launch(context, download),
          icon: Icon(
            download ? Icons.download_rounded : Icons.open_in_new_rounded,
            size: 17,
          ),
          label: Text(download ? '下載 Tailscale' : '開啟 Tailscale'),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 640 &&
            MediaQuery.textScalerOf(context).scale(14) <= 16) {
          return Row(
            children: [
              Expanded(child: summary),
              const SizedBox(width: 8),
              actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [summary, const SizedBox(height: 4), actions],
        );
      },
    );
  }
}

class _RefreshButton extends StatelessWidget {
  final AppState app;

  const _RefreshButton(this.app);

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: '更新 Tailscale 狀態',
    onPressed: app.refreshingTs ? null : app.refreshTailscale,
    icon: app.refreshingTs
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.refresh_rounded, size: 20),
  );
}

Future<TsPeer?> pickTailscalePeer(
  BuildContext context,
  AppState app, {
  required bool forRdp,
}) {
  return showDialog<TsPeer>(
    context: context,
    builder: (_) => _PeerDialog(app: app, forRdp: forRdp),
  );
}

class _PeerDialog extends StatefulWidget {
  final AppState app;
  final bool forRdp;

  const _PeerDialog({required this.app, required this.forRdp});

  @override
  State<_PeerDialog> createState() => _PeerDialogState();
}

class _PeerDialogState extends State<_PeerDialog> {
  String _query = '';
  String? _copied;

  AppState get app => widget.app;

  Widget _list() {
    if (app.refreshingTs) return const Center(child: HintText('正在更新…'));
    if (app.ts.status != TsStatus.connected) {
      return Center(child: HintText(app.ts.status.label));
    }
    final peers = app.ts.peers
        .where(
          (p) => p.name.toLowerCase().contains(_query) || p.ip.contains(_query),
        )
        .toList();
    if (peers.isEmpty) {
      return Center(
        child: HintText(_query.isEmpty ? '沒有其他可用的 IPv4 裝置' : '找不到符合的裝置'),
      );
    }
    return ListView.builder(
      itemCount: peers.length,
      itemBuilder: (context, index) {
        final peer = peers[index];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(peer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${peer.ip} · ${peer.online ? '在線' : '離線'}',
            style: TextStyle(color: peer.online ? M3.ok : M3.onSurfaceVariant),
          ),
          trailing: IconButton(
            tooltip: '複製 ${peer.ip}',
            icon: Icon(
              _copied == peer.ip ? Icons.check_rounded : Icons.copy_rounded,
              size: 18,
            ),
            onPressed: () async {
              await copyToClipboard(peer.ip);
              if (mounted) setState(() => _copied = peer.ip);
            },
          ),
          onTap: () => Navigator.pop(context, peer),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: ListenableBuilder(
            listenable: app,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.forRdp ? '選擇 RDP 裝置' : '選擇中繼裝置',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    _RefreshButton(app),
                    IconButton(
                      tooltip: '關閉',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                HintText(
                  widget.forRdp
                      ? '選取後帶入 RDP 位址，保留區網 IP 與 MAC。'
                      : '請選擇已啟動 WoL Relay 的裝置。「在線」只代表 Tailscale 已連線。',
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: const InputDecoration(
                    hintText: '搜尋名稱或 IP',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (s) =>
                      setState(() => _query = s.trim().toLowerCase()),
                ),
                const SizedBox(height: 8),
                Expanded(child: _list()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
