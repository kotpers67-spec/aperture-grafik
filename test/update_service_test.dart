import 'dart:io';
import 'dart:typed_data';

import 'package:aperture_grafik/domain/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const validApkUrl =
      'https://github.com/kotpers67-spec/aperture-grafik/releases/download/v0.3.13/aperture-grafik.apk';
  final pkHeader = [0x50, 0x4B, 0x03, 0x04];
  const pkHeaderSha256 =
      '8dcc7e601606217f3b754766511182a916b17e9a26a94c9d887104eba92e9bb2';

  group('SemVer parser & comparison', () {
    test('parses basic semver', () {
      final v1 = SemVer.parse('1.2.3');
      expect(v1.major, 1);
      expect(v1.minor, 2);
      expect(v1.patch, 3);
      expect(v1.preRelease, '');
      expect(v1.build, 0);
    });

    test('parses version with v prefix, pre-release and build number', () {
      final v = SemVer.parse('v0.2.1-beta.2+5');
      expect(v.major, 0);
      expect(v.minor, 2);
      expect(v.patch, 1);
      expect(v.preRelease, 'beta.2');
      expect(v.build, 5);
      expect(v.toString(), '0.2.1-beta.2+5');
    });

    test('rejects malformed versions instead of treating them as zero', () {
      expect(() => SemVer.parse('latest'), throwsFormatException);
      expect(() => SemVer.parse('0.4'), throwsFormatException);
      expect(() => SemVer.parse('0.4.-1'), throwsFormatException);
      expect(() => SemVer.parse('0.4.1-alpha..1'), throwsFormatException);
    });

    test('correctly identifies newer versions including pre-release', () {
      final v020 = SemVer.parse('0.2.0');
      final v021 = SemVer.parse('0.2.1');
      final v030 = SemVer.parse('0.3.0');
      final v031Alpha = SemVer.parse('0.3.1-alpha.1');
      final v031Beta = SemVer.parse('0.3.1-beta.1');
      final v031 = SemVer.parse('0.3.1');
      final v031b4 = SemVer.parse('0.3.1+4');
      final v100 = SemVer.parse('1.0.0');
      final v020b1 = SemVer.parse('0.2.0+1');
      final v020b2 = SemVer.parse('0.2.0+2');

      expect(v021.isNewerThan(v020), isTrue);
      expect(v030.isNewerThan(v021), isTrue);
      expect(v031Beta.isNewerThan(v031Alpha), isTrue);
      expect(v031.isNewerThan(v031Beta), isTrue);
      expect(v031b4.isNewerThan(v031), isTrue);
      expect(v100.isNewerThan(v030), isTrue);
      expect(v020b2.isNewerThan(v020b1), isTrue);

      expect(v031Alpha.isNewerThan(v031), isFalse);
      expect(v020.isNewerThan(v021), isFalse);
      expect(v020.isNewerThan(v031), isFalse);
      expect(v030.isNewerThan(v031), isFalse);
      expect(v031.isNewerThan(v031), isFalse);
      expect(v031.isNewerThan(v031b4), isFalse);
    });
  });

  group('DownloadProgress & AppReleaseInfo formatting', () {
    test('displaySize formats bytes to megabytes', () {
      const info = AppReleaseInfo(
        tag: 'v0.3.1',
        version: '0.3.1',
        notes: '',
        downloadUrl: '',
        sizeBytes: 59919418,
      );
      expect(info.displaySize, '57.1 МБ');

      const infoZero = AppReleaseInfo(
        tag: 'v0.3.1',
        version: '0.3.1',
        notes: '',
        downloadUrl: '',
        sizeBytes: 0,
      );
      expect(infoZero.displaySize, '');
    });

    test('etaString formats remaining seconds correctly in RU and EN', () {
      const p1 = DownloadProgress(
        fraction: 0.5,
        receivedBytes: 500,
        totalBytes: 1000,
        remainingSeconds: 45,
      );
      expect(p1.etaString(true), '45 сек');
      expect(p1.etaString(false), '45 sec');

      const p2 = DownloadProgress(
        fraction: 0.5,
        receivedBytes: 500,
        totalBytes: 1000,
        remainingSeconds: 125,
      );
      expect(p2.etaString(true), '3 мин');
      expect(p2.etaString(false), '3 min');

      const p3 = DownloadProgress(
        fraction: 0.5,
        receivedBytes: 500,
        totalBytes: 1000,
        remainingSeconds: 0,
      );
      expect(p3.etaString(true), '');
    });
  });

  group('UpdateService checkForUpdates', () {
    const githubJson = '''
    {
      "tag_name": "v0.3.1",
      "body": "Release v0.3.1 description",
      "published_at": "2026-09-23T17:25:13.169Z",
      "assets": [{
        "name": "aperture-grafik.apk",
        "size": 59919418,
        "browser_download_url": "https://github.com/kotpers67-spec/aperture-grafik/releases/download/v0.3.1/aperture-grafik.apk"
      }]
    }
    ''';

    test(
      'detects v0.3.1 as newer from v0.2.0 and v0.3.0, but not from v0.3.1',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == 'api.github.com') {
            return http.Response(
              githubJson,
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('Not Found', 404);
        });

        const service = UpdateService();

        final rel020 = await service.checkForUpdates(
          currentVersion: 'v0.2.0',
          client: client,
        );
        expect(rel020, isNotNull);
        expect(rel020!.isNewer, isTrue);
        expect(rel020.tag, 'v0.3.1');
        expect(rel020.version, '0.3.1');

        final rel031 = await service.checkForUpdates(
          currentVersion: '0.3.1',
          client: client,
        );
        expect(rel031, isNotNull);
        expect(rel031!.isNewer, isFalse);

        final rel031b4 = await service.checkForUpdates(
          currentVersion: '0.3.1+4',
          client: client,
        );
        expect(rel031b4, isNotNull);
        expect(rel031b4!.isNewer, isFalse);
      },
    );

    test('returns null for invalid currentVersion without throwing', () async {
      var requested = false;
      final client = MockClient((request) async {
        requested = true;
        return http.Response(githubJson, 200);
      });

      const service = UpdateService();
      final release = await service.checkForUpdates(
        currentVersion: 'not-a-semver',
        client: client,
      );

      expect(release, isNull);
      expect(requested, isFalse);
    });

    test('uses GitHub release when available and sets fallback mirror', () async {
      final requestedUrls = <Uri>[];
      final client = MockClient((request) async {
        requestedUrls.add(request.url);
        if (request.url.host == 'api.github.com') {
          return http.Response(
            githubJson,
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      const service = UpdateService();
      final release = await service.checkForUpdates(
        currentVersion: '0.3.0',
        client: client,
      );

      expect(release, isNotNull);
      expect(release!.isNewer, isTrue);
      expect(release.tag, 'v0.3.1');
      expect(release.sizeBytes, 59919418);
      expect(release.alternateDownloadUrls, isNotEmpty);
      expect(
        release.alternateDownloadUrls.first,
        'https://github.com/kotpers67-spec/aperture-grafik/releases/download/v0.3.1/aperture-grafik-release.apk',
      );
      expect(
        requestedUrls.first.toString(),
        'https://api.github.com/repos/kotpers67-spec/aperture-grafik/releases/latest',
      );
    });

    test('returns null when GitHub release is unavailable', () async {
      final client = MockClient((request) async {
        return http.Response('{"message":"Not Found"}', 404);
      });

      const service = UpdateService();
      final release = await service.checkForUpdates(
        currentVersion: '0.3.8',
        client: client,
      );

      expect(release, isNull);
    });
  });

  group('UpdateService downloadApk security & verification', () {
    test('refuses insecure HTTP URLs before making a request', () async {
      var requested = false;
      final client = MockClient((request) async {
        requested = true;
        return http.Response('', 200);
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: 'http://github.com/update.apk',
              targetPath: '${Directory.systemTemp.path}/insecure.apk',
              client: client,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
      expect(requested, isFalse);
    });

    test('refuses untrusted HTTPS host before making a request', () async {
      var requested = false;
      final client = MockClient((request) async {
        requested = true;
        return http.Response('', 200);
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: 'https://evil.example.com/update.apk',
              targetPath: '${Directory.systemTemp.path}/untrusted.apk',
              client: client,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
      expect(requested, isFalse);
    });

    test('rejects redirect to untrusted host', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_redir_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/redir.apk');

      final client = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'https://evil.example.com/malware.apk'},
        );
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: validApkUrl,
              targetPath: targetFile.path,
              client: client,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
      expect(await targetFile.exists(), isFalse);
    });

    test('follows redirect to allowed githubusercontent host', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_ok_redir_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/ok_redir.apk');

      final client = MockClient.streaming((request, bodyStream) async {
        if (request.url.host == 'github.com') {
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {
              'location':
                  'https://objects.githubusercontent.com/release/aperture.apk',
            },
          );
        }
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList(pkHeader)),
          200,
          contentLength: pkHeader.length,
          headers: {'content-type': 'application/vnd.android.package-archive'},
        );
      });

      const service = UpdateService();
      await service
          .downloadApk(
            downloadUrl: validApkUrl,
            targetPath: targetFile.path,
            expectedSha256: pkHeaderSha256,
            client: client,
          )
          .toList();

      expect(await targetFile.exists(), isTrue);
      expect(await targetFile.readAsBytes(), pkHeader);
    });

    test('rejects HTTP 200 HTML response', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_html_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/html.apk');

      final client = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList('<html>error</html>'.codeUnits)),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: validApkUrl,
              targetPath: targetFile.path,
              client: client,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
      expect(await targetFile.exists(), isFalse);
    });

    test('rejects non-ZIP payload and keeps existing target APK', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_magic_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/existing.apk');
      await targetFile.writeAsBytes(pkHeader);

      final client = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList([0x00, 0x01, 0x02, 0x03])),
          200,
          contentLength: 4,
          headers: {'content-type': 'application/octet-stream'},
        );
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: validApkUrl,
              targetPath: targetFile.path,
              client: client,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
      expect(await targetFile.readAsBytes(), pkHeader);
      expect(await File('${targetFile.path}.tmp').exists(), isFalse);
    });

    test('rejects SHA-256 mismatch and removes temp file', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_sha_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/sha.apk');

      final client = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(Uint8List.fromList(pkHeader)),
          200,
          contentLength: pkHeader.length,
        );
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: validApkUrl,
              targetPath: targetFile.path,
              expectedSha256: '0000',
              client: client,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
      expect(await targetFile.exists(), isFalse);
      expect(await File('${targetFile.path}.tmp').exists(), isFalse);
    });

    test(
      'rejects an incomplete response and removes the partial temp file',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'update_partial_',
        );
        addTearDown(() => tempDir.delete(recursive: true));
        final targetFile = File('${tempDir.path}/partial.apk');
        final client = MockClient.streaming((request, bodyStream) async {
          return http.StreamedResponse(
            Stream.value(Uint8List.fromList(pkHeader.sublist(0, 3))),
            200,
            contentLength: 4,
          );
        });

        const service = UpdateService();
        await expectLater(
          service
              .downloadApk(
                downloadUrl: validApkUrl,
                targetPath: targetFile.path,
                client: client,
              )
              .toList(),
          throwsA(isA<HttpException>()),
        );
        expect(await targetFile.exists(), isFalse);
        expect(await File('${targetFile.path}.tmp').exists(), isFalse);
      },
    );

    test('streams valid APK chunks and writes file atomically', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_test_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/test_download.apk');
      final firstChunk = Uint8List.fromList([
        ...pkHeader,
        ...List.filled(2044, 1),
      ]);
      final secondChunk = Uint8List.fromList(List.filled(2048, 2));

      final streamingClient = MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.fromIterable([firstChunk, secondChunk]),
          200,
          contentLength: 4096,
          headers: {'content-type': 'application/vnd.android.package-archive'},
        );
      });

      const service = UpdateService();
      final progressList = await service
          .downloadApk(
            downloadUrl: validApkUrl,
            targetPath: targetFile.path,
            client: streamingClient,
          )
          .toList();

      expect(progressList.length, greaterThanOrEqualTo(2));
      expect(await targetFile.exists(), isTrue);
      expect(await targetFile.length(), 4096);
      expect(await File('${targetFile.path}.tmp').exists(), isFalse);
    });

    test('throws HttpException when status code is 404', () async {
      final tempDir = await Directory.systemTemp.createTemp('update_test_err_');
      addTearDown(() => tempDir.delete(recursive: true));
      final targetFile = File('${tempDir.path}/error.apk');

      final errorClient = MockClient((request) async {
        return http.Response('Not Found', 404);
      });

      const service = UpdateService();
      await expectLater(
        service
            .downloadApk(
              downloadUrl: validApkUrl,
              targetPath: targetFile.path,
              client: errorClient,
            )
            .toList(),
        throwsA(isA<HttpException>()),
      );
    });
  });
}
