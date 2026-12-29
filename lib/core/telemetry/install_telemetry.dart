import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'telemetry_protocol.dart';

/// Explicitly opt-in, offline-first diagnostics. Destination is build configuration,
/// never a user-controlled server field. No financial or personal data is read.
class InstallTelemetry extends ChangeNotifier {
  InstallTelemetry._();
  static final instance = InstallTelemetry._();
  static const _endpointParameter = String.fromEnvironment(
    'HDB_TELEMETRY_ENDPOINT',
    defaultValue: 'https://hdb-telemetry.kotpers67.workers.dev/v1/events',
  );
  Uri? _endpoint;
  File? _consentFile;
  File? _featureFile;
  final _features = <String>{};
  DateTime? _heartbeatDue;
  bool _heartbeatQueued = false;
  Future<void>? _featureTail;
  String? _id;
  bool _featureConsent = false;
  String _version = '';
  String _os = 'other';
  int _generation = 0;
  bool _ready = false;
  bool _choiceMade = false;
  bool _busy = false;
  bool _startupQueued = false;
  bool _draining = false;
  final _queue = <Map<String, Object>>[];
  DateTime? _lastError;
  HttpClient? _active;

  bool get enabled => _id != null;
  bool get available => _ready && _endpoint != null && _consentFile != null;
  bool get busy => _busy;
  bool get needsChoice => available && !_choiceMade;
  String? get host => _endpoint?.host;

