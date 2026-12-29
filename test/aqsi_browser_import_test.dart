import 'dart:convert';
import 'package:aperture_grafik/core/sync/aqsi_sync_service.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('browser snapshot keeps dates missing from a partial export', () {
    final service = AqsiSyncService();
    final initial = service
        .importManualJson(
          jsonEncode({
            'months': ['2026-01'],
            'days': [
              {'date': '2026-01-03', 'status': 'work', 'pay': 1500},
              {'date': '2026-01-04', 'status': 'work', 'pay': 1700},
            ],
          }),
          AppState.initial(),
        )
        .state;
    final payload = AqsiSyncService.parseBrowserImportJson(
      jsonEncode({
        'months': ['2026-01'],
        'days': [
          {'date': '2026-01-03', 'status': 'work', 'pay': 1800},
        ],
      }),
    );
    expect(payload.months, isEmpty);
    final merged = service.mergePayloadIntoState(initial, payload);
    expect(merged.removedCount, 0);
    expect(merged.state.shifts.length, 2);
    expect(merged.state.shifts.first.earningsMinor, 180000);
    expect(merged.state.shifts.last.earningsMinor, 170000);
  });

  test(
    'browser import rejects invalid dates, unknown statuses, duplicates and amounts',
    () {
      final bad = [
        [],
        [
          {'date': '2026-02-31', 'status': 'work'},
        ],
        [
          {'date': '2026-01-01', 'status': 'unknown'},
        ],
        [
          {'date': '2026-01-01', 'status': 'work', 'pay': 'secret'},
        ],
        [
          {'date': '2026-01-01', 'status': 'work', 'pay': -1},
        ],
        [
          {'date': '2026-01-01', 'status': 'work'},
          {'date': '2026-01-01', 'status': 'off'},
        ],
      ];
      for (final rows in bad) {
        expect(
          () => AqsiSyncService.parseBrowserImportJson(
            jsonEncode({'days': rows}),
          ),
          throwsA(isA<AqsiSyncException>()),
        );
      }
    },
  );
}
