import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'native.dart';
import 'net.dart';
import 'theme.dart';

Future<void> showAppDialog(BuildContext context, AppDialog dlg) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      if (dlg.rdpInstall) {
        return AlertDialog(
          title: Text(dlg.title),
          content: SingleChildScrollView(child: Text(dlg.message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () async {
                final copied = dlg.copyText;
                if (copied != null) await copyToClipboard(copied);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('複製位址'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final ok = await Native.openUrl(
                  'market://details?id=com.microsoft.rdc.androidx',
                );
                if (!ok) {
                  await Native.openUrl(
                    'https://play.google.com/store/apps/details?id=com.microsoft.rdc.androidx',
                  );
                }
              },
              child: const Text('前往 Play 商店'),
            ),
          ],
        );
      }
      return AlertDialog(
        title: Text(dlg.title),
        content: SingleChildScrollView(
          child: SelectableText(
            dlg.message,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: M3.onSurfaceVariant,
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      );
    },
  );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '確定',
  String cancelLabel = '取消',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: M3.err)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}
