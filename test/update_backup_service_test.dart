import 'dart:io';

import 'package:aperture_grafik/domain/update_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'creates a durable JSON backup and retains only the newest copies',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'aperture_backups_',
      );
      addTearDown(() => directory.delete(recursive: true));
      const service = UpdateBackupService(maxBackups: 2);

      final first = await service.createBackup(
        documentsDirectory: directory,
        contents: '{"revision":1}',
        timestamp: DateTime.utc(2026, 10, 2, 10),
      );
      await service.createBackup(
        documentsDirectory: directory,
        contents: '{"revision":2}',
        timestamp: DateTime.utc(2026, 10, 2, 11),
      );
      final latest = await service.createBackup(
        documentsDirectory: directory,
        contents: '{"revision":3}',
        timestamp: DateTime.utc(2026, 10, 2, 12),
      );

      expect(await File(first.path).exists(), isFalse);
      expect(await latest.readAsString(), '{"revision":3}');
      final backups = await service.listBackups(documentsDirectory: directory);
      expect(backups, hasLength(2));
      expect(backups.first.path, latest.path);
    },
  );

  test('does not overwrite backups created at the same timestamp', () async {
    final directory = await Directory.systemTemp.createTemp(
      'aperture_backups_same_ts_',
    );
    addTearDown(() => directory.delete(recursive: true));
    const service = UpdateBackupService(maxBackups: 4);
    final stamp = DateTime.utc(2026, 10, 2, 12);

    final a = await service.createBackup(
      documentsDirectory: directory,
      contents: '{"revision":1}',
      timestamp: stamp,
    );
    final b = await service.createBackup(
      documentsDirectory: directory,
      contents: '{"revision":2}',
      timestamp: stamp,
    );

    expect(a.path, isNot(b.path));
    expect(await a.exists(), isTrue);
    expect(await b.exists(), isTrue);
    expect(await service.restoreBackup(a), '{"revision":1}');
    expect(await service.restoreBackup(b), '{"revision":2}');
  });

  test('rejects invalid or empty JSON on backup and restore', () async {
    final directory = await Directory.systemTemp.createTemp(
      'aperture_backups_invalid_',
    );
    addTearDown(() => directory.delete(recursive: true));
    const service = UpdateBackupService();

    await expectLater(
      service.createBackup(documentsDirectory: directory, contents: '   '),
      throwsFormatException,
    );
    await expectLater(
      service.createBackup(documentsDirectory: directory, contents: '{broken'),
      throwsFormatException,
    );

    final corrupted = File('${directory.path}${Platform.pathSeparator}bad.json');
    await corrupted.writeAsString('{broken');
    await expectLater(
      service.restoreBackup(corrupted),
      throwsFormatException,
    );
  });

  test('rejects non-positive maxBackups at runtime', () async {
    final directory = await Directory.systemTemp.createTemp(
      'aperture_backups_max_',
    );
    addTearDown(() => directory.delete(recursive: true));
    const service = UpdateBackupService(maxBackups: 0);

    await expectLater(
      service.createBackup(
        documentsDirectory: directory,
        contents: '{"revision":1}',
      ),
      throwsArgumentError,
    );
  });
}
