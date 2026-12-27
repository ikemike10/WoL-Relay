import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../dialogs.dart';
import '../models.dart';
import '../native.dart';
import '../theme.dart';
import '../update.dart';
import '../update_widgets.dart';
import '../widgets.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({
    super.key,
    required this.app,
    this.openUrl = Native.openUrl,
  });

  final AppState app;
  final Future<bool> Function(String url) openUrl;

  static const _projectUrl = 'https://github.com/$githubRepository';
  static const _logo = CircleAvatar(
    radius: 32,
    backgroundColor: M3.primary,
    child: Icon(
      Icons.power_settings_new_rounded,
      color: M3.onPrimary,
      size: 38,
    ),
  );

  Future<void> _open(BuildContext context, String url) async {
    final opened = await openUrl(url);
    if (opened || !context.mounted) return;
    await showAppDialog(
      context,
      AppDialog(title: '無法開啟連結', message: '請複製以下網址，貼到瀏覽器開啟：\n\n$url'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildOverview(),
              const SizedBox(height: 14),
              _buildResources(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverview() {
    final platform = app.isWindows ? 'Windows' : 'Android';
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: M3.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 560;
          final details = Column(
            crossAxisAlignment: compact
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              const Text(
                'WoL Relay',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: M3.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 2),
              SelectableText(
                'v${M3.version} · $platform',
                style: const TextStyle(
                  fontSize: 14,
                  color: M3.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '透過區域網路或 Tailscale 喚醒電腦，再用遠端桌面（RDP）連線。',
                textAlign: compact ? TextAlign.center : TextAlign.start,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: M3.onSurfaceVariant,
                ),
              ),
            ],
          );
          final check = CheckUpdateButton(app: app, showLabel: true);
          if (compact) {
            return Column(
              children: [
                _logo,
                const SizedBox(height: 12),
                details,
                const SizedBox(height: 18),
                check,
              ],
            );
          }
          return Row(
            children: [
              _logo,
              const SizedBox(width: 20),
              Expanded(child: details),
              const SizedBox(width: 20),
              check,
            ],
          );
        },
      ),
    );
  }

  Widget _buildResources(BuildContext context) {
    return M3Card(
      title: '專案與支援',
      icon: Icons.link_rounded,
      child: Material(
        color: M3.surface,
        child: ListTileTheme(
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          iconColor: M3.primary,
          minLeadingWidth: 24,
          horizontalTitleGap: 12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              for (final (icon, title, path) in const [
                (Icons.code_rounded, 'GitHub 專案', ''),
                (Icons.history_rounded, '版本紀錄', '/releases'),
                (Icons.feedback_outlined, '回報問題', '/issues/new'),
              ]) ...[
                ListTile(
                  leading: Icon(icon),
                  title: Text(title),
                  subtitle: path.isEmpty ? const Text(githubRepository) : null,
                  trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                  onTap: () => _open(context, '$_projectUrl$path'),
                ),
                const Divider(height: 1),
              ],
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('開源授權'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'WoL Relay',
                  applicationVersion: 'v${M3.version}',
                  applicationIcon: _logo,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