  Future<void> initialize() async {
    if (_ready) return;
    try {
      final directory = await getApplicationSupportDirectory();
      _consentFile = File(
        '${directory.path}${Platform.pathSeparator}hdb-telemetry-consent-v1.json',
      );
      _featureFile = File(
        "${directory.path}${Platform.pathSeparator}hdb-telemetry-features-v1.json",
      );
      _endpoint = TelemetryProtocol.endpoint(_endpointParameter);
      _version = (await PackageInfo.fromPlatform()).version;
      _os = Platform.operatingSystem;
      final file = _consentFile!;
      if (await file.exists()) {
        final saved = TelemetryChoice.parse(
          jsonDecode(await file.readAsString()),
          _endpoint,
        );
        _choiceMade = saved != null;
        _id = saved?.installId;
        _featureConsent = saved?.featureConsent == true;
        if (saved == null) await file.delete();
      }
      final featureFile = _featureFile!;
      if (await featureFile.exists()) {
        if (_id == null) {
          await featureFile.delete();
        } else {
          try {
            final stored = jsonDecode(await featureFile.readAsString());
            if (stored is Map && stored['install_id'] == _id) {
              final candidates = stored['features'];
              if (_featureConsent && candidates is List) {
                _features.addAll(
                  candidates
                      .whereType<String>()
                      .where(TelemetryProtocol.validFeatureSlug)
                      .take(32),
                );
              }
              _heartbeatDue = DateTime.tryParse(
                stored['due']?.toString() ?? '',
              );
            }
          } catch (_) {}
        }
      }
    } catch (_) {
      _id = null;
      _featureConsent = false; // Failure is fail-closed; never invent consent.
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  // Only consented, fixed UI slugs stay on device until a weekly heartbeat is accepted.
  void trackFeature(String slug) {
    if (!_featureConsent ||
        !enabled ||
        !available ||
        !TelemetryProtocol.validFeatureSlug(slug) ||
        _features.length >= 32 ||
        !_features.add(slug)) {
      return;
    }
    _saveFeatureState();
  }

  void _saveFeatureState() {
    final file = _featureFile;
    final id = _id;
    if (file == null || id == null) return;
    final generation = _generation;
    final data = jsonEncode({
      'install_id': id,
      'features': _features.toList(),
      'due': _heartbeatDue?.toIso8601String(),
    });
    _featureTail = (_featureTail ?? Future<void>.value())
        .then((_) async {
          if (_generation != generation || _id != id) return;
          await file.parent.create(recursive: true);
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(data, flush: true);
          await temp.rename(file.path);
        })
        .catchError((Object _) {});
  }

  Uri get feedbackUri => Uri.https(
    'hdb-telemetry.kotpers67.workers.dev',
    '/feedback',
    {'project': TelemetryProtocol.project, 'version': _version},
  );
  // A star vote is a separate, user-initiated action. No install ID or free text.
  Future<bool> submitReview(int rating) async {
    if (!available || rating < 1 || rating > 5 || _version.isEmpty) {
      return false;
    }
    final endpoint = _endpoint!;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      return await (() async {
        final request = await client.postUrl(
          endpoint.replace(path: '/v1/reviews'),
        );
        request.followRedirects = false;
        request.persistentConnection = false;
        request.headers.contentType = ContentType.json;
        request.add(
          utf8.encode(
            jsonEncode({
              'project': TelemetryProtocol.project,
              'version': _version,
              'rating': rating,
            }),
          ),
        );
        final response = await request.close();
        return response.statusCode == 202;
      })().timeout(const Duration(seconds: 5));
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _persist(String? id) async {
    final file = _consentFile;
    final endpoint = _endpoint;
    if (file == null || endpoint == null) {
      throw StateError('Storage or endpoint unavailable');
    }
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode(
        TelemetryChoice(
          endpoint: endpoint.toString(),
          installId: id,
          featureConsent: id != null,
        ).toJson(),
      ),
      flush: true,
    );
    await temp.rename(file.path);
  }

  Future<void> setAllowed(bool value, {bool reportDecline = false}) async {
    if (_busy || (value && !available)) return;
    final sendCount = !value && reportDecline && needsChoice;
    _busy = true;
    notifyListeners();
    try {
      if (!value) {
        // Stop new work immediately and close an in-progress request.
        _generation++;
        _id = null;
        _featureConsent = false;
        _queue.clear();
        _active?.close(force: true);
        _startupQueued = false;
        _lastError = null;
        _features.clear();
        _heartbeatDue = null;
        _heartbeatQueued = false;
        await _featureTail;
        final featureFile = _featureFile;
        if (featureFile != null) {
          try {
            if (await featureFile.exists()) await featureFile.delete();
            final temp = File("${featureFile.path}.tmp");
            if (await temp.exists()) await temp.delete();
          } catch (_) {}
        }
        try {
          await _persist(null);
          _choiceMade = true;
          if (sendCount) unawaited(_submitDecline());
        } catch (_) {
          _choiceMade = false;
          final file = _consentFile;
          if (file != null && await file.exists()) await file.delete();
        }
      } else if (_id == null) {
        final id = TelemetryProtocol.newId();
        await _persist(id);
        _generation++;
        _id = id;
        _featureConsent = true;
        _choiceMade = true;
        foreground();
      }
    } catch (_) {
      // Storage failure: remain disabled. Diagnostics must never block the application.
      _id = null;
      _featureConsent = false;
      _generation++;
      _queue.clear();
      _active?.close(force: true);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  // One optional aggregate vote, separate from diagnostics. Persist refusal first.
  // Never send an identifier, device metadata, version or financial information.
  Future<void> _submitDecline() async {
    final endpoint = _endpoint;
    if (endpoint == null) return;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      client.userAgent = 'HDB-Aggregate-Count/1';
      await (() async {
        final request = await client!.postUrl(
          endpoint.replace(path: '/v1/declines'),
        );
        request.followRedirects = false;
        request.persistentConnection = false;
        request.headers.contentType = ContentType.json;
        request.headers.set('Accept', 'application/json');
        request.add(
          utf8.encode(
            jsonEncode(const {
              'project': TelemetryProtocol.project,
              'allow_count': true,
            }),
          ),
        );
        await request.close();
      })().timeout(const Duration(seconds: 5));
    } catch (_) {
      // No queue, retries or error telemetry for a declined choice.
    } finally {
      client?.close(force: true);
    }
  }

  void foreground() {
    if (!enabled || !available) return;
    final now = DateTime.now();
    if (!_startupQueued) {
      _startupQueued = true;
      _enqueue('startup');
    }
    if (_heartbeatDue == null) {
      _heartbeatDue = now.add(const Duration(days: 7));
      _saveFeatureState();
    } else if (!_heartbeatQueued && !now.isBefore(_heartbeatDue!)) {
      _enqueue('heartbeat');
    }
  }

  void error(String code) {
    if (!enabled || !TelemetryProtocol.errors.contains(code)) return;
    final now = DateTime.now();
    if (_lastError != null &&
        now.difference(_lastError!) < const Duration(hours: 1)) {
      return;
    }
    _lastError = now;
    _enqueue('error', code: code);
  }

  void _enqueue(String event, {String? code}) {
    final id = _id;
    if (id == null || !available || _queue.length >= 4) return;
    final body = TelemetryProtocol.payload(
      version: _version,
      id: id,
      os: _os,
      event: event,
      code: code,
      features: event == 'heartbeat' && _featureConsent
          ? _features.toList()
          : null,
    );
    if (body == null) return;
    if (event == 'heartbeat') _heartbeatQueued = true;
    _queue.add(body);
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (_queue.isNotEmpty && enabled && available) {
        final token = _generation;
        final body = _queue.removeAt(0);
        final isHeartbeat = body['event'] == 'heartbeat';
        bool accepted = false;
        HttpClient? client;
        try {
          client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
          client.userAgent = 'HDB-Install-Diagnostics/1';
          _active = client;
          accepted = await (() async {
            final request = await client!.postUrl(_endpoint!);
            if (_generation != token || !enabled) {
              request.abort();
              return false;
            }
            request.followRedirects = false;
            request.persistentConnection = false;
            request.headers.contentType = ContentType.json;
            request.headers.set('Accept', 'application/json');
            request.add(utf8.encode(jsonEncode(body)));
            final response = await request.close();
            return response.statusCode == 202;
          })().timeout(const Duration(seconds: 5));
        } catch (_) {
          // No retries or sensitive logging.
        } finally {
          client?.close(force: true);
          if (identical(_active, client)) _active = null;
          if (isHeartbeat && _generation == token && enabled) {
            _heartbeatQueued = false;
            if (accepted) {
              final sent = body['features'];
              if (sent is List) _features.removeAll(sent.whereType<String>());
            }
            _heartbeatDue = DateTime.now().add(
              Duration(days: accepted ? 7 : 1),
            );
            _saveFeatureState();
          }
        }
      }
    } finally {
      _draining = false;
    }
  }
}
