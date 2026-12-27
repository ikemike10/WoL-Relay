import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'theme.dart';

class CheckUpdateButton extends StatelessWidget {
  final AppState app;
  final bool showLabel;

  const CheckUpdateButton({
    super.key,
    required this.app,
    this.showLabel = false,
  });

  Future<void> _check(BuildContext context) async {
    await app.refreshUpdate(showError: true);
    if (!context.mounted) return;
    final message = app.updateError;
    if (message != null &&
        (app.availableUpdate == null || app.updateDismissed)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final checking = app.checkingUpdate;
    final onPressed = checking || app.updateInstalling
        ? null
        : () => _check(context);
    final icon = checking
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.system_update_alt_rounded);
    if (showLabel) {
      return FilledButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: Text(checking ? '檢查中…' : '檢查更新'),
      );
    }
    return IconButton(tooltip: '檢查更新', onPressed: onPressed, icon: icon);
  }
}

class UpdateBanner extends StatelessWidget {
  final AppState app;

  const UpdateBanner({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final update = app.availableUpdate;
    if (update == null || app.updateDismissed) return const SizedBox.shrink();
    final progress = app.updateProgress;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        decoration: BoxDecoration(
          color: M3.primaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final title = app.updateInstalling
                ? '正在下載 WoL Relay ${update.version}…'
                : 'WoL Relay ${update.version} 已推出';
            final detail =
                app.updateError ??
                (app.updateInstalling && progress > 0
                    ? '下載進度 ${((progress * 100).round())}%'
                    : '有新的功能與修正可用');
            final actions = Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!app.updateInstalling)
                  FilledButton(
                    onPressed: () => app.installUpdate(),
                    child: const Text('下載更新'),
                  ),
                if (!app.updateInstalling)
                  TextButton(
                    onPressed: app.dismissUpdate,
                    child: const Text('稍後'),
                  ),
              ],
            );
            if (constraints.maxWidth < 620) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _UpdateText(title: title, detail: detail),
                  const SizedBox(height: 8),
                  actions,
                ],
              );
            }
            return Row(
              children: [
                const Icon(
                  Icons.system_update_alt_rounded,
                  color: M3.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _UpdateText(title: title, detail: detail),
                ),
                const SizedBox(width: 12),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _UpdateText extends StatelessWidget {
  final String title;
  final String detail;

  const _UpdateText({required this.title, required this.detail});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: M3.onPrimaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: M3.onPrimaryContainer, fontSize: 12),
        ),
      ],
    );
  }
}
