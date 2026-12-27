import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'theme.dart';

const githubRepository = 'ikemike10/WoL-Relay';
const _latestReleaseUrl =
    'https://api.github.com/repos/$githubRepository/releases/latest';

class UpdateAsset {
  final String name;
  final String downloadUrl;
  final int size;

  const UpdateAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
  });
}

class UpdateInfo {
  final String version;
  final String tag;
  final String title;
  final String notes;
  final String pageUrl;
  final List<UpdateAsset> assets;

  const UpdateInfo({
    required this.version,
    required this.tag,
    required this.title,
    required this.notes,
    required this.pageUrl,
    required this.assets,
  });

  UpdateAsset? assetFor({required bool android, required bool windows}) {
    if (android) {
      return _assetWithExtension('.apk');
    }
    if (windows) {
      return assets.firstWhereOrNull(
        (asset) =>
            asset.name.toLowerCase().startsWith('wolrelay-setup-') &&
            asset.name.toLowerCase().endsWith('.exe'),
      );
    }
    return null;
  }

  UpdateAsset? _assetWithExtension(String extension) => assets.firstWhereOrNull(
    (asset) => asset.name.toLowerCase().endsWith(extension),
  );
}

class UpdateService {
  static const _userAgent = 'WoL-Relay/$currentAppVersion';

  static Future<UpdateInfo?> checkLatest({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final client = HttpClient()..userAgent = _userAgent;
    try {
      final request = await client.getUrl(Uri.parse(_latestReleaseUrl));
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set('X-GitHub-Api-Version', '2022-11-28');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('GitHub 回應 ${response.statusCode}');
      }
      final json = await utf8.decoder.bind(response).join();
      final info = parseRelease(json);
      if (info == null ||
          compareVersions(info.version, currentAppVersion) <= 0) {
        return null;
      }
      return info;
    } finally {
      client.close(force: true);
    }
  }

  static UpdateInfo? parseRelease(String source) {
    try {
      final value = jsonDecode(source);
      if (value is! Map<String, dynamic> ||
          value['draft'] == true ||
          value['prerelease'] == true) {
        return null;
      }
      final tag = _text(value['tag_name']);
      final version = normalizeVersion(tag);
      final pageUrl = _text(value['html_url']);
      if (version.isEmpty || pageUrl.isEmpty) return null;

      final assets = <UpdateAsset>[];
      final rawAssets = value['assets'];
      if (rawAssets is List) {
        for (final raw in rawAssets) {
          if (raw is! Map) continue;
          final name = _text(raw['name']);
          final url = _text(raw['browser_download_url']);
          if (name.isEmpty || url.isEmpty || !url.startsWith('https://')) {
            continue;
          }
          assets.add(
            UpdateAsset(
              name: name,
              downloadUrl: url,
              size: raw['size'] is int ? raw['size'] as int : 0,
            ),
          );
        }
      }
      return UpdateInfo(
        version: version,
        tag: tag,
        title: _text(value['name']).ifEmpty('WoL Relay $version'),
        notes: _text(value['body']),
        pageUrl: pageUrl,
        assets: assets,
      );
    } on FormatException {
      return null;
    }
  }

  static Future<File> download(
    UpdateAsset asset, {
    void Function(int received, int total)? onProgress,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    final uri = Uri.tryParse(asset.downloadUrl);
    if (uri == null || uri.scheme != 'https') {
      throw const FormatException('更新下載網址不安全');
    }
    final client = HttpClient()..userAgent = _userAgent;
    final safeName = asset.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$safeName',
    );
    try {
      if (await file.exists()) await file.delete();
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('下載失敗（HTTP ${response.statusCode}）');
      }
      final total = response.contentLength > 0
          ? response.contentLength
          : asset.size;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.timeout(timeout)) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
      } finally {
        await sink.close();
      }
      if (received == 0 || (total > 0 && received != total)) {
        throw HttpException('更新檔案下載不完整');
      }
      return file;
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

const currentAppVersion = M3.version;

String normalizeVersion(String value) {
  final match = RegExp(r'\d+(?:\.\d+){0,2}').firstMatch(value);
  return match?.group(0) ?? '';
}

int compareVersions(String left, String right) {
  final a = _versionParts(left);
  final b = _versionParts(right);
  for (var i = 0; i < 3; i++) {
    final diff = a[i].compareTo(b[i]);
    if (diff != 0) return diff;
  }
  return 0;
}

List<int> _versionParts(String value) {
  final parts = normalizeVersion(value).split('.');
  return [
    for (var i = 0; i < 3; i++)
      int.tryParse(i < parts.length ? parts[i] : '') ?? 0,
  ];
}

String _text(Object? value) => value is String ? value.trim() : '';

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

extension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T value) test) {
    for (final value in this) {
      if (test(value)) return value;
    }
    return null;
  }
}
