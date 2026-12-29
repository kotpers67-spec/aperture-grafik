import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'models.dart';

class LocalBackupSummary {
  const LocalBackupSummary({
    required this.file,
    required this.savedAt,
    required this.shiftCount,
    required this.payoutCount,
  });

  final File file;
  final DateTime savedAt;
  final int? shiftCount;
  final int? payoutCount;
  bool get valid => shiftCount != null && payoutCount != null;
}

/// Keeps durable local JSON snapshots before handing an app update to Android.
class UpdateBackupService {
  const UpdateBackupService({this.maxBackups = 8});

  static const String _backupPrefix = 'aperture_grafik_pre_update_';
  static int _sequence = 0;

  final int maxBackups;

  void _validateMaxBackups() {
    if (maxBackups <= 0) {
      throw ArgumentError.value(
        maxBackups,
        'maxBackups',
        'Must be greater than zero',
      );
    }
  }

  void _validateJsonContents(String contents) {
    final normalized = contents.startsWith('\uFEFF')
        ? contents.substring(1)
        : contents;
    if (normalized.trim().isEmpty) {
      throw const FormatException('Backup contents must not be empty');
    }
    final decoded = jsonDecode(normalized);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup contents must be a JSON object');
    }
  }

  Directory _backupDirectoryFor(Directory documentsDirectory) {
    return Directory(path.join(documentsDirectory.path, 'backups'));
  }

  Future<File> createBackup({
    required Directory documentsDirectory,
    required String contents,
    DateTime? timestamp,
  }) async {
    _validateMaxBackups();
    _validateJsonContents(contents);

    final backupDirectory = _backupDirectoryFor(documentsDirectory);
    await backupDirectory.create(recursive: true);

    final utcStamp = (timestamp ?? DateTime.now())
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('+', '_plus_');
    final seq = (++_sequence).toString().padLeft(4, '0');
    var destination = File(
      path.join(backupDirectory.path, '$_backupPrefix${utcStamp}_$seq.json'),
    );
    var collision = 0;
    while (await destination.exists()) {
      collision++;
      destination = File(
        path.join(
          backupDirectory.path,
          '$_backupPrefix${utcStamp}_${seq}_$collision.json',
        ),
      );
    }
    final temporary = File('${destination.path}.tmp');
    try {
      await temporary.writeAsString(contents, flush: true);
      final saved = await temporary.rename(destination.path);
      try {
        await _pruneBackups(backupDirectory);
      } on FileSystemException {
        // Backup cleanup is best-effort; the new copy is already durable.
      }
      return saved;
    } catch (_) {
      if (await temporary.exists()) {
        await temporary.delete();
      }
      rethrow;
    }
  }

  /// Lists available pre-update backups, newest first.
  Future<List<File>> listBackups({
    required Directory documentsDirectory,
  }) async {
    final backupDirectory = _backupDirectoryFor(documentsDirectory);
    if (!await backupDirectory.exists()) {
      return const [];
    }
    final backups = <File>[];
    await for (final entry in backupDirectory.list(followLinks: false)) {
      final name = path.basename(entry.path);
      if (entry is File &&
          name.endsWith('.json') &&
          name.startsWith(_backupPrefix)) {
        backups.add(entry);
      }
    }
    backups.sort(
      (a, b) => path.basename(b.path).compareTo(path.basename(a.path)),
    );
    return backups;
  }

  /// Inspect only; never replace the local database or delete an unreadable copy.
  Future<List<LocalBackupSummary>> inspectBackups({
    required Directory documentsDirectory,
  }) async {
    final files = await listBackups(documentsDirectory: documentsDirectory);
    final result = <LocalBackupSummary>[];
    for (final file in files) {
      DateTime savedAt = DateTime.fromMillisecondsSinceEpoch(0);
      int? shifts;
      int? payouts;
      try {
        savedAt = (await file.stat()).modified;
        final contents = await restoreBackup(file);
        final normalized = contents.startsWith('\uFEFF')
            ? contents.substring(1)
            : contents;
        final raw = jsonDecode(normalized) as Map<String, dynamic>;
        if (raw['shifts'] is! List || raw['payouts'] is! List) {
          throw const FormatException('Missing backup records');
        }
        final state = AppState.fromJson(raw);
        if (state.shifts.length != (raw['shifts'] as List).length ||
            state.payouts.length != (raw['payouts'] as List).length) {
          throw const FormatException('Invalid backup records');
        }
        shifts = state.shifts.length;
        payouts = state.payouts.length;
      } catch (_) {
        // Keep damaged backups visible and exportable without touching them.
      }
      result.add(
        LocalBackupSummary(
          file: file,
          savedAt: savedAt,
          shiftCount: shifts,
          payoutCount: payouts,
        ),
      );
    }
    return result;
  }

  /// Reads and validates a backup JSON file before restoring it.
  Future<String> restoreBackup(File backupFile) async {
    if (!await backupFile.exists()) {
      throw FileSystemException('Backup file not found', backupFile.path);
    }
    final contents = await backupFile.readAsString();
    _validateJsonContents(contents);
    return contents;
  }

  Future<void> _pruneBackups(Directory directory) async {
    _validateMaxBackups();
    final backups = <File>[];
    await for (final entry in directory.list(followLinks: false)) {
      final name = path.basename(entry.path);
      if (entry is File &&
          name.endsWith('.json') &&
          name.startsWith(_backupPrefix)) {
        backups.add(entry);
      }
    }
    backups.sort(
      (a, b) => path.basename(b.path).compareTo(path.basename(a.path)),
    );
    for (final file in backups.skip(maxBackups)) {
      try {
        await file.delete();
      } on FileSystemException {
        // A cleanup failure must not invalidate the backup just written.
      }
    }
  }
}
