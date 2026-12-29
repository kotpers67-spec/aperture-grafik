import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'aqsi_sync_service.dart';

enum LearnedImportErrorCode {
  invalidEndpoint,
  redirectBlocked,
  authRequired,
  httpError,
  invalidContentType,
  payloadTooLarge,
  invalidJson,
  noRowsFound,
  missingDateField,
  invalidDateFormat,
  duplicateDay,
  unknownStatus,
  invalidPay,
  invalidColleagues,
  duplicateTemplate,
  invalidTemplate,
  templateLimit,
  networkTimeout,
  networkError,
}

class LearnedImportException implements FormatException {
  const LearnedImportException(
    this.code,
    this.message, {
    this.statusCode,
    this.source,
    this.offset,
  });

  final LearnedImportErrorCode code;
  @override
  final String message;
  final int? statusCode;
  @override
  final dynamic source;
  @override
  final int? offset;

  @override
  String toString() => 'FormatException: $message';
}

class LearnedShiftTemplate {
  const LearnedShiftTemplate({
    required this.id,
    required this.name,
    this.endpoint = '',
    this.rowsPath = '',
    required this.dateField,
    this.statusField = '',
    this.payField = '',
    this.colleaguesField = '',
    this.payInMinor = false,
    this.workplaceId,
    this.autoSync = false,
  });

  final String id;
  final String name;
  final String endpoint;
  final String rowsPath;
  final String dateField;
  final String statusField;
  final String payField;
  final String colleaguesField;
  final bool payInMinor;
  final bool autoSync;
  final String? workplaceId;

  LearnedShiftTemplate copyWith({
    String? id,
    String? name,
    String? endpoint,
    String? rowsPath,
    String? dateField,
    String? statusField,
    String? payField,
    String? colleaguesField,
    bool? payInMinor,
    String? workplaceId,
    bool clearWorkplaceId = false,
    bool? autoSync,
  }) {
    return LearnedShiftTemplate(
      id: id ?? this.id,
      name: name ?? this.name,
      endpoint: endpoint ?? this.endpoint,
      rowsPath: rowsPath ?? this.rowsPath,
      dateField: dateField ?? this.dateField,
      statusField: statusField ?? this.statusField,
      payField: payField ?? this.payField,
      colleaguesField: colleaguesField ?? this.colleaguesField,
      payInMinor: payInMinor ?? this.payInMinor,
      workplaceId: clearWorkplaceId ? null : (workplaceId ?? this.workplaceId),
      autoSync: autoSync ?? this.autoSync,
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'endpoint': endpoint,
    'rowsPath': rowsPath,
    'dateField': dateField,
    'statusField': statusField,
    'payField': payField,
    'colleaguesField': colleaguesField,
    'payInMinor': payInMinor,
    'workplaceId': ?workplaceId,
    'autoSync': autoSync,
  };

  static LearnedShiftTemplate fromJson(Map<String, dynamic> json) {
    String read(String key) {
      final value = json[key];
      if (value is String && value.length <= 2048) return value;
      return '';
    }

    final wp = read('workplaceId');
    final result = LearnedShiftTemplate(
      id: read('id'),
      name: read('name'),
      endpoint: read('endpoint'),
      rowsPath: read('rowsPath'),
      dateField: read('dateField'),
      statusField: read('statusField'),
      payField: read('payField'),
      colleaguesField: read('colleaguesField'),
      payInMinor: json['payInMinor'] == true,
      workplaceId: wp.isEmpty ? null : wp,
      autoSync: json['autoSync'] == true,
    );
    result.validate();
    return result;
  }

  void validate() {
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(id) ||
        name.trim().isEmpty ||
        name.trim().length > 100) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidTemplate,
        'Invalid template name or id',
      );
    }
    if (dateField.trim().isEmpty) {
      throw const LearnedImportException(
        LearnedImportErrorCode.missingDateField,
        'Date field mapping is required',
      );
    }
    for (final path in [
      rowsPath,
      dateField,
      statusField,
      payField,
      colleaguesField,
    ]) {
      if (path.length > 120 || path.split('.').length > 8) {
        throw const LearnedImportException(
          LearnedImportErrorCode.invalidTemplate,
          'Invalid field path',
        );
      }
    }
    if (autoSync && endpoint.trim().isEmpty) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidTemplate,
        'Automatic sync requires a JSON endpoint',
      );
    }
    if (endpoint.trim().isNotEmpty) {
      LearnedShiftImporter.endpointUri(endpoint);
    }
  }
}

