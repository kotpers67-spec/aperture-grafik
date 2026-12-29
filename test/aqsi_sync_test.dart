import 'dart:convert';
import 'dart:io';

import 'package:aperture_grafik/core/sync/aqsi_sync_service.dart';
import 'package:aperture_grafik/core/telemetry/telemetry_protocol.dart';
import 'package:aperture_grafik/domain/finance_service.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/domain/report_service.dart';
import 'package:aperture_grafik/domain/schedule_share_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

class _MemorySecretStore implements AqsiSecretStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  const testOrigin = 'https://aqsi.example.test';
  const testInviteKey = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde';

  setUpAll(() async {
    await initializeDateFormatting('ru_RU');
    await initializeDateFormatting('en_US');
  });

  group('AQSI invite URL & origin parsing', () {
    test('parses #invite= URL, strips trailing slashes, and keeps port', () {
      final link = AqsiSyncService.parseInviteUrl(
        '  https://aqsi.example.test///#invite=$testInviteKey  ',
      );
      expect(link.origin, testOrigin);
      expect(link.inviteKey, testInviteKey);

      final withPort = AqsiSyncService.parseInviteUrl(
        'https://aqsi.example.test:8443/portal/#foo=1&invite=$testInviteKey',
      );
      expect(withPort.origin, 'https://aqsi.example.test:8443');
      expect(withPort.inviteKey, testInviteKey);

      final ipv4 = AqsiSyncService.parseInviteUrl(
        'https://192.0.2.10/#invite=$testInviteKey',
      );
      expect(ipv4.origin, 'https://192.0.2.10');
      expect(ipv4.inviteKey, testInviteKey);
    });

    test(
      'parses ?invite= query fallback and prefers #invite= over ?invite=',
      () {
        final queryOnly = AqsiSyncService.parseInviteUrl(
          '$testOrigin/?tab=home&invite=$testInviteKey',
        );
        expect(queryOnly.origin, testOrigin);
        expect(queryOnly.inviteKey, testInviteKey);

        const secondKey = 'ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543210_-zyxwv';
        final both = AqsiSyncService.parseInviteUrl(
          '$testOrigin/?invite=$secondKey#invite=$testInviteKey',
        );
        expect(both.inviteKey, testInviteKey);
      },
    );

    test(
      'rejects non-https scheme, userinfo, empty host, and bad invite keys',
      () {
        expect(
          () => AqsiSyncService.parseInviteUrl(
            'http://aqsi.example.test/#invite=$testInviteKey',
          ),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteUrl,
            ),
          ),
        );
        expect(
          () => AqsiSyncService.parseInviteUrl(
            'https://user:pass@aqsi.example.test/#invite=$testInviteKey',
          ),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteUrl,
            ),
          ),
        );
        expect(
          () => AqsiSyncService.parseInviteUrl(
            'https://user@aqsi.example.test/#invite=$testInviteKey',
          ),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteUrl,
            ),
          ),
        );
        expect(
          () =>
              AqsiSyncService.parseInviteUrl('https:///#invite=$testInviteKey'),
          throwsA(isA<AqsiSyncException>()),
        );
        expect(
          () => AqsiSyncService.parseInviteUrl('$testOrigin/#invite=too_short'),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteKey,
            ),
          ),
        );
        expect(
          () =>
              AqsiSyncService.parseInviteUrl('$testOrigin/#invite=${'A' * 44}'),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteKey,
            ),
          ),
        );
        expect(
          () => AqsiSyncService.parseInviteUrl(
            '$testOrigin/#invite=${'A' * 42}=',
          ),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteKey,
            ),
          ),
        );
        expect(
          AqsiSyncService.tryParseInviteUrl('$testOrigin/#invite=invalid'),
          isNull,
        );
      },
    );
  });

  group('AQSI HTTP auth lifecycle & secure session persistence', () {
    test('plain HTTPS address resumes only same origin session and does not send an invite', () async {
      final secrets = _MemorySecretStore();
      var accepts = 0;
      final service = AqsiSyncService(secretStore: secrets, httpClient: MockClient((req) async {
        accepts++;
        expect(req.url.path, '/accept');
        return http.Response('{"tab":"fixture-tab"}', 200, headers:{'set-cookie':'aqsi_sid=fixture; Path=/; HttpOnly'});
      }));
      await service.acceptInvite('$testOrigin/#invite=$testInviteKey');
      final reused = await service.acceptOrReuseInvite('$testOrigin/');
      expect(reused.origin, testOrigin);
      expect(accepts,1);
      await expectLater(service.acceptOrReuseInvite('https://other.example.test/'),throwsA(isA<AqsiSyncException>()));
      expect(accepts,1);
    });
    test(
      'different origin never receives stored cookies or X-AQSI-Tab and redirects are rejected',
      () async {
        final secrets = _MemorySecretStore();
        final seenOtherHeaders = <Map<String, String>>[];
        final client = MockClient((req) async {
          if (req.url.origin == testOrigin && req.url.path == '/accept') {
            return http.Response(
              '{"tab":"origin-tab-secret"}',
              200,
              headers: {'set-cookie': 'aqsi_sid=origin-cookie; Path=/; HttpOnly'},
            );
          }
          seenOtherHeaders.add(Map<String, String>.from(req.headers));
          if (req.url.path == '/redirect') {
            return http.Response('', 302, headers: {'location': 'https://evil.test/'});
          }
          return http.Response('{}', 409);
        });
        final service = AqsiSyncService(httpClient: client, secretStore: secrets);
        await service.acceptInvite('$testOrigin/#invite=$testInviteKey');

        // Inviting a foreign origin must never carry cookies or tab proof of testOrigin.
        await expectLater(
          service.acceptOrReuseInvite('https://other.example.test/#invite=$testInviteKey'),
          throwsA(
            isA<AqsiSyncException>()
                .having((e) => e.code, 'code', AqsiSyncErrorCode.invalidInviteKey)
                .having((e) => e.statusCode, 'status', 409),
          ),
        );
        expect(seenOtherHeaders, hasLength(1));
        expect(seenOtherHeaders.single.containsKey('cookie'), isFalse);
        expect(seenOtherHeaders.single.containsKey('x-aqsi-tab'), isFalse);

        // Stored session for testOrigin stays intact.
        expect((await service.loadSession())?.origin, testOrigin);
      },
    );
    test(
      'refusals 409, 410 and 401 fail explicitly and HTTP redirects do not forward credentials',
      () async {
        for (final code in [401, 409, 410]) {
          final service = AqsiSyncService(
            httpClient: MockClient((_) async => http.Response('{}', code)),
            secretStore: _MemorySecretStore(),
          );
          await expectLater(
            service.acceptInvite('$testOrigin/#invite=$testInviteKey'),
            throwsA(
              isA<AqsiSyncException>()
                  .having((e) => e.code, 'code', AqsiSyncErrorCode.invalidInviteKey)
                  .having((e) => e.statusCode, 'status', code),
            ),
          );
        }

        final secrets = _MemorySecretStore();
        var redirectAttempted = false;
        final service = AqsiSyncService(
          secretStore: secrets,
          httpClient: MockClient((req) async {
            if (req.url.path == '/accept') {
              return http.Response(
                '{"tab":"t1"}',
                200,
                headers: {'set-cookie': 'aqsi_sid=c1; Path=/'},
              );
            }
            if (req.url.path == '/me') {
              expect(req.followRedirects, isFalse);
              redirectAttempted = true;
              return http.Response('', 302, headers: {'location': 'https://foreign.example.test/'});
            }
            return http.Response('', 404);
          }),
        );
        await service.acceptInvite('$testOrigin/#invite=$testInviteKey');
        await expectLater(
          service.fetchMe(),
          throwsA(
            isA<AqsiSyncException>()
                .having((e) => e.code, 'code', AqsiSyncErrorCode.httpError)
                .having((e) => e.statusCode, 'status', 302),
          ),
        );
        expect(redirectAttempted, isTrue);
      },
    );
    test(
      'previously accepted exact link reuses securely stored session without another accept',
      () async {
        final secrets = _MemorySecretStore();
        var accepts = 0;
        final client = MockClient((req) async {
          expect(req.url.path, '/accept');
          accepts++;
          return http.Response(
            '{"tab":"fixture-tab"}',
            200,
            headers: {'set-cookie': 'aqsi_sid=fixture; Path=/; HttpOnly'},
          );
        });
        final service = AqsiSyncService(
          httpClient: client,
          secretStore: secrets,
        );
        await service.acceptOrReuseInvite('$testOrigin/#invite=$testInviteKey');
        final freshInstance = AqsiSyncService(
          httpClient: client,
          secretStore: secrets,
        );
        final resumed = await freshInstance.acceptOrReuseInvite(
          '$testOrigin/#invite=$testInviteKey',
        );
        expect(accepts, 1);
        expect(resumed.cookies['aqsi_sid'], 'fixture');
        expect(secrets.values.values.join(), isNot(contains(testInviteKey)));
        const different = 'ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543210_-zyxwv';
        await freshInstance.acceptOrReuseInvite(
          '$testOrigin/#invite=$different',
        );
        expect(accepts, 2);
      },
    );

    test(
      'used invite without a stored session fails rather than bypassing server',
      () async {
        final service = AqsiSyncService(
          httpClient: MockClient((req) async => http.Response('{}', 410)),
          secretStore: _MemorySecretStore(),
        );
        await expectLater(
          service.acceptOrReuseInvite('$testOrigin/#invite=$testInviteKey'),
          throwsA(
            isA<AqsiSyncException>().having((e) => e.statusCode, 'status', 410),
          ),
        );
        expect(await service.hasSession(), isFalse);
      },
    );
    test(
      'accept -> resume -> me -> logout captures cookies, X-AQSI-Tab, and clears storage',
      () async {
        final secrets = _MemorySecretStore();
        final requests =
            <
              ({
                String method,
                String path,
                Map<String, String> headers,
                String body,
              })
            >[];

        final client = MockClient((request) async {
          requests.add((
            method: request.method,
            path: request.url.path,
            headers: Map<String, String>.from(request.headers),
            body: request.body,
          ));

          if (request.method == 'POST' && request.url.path == '/accept') {
            expect(
              request.headers['content-type'],
              startsWith('application/json'),
            );
            expect(jsonDecode(request.body), {'key': testInviteKey});
            return http.Response(
              jsonEncode({'tab': 'tab-proof-1'}),
              200,
              headers: {
                'content-type': 'application/json',
                'set-cookie':
                    'aqsi_sid=sess-1; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/; HttpOnly, aqsi_csrf=csrf-1; Path=/',
              },
            );
          }

          if (request.method == 'POST' && request.url.path == '/resume') {
            expect(request.headers['cookie'], contains('aqsi_sid=sess-1'));
            expect(request.headers['cookie'], contains('aqsi_csrf=csrf-1'));
            expect(request.headers['x-aqsi-tab'], 'tab-proof-1');
            expect(request.body, '{}');
            return http.Response(
              jsonEncode({'tab': 'tab-proof-2'}),
              200,
              headers: {
                'content-type': 'application/json',
                'set-cookie': 'aqsi_sid=sess-2; Path=/; HttpOnly',
              },
            );
          }

          if (request.method == 'GET' && request.url.path == '/me') {
            expect(request.headers['cookie'], contains('aqsi_sid=sess-2'));
            expect(request.headers['cookie'], contains('aqsi_csrf=csrf-1'));
            expect(request.headers['x-aqsi-tab'], 'tab-proof-2');
            // Omit charset=utf-8 intentionally to test explicit UTF-8 decoding.
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'me': {
                    'name': 'Иван Петров',
                    'role': 'Курьер',
                    'initials': 'ИП',
                  },
                  'today': '2026-12-20',
                  'at': '2026-12-20T10:15:00Z',
                  'demo': false,
                  'stale': false,
                  'months': ['2026-12'],
                  'days': [
                    {
                      'date': '2026-12-18',
                      'status': 'work',
                      'planned': false,
                      'pay': 4200,
                      'base': 3000,
                      'trips': 9,
                    },
                  ],
                }),
              ),
              200,
              headers: {'content-type': 'application/json'},
            );
          }

          if (request.method == 'POST' && request.url.path == '/logout') {
            expect(request.headers['cookie'], contains('aqsi_sid=sess-2'));
            expect(request.headers['x-aqsi-tab'], 'tab-proof-2');
            return http.Response('{"ok":true}', 200);
          }

          return http.Response('not found', 404);
        });

        final service = AqsiSyncService(
          httpClient: client,
          secretStore: secrets,
          clock: () => DateTime(2026, 12, 20, 12, 0),
        );

        final creds = await service.acceptInvite(
          '$testOrigin/#invite=$testInviteKey',
        );
        expect(creds.origin, testOrigin);
        expect(creds.tabProof, 'tab-proof-1');
        expect(creds.cookies, {'aqsi_sid': 'sess-1', 'aqsi_csrf': 'csrf-1'});
        expect(secrets.values, isNotEmpty);

        final resumed = await service.resumeSession();
        expect(resumed.tabProof, 'tab-proof-2');
        expect(resumed.cookies['aqsi_sid'], 'sess-2');
        expect(resumed.cookies['aqsi_csrf'], 'csrf-1');

        final syncResult = await service.syncFromSession(AppState.initial());
        expect(syncResult.payload.me.name, 'Иван Петров');
        expect(syncResult.payload.me.role, 'Курьер');
        expect(syncResult.addedCount, 1);

        // Backup JSON must never persist session cookies, tab proof, or invite key.
        final backupJson = syncResult.state.toBackupJson();
        expect(backupJson, isNot(contains('sess-2')));
        expect(backupJson, isNot(contains('tab-proof-2')));
        expect(backupJson, isNot(contains(testInviteKey)));

        await service.logout();
        expect(secrets.values, isEmpty);
        expect(await service.hasSession(), isFalse);
        expect(requests.map((r) => '${r.method} ${r.path}').toList(), [
          'POST /accept',
          'POST /resume',
          'GET /me',
          'POST /logout',
        ]);
      },
    );

    test(
      'retries /resume once when /me returns 401 and succeeds on retry',
      () async {
        final secrets = _MemorySecretStore();
        var meCalls = 0;
        var resumeCalls = 0;

        final client = MockClient((request) async {
          if (request.url.path == '/accept') {
            return http.Response(
              jsonEncode({'tab': 't1'}),
              200,
              headers: {'set-cookie': 'sid=s1; Path=/'},
            );
          }
          if (request.url.path == '/me') {
            meCalls++;
            if (meCalls == 1) {
              return http.Response('unauthorized', 401);
            }
            expect(request.headers['cookie'], 'sid=s2');
            expect(request.headers['x-aqsi-tab'], 't2');
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'me': {'name': 'Мария', 'role': 'Кассир'},
                  'today': '2026-12-20',
                  'months': ['2026-12'],
                  'days': [],
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.url.path == '/resume') {
            resumeCalls++;
            return http.Response(
              jsonEncode({'tab': 't2'}),
              200,
              headers: {'set-cookie': 'sid=s2; Path=/'},
            );
          }
          return http.Response('not found', 404);
        });

        final service = AqsiSyncService(
          httpClient: client,
          secretStore: secrets,
        );
        await service.acceptInvite('$testOrigin/#invite=$testInviteKey');
        final payload = await service.fetchMe();

        expect(meCalls, 2);
        expect(resumeCalls, 1);
        expect(payload.me.name, 'Мария');
      },
    );

    test(
      'throws AqsiSessionExpiredException if /me remains 401/403 after single /resume retry',
      () async {
        final secrets = _MemorySecretStore();
        var meCalls = 0;
        var resumeCalls = 0;

        final client = MockClient((request) async {
          if (request.url.path == '/accept') {
            return http.Response(
              jsonEncode({'tab': 't1'}),
              200,
              headers: {'set-cookie': 'sid=s1; Path=/'},
            );
          }
          if (request.url.path == '/me') {
            meCalls++;
            return http.Response('unauthorized', meCalls == 1 ? 401 : 403);
          }
          if (request.url.path == '/resume') {
            resumeCalls++;
            return http.Response(
              jsonEncode({'tab': 't2'}),
              200,
              headers: {'set-cookie': 'sid=s2; Path=/'},
            );
          }
          return http.Response('not found', 404);
        });

        final service = AqsiSyncService(
          httpClient: client,
          secretStore: secrets,
        );
        await service.acceptInvite('$testOrigin/#invite=$testInviteKey');

        await expectLater(
          service.fetchMe(),
          throwsA(isA<AqsiSessionExpiredException>()),
        );
        expect(meCalls, 2);
        expect(resumeCalls, 1);
        expect(await service.hasSession(), isFalse);
      },
    );

    test('logout still clears secure storage if network call fails', () async {
      final secrets = _MemorySecretStore();
      final client = MockClient((request) async {
        if (request.url.path == '/accept') {
          return http.Response(
            jsonEncode({'tab': 't1'}),
            200,
            headers: {'set-cookie': 'sid=s1; Path=/'},
          );
        }
        throw const SocketException('offline');
      });

      final service = AqsiSyncService(httpClient: client, secretStore: secrets);
      await service.acceptInvite('$testOrigin/#invite=$testInviteKey');
      expect(await service.hasSession(), isTrue);

      await service.logout();
      expect(await service.hasSession(), isFalse);
      expect(secrets.values, isEmpty);
    });

    test(
      'connectAndSync persists session and handles invalid invite HTTP 410 and bad JSON',
      () async {
        final secrets = _MemorySecretStore();
        final client = MockClient((request) async {
          if (request.url.path == '/accept') {
            if (request.url.host == 'expired.example.test') {
              return http.Response('gone', 410);
            }
            return http.Response(
              jsonEncode({'tab': 'tab-connect'}),
              200,
              headers: {
                'set-cookie': 'aqsi_sid=sess-connect; Path=/; HttpOnly',
              },
            );
          }
          if (request.url.path == '/me') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'me': {'name': 'Дмитрий', 'role': 'Курьер'},
                  'today': '2026-12-20',
                  'months': ['2026-12'],
                  'days': [
                    {
                      'date': '2026-12-19',
                      'status': 'work',
                      'planned': false,
                      'base': 2000,
                      'factor100': 150,
                    },
                  ],
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('not found', 404);
        });

        final service = AqsiSyncService(
          httpClient: client,
          secretStore: secrets,
          clock: () => DateTime(2026, 12, 20),
        );

        await expectLater(
          service.connectAndSync(
            'https://expired.example.test/#invite=$testInviteKey',
            AppState.initial(),
          ),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidInviteKey,
            ),
          ),
        );

        final result = await service.connectAndSync(
          '$testOrigin/#invite=$testInviteKey',
          AppState.initial(),
          workplaceId: 'wp-1',
        );
        expect(result.state.settings.onlineSyncEnabled, isTrue);
        expect(result.state.settings.aqsiOriginUrl, testOrigin);
        expect(result.state.settings.aqsiStaffName, 'Дмитрий');
        expect(result.state.shifts.single.earningsMinor, 300000); // 2000 * 1.5
        expect(result.state.shifts.single.rateMultiplier, closeTo(1.5, 0.0001));

        expect(
          () => AqsiSyncService.parseMeJson('{broken json'),
          throwsA(
            isA<AqsiSyncException>().having(
              (e) => e.code,
              'code',
              AqsiSyncErrorCode.invalidJson,
            ),
          ),
        );
      },
    );
  });

  group('AQSI /me parsing and shift mapping', () {
    test(
      'maps worked, planned, call, off, leave, sick, missing, courier trips, factor100, and corrections',
      () {
        final service = AqsiSyncService(
          secretStore: _MemorySecretStore(),
          clock: () => DateTime(2026, 12, 20, 15, 30),
        );

        final rawMe = jsonEncode({
          'me': {'name': 'Алексей', 'role': 'Курьер', 'initials': 'АС'},
          'today': '2026-12-20',
          'at': '2026-12-20T15:00:00Z',
          'demo': true,
          'stale': true,
          'months': ['2026-12'],
          'days': [
            {
              'date': '2026-12-10',
              'status': 'work',
              'planned': false,
              'pay': 4500.5,
              'base': 3000,
              'trips': 12,
              'factor100': 150,
              'partial': false,
              'canRequest': true,
              'onDuty': ['Ольга', 'Сергей'],
            },
            {
              'date': '2026-12-11',
              'status': 'call',
              'planned': false,
              'pay': 3800,
              'partial': true,
              'onDuty': ['Дмитрий'],
            },
            {'date': '2026-12-12', 'status': 'off', 'planned': false},
            {
              'date': '2026-12-13',
              'status': 'leave',
              'planned': false,
              'pay': 1500,
            },
            {'date': '2026-12-14', 'status': 'sick', 'planned': false},
            {
              'date': '2026-12-15',
              'status': 'missing',
              'planned': false,
              'base': 3000,
            },
            {
              'date': '2026-12-25',
              'status': 'work',
              'planned': true,
              'base': 3000,
              'onDuty': ['Анна'],
            },
            {
              'date': '2026-12-26',
              'status': 'work',
              'planned': true,
              'pay': 1000,
              'base': 3000,
            },
          ],
          'corrections': [
            {
              'date': '2026-12-10',
              'state': 'approved',
              'waiting': false,
              'delta': 500,
            },
          ],
        });

        final result = service.importManualJson(
          rawMe,
          AppState.initial(),
          workplaceId: 'wp-courier',
        );
        final shifts = result.state.shifts;
        expect(shifts, hasLength(8));
        expect(result.payload.corrections, hasLength(1));
        expect(result.payload.corrections.first.delta, 500);
        expect(result.state.settings.aqsiDemoMode, isTrue);
        expect(result.state.settings.aqsiLastSyncStale, isTrue);
        expect(result.state.settings.aqsiStaffName, 'Алексей');
        expect(result.state.settings.aqsiStaffRole, 'Курьер');
        expect(result.state.settings.aqsiWorkplaceId, 'wp-courier');

        Shift byDate(String dateIso) => shifts.singleWhere(
          (s) => s.externalId == 'aqsi:$dateIso:wp-courier',
        );

        final worked = byDate('2026-12-10');
        expect(worked.origin, DataOrigin.online);
        expect(worked.kind, ShiftKind.scheduled);
        expect(worked.earningsMinor, 450050);
        expect(worked.manualEarningsMinor, 450050);
        expect(worked.customDailyRateMinor, 300000);
        expect(worked.externalTrips, 12);
        expect(worked.rateMultiplier, closeTo(1.5, 0.0001));
        expect(worked.externalPlanned, isFalse);
        expect(worked.externalPartial, isFalse);
        expect(worked.comment, contains('12'));
        expect(worked.comment, contains('Ольга, Сергей'));

        final extra = byDate('2026-12-11');
        expect(extra.kind, ShiftKind.extra);
        expect(extra.earningsMinor, 380000);
        expect(extra.externalPartial, isTrue);
        expect(extra.comment, contains('Дмитрий'));

        final dayOff = byDate('2026-12-12');
        expect(dayOff.kind, ShiftKind.dayOff);
        expect(dayOff.earningsMinor, 0);
        expect(dayOff.durationHours, 0.0);

        final leavePaid = byDate('2026-12-13');
        expect(leavePaid.kind, ShiftKind.vacation);
        expect(leavePaid.earningsMinor, 150000);

        final sick = byDate('2026-12-14');
        expect(sick.kind, ShiftKind.sickLeave);
        expect(sick.earningsMinor, 0);

        final missing = byDate('2026-12-15');
        expect(missing.kind, ShiftKind.missed);
        expect(missing.earningsMinor, 0);
        expect(missing.manualEarningsMinor, 0);

        final plannedUnpaid = byDate('2026-12-25');
        expect(plannedUnpaid.kind, ShiftKind.scheduled);
        expect(plannedUnpaid.externalPlanned, isTrue);
        expect(plannedUnpaid.earningsMinor, 0);
        expect(plannedUnpaid.manualEarningsMinor, 0);

        final plannedPaid = byDate('2026-12-26');
        expect(plannedPaid.externalPlanned, isTrue);
        expect(plannedPaid.earningsMinor, 100000);
        expect(plannedPaid.manualEarningsMinor, 100000);
      },
    );
  });

  group('Offline vs Online separation, persistence, and visibility filtering', () {
    test(
      'models preserve backward compatibility and sanitize aqsiOriginUrl',
      () {
        final legacyShift = Shift.fromJson({
          'id': 'legacy-1',
          'date': '2026-12-01T00:00:00.000',
          'kind': 'scheduled',
          'actualStart': '2026-12-01T09:00:00.000',
          'actualEnd': '2026-12-01T21:00:00.000',
          'colleagueIds': const [],
          'revenueMinor': 0,
          'earningsMinor': 300000,
          'comment': '',
          'createdAt': '2026-12-01T09:00:00.000',
          'updatedAt': '2026-12-01T09:00:00.000',
        });
        expect(legacyShift.origin, DataOrigin.offline);
        expect(legacyShift.externalId, isNull);
        expect(legacyShift.externalPlanned, isFalse);
        expect(legacyShift.externalTrips, isNull);
        expect(legacyShift.externalPartial, isFalse);

        final sanitizedSettings = AppSettings.fromJson({
          'aqsiOriginUrl': 'https://aqsi.example.test/#invite=$testInviteKey',
          'dataVisibilityMode': 'onlineOnly',
          'onlineSyncEnabled': true,
        });
        expect(sanitizedSettings.aqsiOriginUrl, testOrigin);
        expect(
          sanitizedSettings.dataVisibilityMode,
          DataVisibilityMode.onlineOnly,
        );
        expect(sanitizedSettings.onlineSyncEnabled, isTrue);

        final httpRejected = AppSettings.fromJson({
          'aqsiOriginUrl': 'http://insecure.example.test',
        });
        expect(httpRejected.aqsiOriginUrl, isNull);
      },
    );

    test(
      'merge never overwrites offline shifts and prunes stale online shifts in synced months',
      () {
        final service = AqsiSyncService(
          secretStore: _MemorySecretStore(),
          clock: () => DateTime(2026, 12, 20),
        );
        final day10 = DateTime(2026, 12, 10);
        final offlineShift = Shift(
          id: 'offline-user-shift',
          date: day10,
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 12, 10, 9),
          actualEnd: DateTime(2026, 12, 10, 21),
          colleagueIds: const [],
          revenueMinor: 1000000,
          earningsMinor: 350000,
          comment: 'Моя локальная смена',
          createdAt: day10,
          updatedAt: day10,
        );
        final staleOnlineDec = Shift(
          id: 'aqsi:2026-12-09:main',
          date: DateTime(2026, 12, 9),
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 12, 9, 9),
          actualEnd: DateTime(2026, 12, 9, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: 250000,
          comment: '',
          createdAt: DateTime(2026, 12, 9),
          updatedAt: DateTime(2026, 12, 9),
          origin: DataOrigin.online,
          externalId: 'aqsi:2026-12-09:main',
        );
        final olderMonthOnline = Shift(
          id: 'aqsi:2026-11-28:main',
          date: DateTime(2026, 11, 28),
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 11, 28, 9),
          actualEnd: DateTime(2026, 11, 28, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: 280000,
          comment: '',
          createdAt: DateTime(2026, 11, 28),
          updatedAt: DateTime(2026, 11, 28),
          origin: DataOrigin.online,
          externalId: 'aqsi:2026-11-28:main',
        );

        final initialState = AppState.initial().copyWith(
          shifts: [offlineShift, staleOnlineDec, olderMonthOnline],
        );

        final merged = service.importManualJson(
          jsonEncode({
            'me': {'name': 'Ольга', 'role': 'Кассир'},
            'today': '2026-12-20',
            'months': ['2026-12'],
            'days': [
              {
                'date': '2026-12-10',
                'status': 'work',
                'planned': false,
                'pay': 5000,
              },
            ],
          }),
          initialState,
        );

        expect(merged.removedCount, 1);
        expect(
          merged.state.shifts
              .where((s) => s.id == 'offline-user-shift')
              .single
              .comment,
          'Моя локальная смена',
        );
        expect(
          merged.state.shifts.any(
            (s) => s.externalId == 'aqsi:2026-12-09:main',
          ),
          isFalse,
        );
        expect(
          merged.state.shifts.any(
            (s) => s.externalId == 'aqsi:2026-11-28:main',
          ),
          isTrue,
        );
        expect(
          merged.state.shifts
              .singleWhere((s) => s.externalId == 'aqsi:2026-12-10:main')
              .earningsMinor,
          500000,
        );

        final disconnectedKeep = service.clearOnlineData(
          merged.state,
          removeOnlineShifts: false,
        );
        expect(
          disconnectedKeep.shifts.where((s) => s.origin == DataOrigin.online),
          hasLength(2),
        );

        final disconnectedPurge = service.clearOnlineData(
          merged.state,
          removeOnlineShifts: true,
        );
        expect(disconnectedPurge.shifts, hasLength(1));
        expect(disconnectedPurge.shifts.single.id, 'offline-user-shift');
      },
    );

    test(
      'FinanceService, ReportService, and ScheduleShareService respect DataVisibilityMode',
      () {
        const finance = FinanceService();
        const reports = ReportService(finance: finance);
        const share = ScheduleShareService(finance: finance);
        final now = DateTime(2026, 12, 20);
        final c1 = Colleague(
          id: 'col-1',
          name: 'Наталья',
          colorValue: 0xFF2F80ED,
          createdAt: now,
          updatedAt: now,
        );
        final offlineShift = Shift(
          id: 'off-1',
          date: DateTime(2026, 12, 7), // Monday
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 12, 7, 9),
          actualEnd: DateTime(2026, 12, 7, 21),
          colleagueIds: const ['col-1'],
          revenueMinor: 1000000,
          earningsMinor: 300000,
          comment: 'Local Monday',
          createdAt: now,
          updatedAt: now,
        );
        final onlineShift = Shift(
          id: 'aqsi:2026-12-08:main',
          date: DateTime(2026, 12, 8), // Tuesday
          kind: ShiftKind.extra,
          actualStart: DateTime(2026, 12, 8, 9),
          actualEnd: DateTime(2026, 12, 8, 21),
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: 450000,
          comment: 'AQSI Tuesday',
          createdAt: now,
          updatedAt: now,
          origin: DataOrigin.online,
          externalId: 'aqsi:2026-12-08:main',
        );
        final goal = FinancialGoal(
          id: 'g-1',
          title: 'Goal',
          targetMinor: 1000000,
          deadline: DateTime(2026, 12, 31),
          createdAt: DateTime(2026, 12, 1),
        );

        final base = AppState.initial().copyWith(
          colleagues: [c1],
          shifts: [offlineShift, onlineShift],
          goals: [goal],
          payment: const PaymentSettings(
            dailyRateMinor: 300000,
            revenuePercent: 0,
            advanceDay: 30,
            salaryDay: 15,
            advancePercent: 30,
          ),
        );

        final split = finance.splitByOrigin(base, month: DateTime(2026, 12, 1));
        expect(split.offlineMinor, 300000);
        expect(split.onlineMinor, 450000);
        expect(split.offlineCount, 1);
        expect(split.onlineCount, 1);

        // Combined mode
        expect(finance.visibleShifts(base), hasLength(2));
        expect(
          finance.calculateGoalProgress(goal, base, now).savedMinor,
          750000,
        );
        expect(
          finance
              .calculatePayoutStatus(state: base, now: now)
              .earnedSinceLastPayoutMinor,
          750000,
        );
        expect(
          reports.summarizeMonth(base, DateTime(2026, 12, 1)).grossMinor,
          750000,
        );

        // Offline only
        final offlineState = base.copyWith(
          settings: base.settings.copyWith(
            dataVisibilityMode: DataVisibilityMode.offlineOnly,
          ),
        );
        expect(finance.visibleShifts(offlineState), [offlineShift]);
        expect(
          finance.calculateGoalProgress(goal, offlineState, now).savedMinor,
          300000,
        );
        expect(
          finance
              .calculatePayoutStatus(state: offlineState, now: now)
              .earnedSinceLastPayoutMinor,
          300000,
        );
        expect(finance.weekdayBreakdown(offlineState, now: now).keys, [
          DateTime.monday,
        ]);
        expect(
          finance.colleagueBreakdown(offlineState, now: now),
          hasLength(1),
        );
        expect(
          reports
              .summarizeMonth(offlineState, DateTime(2026, 12, 1))
              .grossMinor,
          300000,
        );
        final offlineIcs = share.buildIcsCalendar(
          offlineState,
          DateTime(2026, 12, 1),
          isRussian: false,
        );
        expect(offlineIcs, contains('Local Monday'));
        expect(offlineIcs, isNot(contains('AQSI Tuesday')));

        // Online only
        final onlineState = base.copyWith(
          settings: base.settings.copyWith(
            dataVisibilityMode: DataVisibilityMode.onlineOnly,
          ),
        );
        expect(finance.visibleShifts(onlineState), [onlineShift]);
        expect(
          finance.calculateGoalProgress(goal, onlineState, now).savedMinor,
          450000,
        );
        expect(
          finance
              .calculatePayoutStatus(state: onlineState, now: now)
              .earnedSinceLastPayoutMinor,
          450000,
        );
        expect(finance.weekdayBreakdown(onlineState, now: now).keys, [
          DateTime.tuesday,
        ]);
        expect(finance.colleagueBreakdown(onlineState, now: now), isEmpty);
        expect(
          reports.summarizeMonth(onlineState, DateTime(2026, 12, 1)).grossMinor,
          450000,
        );
        final onlineIcs = share.buildIcsCalendar(
          onlineState,
          DateTime(2026, 12, 1),
          isRussian: false,
        );
        expect(onlineIcs, contains('AQSI Tuesday'));
        expect(onlineIcs, isNot(contains('Local Monday')));
        expect(onlineIcs, isNot(contains('Scheduled shift')));
      },
    );

    test(
      'onDuty matches colleagues by normalized name, excludes self without duplicates or manual overwrite, and blocks telemetry leaks',
      () {
        final service = AqsiSyncService(
          secretStore: _MemorySecretStore(),
          clock: () => DateTime(2026, 12, 22, 10),
        );
        final day20 = DateTime(2026, 12, 20);
        final manualMaria = Colleague(
          id: 'manual-maria',
          name: 'Мария Соколова',
          colorValue: 0xFF10B981,
          createdAt: day20,
          updatedAt: day20,
        );
        final manualKeep = Colleague(
          id: 'manual-oleg',
          name: 'Олег Ручной',
          colorValue: 0xFFF59E0B,
          createdAt: day20,
          updatedAt: day20,
        );
        final existingOnline = Shift(
          id: 'aqsi:2026-12-20:main',
          date: day20,
          kind: ShiftKind.scheduled,
          actualStart: DateTime(2026, 12, 20, 9),
          actualEnd: DateTime(2026, 12, 20, 21),
          colleagueIds: const ['manual-oleg'],
          revenueMinor: 0,
          earningsMinor: 320000,
          comment: '',
          createdAt: day20,
          updatedAt: day20,
          origin: DataOrigin.online,
          externalId: 'aqsi:2026-12-20:main',
        );
        final initial = AppState.initial().copyWith(
          colleagues: [manualMaria, manualKeep],
          shifts: [existingOnline],
        );

        final payload = AqsiSyncService.parseMeJson(
          jsonEncode({
            'me': {'name': 'Иван Петров', 'role': 'Курьер', 'initials': 'Петров И.'},
            'today': '2026-12-22',
            'months': ['2026-12'],
            'days': [
              {
                'date': '2026-12-20',
                'status': 'work',
                'planned': false,
                'pay': 4200,
                'onDuty': [
                  'Иван   Петров',
                  'Петров Иван',
                  'петров и.',
                  '  мария   СОКОЛОВА ',
                  'Анна Смирнова',
                  {'name': 'анна   смирнова'},
                  '-',
                  ' ',
                ],
              },
              {
                'date': '2026-12-21',
                'status': 'work',
                'planned': false,
                'pay': 4200,
                'onDuty': ['Анна Смирнова', 'Денис Орлов'],
              },
            ],
          }),
        );

        final res1 = service.mergePayloadIntoState(initial, payload);
        // Repeat import to assert zero duplicates.
        final res2 = service.mergePayloadIntoState(res1.state, payload);

        final names = res2.state.colleagues.map((c) => c.name).toList();
        expect(names, containsAll(['Мария Соколова', 'Олег Ручной', 'Анна Смирнова', 'Денис Орлов']));
        expect(names, hasLength(4));
        expect(names.any((n) => n.toLowerCase().contains('иван') || n.toLowerCase().contains('петров')), isFalse);

        final shift20 = res2.state.shifts.singleWhere((s) => s.externalId == 'aqsi:2026-12-20:main');
        expect(shift20.colleagueIds, contains('manual-oleg'));
        expect(shift20.colleagueIds, contains('manual-maria'));
        expect(shift20.colleagueIds.length, 3); // manual-oleg + manual-maria + Анна Смирнова

        // Telemetry protocol must never accept colleague or shift slugs.
        expect(TelemetryProtocol.validFeatureSlug('Анна Смирнова'), isFalse);
        expect(TelemetryProtocol.validFeatureSlug('onDuty'), isFalse);
        expect(
          TelemetryProtocol.payload(
            version: '0.6.10',
            id: TelemetryProtocol.newId(),
            os: 'android',
            event: 'error',
            code: 'Anna Smirnova',
          ),
          isNull,
        );
      },
    );

    test(
      'migrating legacy pre-0.6.8 backup preserves shifts, payouts, workplaces, and settings',
      () {
        final legacyJson = {
          'schemaVersion': 1,
          'settings': {
            'onboardingComplete': true,
            'language': 'russian',
            'currency': 'rub',
            'designStyle': 'swiss',
          },
          'schedule': {
            'type': 'fiveTwo',
            'start': {'hour': 9, 'minute': 0},
            'end': {'hour': 18, 'minute': 0},
          },
          'payment': {
            'dailyRateMinor': 410000,
            'advanceDay': 25,
            'salaryDay': 10,
            'advancePercent': 40,
          },
          'workplaces': [
            {
              'id': 'wp-legacy',
              'name': 'Склад №1',
              'colorValue': 0xFF2563EB,
              'schedule': {
                'type': 'fiveTwo',
                'start': {'hour': 9, 'minute': 0},
                'end': {'hour': 18, 'minute': 0},
              },
              'payment': {'dailyRateMinor': 410000},
            },
          ],
          'shifts': [
            {
              'id': 'shift-legacy-1',
              'date': '2026-11-10T00:00:00.000',
              'kind': 'scheduled',
              'actualStart': '2026-11-10T09:00:00.000',
              'actualEnd': '2026-11-10T18:00:00.000',
              'revenueMinor': 0,
              'earningsMinor': 410000,
              'workplaceId': 'wp-legacy',
            },
          ],
          'payouts': [
            {
              'id': 'pay-legacy-1',
              'date': '2026-11-25T00:00:00.000',
              'kind': 'advance',
              'amountMinor': 150000,
              'workplaceId': 'wp-legacy',
            },
          ],
        };

        final migrated = AppState.fromJson(legacyJson);
        expect(migrated.shifts, hasLength(1));
        expect(migrated.shifts.single.id, 'shift-legacy-1');
        expect(migrated.shifts.single.origin, DataOrigin.offline);
        expect(migrated.shifts.single.earningsMinor, 410000);
        expect(migrated.payouts, hasLength(1));
        expect(migrated.payouts.single.amountMinor, 150000);
        expect(migrated.workplaces, hasLength(1));
        expect(migrated.workplaces.single.name, 'Склад №1');
        expect(migrated.payment.dailyRateMinor, 410000);
        expect(migrated.settings.dataVisibilityMode, DataVisibilityMode.combined);
        expect(migrated.settings.designStyle, AppDesignStyle.swiss);
      },
    );
  });
}
