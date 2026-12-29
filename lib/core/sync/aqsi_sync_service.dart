import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../domain/finance_service.dart';
import '../../domain/models.dart';
import '../../domain/schedule_service.dart';

abstract interface class AqsiSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureAqsiSecretStore implements AqsiSecretStore {
  const FlutterSecureAqsiSecretStore([
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  ]) : _storage = storage;

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

enum AqsiSyncErrorCode {
  invalidInviteUrl,
  invalidInviteKey,
  invalidJson,
  notConnected,
  sessionExpired,
  networkError,
  httpError,
  invalidResponse,
}

class AqsiSyncException implements Exception {
  const AqsiSyncException(this.code, this.message, {this.statusCode});

  final AqsiSyncErrorCode code;
  final String message;
  final int? statusCode;

  @override
  String toString() =>
      'AqsiSyncException(${code.name}${statusCode != null ? ', $statusCode' : ''}): $message';
}

class AqsiSessionExpiredException extends AqsiSyncException {
  const AqsiSessionExpiredException([
    String message = 'AQSI session expired. Reconnect via invite link.',
  ]) : super(AqsiSyncErrorCode.sessionExpired, message, statusCode: 401);
}

class AqsiInviteLink {
  const AqsiInviteLink({required this.origin, required this.inviteKey});

  final String origin;
  final String inviteKey;
}

class AqsiSessionCredentials {
  const AqsiSessionCredentials({
    required this.origin,
    required this.cookies,
    required this.tabProof,
    this.inviteFingerprint,
  });

  final String origin;
  final Map<String, String> cookies;
  final String tabProof;
  final String? inviteFingerprint;

  String get cookieHeader =>
      cookies.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

  Map<String, dynamic> toJson() => {
    'origin': origin,
    'cookies': cookies,
    'tab': tabProof,
    if (inviteFingerprint != null) 'invite_fingerprint': inviteFingerprint,
  };

  static AqsiSessionCredentials? fromJson(Map<String, dynamic> json) {
    final rawOrigin = json['origin']?.toString();
    final rawTab = json['tab']?.toString().trim();
    final rawCookies = json['cookies'];
    if (rawOrigin == null || rawTab == null || rawTab.isEmpty) return null;
    if (rawCookies is! Map) return null;

    final cookies = <String, String>{};
    for (final entry in rawCookies.entries) {
      final k = entry.key?.toString().trim() ?? '';
      final v = entry.value?.toString() ?? '';
      if (k.isNotEmpty && v.isNotEmpty) {
        cookies[k] = v;
      }
    }
    if (cookies.isEmpty) return null;

    try {
      final normalizedOrigin = AqsiSyncService.normalizeOrigin(rawOrigin);
      return AqsiSessionCredentials(
        origin: normalizedOrigin,
        cookies: Map<String, String>.unmodifiable(cookies),
        tabProof: rawTab,
        inviteFingerprint: json['invite_fingerprint'] is String
            ? json['invite_fingerprint'] as String
            : null,
      );
    } on AqsiSyncException {
      return null;
    }
  }
}

class AqsiStaffProfile {
  const AqsiStaffProfile({
    required this.name,
    required this.role,
    this.initials,
  });

  final String name;
  final String role;
  final String? initials;
}

class AqsiDayEntry {
  const AqsiDayEntry({
    required this.dateIso,
    required this.date,
    required this.status,
    this.planned = false,
    this.pay,
    this.base,
    this.trips,
    this.factor100,
    this.partial = false,
    this.canRequest = false,
    this.onDuty = const [],
  });

  final String dateIso;
  final DateTime date;
  final String status;
  final bool planned;
  final double? pay;
  final double? base;
  final int? trips;
  final int? factor100;
  final bool partial;
  final bool canRequest;
  final List<String> onDuty;

  ShiftKind? toShiftKind() {
    switch (status) {
      case 'work':
        return ShiftKind.scheduled;
      case 'call':
        return ShiftKind.extra;
      case 'off':
        return ShiftKind.dayOff;
      case 'leave':
        return ShiftKind.vacation;
      case 'sick':
        return ShiftKind.sickLeave;
      case 'missing':
        return ShiftKind.missed;
      default:
        return null;
    }
  }
}

class AqsiCorrection {
  const AqsiCorrection({
    required this.dateIso,
    required this.state,
    this.waiting = false,
    this.delta,
  });

  final String dateIso;
  final String state;
  final bool waiting;
  final double? delta;
}

class AqsiMePayload {
  const AqsiMePayload({
    required this.me,
    required this.todayIso,
    this.at,
    this.demo = false,
    this.stale = false,
    this.months = const [],
    this.days = const [],
    this.corrections = const [],
  });