class LearnedSampleInspection {
  const LearnedSampleInspection({
    required this.template,
    required this.candidatePaths,
    required this.rowCount,
  });

  final LearnedShiftTemplate template;
  final List<String> candidatePaths;
  final int rowCount;
}

/// Data mapping is learned from field names, not from user content or credentials.
/// Samples remain in memory; saved templates contain only names/paths/endpoint.
class LearnedShiftImporter {
  static const int maxBytes = 1024 * 1024;
  static const int maxRows = 2000;
  static const Duration networkTimeout = Duration(seconds: 5);

  static Uri endpointUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 2048 ||
        trimmed.contains('?') ||
        trimmed.contains('#')) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidEndpoint,
        'Use an HTTPS JSON endpoint without query or credentials',
      );
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidEndpoint,
        'Use an HTTPS JSON endpoint without query or credentials',
      );
    }
    final schemeSplit = trimmed.indexOf('://');
    if (schemeSplit != -1) {
      final afterScheme = trimmed.substring(schemeSplit + 3);
      final slashIndex = afterScheme.indexOf('/');
      final authority = slashIndex == -1
          ? afterScheme
          : afterScheme.substring(0, slashIndex);
      if (authority.contains('@')) {
        throw const LearnedImportException(
          LearnedImportErrorCode.invalidEndpoint,
          'Endpoint must not include userinfo',
        );
      }
    }
    if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidEndpoint,
        'Endpoint contains an invalid port',
      );
    }
    return uri;
  }

  static Future<String> fetchJson(String endpoint, {http.Client? client}) async {
    final uri = endpointUri(endpoint);
    final actual =
        client ??
        IOClient(HttpClient()..connectionTimeout = networkTimeout);
    try {
      return await (() async {
        final request = http.Request('GET', uri)
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
        final response = await actual.send(request);
        if (response.statusCode == 301 ||
            response.statusCode == 302 ||
            response.statusCode == 303 ||
            response.statusCode == 307 ||
            response.statusCode == 308) {
          throw LearnedImportException(
            LearnedImportErrorCode.redirectBlocked,
            'Redirects are blocked (HTTP ${response.statusCode})',
            statusCode: response.statusCode,
          );
        }
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw LearnedImportException(
            LearnedImportErrorCode.authRequired,
            'Endpoint requires portal authorization (HTTP ${response.statusCode})',
            statusCode: response.statusCode,
          );
        }
        if (response.statusCode != 200) {
          throw LearnedImportException(
            LearnedImportErrorCode.httpError,
            'JSON endpoint refused the request (HTTP ${response.statusCode})',
            statusCode: response.statusCode,
          );
        }
        final type = response.headers['content-type'] ?? '';
        if (!type.toLowerCase().contains('json')) {
          throw const LearnedImportException(
            LearnedImportErrorCode.invalidContentType,
            'Expected bounded JSON response',
          );
        }
        if ((response.contentLength ?? 0) > maxBytes) {
          throw const LearnedImportException(
            LearnedImportErrorCode.payloadTooLarge,
            'JSON response exceeds 1 MiB limit',
          );
        }
        final bytes = <int>[];
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > maxBytes) {
            throw const LearnedImportException(
              LearnedImportErrorCode.payloadTooLarge,
              'JSON sample too large',
            );
          }
          bytes.addAll(chunk);
        }
        try {
          return utf8.decode(bytes);
        } on FormatException {
          throw const LearnedImportException(
            LearnedImportErrorCode.invalidJson,
            'Response body is not valid UTF-8 JSON',
          );
        }
      })().timeout(networkTimeout);
    } on LearnedImportException {
      rethrow;
    } on TimeoutException {
      throw const LearnedImportException(
        LearnedImportErrorCode.networkTimeout,
        'JSON endpoint timed out after 5 seconds',
      );
    } on SocketException catch (e) {
      throw LearnedImportException(
        LearnedImportErrorCode.networkError,
        'Network error: ${e.message}',
      );
    } on HandshakeException catch (e) {
      throw LearnedImportException(
        LearnedImportErrorCode.networkError,
        'TLS verification failed: ${e.message}',
      );
    } on http.ClientException catch (e) {
      throw LearnedImportException(
        LearnedImportErrorCode.networkError,
        'HTTP client error: ${e.message}',
      );
    } finally {
      if (client == null) {
        actual.close();
      }
    }
  }

  static Object? _decode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidJson,
        'JSON payload must not be empty',
      );
    }
    if (utf8.encode(trimmed).length > maxBytes) {
      throw const LearnedImportException(
        LearnedImportErrorCode.payloadTooLarge,
        'JSON too large',
      );
    }
    try {
      return jsonDecode(trimmed);
    } on FormatException catch (e) {
      throw LearnedImportException(
        LearnedImportErrorCode.invalidJson,
        e.message,
      );
    }
  }

  static Object? _at(Object? node, String path) {
    if (path.trim().isEmpty) return node;
    for (final part in path.split('.')) {
      if (node is! Map) return null;
      node = node[part];
    }
    return node;
  }

  static String? _findRows(Object? node, [String prefix = '', int depth = 0]) {
    if (depth > 4) return null;
    if (node is List && node.isNotEmpty && node.first is Map) return prefix;
    if (node is Map) {
      const preferred = [
        'days',
        'shifts',
        'records',
        'items',
        'data',
        'results',
        'schedule',
      ];
      final ordered = <String>[
        ...preferred.where(node.containsKey),
        ...node.keys.whereType<String>().where((k) => !preferred.contains(k)),
      ];
      for (final key in ordered) {
        if (key.contains('.')) continue;
        final found = _findRows(
          node[key],
          prefix.isEmpty ? key : '$prefix.$key',
          depth + 1,
        );
        if (found != null) return found;
      }
    }
    return null;
  }

  static void _collectCandidatePaths(
    Map<dynamic, dynamic> map,
    Set<String> out, [
    String prefix = '',
    int depth = 0,
  ]) {
    if (depth > 3 || out.length >= 48) return;
    for (final entry in map.entries) {
      final key = entry.key;
      if (key is! String || key.isEmpty || key.contains('.')) continue;
      final full = prefix.isEmpty ? key : '$prefix.$key';
      final value = entry.value;
      if (value is Map && value.isNotEmpty) {
        _collectCandidatePaths(value, out, full, depth + 1);
      } else {
        out.add(full);
      }
    }
  }

  static LearnedSampleInspection inspectSample(
    String raw, {
    String name = 'Service',
    String endpoint = '',
    String? templateId,
    String? workplaceId,
    bool payInMinor = false,
  }) {
    final decoded = _decode(raw);
    final path = _findRows(decoded);
    if (path == null) {
      throw const LearnedImportException(
        LearnedImportErrorCode.noRowsFound,
        'No list of shift records found',
      );
    }
    final rows = _at(decoded, path) as List;
    final candidateSet = <String>{};
    for (final item in rows.take(25)) {
      if (item is Map) {
        _collectCandidatePaths(item, candidateSet);
      }
    }
    final candidates = candidateSet.toList(growable: false);

    String choose(List<String> aliases) {
      for (final alias in aliases) {
        final target = alias.toLowerCase();
        for (final candidate in candidates) {
          final leaf = candidate.split('.').last.toLowerCase();
          if (!candidate.contains('.') && leaf == target) return candidate;
        }
        for (final candidate in candidates) {
          final leaf = candidate.split('.').last.toLowerCase();
          if (leaf == target) return candidate;
        }
      }
      return '';
    }

    final template = LearnedShiftTemplate(
      id: templateId ?? const Uuid().v4(),
      name: name.trim().isEmpty ? 'Service' : name.trim(),
      endpoint: endpoint.trim(),
      rowsPath: path,
      dateField: choose([
        'date',
        'day',
        'shiftDate',
        'workDate',
        'дата',
      ]),
      statusField: choose([
        'status',
        'kind',
        'type',
        'shiftType',
        'статус',
      ]),
      payField: choose([
        'pay',
        'earnings',
        'amount',
        'salary',
        'payout',
        'начисление',
        'оплата',
      ]),
      colleaguesField: choose([
        'onDuty',
        'colleagues',
        'coworkers',
        'staff',
        'employees',
        'коллеги',
        'сотрудники',
      ]),
      payInMinor: payInMinor,
      workplaceId: workplaceId,
    );

    return LearnedSampleInspection(
      template: template,
      candidatePaths: candidates,
      rowCount: rows.length,
    );
  }

  static LearnedShiftTemplate learn(
    String raw, {
    String name = 'Service',
    String endpoint = '',
    String? templateId,
    String? workplaceId,
    bool payInMinor = false,
  }) =>
      inspectSample(
        raw,
        name: name,
        endpoint: endpoint,
        templateId: templateId,
        workplaceId: workplaceId,
        payInMinor: payInMinor,
      ).template;

  static String _status(Object? raw) {
    final value = raw?.toString().trim().toLowerCase();
    switch (value) {
      case 'work':
      case 'worked':
      case 'worked_shift':
      case 'scheduled':
      case 'shift':
      case 'работа':
      case 'смена':
      case 'работал':
        return 'work';
      case 'call':
      case 'extra':
      case 'overtime':
      case 'подработка':
        return 'call';
      case 'off':
      case 'dayoff':
      case 'day_off':
      case 'day off':
      case 'выходной':
        return 'off';
      case 'leave':
      case 'vacation':
      case 'отпуск':
        return 'leave';
      case 'sick':
      case 'sickleave':
      case 'sick_leave':
      case 'больничный':
        return 'sick';
      case 'missing':
      case 'missed':
      case 'пропуск':
        return 'missing';
      default:
        throw const LearnedImportException(
          LearnedImportErrorCode.unknownStatus,
          'Unknown shift status; map a supported status',
        );
    }
  }

  static DateTime _date(Object? raw) {
    if (raw is! String) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidDateFormat,
        'Date field must be a string',
      );
    }
    final input = raw.trim();
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(input);
    final local = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(input);
    if (iso == null && local == null) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidDateFormat,
        'Use YYYY-MM-DD or DD.MM.YYYY dates',
      );
    }
    final year = int.parse(iso?.group(1) ?? local!.group(3)!);
    final month = int.parse(iso?.group(2) ?? local!.group(2)!);
    final day = int.parse(iso?.group(3) ?? local!.group(1)!);
    final value = DateTime(year, month, day);
    if (value.year != year || value.month != month || value.day != day) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidDateFormat,
        'Invalid date',
      );
    }
    return value;
  }

  static double? _pay(Object? raw, bool minor) {
    if (raw == null) return null;
    final number = raw is num
        ? raw.toDouble()
        : double.tryParse(raw.toString().trim().replaceAll(',', '.'));
    if (number == null ||
        !number.isFinite ||
        number < 0 ||
        number > 1000000000) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidPay,
        'Invalid payment amount',
      );
    }
    return minor ? number / 100 : number;
  }

  static List<String> _names(Object? raw) {
    if (raw == null) return const [];
    final values = raw is List
        ? raw
        : raw is String
        ? raw.split(RegExp(r'[,;]'))
        : null;
    if (values == null) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidColleagues,
        'Colleagues must be a list or comma-separated names',
      );
    }
    final result = <String>[];
    final seen = <String>{};
    for (final item in values) {
      final rawValue = item is String
          ? item
          : item is Map
          ? (item['name'] ?? item['fullName'] ?? item['displayName'])
          : null;
      if (rawValue is! String || rawValue.trim().length > 120) {
        throw const LearnedImportException(
          LearnedImportErrorCode.invalidColleagues,
          'Invalid colleague name',
        );
      }
      final trimmed = rawValue.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (trimmed.isEmpty || RegExp(r'^[-–—.?]+$').hasMatch(trimmed)) continue;
      if (seen.add(trimmed.toLowerCase())) {
        result.add(trimmed);
      }
    }
    return List<String>.unmodifiable(result);
  }

  /// A preview is all-or-nothing. Duplicate dates or invalid mappings fail before saving.
  static AqsiMePayload preview(String raw, LearnedShiftTemplate template) {
    template.validate();
    final rows = _at(_decode(raw), template.rowsPath);
    if (rows is! List || rows.isEmpty || rows.length > maxRows) {
      throw const LearnedImportException(
        LearnedImportErrorCode.noRowsFound,
        'Expected 1–2000 rows',
      );
    }
    final days = <AqsiDayEntry>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map) {
        throw const LearnedImportException(
          LearnedImportErrorCode.invalidJson,
          'Expected object records',
        );
      }
      final date = _date(_at(row, template.dateField));
      final iso =
          '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      if (!seen.add(iso)) {
        throw const LearnedImportException(
          LearnedImportErrorCode.duplicateDay,
          'More than one row per day: cannot merge safely',
        );
      }
      final status = template.statusField.trim().isEmpty
          ? 'work'
          : _status(_at(row, template.statusField));
      final pay = template.payField.trim().isEmpty
          ? null
          : _pay(_at(row, template.payField), template.payInMinor);
      final names = template.colleaguesField.trim().isEmpty
          ? <String>[]
          : _names(_at(row, template.colleaguesField));
      days.add(
        AqsiDayEntry(
          dateIso: iso,
          date: date,
          status: status,
          pay: pay,
          onDuty: names,
        ),
      );
    }
    return AqsiMePayload(
      me: const AqsiStaffProfile(name: '', role: ''),
      todayIso: '',
      days: List<AqsiDayEntry>.unmodifiable(days),
    );
  }
}

