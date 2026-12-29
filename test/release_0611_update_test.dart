import 'dart:convert';
import 'dart:io';
import 'package:aperture_grafik/domain/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('auto-updater sees the current published fallback manifest', () async {
    final raw = File('version.json').readAsStringSync();
    final manifest = jsonDecode(raw) as Map<String, dynamic>;
    final spec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version: (\d+\.\d+\.\d+)\+(\d+)$',
      multiLine: true,
    ).firstMatch(spec)!;
    final version = match.group(1)!;
    final build = int.parse(match.group(2)!);
    expect(manifest['version'], 'v$version');
    expect(manifest['versionCode'], build);
    final client = MockClient((r) async {
      if (r.url.host == 'api.github.com') return http.Response('', 403);
      if (r.url.host == 'raw.githubusercontent.com')
        return http.Response(raw, 200);
      expect(r.url.toString(), manifest['apkDownloadUrl']);
      expect(r.method, 'HEAD');
      return http.Response(
        '',
        302,
        headers: {
          'location': 'https://release-assets.githubusercontent.com/asset',
        },
      );
    });
    final updated = await const UpdateService().checkForUpdates(
      currentVersion: '0.0.0',
      currentBuildNumber: '0',
      client: client,
    );
    expect(updated?.tag, 'v$version');
    expect(updated?.isNewer, isTrue);
    expect(updated?.downloadUrl, manifest['apkDownloadUrl']);
  });
}
