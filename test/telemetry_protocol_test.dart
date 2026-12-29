import 'package:flutter_test/flutter_test.dart';
import 'package:aperture_grafik/core/telemetry/telemetry_protocol.dart';

void main() {
  const id = '550e8400-e29b-41d4-a716-446655440000';
  test('endpoint must be HTTPS, exact path and without secrets', () {
    expect(
      TelemetryProtocol.endpoint('https://example.invalid/v1/events'),
      isNotNull,
    );
    for (final url in [
      '',
      'http://example.invalid/v1/events',
      'https://a:b@example.invalid/v1/events',
      'https://example.invalid/v1/events?secret=x',
      'https://example.invalid/v1/events#x',
      'https://example.invalid/v1/events/other',
      'https://example.invalid:8000/v1/events',
    ]) {
      expect(TelemetryProtocol.endpoint(url), isNull, reason: url);
    }
  });
  test('startup includes only allowlisted fields', () {
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: id,
        os: 'android',
        event: 'startup',
      ),
      {
        'project': 'aperture-grafik',
        'version': '0.6.3',
        'install_id': id,
        'event': 'startup',
        'consent': true,
        'os': 'android',
      },
    );
  });
  test('errors must be fixed codes; invalid IDs, versions, event rejected', () {
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: id,
        os: 'android',
        event: 'error',
        code: 'CRASH',
      ),
      isNotNull,
    );
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: id,
        os: 'android',
        event: 'error',
        code: 'raw file path',
      ),
      isNull,
    );
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: id,
        os: 'android',
        event: 'error',
      ),
      isNull,
    );
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: id,
        os: 'android',
        event: 'heartbeat',
        code: 'CRASH',
      ),
      isNull,
    );
    expect(
      TelemetryProtocol.payload(
        version: '"secret"',
        id: id,
        os: 'android',
        event: 'startup',
      ),
      isNull,
    );
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: 'serial',
        os: 'android',
        event: 'startup',
      ),
      isNull,
    );
    expect(
      TelemetryProtocol.payload(
        version: '0.6.3',
        id: id,
        os: 'android',
        event: 'anything',
      ),
      isNull,
    );
  });
  test(
    'accept and decline persist only for exact endpoint; no ID in refusal',
    () {
      final dest = Uri.parse('https://example.invalid/v1/events');
      final yes = TelemetryChoice(endpoint: dest.toString(), installId: id);
      final no = TelemetryChoice(endpoint: dest.toString());
      expect(TelemetryChoice.parse(null, dest), isNull);
      expect(TelemetryChoice.parse({'consent': false}, dest), isNull);
      expect(TelemetryChoice.parse(yes.toJson(), dest)?.installId, id);
      expect(no.toJson().containsKey('install_id'), isFalse);
      expect(TelemetryChoice.parse(no.toJson(), dest)?.allowed, isFalse);
      expect(
        TelemetryChoice.parse(
          no.toJson(),
          Uri.parse('https://different.invalid/v1/events'),
        ),
        isNull,
      );
    },
  );
  test('feature slugs are fixed, deduplicated and heartbeat only', () {
    final features = [
      'design_swiss',
      'design_claymorphism',
      'design_swiss',
      'secret user text',
    ];
    expect(
      TelemetryProtocol.payload(
        version: '0.6.8',
        id: id,
        os: 'android',
        event: 'heartbeat',
        features: features,
      )?['features'],
      ['design_swiss', 'design_claymorphism'],
    );
    expect(
      TelemetryProtocol.payload(
        version: '0.6.8',
        id: id,
        os: 'android',
        event: 'startup',
        features: features,
      )?.containsKey('features'),
      isFalse,
    );
  });
  test(
    'legacy consent does not extend to new feature usage, new consent persists it',
    () {
      final dest = Uri.parse('https://example.invalid/v1/events');
      final old = TelemetryChoice.parse({
        'endpoint': dest.toString(),
        'consent': true,
        'install_id': id,
      }, dest);
      expect(old?.allowed, isTrue);
      expect(old?.featureConsent, isFalse);
      final updated = TelemetryChoice(
        endpoint: dest.toString(),
        installId: id,
        featureConsent: true,
      );
      expect(
        TelemetryChoice.parse(updated.toJson(), dest)?.featureConsent,
        isTrue,
      );
    },
  );
  test('legacy automatic profile linkage is not consent', () {
    final dest = Uri.parse('https://example.invalid/v1/events');
    expect(
      TelemetryChoice.parse({
        'endpoint': dest.toString(),
        'consent': true,
        'install_id': id,
        'profile_id': id,
      }, dest),
      isNull,
    );
  });
  test('random installation UUIDv4', () {
    final a = TelemetryProtocol.newId(), b = TelemetryProtocol.newId();
    expect(TelemetryProtocol.validId(a), isTrue);
    expect(TelemetryProtocol.validId(b), isTrue);
    expect(a, isNot(b));
  });
}