class LearnedShiftTemplateStore {
  const LearnedShiftTemplateStore({this.directory});
  final Directory? directory;

  Future<File> _file() async {
    final dir = directory ?? await getApplicationSupportDirectory();
    return File(
      '${dir.path}${Platform.pathSeparator}learned-shift-templates-v1.json',
    );
  }

  Future<List<LearnedShiftTemplate>> load() async {
    final file = await _file();
    if (!await file.exists()) return [];
    final raw = jsonDecode(await file.readAsString());
    if (raw is! List) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidTemplate,
        'Invalid saved templates',
      );
    }
    return raw
        .map(
          (v) => LearnedShiftTemplate.fromJson(
            Map<String, dynamic>.from(v as Map),
          ),
        )
        .toList();
  }

  static String _endpointKey(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return LearnedShiftImporter.endpointUri(trimmed).toString();
  }

  Future<void> _writeAll(List<LearnedShiftTemplate> items) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode(items.map((v) => v.toJson()).toList()),
      flush: true,
    );
    await tmp.rename(file.path);
  }

  Future<void> save(LearnedShiftTemplate template) async {
    template.validate();
    final items = await load();
    final normalizedName = template.name.trim().toLowerCase();
    final endpointKey = _endpointKey(template.endpoint);
    final targetWp = template.workplaceId ?? '';

    for (final existing in items) {
      if (existing.id == template.id) continue;
      final sameWp = (existing.workplaceId ?? '') == targetWp;
      if (sameWp && existing.name.trim().toLowerCase() == normalizedName) {
        throw const LearnedImportException(
          LearnedImportErrorCode.duplicateTemplate,
          'A template with this name already exists for this workplace',
        );
      }
      if (endpointKey.isNotEmpty &&
          sameWp &&
          _endpointKey(existing.endpoint) == endpointKey) {
        throw const LearnedImportException(
          LearnedImportErrorCode.duplicateTemplate,
          'A template with this endpoint already exists for this workplace',
        );
      }
    }

    final idx = items.indexWhere((v) => v.id == template.id);
    if (idx >= 0) {
      items[idx] = template;
    } else {
      if (items.length >= 20) {
        throw const LearnedImportException(
          LearnedImportErrorCode.templateLimit,
          'Template limit reached',
        );
      }
      items.add(template);
    }
    await _writeAll(items);
  }

  Future<void> setAutoSync(String id, bool enabled) async {
    final items = await load();
    final idx = items.indexWhere((v) => v.id == id);
    if (idx < 0) {
      throw const LearnedImportException(
        LearnedImportErrorCode.invalidTemplate,
        'Template not found',
      );
    }
    final updated = items[idx].copyWith(autoSync: enabled);
    updated.validate();
    items[idx] = updated;
    await _writeAll(items);
  }

  Future<void> delete(String id) async {
    final items = await load();
    final filtered = items.where((v) => v.id != id).toList();
    if (filtered.length == items.length) return;
    await _writeAll(filtered);
  }
}