  final AqsiStaffProfile me;
  final String todayIso;
  final DateTime? at;
  final bool demo;
  final bool stale;
  final List<String> months;
  final List<AqsiDayEntry> days;
  final List<AqsiCorrection> corrections;
}

class AqsiSyncResult {
  const AqsiSyncResult({
    required this.state,
    required this.payload,
    required this.addedCount,
    required this.updatedCount,
    required this.removedCount,
    required this.totalOnlineCount,
  });

  final AppState state;
  final AqsiMePayload payload;
  final int addedCount;
  final int updatedCount;
  final int removedCount;
  final int totalOnlineCount;
}

class AqsiSyncService {
  AqsiSyncService({
    http.Client? httpClient,
    FlutterSecureStorage? secureStorage,
    AqsiSecretStore? secretStore,
    DateTime Function()? clock,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _httpClient = httpClient,
       _secretStore =
           secretStore ??
           FlutterSecureAqsiSecretStore(
             secureStorage ?? const FlutterSecureStorage(),
           ),
       _clock = clock ?? DateTime.now;

  static const String _sessionStorageKey = 'aperture_grafik_aqsi_session_v1';
  static final RegExp _inviteKeyRegex = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static final RegExp _dateIsoRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
  static final RegExp _monthIsoRegex = RegExp(r'^\d{4}-\d{2}$');
  static final RegExp _setCookieSplitter = RegExp(
    r"[ \t]*,[ \t]*(?=[!#$%&'*+\-.0-9A-Z^_`a-z|~]+=)",
  );

  final http.Client? _httpClient;
  final AqsiSecretStore _secretStore;
  final DateTime Function() _clock;
  final Duration requestTimeout;

  static String normalizeOrigin(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidInviteUrl,
        'AQSI portal URL must not be empty.',
      );
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        !uri.hasAuthority ||
        uri.host.trim().isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidInviteUrl,
        'AQSI portal URL must use https:// without userinfo.',
      );
    }
    final authoritySplit = trimmed.indexOf('://');
    if (authoritySplit != -1) {
      final afterScheme = trimmed.substring(authoritySplit + 3);
      final authorityEnd = afterScheme.indexOf(RegExp(r'[/?#]'));
      final rawAuthority = authorityEnd == -1
          ? afterScheme
          : afterScheme.substring(0, authorityEnd);
      if (rawAuthority.contains('@')) {
        throw const AqsiSyncException(
          AqsiSyncErrorCode.invalidInviteUrl,
          'AQSI portal URL must not contain userinfo.',
        );
      }
    }
    if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidInviteUrl,
        'AQSI portal URL contains an invalid port.',
      );
    }
    return uri.origin.replaceFirst(RegExp(r'/+$'), '');
  }

  static AqsiInviteLink parseInviteUrl(String raw) {
    final trimmed = raw.trim();
    final origin = normalizeOrigin(trimmed);
    final uri = Uri.parse(trimmed);

    final fragmentInvite = _extractParam(uri.fragment, 'invite');
    final queryInvite = _extractParam(uri.query, 'invite');
    final inviteKey = (fragmentInvite != null && fragmentInvite.isNotEmpty)
        ? fragmentInvite
        : queryInvite;

    if (inviteKey == null || inviteKey.isEmpty) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidInviteKey,
        'Invite key (#invite=...) was not found in the URL.',
      );
    }
    if (!_inviteKeyRegex.hasMatch(inviteKey)) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidInviteKey,
        'Invite key must be a 43-character base64url token.',
      );
    }

    return AqsiInviteLink(origin: origin, inviteKey: inviteKey);
  }

  static AqsiInviteLink? tryParseInviteUrl(String raw) {
    try {
      return parseInviteUrl(raw);
    } on AqsiSyncException {
      return null;
    }
  }

  /// Only a plain HTTPS origin; reject hidden credentials or arbitrary paths.
  static String? tryParsePortalOrigin(String raw) {
    try {
      final trimmed = raw.trim();
      if (trimmed.contains('?') || trimmed.contains('#')) {
        return null;
      }
      final uri = Uri.parse(trimmed);
      if ((uri.path.isNotEmpty && uri.path != '/') ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.userInfo.isNotEmpty) {
        return null;
      }
      return normalizeOrigin(trimmed);
    } catch (_) {
      return null;
    }
  }

  static String? tryParseConnectionOrigin(String raw) =>
      tryParseInviteUrl(raw)?.origin ?? tryParsePortalOrigin(raw);

  static bool looksLikeMeJson(String raw) => raw.trimLeft().startsWith('{');

  static AqsiMePayload parseMeJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'AQSI /me JSON payload must not be empty.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (e) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'Invalid AQSI JSON: ${e.message}',
      );
    }
    if (decoded is! Map) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'AQSI /me JSON root must be an object.',
      );
    }
    return parseMeMap(Map<String, dynamic>.from(decoded));
  }

  /// A browser export is a partial snapshot: never delete dates not included.
  /// Only explicit, valid, unique calendar rows may reach the merge.
  static AqsiMePayload parseBrowserImportJson(String raw) {
    if (utf8.encode(raw).length > 1024 * 1024) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'JSON exceeds 1 MiB.',
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['days'] is! List) {
        throw const FormatException('Invalid browser export');
      }
      final rows = decoded['days'] as List;
      if (rows.isEmpty || rows.length > 3660) {
        throw const FormatException('Invalid row count');
      }
      if (rows.any(
        (row) =>
            row is! Map ||
            (row['pay'] != null && _numOrNull(row['pay']) == null),
      )) {
        throw const FormatException('Invalid amount');
      }
      final payload = parseMeMap({
        ...decoded,
        'months': <String>[],
        'corrections': <dynamic>[],
      });
      final seen = <String>{};
      if (payload.days.length != rows.length ||
          payload.days.any(
            (d) =>
                d.toShiftKind() == null ||
                !seen.add(d.dateIso) ||
                (d.pay != null && (!d.pay!.isFinite || d.pay! < 0)),
          )) {
        throw const FormatException('Invalid calendar row');
      }
      return payload;
    } catch (_) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'Invalid or incomplete browser export.',
      );
    }
  }

  static AqsiMePayload parseMeMap(Map<String, dynamic> json) {
    final daysRaw = json['days'];
    if (daysRaw is! List) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'AQSI /me JSON is missing the "days" array.',
      );
    }
    final meRaw = json['me'];
    if (meRaw != null && meRaw is! Map) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidJson,
        'AQSI /me JSON field "me" must be an object.',
      );
    }

    final meMap = meRaw is Map
        ? Map<String, dynamic>.from(meRaw)
        : const <String, dynamic>{};
    final rawInitials = meMap['initials']?.toString().trim();
    final profile = AqsiStaffProfile(
      name: meMap['name']?.toString().trim() ?? '',
      role: meMap['role']?.toString().trim() ?? '',
      initials: (rawInitials != null && rawInitials.isNotEmpty)
          ? rawInitials
          : null,
    );

    final months = List<String>.unmodifiable(
      (json['months'] as List<dynamic>? ?? const <dynamic>[])
          .map((item) => item?.toString().trim() ?? '')
          .where((value) => _monthIsoRegex.hasMatch(value)),
    );

    final days = <AqsiDayEntry>[];
    for (final item in daysRaw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final dateIso = map['date']?.toString().trim() ?? '';
      final parsedDate = _parseStrictIsoDate(dateIso);
      final status = map['status']?.toString().trim().toLowerCase() ?? '';
      if (parsedDate == null || status.isEmpty) continue;

      final onDuty = List<String>.unmodifiable(
        (map['onDuty'] is List ? map['onDuty'] as List : const [])
            .map(
              (e) => e is String
                  ? e
                  : (e is Map
                        ? (e['name'] ?? e['fullName'] ?? e['displayName'])
                        : null),
            )
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty && e.length <= 120),
      );

      days.add(
        AqsiDayEntry(
          dateIso: dateIso,
          date: parsedDate,
          status: status,
          planned: map['planned'] as bool? ?? false,
          pay: _numOrNull(map['pay']),
          base: _numOrNull(map['base']),
          trips: _intOrNull(map['trips']),
          factor100: _intOrNull(map['factor100']),
          partial: map['partial'] as bool? ?? false,
          canRequest: map['canRequest'] as bool? ?? false,
          onDuty: onDuty,
        ),
      );
    }

    final corrections = <AqsiCorrection>[];
    final correctionsRaw = json['corrections'];
    if (correctionsRaw is List) {
      for (final item in correctionsRaw) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final dateIso = map['date']?.toString().trim() ?? '';
        final state = map['state']?.toString().trim() ?? '';
        if (dateIso.isEmpty && state.isEmpty) continue;
        corrections.add(
          AqsiCorrection(
            dateIso: dateIso,
            state: state,
            waiting: map['waiting'] as bool? ?? false,
            delta: _numOrNull(map['delta']),
          ),
        );
      }
    }

    return AqsiMePayload(
      me: profile,
      todayIso: json['today']?.toString().trim() ?? '',
      at: _parseFlexibleTimestamp(json['at']),
      demo: json['demo'] as bool? ?? false,
      stale: json['stale'] as bool? ?? false,
      months: months,
      days: List<AqsiDayEntry>.unmodifiable(days),
      corrections: List<AqsiCorrection>.unmodifiable(corrections),
    );
  }

  Future<bool> hasSession() async => (await loadSession()) != null;

  Future<AqsiSessionCredentials?> loadSession() async {
    final raw = await _secretStore.read(_sessionStorageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return AqsiSessionCredentials.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveSession(AqsiSessionCredentials credentials) async {
    await _secretStore.write(
      _sessionStorageKey,
      jsonEncode(credentials.toJson()),
    );
  }

  Future<void> _clearSession() async {
    await _secretStore.delete(_sessionStorageKey);
  }

  static String _fingerprint(AqsiInviteLink link) => sha256
      .convert(utf8.encode('${link.origin}\n${link.inviteKey}'))
      .toString();

  /// Reuse only the authenticated session for this exact previously accepted URL.
  /// Legacy sessions are resumed separately by an explicit user action.
  Future<AqsiSessionCredentials> acceptOrReuseInvite(
    String rawInviteUrl,
  ) async {
    final origin = tryParsePortalOrigin(rawInviteUrl);
    if (origin != null) {
      final stored = await loadSession();
      if (stored != null && stored.origin == origin) return stored;
      throw const AqsiSyncException(
        AqsiSyncErrorCode.notConnected,
        'This portal has no saved authenticated session. Connect using a new invite.',
      );
    }
    final link = parseInviteUrl(rawInviteUrl);
    final existing = await loadSession();
    if (existing != null &&
        existing.origin == link.origin &&
        existing.inviteFingerprint == _fingerprint(link)) {
      return existing;
    }
    return acceptInvite(rawInviteUrl);
  }

  /// Authenticates an explicit invite URL via `POST <origin>/accept`.
  /// Persists origin, cookies, and tab proof strictly in `FlutterSecureStorage`.
  Future<AqsiSessionCredentials> acceptInvite(String rawInviteUrl) async {
    final link = parseInviteUrl(rawInviteUrl);
    final uri = Uri.parse('${link.origin}/accept');
    final response = await _send(
      method: 'POST',
      uri: uri,
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({'key': link.inviteKey}),
    );

    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        response.statusCode == 404 ||
        response.statusCode == 409 ||
        response.statusCode == 410) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.invalidInviteKey,
        'Invite link is invalid, expired, or already used.',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.httpError,
        'Failed to accept invite (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final cookies = _extractCookies(response, const {});
    final jsonMap = _decodeJsonMap(response);
    final tabProof = jsonMap['tab']?.toString().trim() ?? '';
    if (cookies.isEmpty || tabProof.isEmpty) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidResponse,
        'AQSI /accept response did not provide both session cookies and tab proof.',
      );
    }

    final credentials = AqsiSessionCredentials(
      origin: link.origin,
      cookies: Map<String, String>.unmodifiable(cookies),
      tabProof: tabProof,
      inviteFingerprint: _fingerprint(link),
    );
    await _saveSession(credentials);
    return credentials;
  }

  /// Refreshes cookies and tab proof via `POST <origin>/resume`.
  Future<AqsiSessionCredentials> resumeSession() async {
    final current = await loadSession();
    if (current == null) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.notConnected,
        'No active AQSI session.',
      );
    }
    return _performResume(current);
  }

  Future<AqsiSessionCredentials> _performResume(
    AqsiSessionCredentials current,
  ) async {
    final uri = Uri.parse('${current.origin}/resume');
    final response = await _send(
      method: 'POST',
      uri: uri,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Cookie': current.cookieHeader,
        'X-AQSI-Tab': current.tabProof,
      },
      body: '{}',
    );

    if (response.statusCode == 401 || response.statusCode == 403) {
      await _clearSession();
      throw const AqsiSessionExpiredException();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.httpError,
        'Failed to resume AQSI session (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final updatedCookies = _extractCookies(response, current.cookies);
    final jsonMap = _decodeJsonMap(response);
    final rawTab = jsonMap['tab']?.toString().trim() ?? '';
    final updatedTab = rawTab.isNotEmpty ? rawTab : current.tabProof;
    if (updatedCookies.isEmpty || updatedTab.isEmpty) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidResponse,
        'AQSI /resume response returned invalid session credentials.',
      );
    }

    final refreshed = AqsiSessionCredentials(
      origin: current.origin,
      cookies: Map<String, String>.unmodifiable(updatedCookies),
      tabProof: updatedTab,
      inviteFingerprint: current.inviteFingerprint,
    );
    await _saveSession(refreshed);
    return refreshed;
  }

  /// Fetches `GET <origin>/me`. If `/me` returns 401, retries `/resume` once;
  /// if still 401/403 throws [AqsiSessionExpiredException].
  Future<AqsiMePayload> fetchMe() async {
    var creds = await loadSession();
    if (creds == null) {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.notConnected,
        'No active AQSI session.',
      );
    }

    var response = await _getMeWithCredentials(creds);
    if (response.statusCode == 401) {
      creds = await _performResume(creds);
      response = await _getMeWithCredentials(creds);
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      await _clearSession();
      throw const AqsiSessionExpiredException();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.httpError,
        'Failed to fetch AQSI shifts (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final bodyText = _decodeUtf8(response);
    return parseMeJson(bodyText);
  }

  Future<http.Response> _getMeWithCredentials(AqsiSessionCredentials creds) {
    return _send(
      method: 'GET',
      uri: Uri.parse('${creds.origin}/me'),
      headers: {
        'Accept': 'application/json',
        'Cookie': creds.cookieHeader,
        'X-AQSI-Tab': creds.tabProof,
      },
    );
  }

  /// Calls `POST <origin>/logout` best-effort and clears stored cookies/proof.
  Future<void> logout() async {
    final current = await loadSession();
    try {
      if (current != null) {
        await _send(
          method: 'POST',
          uri: Uri.parse('${current.origin}/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Cookie': current.cookieHeader,
            'X-AQSI-Tab': current.tabProof,
          },
          body: '{}',
        );
      }
    } catch (_) {
      // Logout must still clear local secure session credentials on network errors.
    } finally {
      await _clearSession();
    }
  }

  Future<AqsiSyncResult> connectAndSync(
    String rawInviteUrl,
    AppState currentState, {
    String? workplaceId,
  }) async {
    final creds = await acceptOrReuseInvite(rawInviteUrl);
    final payload = await fetchMe();
    return mergePayloadIntoState(
      currentState,
      payload,
      workplaceId: workplaceId,
      originUrl: creds.origin,
      enableOnlineSync: true,
    );
  }

  Future<AqsiSyncResult> syncFromSession(
    AppState currentState, {
    String? workplaceId,
  }) async {
    final creds = await loadSession();
    final targetWorkplaceId =
        workplaceId ?? currentState.settings.aqsiWorkplaceId;
    final payload = await fetchMe();
    return mergePayloadIntoState(
      currentState,
      payload,
      workplaceId: targetWorkplaceId,
      originUrl: creds?.origin ?? currentState.settings.aqsiOriginUrl,
      enableOnlineSync: true,
    );
  }

  AqsiSyncResult importManualJson(
    String rawJson,
    AppState currentState, {
    String? workplaceId,
  }) {
    final payload = parseMeJson(rawJson);
    return mergePayloadIntoState(
      currentState,
      payload,
      workplaceId: workplaceId ?? currentState.settings.aqsiWorkplaceId,
    );
  }

  /// Converts parsed AQSI `/me` days into [DataOrigin.online] shifts and merges
  /// them into [state] without ever overwriting [DataOrigin.offline] shifts.
  AqsiSyncResult mergePayloadIntoState(
    AppState state,
    AqsiMePayload payload, {
    String? workplaceId,
    String? originUrl,
    bool? enableOnlineSync,
    DateTime? syncAt,
    String? learnedSourceId,
  }) {
    final now = syncAt ?? _clock();
    final isRu = state.settings.language == AppLanguage.russian;
    const finance = FinanceService();
    const scheduleService = ScheduleService();
    final schedule = finance.scheduleForWorkplace(state, workplaceId);

    final existingOnlineByExtId = <String, Shift>{};
    for (final shift in state.shifts) {
      if (shift.origin == DataOrigin.online && shift.externalId != null) {
        existingOnlineByExtId[shift.externalId!] = shift;
      }
    }

    final colleagues = [...state.colleagues];
    String nameKey(String value) =>
        value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    String tokenSignature(String normalized) {
      final parts = normalized.split(' ').where((p) => p.isNotEmpty).toList()
        ..sort();
      return parts.length >= 2 ? parts.join(' ') : '';
    }

    final knownNames = <String, String>{};
    for (final c in colleagues) {
      knownNames.putIfAbsent(nameKey(c.name), () => c.id);
    }
    final rawSelfName = payload.me.name.trim().isNotEmpty
        ? payload.me.name
        : (learnedSourceId == null ? (state.settings.aqsiStaffName ?? '') : '');
    final selfName = nameKey(rawSelfName);
    final selfTokenSig = selfName.isNotEmpty ? tokenSignature(selfName) : '';
    final rawInitials = payload.me.initials;
    final selfInitials = rawInitials != null ? nameKey(rawInitials) : '';
    const palette = <int>[
      0xFF2F80ED,
      0xFF0EA5E9,
      0xFF10B981,
      0xFFF59E0B,
      0xFFEC4899,
      0xFF8B5CF6,
    ];
    final upsertedByExtId = <String, Shift>{};
    var addedCount = 0;
    var updatedCount = 0;

    for (final day in payload.days) {
      final kind = day.toShiftKind();
      if (kind == null) continue;

      final extId = learnedSourceId == null
          ? buildExternalId(day.dateIso, workplaceId: workplaceId)
          : 'learned:$learnedSourceId:${day.dateIso}:${workplaceId ?? 'main'}';
      final existing = existingOnlineByExtId[extId];
      if (existing != null) {
        updatedCount++;
      } else {
        addedCount++;
      }

      final payMinor = day.pay != null ? _toMinor(day.pay!) : null;
      final baseMinor = day.base != null ? _toMinor(day.base!) : null;
      final isPaid = (payMinor ?? 0) > 0;
      final int earningsMinor;
      final int manualEarningsMinor;
      if ((day.planned || day.status == 'missing') && !isPaid) {
        earningsMinor = 0;
        manualEarningsMinor = 0;
      } else if (isPaid) {
        earningsMinor = payMinor!;
        manualEarningsMinor = payMinor;
      } else if (kind.isWorking && payMinor == null && (baseMinor ?? 0) > 0) {
        final factor = (day.factor100 != null && day.factor100! > 0)
            ? day.factor100! / 100.0
            : 1.0;
        final computed = (baseMinor! * factor).round();
        earningsMinor = computed;
        manualEarningsMinor = computed;
      } else {
        earningsMinor = 0;
        manualEarningsMinor = 0;
      }

      final double? rateMultiplier =
          (day.factor100 != null && day.factor100! > 0 && day.factor100! != 100)
          ? day.factor100! / 100.0
          : null;
      final int? customDailyRateMinor = (baseMinor != null && baseMinor > 0)
          ? baseMinor
          : null;

      final DateTime actualStart;
      final DateTime actualEnd;
      if (kind.isWorking) {
        actualStart = scheduleService.startAt(schedule, day.date);
        actualEnd = scheduleService.endAt(schedule, day.date);
      } else {
        actualStart = DateTime(day.date.year, day.date.month, day.date.day);
        actualEnd = DateTime(day.date.year, day.date.month, day.date.day);
      }

      final comment = _formatDayComment(
        day,
        isRussian: isRu,
        rateMultiplier: rateMultiplier,
        isLearned: learnedSourceId != null,
      );

      final trips = (day.trips != null && day.trips! >= 0) ? day.trips : null;

      final colleagueIds = <String>{...?existing?.colleagueIds};
      if (kind.isWorking && !day.planned) {
        for (final rawName in day.onDuty) {
          final name = rawName.trim().replaceAll(RegExp(r'\s+'), ' ');
          final key = nameKey(name);
          if (key.isEmpty ||
              name.length > 120 ||
              RegExp(r'^[-–—.?]+$').hasMatch(name) ||
              key == selfName ||
              (selfTokenSig.isNotEmpty &&
                  tokenSignature(key) == selfTokenSig) ||
              (selfInitials.length >= 3 && key == selfInitials)) {
            continue;
          }
          var id = knownNames[key];
          if (id == null) {
            id = 'imported-colleague-${sha256.convert(utf8.encode(key))}';
            knownNames[key] = id;
            colleagues.add(
              Colleague(
                id: id,
                name: name,
                colorValue: palette[colleagues.length % palette.length],
                createdAt: now,
                updatedAt: now,
              ),
            );
          }
          colleagueIds.add(id);
        }
      }

      upsertedByExtId[extId] = Shift(
        id: existing?.id ?? extId,
        date: DateTime(day.date.year, day.date.month, day.date.day),
        kind: kind,
        actualStart: actualStart,
        actualEnd: actualEnd,
        colleagueIds: List<String>.unmodifiable(colleagueIds),
        revenueMinor: existing?.revenueMinor ?? 0,
        earningsMinor: earningsMinor,
        comment: comment,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        customDailyRateMinor: customDailyRateMinor,
        manualEarningsMinor: manualEarningsMinor,
        workplaceId: workplaceId,
        rateMultiplier: rateMultiplier,
        origin: DataOrigin.online,
        externalId: extId,
        externalPlanned: day.planned,
        externalTrips: trips,
        externalPartial: day.partial,
      );
    }

    final coveredMonths = payload.months.toSet();
    final mergedShifts = <Shift>[];
    var removedCount = 0;

    for (final existing in state.shifts) {
      if (existing.origin == DataOrigin.offline) {
        // Offline shifts are strictly owned by the user and never overwritten.
        mergedShifts.add(existing);
        continue;
      }

      final extId = existing.externalId;
      if (extId != null && upsertedByExtId.containsKey(extId)) {
        continue;
      }

      if (learnedSourceId == null &&
          coveredMonths.isNotEmpty &&
          (extId == null || extId.startsWith('aqsi:')) &&
          existing.workplaceId == workplaceId &&
          coveredMonths.contains(_formatMonthIso(existing.date))) {
        removedCount++;
        continue;
      }

      mergedShifts.add(existing);
    }

    mergedShifts.addAll(upsertedByExtId.values);
    mergedShifts.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final byOrigin = a.origin.index.compareTo(b.origin.index);
      if (byOrigin != 0) return byOrigin;
      final byStart = a.actualStart.compareTo(b.actualStart);
      if (byStart != 0) return byStart;
      return a.id.compareTo(b.id);
    });

    final sanitizedOrigin = originUrl == null
        ? state.settings.aqsiOriginUrl
        : _tryNormalizeOrigin(originUrl);

    final updatedSettings = state.settings.copyWith(
      onlineSyncEnabled: enableOnlineSync ?? state.settings.onlineSyncEnabled,
      aqsiOriginUrl: sanitizedOrigin,
      aqsiStaffName: payload.me.name.isNotEmpty
          ? payload.me.name
          : state.settings.aqsiStaffName,
      aqsiStaffRole: payload.me.role.isNotEmpty
          ? payload.me.role
          : state.settings.aqsiStaffRole,
      aqsiWorkplaceId: workplaceId,
      clearAqsiWorkplaceId: workplaceId == null,
      aqsiLastSyncAt: now,
      aqsiLastSyncStale: payload.stale,
      aqsiDemoMode: payload.demo,
    );

    final updatedState = state.copyWith(
      settings: learnedSourceId == null ? updatedSettings : state.settings,
      colleagues: List<Colleague>.unmodifiable(colleagues),
      shifts: List<Shift>.unmodifiable(mergedShifts),
    );

    final totalOnlineCount = mergedShifts
        .where((s) => s.origin == DataOrigin.online)
        .length;

    return AqsiSyncResult(
      state: updatedState,
      payload: payload,
      addedCount: addedCount,
      updatedCount: updatedCount,
      removedCount: removedCount,
      totalOnlineCount: totalOnlineCount,
    );
  }

  List<Shift> removeOnlineShifts(List<Shift> shifts, {String? workplaceId}) {
    return List<Shift>.unmodifiable(
      shifts.where((s) {
        if (s.origin != DataOrigin.online ||
            (s.externalId?.startsWith('learned:') ?? false)) {
          return true;
        }
        if (workplaceId != null && s.workplaceId != workplaceId) return true;
        return false;
      }),
    );
  }

  AppState clearOnlineData(
    AppState state, {
    bool removeOnlineShifts = false,
    String? workplaceId,
  }) {
    final nextShifts = removeOnlineShifts
        ? this.removeOnlineShifts(state.shifts, workplaceId: workplaceId)
        : state.shifts;
    final hasAnyOnlineRemaining = nextShifts.any(
      (s) => s.origin == DataOrigin.online,
    );
    final nextVisibility =
        (!hasAnyOnlineRemaining &&
            state.settings.dataVisibilityMode == DataVisibilityMode.onlineOnly)
        ? DataVisibilityMode.combined
        : state.settings.dataVisibilityMode;

    return state.copyWith(
      settings: state.settings.copyWith(
        onlineSyncEnabled: false,
        clearAqsiOriginUrl: true,
        clearAqsiStaffName: true,
        clearAqsiStaffRole: true,
        clearAqsiWorkplaceId: true,
        clearAqsiLastSyncAt: true,
        aqsiLastSyncStale: false,
        aqsiDemoMode: false,
        dataVisibilityMode: nextVisibility,
      ),
      shifts: nextShifts,
    );
  }

  static String buildExternalId(String dateIso, {String? workplaceId}) =>
      'aqsi:$dateIso:${workplaceId ?? 'main'}';

  Future<http.Response> _send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    final ownsClient = _httpClient == null;
    final client = _httpClient ?? _createStrictIoClient();
    try {
      final request = http.Request(method, uri)
        ..followRedirects = false
        ..headers.addAll(headers);
      if (body != null) {
        request.body = body;
      }
      final streamed = await client.send(request).timeout(requestTimeout);
      return await http.Response.fromStream(streamed).timeout(requestTimeout);
    } on TimeoutException {
      throw const AqsiSyncException(
        AqsiSyncErrorCode.networkError,
        'AQSI request timed out.',
      );
    } on SocketException catch (e) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.networkError,
        'AQSI network error: ${e.message}',
      );
    } on HandshakeException catch (e) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.networkError,
        'AQSI TLS verification failed: ${e.message}',
      );
    } on http.ClientException catch (e) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.networkError,
        'AQSI HTTP client error: ${e.message}',
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static http.Client _createStrictIoClient() {
    // Standard dart:io HttpClient enforces strict system TLS validation without
    // overriding badCertificateCallback.
    final ioClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    return IOClient(ioClient);
  }

  static Map<String, String> _extractCookies(
    http.BaseResponse response,
    Map<String, String> existing,
  ) {
    final merged = Map<String, String>.from(existing);
    final rawSetCookies = <String>[];

    final splitValues = response.headersSplitValues['set-cookie'];
    if (splitValues != null) {
      rawSetCookies.addAll(splitValues);
    } else {
      for (final entry in response.headers.entries) {
        if (entry.key.toLowerCase() == 'set-cookie') {
          rawSetCookies.addAll(entry.value.split(_setCookieSplitter));
        }
      }
    }

    for (final raw in rawSetCookies) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      String? name;
      String? value;
      int? maxAge;
      try {
        final parsed = Cookie.fromSetCookieValue(trimmed);
        name = parsed.name.trim();
        value = parsed.value;
        maxAge = parsed.maxAge;
      } catch (_) {
        final firstPart = trimmed.split(';').first;
        final eq = firstPart.indexOf('=');
        if (eq > 0) {
          name = firstPart.substring(0, eq).trim();
          value = firstPart.substring(eq + 1).trim();
        }
      }
      if (name == null || name.isEmpty || value == null) continue;
      if (value.isEmpty || maxAge == 0) {
        merged.remove(name);
      } else {
        merged[name] = value;
      }
    }
    return merged;
  }

  static Map<String, dynamic> _decodeJsonMap(http.Response response) {
    final text = _decodeUtf8(response).trim();
    if (text.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      throw const AqsiSyncException(
        AqsiSyncErrorCode.invalidResponse,
        'AQSI response JSON root must be an object.',
      );
    } on FormatException catch (e) {
      throw AqsiSyncException(
        AqsiSyncErrorCode.invalidResponse,
        'Invalid AQSI response JSON: ${e.message}',
      );
    }
  }

  static String _decodeUtf8(http.Response response) {
    try {
      return utf8.decode(response.bodyBytes);
    } on FormatException {
      return response.body;
    }
  }

  static String? _extractParam(String rawQueryLike, String key) {
    if (rawQueryLike.isEmpty) return null;
    for (final part in rawQueryLike.split('&')) {
      if (part.isEmpty) continue;
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final name = part.substring(0, eq).trim();
      if (name != key) continue;
      final value = part.substring(eq + 1).trim();
      if (value.isEmpty) return null;
      try {
        return Uri.decodeComponent(value);
      } catch (_) {
        return value;
      }
    }
    return null;
  }

  static DateTime? _parseStrictIsoDate(String raw) {
    final match = _dateIsoRegex.firstMatch(raw);
    if (match == null) return null;
    final y = int.parse(match[1]!);
    final m = int.parse(match[2]!);
    final d = int.parse(match[3]!);
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime(y, m, d);
    if (date.year != y || date.month != m || date.day != d) return null;
    return date;
  }

  static DateTime? _parseFlexibleTimestamp(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      final normalized = raw.trim().contains(' ')
          ? raw.trim().replaceFirst(' ', 'T')
          : raw.trim();
      return DateTime.tryParse(normalized)?.toLocal();
    }
    if (raw is num && raw.isFinite && raw > 0) {
      final millis = raw > 1000000000000 ? raw.round() : (raw * 1000).round();
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toLocal();
    }
    return null;
  }

  static double? _numOrNull(Object? raw) {
    if (raw is num && raw.isFinite) return raw.toDouble();
    if (raw is String) {
      final parsed = double.tryParse(raw.trim().replaceAll(',', '.'));
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return null;
  }

  static int? _intOrNull(Object? raw) {
    if (raw is num && raw.isFinite) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static int _toMinor(double major) {
    if (!major.isFinite || major <= 0) return 0;
    return (major * 100.0).round();
  }

  static String _formatMonthIso(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  static String? _tryNormalizeOrigin(String raw) {
    try {
      return normalizeOrigin(raw);
    } on AqsiSyncException {
      return null;
    }
  }

  static String _formatDayComment(
    AqsiDayEntry day, {
    required bool isRussian,
    required double? rateMultiplier,
    bool isLearned = false,
  }) {
    final parts = <String>[];
    if (day.planned) {
      parts.add(
        isLearned
            ? (isRussian ? 'План' : 'Planned')
            : (isRussian ? 'План (AQSI)' : 'Planned (AQSI)'),
      );
    }
    if (day.partial) {
      parts.add(isRussian ? 'Неполная смена' : 'Partial shift');
    }
    if (day.trips != null && day.trips! > 0) {
      parts.add(isRussian ? 'Поездок: ${day.trips}' : 'Trips: ${day.trips}');
    }
    if (rateMultiplier != null && day.factor100 != null) {
      parts.add('×${_formatFactor(day.factor100!)}');
    }
    if (day.onDuty.isNotEmpty) {
      parts.add(
        isRussian
            ? 'На смене: ${day.onDuty.join(', ')}'
            : 'On duty: ${day.onDuty.join(', ')}',
      );
    }
    return parts.join(' • ');
  }

  static String _formatFactor(int factor100) {
    if (factor100 % 100 == 0) {
      return (factor100 ~/ 100).toString();
    }
    if (factor100 % 10 == 0) {
      return (factor100 / 100.0).toStringAsFixed(1);
    }
    return (factor100 / 100.0).toStringAsFixed(2);
  }
}
