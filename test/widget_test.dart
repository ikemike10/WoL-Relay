import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wolrelay/src/net.dart';
import 'package:wolrelay/src/theme.dart';
import 'package:wolrelay/src/widgets.dart';

void main() {
  test('MAC 解析與格式化', () {
    final raw = parseMac('28-92-00-60-c5-fc');
    expect(raw, [0x28, 0x92, 0x00, 0x60, 0xC5, 0xFC]);
    expect(formatMac(raw), '28:92:00:60:C5:FC');
    expect(() => parseMac('123'), throwsA(isA<MacFormatException>()));
  });

  test('WoL 目標位址', () {
    final targets = wolTargets(ip: '192.168.68.92', localIp: '192.168.68.6');
    expect(targets.first, '255.255.255.255:9');
    expect(targets, contains('192.168.68.255:9'));
    expect(targets, contains('192.168.68.92:9'));
    final extra = wolTargets(
      ip: '192.168.68.92',
      localIp: '192.168.68.6',
      extraPorts: true,
    );
    expect(extra, contains('192.168.68.92:7'));
  });

  test('Tailscale IP 與魔術封包', () {
    expect(isTailscaleIp('100.74.183.88'), isTrue);
    expect(isTailscaleIp('100.128.0.1'), isFalse);
    expect(isTailscaleIp('192.168.68.6'), isFalse);
    final pkt = buildWolPacket([0x28, 0x92, 0x00, 0x60, 0xC5, 0xFC]);
    expect(pkt.length, 102);
    expect(pkt.take(6).every((b) => b == 0xFF), isTrue);
  });

  test('M3 主題可建立', () {
    expect(buildM3Theme().useMaterial3, isTrue);
  });

  testWidgets('M3Card 標題列在窄螢幕不溢出（提示移到下一行）', (tester) async {
    const longHint = '埠號 8080｜首次啟動若防火牆詢問，請按「允許存取」';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildM3Theme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: 300,
                child: M3Card(
                  title: '中繼服務',
                  icon: Icons.power_settings_new_rounded,
                  trailing: const HintText(longHint),
                  child: const Text('內容'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // 標題應保持單行，不會被提示擠成逐字換行。
    final title = tester.getSize(find.text('中繼服務'));
    expect(title.height, lessThan(30));
    // 提示在標題下方（窄版排列）。
    final hintTop = tester.getTopLeft(find.text(longHint)).dy;
    final titleBottom = tester.getBottomLeft(find.text('中繼服務')).dy;
    expect(hintTop, greaterThanOrEqualTo(titleBottom));
  });

  testWidgets('M3Card 標題列在寬螢幕與提示同一列', (tester) async {
    const hint = '埠號 8080';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildM3Theme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 700,
              child: M3Card(
                title: '中繼服務',
                icon: Icons.power_settings_new_rounded,
                trailing: const HintText(hint),
                child: const Text('內容'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final titleMidY =
        (tester.getTopLeft(find.text('中繼服務')).dy +
            tester.getBottomLeft(find.text('中繼服務')).dy) /
        2;
    final hintMidY =
        (tester.getTopLeft(find.text(hint)).dy +
            tester.getBottomLeft(find.text(hint)).dy) /
        2;
    expect((titleMidY - hintMidY).abs(), lessThan(6));
  });
}
