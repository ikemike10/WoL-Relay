import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wolrelay/src/update.dart';

void main() {
  test('版本比較會忽略 v 前綴並補齊三段版本號', () {
    expect(normalizeVersion('v1.6.3'), '1.6.3');
    expect(compareVersions('1.6.3', '1.6.2'), greaterThan(0));
    expect(compareVersions('v1.6', '1.6.0'), 0);
    expect(compareVersions('1.5.9', '1.6.0'), lessThan(0));
  });

  test('解析公開 Release 與 Windows/Android 更新檔', () {
    final json = jsonEncode({
      'tag_name': 'v1.6.3',
      'name': 'WoL Relay 1.6.3',
      'body': '修正連線問題',
      'html_url': 'https://github.com/ikemike10/WoL-Relay/releases/tag/v1.6.3',
      'draft': false,
      'prerelease': false,
      'assets': [
        {
          'name': 'WoLRelay-Setup-1.6.3.exe',
          'browser_download_url': 'https://github.com/ikemike10/WoL-Relay/releases/download/v1.6.3/WoLRelay-Setup-1.6.3.exe',
          'size': 123,
        },
        {
          'name': 'WoLRelay-debug.apk',
          'browser_download_url': 'https://github.com/ikemike10/WoL-Relay/releases/download/v1.6.3/WoLRelay-debug.apk',
          'size': 456,
        },
      ],
    });
    final info = UpdateService.parseRelease(json);
    expect(info, isNotNull);
    expect(info!.version, '1.6.3');
    expect(
      info.assetFor(android: false, windows: true)!.name,
      'WoLRelay-Setup-1.6.3.exe',
    );
    expect(
      info.assetFor(android: true, windows: false)!.name,
      'WoLRelay-debug.apk',
    );
  });

  test('不接受草稿、預覽版、錯誤網址或無效 JSON', () {
    final base = {
      'tag_name': 'v1.6.3',
      'html_url': 'https://github.com/ikemike10/WoL-Relay/releases/tag/v1.6.3',
      'assets': <Object>[],
    };
    expect(
      UpdateService.parseRelease(jsonEncode({...base, 'draft': true})),
      isNull,
    );
    expect(
      UpdateService.parseRelease(jsonEncode({...base, 'prerelease': true})),
      isNull,
    );
    expect(UpdateService.parseRelease('{not-json}'), isNull);
    expect(
      UpdateService.parseRelease(
        jsonEncode({
          ...base,
          'assets': [
            {
              'name': 'evil.apk',
              'browser_download_url': 'http://example.com/evil.apk',
            },
          ],
        }),
      )!.assets,
      isEmpty,
    );
  });
}
