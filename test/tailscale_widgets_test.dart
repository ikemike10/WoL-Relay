import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wolrelay/src/app_state.dart';
import 'package:wolrelay/src/models.dart';
import 'package:wolrelay/src/pages/relay_page.dart';
import 'package:wolrelay/src/pages/remote_page.dart';
import 'package:wolrelay/src/tailscale.dart';
import 'package:wolrelay/src/theme.dart';

class _TestApp extends AppState {
  _TestApp({required this.isWindows});

  @override
  final bool isWindows;

  @override
  bool get isAndroid => !isWindows;
}

const _connected = TsInfo(
  TsStatus.connected,
  ip: '100.64.0.1',
  dns: 'test.example.ts.net',
  peers: [
    TsPeer('Relay-PC', '100.64.0.2', online: true),
    TsPeer('Desktop', '100.64.0.3', online: false),
  ],
);

Widget _screen(Widget page) => MaterialApp(
  theme: buildM3Theme(),
  home: Scaffold(body: page),
);

Finder _field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

String _value(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

void main() {
  testWidgets('控制端可以搜尋並選擇中繼，選擇本身不連線或寫入設定', (tester) async {
    final app = _TestApp(isWindows: true)..ts = _connected;
    addTearDown(app.dispose);
    await tester.pumpWidget(_screen(RemotePage(app: app)));
    await tester.tap(find.text('選擇中繼裝置'));
    await tester.pumpAndSettle();
    expect(find.text('100.64.0.2 · 在線'), findsOneWidget);
    expect(find.text('100.64.0.3 · 離線'), findsOneWidget);
    final search = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'missing');
    await tester.pump();
    expect(find.text('找不到符合的裝置'), findsOneWidget);
    await tester.enterText(search, 'relay');
    await tester.pump();
    expect(find.text('Desktop'), findsNothing);
    await tester.tap(find.text('Relay-PC'));
    await tester.pumpAndSettle();
    expect(_value(tester, '中繼位址'), '100.64.0.2');
    expect(app.cfg.lastRelayIp, isEmpty);
    expect(app.remoteBusy, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RDP 裝置選擇保留原本名稱、實體 MAC 和區網 IP；新增時自動填名稱', (tester) async {
    final app = _TestApp(isWindows: true)..ts = _connected;
    addTearDown(app.dispose);
    app.cfg.computers.add(
      ComputerEntry(name: '書房', mac: '00:11:22:33:44:55', ip: '192.168.1.2'),
    );
    await tester.pumpWidget(_screen(RelayPage(app: app)));
    await tester.pumpAndSettle();
    for (final isNew in [false, true]) {
      if (isNew) {
        await tester.tap(find.text('新增電腦'));
        await tester.pumpAndSettle();
      }
      final pick = find.text('從 Tailscale 帶入 RDP');
      await tester.ensureVisible(pick);
      await tester.tap(pick);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Desktop'));
      await tester.pumpAndSettle();
      expect(_value(tester, '名稱'), isNew ? 'Desktop' : '書房');
      expect(_value(tester, '區網 IP'), isNew ? '' : '192.168.1.2');
      expect(_value(tester, 'MAC'), isNew ? '' : '00:11:22:33:44:55');
      expect(_value(tester, 'RDP 位址（選填）'), '100.64.0.3');
      expect(app.cfg.computers.single.rdp, isEmpty);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('手機窄版兩頁：有 VPN 可複製，未安裝顯示下載，區網仍可用', (tester) async {
    final app = _TestApp(isWindows: false);
    addTearDown(app.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [320.0, 360.0, 412.0]) {
      await tester.binding.setSurfaceSize(Size(width, 740));
      app.ts = const TsInfo(TsStatus.detected, ip: '100.64.0.1');
      await tester.pumpWidget(_screen(RelayPage(app: app)));
      expect(find.text('複製 IP'), findsOneWidget);
      expect(find.text('開啟 Tailscale'), findsOneWidget);
      expect(tester.takeException(), isNull);
      app.ts = const TsInfo(TsStatus.notFound);
      await tester.pumpWidget(_screen(RemotePage(app: app)));
      expect(find.text('下載 Tailscale'), findsOneWidget);
      expect(find.text('選擇中繼裝置'), findsNothing);
      expect(tester.widget<TextField>(_field('中繼位址')).enabled, isTrue);
      expect(tester.takeException(), isNull);
    }
  });
}
