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
  String? _id;
  String _version = '';
  String _os = 'other';
  int _generation = 0;
  bool _ready = false;
  bool _choiceMade = false;
  bool _busy = false;
  bool _startupQueued = false;
  bool _draining = false;
  final _queue = <Map<String, Object>>[];
  DateTime? _lastForeground;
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
      _consentFile = File('${directory.path}${Platform.pathSeparator}hdb-telemetry-consent-v1.json');
      _endpoint = TelemetryProtocol.endpoint(_endpointParameter);
      _version = (await PackageInfo.fromPlatform()).version;
      _os = Platform.operatingSystem;
      final file = _consentFile!;
      if (await file.exists()) {
        final saved = TelemetryChoice.parse(jsonDecode(await file.readAsString()), _endpoint);
        _choiceMade = saved != null;
        _id = saved?.installId;
        if (saved == null) await file.delete();
      }
    } catch (_) {
      _id = null; // Failure is fail-closed; never invent consent.
    } finally {
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> _persist(String? id) async {
    final file = _consentFile;
    final endpoint = _endpoint;
    if (file == null || endpoint == null) throw StateError('Storage or endpoint unavailable');
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(TelemetryChoice(endpoint: endpoint.toString(), installId: id).toJson()),
        flush: true);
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
        _queue.clear();
        _active?.close(force: true);
        _startupQueued = false;
        _lastForeground = null;
        _lastError = null;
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
        _choiceMade = true;
        foreground();
      }
    } catch (_) {
      // Storage failure: remain disabled. Diagnostics must never block the application.
      _id = null;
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
      final request = await client.postUrl(endpoint.replace(path: '/v1/declines')).timeout(const Duration(seconds: 4));
      request.followRedirects = false;
      request.persistentConnection = false;
      request.headers.contentType = ContentType.json;
      request.headers.set('Accept', 'application/json');
      request.add(utf8.encode(jsonEncode(const {'project': TelemetryProtocol.project, 'allow_count': true})));
      await request.close().timeout(const Duration(seconds: 4));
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
      _lastForeground = now;
      _enqueue('startup');
    } else if (_lastForeground == null || now.difference(_lastForeground!) >= const Duration(days: 1)) {
      _lastForeground = now;
      _enqueue('heartbeat');
    }
  }

  void error(String code) {
    if (!enabled || !TelemetryProtocol.errors.contains(code)) return;
    final now = DateTime.now();
    if (_lastError != null && now.difference(_lastError!) < const Duration(hours: 1)) return;
    _lastError = now;
    _enqueue('error', code: code);
  }

  void _enqueue(String event, {String? code}) {
    final id = _id;
    if (id == null || !available || _queue.length >= 4) return;
    final body = TelemetryProtocol.payload(version: _version, id: id, os: _os, event: event, code: code);
    if (body == null) return;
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
        HttpClient? client;
        try {
          client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
          client.userAgent = 'HDB-Install-Diagnostics/1';
          _active = client;
          final request = await client.postUrl(_endpoint!).timeout(const Duration(seconds: 4));
          if (_generation != token || !enabled) { request.abort(); continue; }
          request.followRedirects = false;
          request.persistentConnection = false;
          request.headers.contentType = ContentType.json;
          request.headers.set('Accept', 'application/json');
          request.add(utf8.encode(jsonEncode(body)));
          await request.close().timeout(const Duration(seconds: 4));
          // The response body contains no required application data.
        } catch (_) {
          // No retries or sensitive logging.
        } finally {
          client?.close(force: true);
          if (identical(_active, client)) _active = null;
        }
      }
    } finally {
      _draining = false;
    }
  }
}
