import 'dart:convert';
import 'package:aperture_grafik/domain/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const tag = 'v0.6.5';
  const base =
      'https://github.com/kotpers67-spec/aperture-grafik/releases/download/v0.6.5/aperture-grafik.apk';
  const svc = UpdateService();
  String manifest({String url = base}) => jsonEncode({
    'version': tag,
    'apkDownloadUrl': url,
    'changelog': 'release',
  });
  test('API 403 falls back to trusted published manifest', () async {
    final client = MockClient((r) async {
      if (r.url.host == 'api.github.com') return http.Response('', 403);
      if (r.url.host == 'raw.githubusercontent.com') {
        return http.Response(manifest(), 200);
      }
      expect(r.method, 'HEAD');
      return http.Response(
        '',
        302,
        headers: {
          'location': 'https://release-assets.githubusercontent.com/asset',
        },
      );
    });
    final result = await svc.checkForUpdates(
      currentVersion: '0.6.4',
      client: client,
    );
    expect(result?.isNewer, isTrue);
    expect(result?.tag, tag);
    expect(result?.downloadUrl, base);
  });
  test('stale API falls back to newer published manifest', () async {
    final client = MockClient((r) async {
      if (r.url.host == 'api.github.com') {
        return http.Response(
          jsonEncode({'tag_name': 'v0.6.4', 'assets': []}),
          200,
        );
      }
      if (r.url.host == 'raw.githubusercontent.com') {
        return http.Response(manifest(), 200);
      }
      return http.Response(
        '',
        302,
        headers: {
          'location': 'https://release-assets.githubusercontent.com/asset',
        },
      );
    });
    final result = await svc.checkForUpdates(
      currentVersion: '0.6.4',
      client: client,
    );
    expect(result?.tag, tag);
    expect(result?.isNewer, isTrue);
  });
  test('unpublished manifest is not advertised', () async {
    final client = MockClient((r) async {
      if (r.url.host == 'api.github.com') return http.Response('', 403);
      if (r.url.host == 'raw.githubusercontent.com') {
        return http.Response(manifest(), 200);
      }
      return http.Response('', 404);
    });
    expect(
      await svc.checkForUpdates(currentVersion: '0.6.4', client: client),
      isNull,
    );
  });
  test('manifest cannot install an unrelated APK', () async {
    final client = MockClient((r) async {
      if (r.url.host == 'api.github.com') return http.Response('', 403);
      if (r.url.host == 'raw.githubusercontent.com') {
        return http.Response(
          manifest(
            url:
                'https://github.com/other/repo/releases/download/v0.6.5/aperture-grafik.apk',
          ),
          200,
        );
      }
      fail('untrusted APK request');
    });
    expect(
      await svc.checkForUpdates(currentVersion: '0.6.4', client: client),
      isNull,
    );
  });
  test('both sources unavailable is unknown, not up-to-date', () async {
    final client = MockClient((r) async => http.Response('', 503));
    expect(
      await svc.checkForUpdates(currentVersion: '0.6.4', client: client),
      isNull,
    );
  });
}
