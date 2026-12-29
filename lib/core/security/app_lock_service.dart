import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class AppLockService {
  AppLockService({
    FlutterSecureStorage? storage,
    LocalAuthentication? localAuth,
    DateTime Function()? now,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _localAuth = localAuth ?? LocalAuthentication(),
       _now = now ?? DateTime.now;

  static final AppLockService instance = AppLockService();
  static final ValueNotifier<bool> lockState = ValueNotifier<bool>(false);

  static bool get isLocked => lockState.value;

  static void lock() {
    if (!lockState.value) {
      lockState.value = true;
    }
  }

  static void unlock() {
    if (lockState.value) {
      lockState.value = false;
    }
  }

  static void setLocked(bool locked) {
    if (lockState.value != locked) {
      lockState.value = locked;
    }
  }

  static bool _biometricAuthInProgress = false;
  static bool get isAuthenticatingBiometric => _biometricAuthInProgress;

  static const _pinRecordKey = 'aperture_grafik_pin_record_v2';
  static const _pinLockoutKey = 'aperture_grafik_pin_lockout_v1';
  static const _pinHashKey = 'aperture_grafik_pin_hash_v1';
  static const _pinSaltKey = 'aperture_grafik_pin_salt_v1';
  static const _pbkdf2Iterations = 10000;

  final FlutterSecureStorage _storage;
  final LocalAuthentication _localAuth;
  final DateTime Function() _now;
  final Random _random = Random.secure();

  Future<bool> hasPin() async {
    try {
      final v2 = await _readV2Record();
      if (v2 != null) return true;
      final salt = await _storage.read(key: _pinSaltKey);
      final hash = await _storage.read(key: _pinHashKey);
      return salt != null &&
          salt.isNotEmpty &&
          hash != null &&
          hash.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> setPin(String pin) async {
    final normalized = pin.trim();
    if (normalized.length < 4) {
      throw ArgumentError('PIN must be at least 4 characters long.');
    }
    final salt = _generateSalt();
    final hash = _hashPin(normalized, salt);
    await _writeV2Record(salt: salt, hash: hash);
    await _deleteLegacyPinKeys();
    await resetAttempts();
  }

  Future<Duration> lockoutRemaining() async {
    try {
      final record = await _readLockoutRecord();
      final lockedUntilMs = record?.lockedUntilMs;
      if (lockedUntilMs == null) return Duration.zero;
      final remainingMs = lockedUntilMs - _now().millisecondsSinceEpoch;
      if (remainingMs <= 0) return Duration.zero;
      return Duration(milliseconds: remainingMs);
    } catch (_) {
      return Duration.zero;
    }
  }

  Future<Duration> recordFailedAttempt() async {
    try {
      final record = await _readLockoutRecord();
      final nextAttempts = (record?.attempts ?? 0) + 1;
      final backoff = _backoffForAttempts(nextAttempts);
      final lockedUntilMs = backoff > Duration.zero
          ? _now().add(backoff).millisecondsSinceEpoch
          : null;
      await _storage.write(
        key: _pinLockoutKey,
        value: jsonEncode({
          'attempts': nextAttempts,
          'lockedUntilMs': ?lockedUntilMs,
        }),
      );
      return backoff;
    } catch (_) {
      return Duration.zero;
    }
  }

  Future<void> resetAttempts() async {
    try {
      await _storage.delete(key: _pinLockoutKey);
    } catch (_) {}
  }

  Future<bool> verifyPin(String pin) async {
    try {
      final normalized = pin.trim();
      if (normalized.isEmpty) return false;
      if (await lockoutRemaining() > Duration.zero) {
        return false;
      }

      var fromLegacyKeys = false;
      var record = await _readV2Record();
      if (record == null) {
        final legacySalt = await _storage.read(key: _pinSaltKey);
        final legacyHash = await _storage.read(key: _pinHashKey);
        if (legacySalt == null ||
            legacySalt.isEmpty ||
            legacyHash == null ||
            legacyHash.isEmpty) {
          return false;
        }
        fromLegacyKeys = true;
        record = (salt: legacySalt, hash: legacyHash);
      }

      final isV2Hash = record.hash.startsWith('v2:');
      final bool matched;
      if (isV2Hash) {
        final iterations = _parseV2Iterations(record.hash);
        if (iterations == null) {
          await recordFailedAttempt();
          return false;
        }
        final actual = _hashPin(
          normalized,
          record.salt,
          iterations: iterations,
        );
        matched = _constantTimeEquals(actual, record.hash);
      } else {
        final actualLegacy = _hashPinLegacy(normalized, record.salt);
        matched = _constantTimeEquals(actualLegacy, record.hash);
      }

      if (!matched) {
        await recordFailedAttempt();
        return false;
      }

      if (fromLegacyKeys || !isV2Hash) {
        await _upgradeToV2(normalized);
      }
      await resetAttempts();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearPin() async {
    try {
      await _storage.delete(key: _pinRecordKey);
      await _deleteLegacyPinKeys();
      await resetAttempts();
    } catch (_) {}
  }

  Future<bool> canUseBiometrics() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      if (!canCheck || !isSupported) return false;
      final enrolled = await _localAuth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> canAuthenticateDevice() async {
    try {
      return await _localAuth.isDeviceSupported();
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric({
    required String reason,
  }) async {
    try {
      final available = await canUseBiometrics();
      if (!available) return false;
      _biometricAuthInProgress = true;
      try {
        final ok = await _localAuth.authenticate(
          localizedReason: reason,
          options: const AuthenticationOptions(
            biometricOnly: false,
            stickyAuth: true,
            useErrorDialogs: true,
          ),
        );
        if (ok) {
          await resetAttempts();
        }
        return ok;
      } finally {
        _biometricAuthInProgress = false;
      }
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Duration _backoffForAttempts(int attempts) {
    if (attempts < 5) return Duration.zero;
    if (attempts == 5) return const Duration(seconds: 30);
    if (attempts == 6) return const Duration(seconds: 60);
    return const Duration(seconds: 300);
  }

  String _generateSalt() {
    final saltBytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return base64UrlEncode(saltBytes);
  }

  Future<({String salt, String hash})?> _readV2Record() async {
    final raw = await _storage.read(key: _pinRecordKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final salt = decoded['salt'];
      final hash = decoded['hash'];
      if (salt is! String ||
          salt.isEmpty ||
          hash is! String ||
          hash.isEmpty) {
        return null;
      }
      return (salt: salt, hash: hash);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeV2Record({
    required String salt,
    required String hash,
  }) async {
    await _storage.write(
      key: _pinRecordKey,
      value: jsonEncode({
        'v': 2,
        'salt': salt,
        'hash': hash,
      }),
    );
  }

  Future<void> _upgradeToV2(String normalizedPin) async {
    try {
      final newSalt = _generateSalt();
      final newHash = _hashPin(normalizedPin, newSalt);
      await _writeV2Record(salt: newSalt, hash: newHash);
      await _deleteLegacyPinKeys();
    } catch (_) {
      // Best-effort transparent upgrade; valid login still succeeds.
    }
  }

  Future<void> _deleteLegacyPinKeys() async {
    try {
      await _storage.delete(key: _pinHashKey);
      await _storage.delete(key: _pinSaltKey);
    } catch (_) {}
  }

  Future<({int attempts, int? lockedUntilMs})?> _readLockoutRecord() async {
    final raw = await _storage.read(key: _pinLockoutKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    final attemptsRaw = decoded['attempts'];
    final lockedUntilRaw = decoded['lockedUntilMs'];
    final attempts = attemptsRaw is num ? attemptsRaw.toInt() : 0;
    final lockedUntilMs = lockedUntilRaw is num ? lockedUntilRaw.toInt() : null;
    return (attempts: attempts < 0 ? 0 : attempts, lockedUntilMs: lockedUntilMs);
  }

  int? _parseV2Iterations(String storedHash) {
    final parts = storedHash.split(':');
    if (parts.length != 3 || parts[0] != 'v2') return null;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations < 1 || iterations > 1000000) {
      return null;
    }
    if (parts[2].isEmpty) return null;
    return iterations;
  }

  String _hashPin(
    String pin,
    String salt, {
    int iterations = _pbkdf2Iterations,
  }) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    final blockInput = <int>[...utf8.encode(salt), 0, 0, 0, 1];
    var u = hmac.convert(blockInput).bytes;
    final derived = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < derived.length; j++) {
        derived[j] ^= u[j];
      }
    }
    final hex = derived
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return 'v2:$iterations:$hex';
  }

  String _hashPinLegacy(String pin, String salt) {
    final bytes = utf8.encode('$salt:$pin');
    return sha256.convert(bytes).toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
