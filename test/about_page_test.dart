import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wolrelay/main.dart';
import 'package:wolrelay/src/app_state.dart';
import 'package:wolrelay/src/pages/about_page.dart';
import 'package:wolrelay/src/theme.dart';
import 'package:wolrelay/src/update.dart';

class _TestApp extends AppState {
  _TestApp({this.isWindows = false});

  @override
  final bool isWindows;
  @override
  bool get isAndroid => !isWindows;

  final result = Completer<UpdateInfo?>();
  int checks = 0;
  @override
  bool checkingUpdate = false;

  @override
  Future<void> refreshUpdate({bool showError = false}) async {
    checks++;
    checkingUpdate = true;
    notifyListeners();
    availableUpdate = await result.future;
    if (availableUpdate == null && showError) updateError = '目前已是最新版本';
    checkingUpdate = false;
    notifyListeners();
  }
}

Future<void> _screen(WidgetTester tester, Widget home, Size size) async {
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(MaterialApp(theme: buildM3Theme(), home: home));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('調整視窗跨越寬窄版時保留未儲存的電腦名稱和中繼位址', (tester) async {
    final app = _TestApp();
    addTearDown(app.dispose);
    await _screen(tester, HomeShell(app: app), const Size(800, 800));
    Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await tester.enterText(field('名稱'), '客廳草稿');
    await tester.tap(find.text('控制端'));
    await tester.pumpAndSettle();
    await tester.enterText(field('中繼位址'), 'new-relay.example');
    for (final width in [1050.0, 800.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('中繼位址')).controller!.text,
        'new-relay.example',
      );
    }
    await tester.tap(find.text('中繼端'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field('名稱')).controller!.text, '客廳草稿');
    expect(app.defaultRelayIp, isEmpty);
  });

  for (final size in [const Size(320, 640), const Size(900, 620)]) {
    testWidgets('從導覽列進入關於再返回，保留控制端輸入（${size.width}）', (tester) async {
      final app = _TestApp();
      addTearDown(app.dispose);
      await _screen(tester, HomeShell(app: app), size);
      await tester.tap(find.text('控制端'));
      await tester.pumpAndSettle();
      final address = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == '中繼位址',
      );
      await tester.enterText(address, 'my-relay');
      await tester.tap(find.text('關於'));
      await tester.pumpAndSettle();
      expect(find.text('v${M3.version} · Android'), findsOneWidget);
      expect(find.text('檢查更新'), findsOneWidget);
      expect(app.checks, 0);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('開源授權'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('控制端'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(address).controller!.text, 'my-relay');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('關於頁的手動更新會防止重複請求並回報最新版本', (tester) async {
    final app = _TestApp();
    addTearDown(app.dispose);
    await _screen(tester, HomeShell(app: app), const Size(360, 740));
    await tester.tap(find.text('關於'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('檢查更新'));
    await tester.pump();
    await tester.tap(find.text('檢查中…'));
    expect(app.checks, 1);
    app.result.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('目前已是最新版本'), findsOneWidget);
    expect(find.text('檢查更新'), findsOneWidget);
  });

  testWidgets('有新版時沿用下載提示，使用者可選擇稍後', (tester) async {
    final app = _TestApp();
    addTearDown(app.dispose);
    await _screen(tester, HomeShell(app: app), const Size(320, 640));
    await tester.tap(find.text('關於'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('檢查更新'));
    app.result.complete(
      const UpdateInfo(
        version: '9.0.0',
        tag: 'v9.0.0',
        title: 'WoL Relay',
        notes: '',
        pageUrl: 'https://github.com/$githubRepository/releases',
        assets: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('下載更新'), findsOneWidget);
    await tester.tap(find.text('稍後'));
    await tester.pumpAndSettle();
    expect(find.text('下載更新'), findsNothing);
    expect(find.text('專案與支援'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows 版資訊、外部連結與開啟失敗的可複製網址', (tester) async {
    final app = _TestApp(isWindows: true);
    addTearDown(app.dispose);
    final links = <String>[];
    await _screen(
      tester,
      Scaffold(
        body: AboutPage(
          app: app,
          openUrl: (url) async {
            links.add(url);
            return links.length != 3;
          },
        ),
      ),
      const Size(1000, 700),
    );
    expect(find.text('v${M3.version} · Windows'), findsOneWidget);
    expect(links, isEmpty);
    for (final title in ['GitHub 專案', '版本紀錄', '回報問題']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }
    const repo = 'https://github.com/ikemike10/WoL-Relay';
    expect(links, [repo, '$repo/releases', '$repo/issues/new']);
    expect(find.text('無法開啟連結'), findsOneWidget);
    expect(find.textContaining('$repo/issues/new'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('窄螢幕可捲動到開源授權並返回關於', (tester) async {
    final app = _TestApp();
    addTearDown(app.dispose);
    await _screen(
      tester,
      Scaffold(body: AboutPage(app: app)),
      const Size(320, 560),
    );
    final licenses = find.text('開源授權');
    await tester.ensureVisible(licenses);
    await tester.pumpAndSettle();
    await tester.tap(licenses);
    await tester.pumpAndSettle();
    final page = tester.widget<LicensePage>(find.byType(LicensePage));
    expect(page.applicationName, 'WoL Relay');
    expect(page.applicationVersion, 'v${M3.version}');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(licenses, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
