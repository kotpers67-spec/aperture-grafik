import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tag,
    required this.version,
    required this.notes,
    required this.downloadUrl,
    this.alternateDownloadUrls = const [],
    this.sizeBytes,
    this.publishedAt,
    this.isNewer = false,
  });

  final String tag;
  final String version;
  final String notes;
  final String downloadUrl;

  /// Other public mirrors for the same APK, in fallback order.
  final List<String> alternateDownloadUrls;
  final int? sizeBytes;
  final DateTime? publishedAt;
  final bool isNewer;

  String get displaySize {
    if (sizeBytes == null || sizeBytes! <= 0) return '';
    final mb = sizeBytes! / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} МБ';
  }
}

class DownloadProgress {
  const DownloadProgress({
    required this.fraction,
    required this.receivedBytes,
    required this.totalBytes,
    this.remainingSeconds,
  });

  final double fraction;
  final int receivedBytes;
  final int totalBytes;
  final int? remainingSeconds;

  String etaString(bool isRu) {
    if (remainingSeconds == null || remainingSeconds! <= 0) return '';
    if (remainingSeconds! >= 60) {
      final mins = (remainingSeconds! / 60).ceil();
      return isRu ? '$mins мин' : '$mins min';
    }
    return isRu ? '$remainingSeconds сек' : '$remainingSeconds sec';
  }
}

enum UpdateCheckStatus { updateAvailable, upToDate, error }

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    this.release,
    this.errorMessage,
    this.statusCode,
  });

  final UpdateCheckStatus status;
  final AppReleaseInfo? release;
  final String? errorMessage;
  final int? statusCode;

  bool get isUpdateAvailable =>
      status == UpdateCheckStatus.updateAvailable && release != null;
  bool get isUpToDate => status == UpdateCheckStatus.upToDate;
  bool get hasError => status == UpdateCheckStatus.error;
}

class SemVer {
  const SemVer({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease = '',
    this.build = 0,
    this.hasBuild = false,
  });

  final int major;
  final int minor;
  final int patch;
  final String preRelease;
  final int build;
  final bool hasBuild;

  static SemVer parse(String raw) {
    final match = RegExp(
      r'^[vV]?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+(\d+))?$',
    ).firstMatch(raw.trim());
    if (match == null) {
      throw FormatException('Invalid application version: $raw');
    }
    final pre = match[4] ?? '';
    if (pre.isNotEmpty) {
      final parts = pre.split('.');
      if (parts.any((p) => p.isEmpty)) {
        throw FormatException('Invalid application version: $raw');
      }
    }
    final buildGroup = match[5];
    return SemVer(
      major: int.parse(match[1]!),
      minor: int.parse(match[2]!),
      patch: int.parse(match[3]!),
      preRelease: pre,
      build: buildGroup != null ? int.parse(buildGroup) : 0,
      hasBuild: buildGroup != null,
    );
  }

  SemVer withBuildNumber(int buildNumber) => SemVer(
    major: major,
    minor: minor,
    patch: patch,
    preRelease: preRelease,
    build: buildNumber,
    hasBuild: true,
  );

  bool isNewerThan(SemVer other, {bool compareBuild = true}) {
    if (major != other.major) return major > other.major;
    if (minor != other.minor) return minor > other.minor;
    if (patch != other.patch) return patch > other.patch;
    final preCmp = _comparePreRelease(preRelease, other.preRelease);
    if (preCmp != 0) return preCmp > 0;
    if (!compareBuild) return false;
    return build > other.build;
  }

  static int _comparePreRelease(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return 1;
    if (b.isEmpty) return -1;
    final aParts = a.split('.');
    final bParts = b.split('.');
    final minLen = aParts.length < bParts.length
        ? aParts.length
        : bParts.length;
    for (var i = 0; i < minLen; i++) {
      final ap = aParts[i];
      final bp = bParts[i];
      if (ap == bp) continue;
      final aNum = int.tryParse(ap);
      final bNum = int.tryParse(bp);
      if (aNum != null && bNum != null) {
        return aNum.compareTo(bNum);
      }
      if (aNum != null) return -1;
      if (bNum != null) return 1;
      return ap.compareTo(bp);
    }
    return aParts.length.compareTo(bParts.length);
  }

  @override
  String toString() {
    final pre = preRelease.isNotEmpty ? '-$preRelease' : '';
    final bld = build > 0 ? '+$build' : '';
    return '$major.$minor.$patch$pre$bld';
  }
}

class _ReleaseCandidate {
  const _ReleaseCandidate({
    required this.tag,
    required this.version,
    required this.notes,
    required this.downloadUrl,
    this.sizeBytes,
    this.publishedAt,
  });

  final String tag;
  final String version;
  final String notes;
  final String downloadUrl;
  final int? sizeBytes;
  final DateTime? publishedAt;
}

class UpdateService {
  const UpdateService();

  static const String githubRepo = 'kotpers67-spec/aperture-grafik';
  static const MethodChannel _updaterChannel = MethodChannel(
    'app.aperturegrafik.mobile/updater',
  );
  static const Set<String> _allowedHosts = {
    'github.com',
    'api.github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };
  static const List<int> _zipMagicBytes = [0x50, 0x4B, 0x03, 0x04];

  Future<AppReleaseInfo?> checkForUpdates({
    required String currentVersion,
    String? currentBuildNumber,
    http.Client? client,
  }) async {
    final result = await checkForUpdatesResult(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
      client: client,
    );
    return result.release;
  }

  Future<UpdateCheckResult> checkForUpdatesResult({
    required String currentVersion,
    String? currentBuildNumber,
    http.Client? client,
  }) async {
    SemVer parsedCurrent;
    try {
      parsedCurrent = SemVer.parse(currentVersion);
    } on FormatException catch (error) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        errorMessage: error.message,
      );
    }

    if (!parsedCurrent.hasBuild && currentBuildNumber != null) {
      final parsedBuild = int.tryParse(currentBuildNumber.trim());
      if (parsedBuild != null && parsedBuild >= 0) {
        parsedCurrent = parsedCurrent.withBuildNumber(parsedBuild);
      }
    }

    final httpClient = client ?? http.Client();
    try {
      final fetch = await _fetchGithubRelease(httpClient);
      var latest = fetch.candidate;
      if (latest == null ||
          !SemVer.parse(latest.version).isNewerThan(parsedCurrent)) {
        final fallback = await _fetchPublicManifest(httpClient);
        if (fallback != null &&
            (latest == null ||
                SemVer.parse(fallback.version).isNewerThan(SemVer.parse(latest.version)))) {
          latest = fallback;
        }
      }
      if (latest == null) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          errorMessage: fetch.errorMessage ?? 'Unable to fetch latest release',
          statusCode: fetch.statusCode,
        );
      }

      // Android PackageInfo.version omits '+build' unless currentBuildNumber
      // was explicitly provided; ignore remote '+build' in that case so the
      // current release tag doesn't falsely trigger an infinite self-update loop.
      final isNewer = SemVer.parse(latest.version).isNewerThan(
        parsedCurrent,
        compareBuild: parsedCurrent.hasBuild,
      );
      final releaseInfo = AppReleaseInfo(
        tag: latest.tag,
        version: latest.version,
        notes: latest.notes,
        downloadUrl: latest.downloadUrl,
        alternateDownloadUrls: _defaultMirrorUrls(
          latest.tag,
          latest.downloadUrl,
        ),
        sizeBytes: latest.sizeBytes,
        publishedAt: latest.publishedAt,
        isNewer: isNewer,
      );
      return UpdateCheckResult(
        status: isNewer
            ? UpdateCheckStatus.updateAvailable
            : UpdateCheckStatus.upToDate,
        release: releaseInfo,
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  Future<({_ReleaseCandidate? candidate, String? errorMessage, int? statusCode})>
  _fetchGithubRelease(http.Client client) async {
    try {
      final response = await client
          .get(
            Uri.parse(
              'https://api.github.com/repos/$githubRepo/releases/latest',
            ),
            headers: {
              'Accept': 'application/vnd.github.v3+json',
              'User-Agent': 'ApertureGrafik-Updater',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        return (
          candidate: null,
          errorMessage: 'HTTP ${response.statusCode}',
          statusCode: response.statusCode,
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return (
          candidate: null,
          errorMessage: 'Invalid release JSON payload',
          statusCode: response.statusCode,
        );
      }
      final parsed = _parseGithubRelease(decoded);
      if (parsed == null) {
        return (
          candidate: null,
          errorMessage: 'Missing tag_name in release payload',
          statusCode: response.statusCode,
        );
      }
      return (candidate: parsed, errorMessage: null, statusCode: 200);
    } catch (error) {
      return (candidate: null, errorMessage: '$error', statusCode: null);
    }
  }

  // Independent public CDN path, used if API is unavailable or stale.
  // Never accept an arbitrary URL or a manifest for an unrelated repository.
  Future<_ReleaseCandidate?> _fetchPublicManifest(http.Client client) async {
    try {
      final response = await client
          .get(
            Uri.parse(
              'https://raw.githubusercontent.com/$githubRepo/main/version.json',
            ),
            headers: const {'Cache-Control': 'no-cache'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final tag = data['version'] as String;
      final version = SemVer.parse(tag);
      if (version.preRelease.isNotEmpty ||
          version.build != 0 ||
          tag != 'v$version') {
        return null;
      }
      final expected =
          'https://github.com/$githubRepo/releases/download/$tag/aperture-grafik.apk';
      if (data['apkDownloadUrl'] != expected) return null;
      // Do not announce a release that has not been published yet.
      final req = http.Request('HEAD', Uri.parse(expected))
        ..followRedirects = false;
      final asset = await client.send(req).timeout(const Duration(seconds: 8));
      await _drainQuietly(asset.stream);
      if (asset.statusCode != 200 &&
          asset.statusCode != 302 &&
          asset.statusCode != 301 &&
          asset.statusCode != 307 &&
          asset.statusCode != 308) {
        return null;
      }
      if (asset.statusCode != 200) {
        final location = asset.headers['location'];
        if (location == null) return null;
        final redirected = Uri.parse(expected).resolve(location);
        _validateDownloadUri(redirected);
        if (redirected.host != 'release-assets.githubusercontent.com' &&
            redirected.host != 'objects.githubusercontent.com') {
          return null;
        }
      }
      return _ReleaseCandidate(
        tag: tag,
        version: version.toString(),
        notes: data['changelog'] is String ? data['changelog'] as String : '',
        downloadUrl: expected,
      );
    } catch (_) {
      return null;
    }
  }

  List<String> _defaultMirrorUrls(String tag, String primaryUrl) => [
    'https://github.com/$githubRepo/releases/download/$tag/aperture-grafik.apk',
    'https://github.com/$githubRepo/releases/download/$tag/aperture-grafik-release.apk',
  ].where((url) => url != primaryUrl).toList();

  _ReleaseCandidate? _parseGithubRelease(Map<String, dynamic> json) {
    final tagName = json['tag_name'] as String? ?? '';
    if (tagName.isEmpty) return null;

    final body = json['body'] as String? ?? '';
    final publishedAtStr = json['published_at'] as String?;
    final publishedAt = publishedAtStr != null
        ? DateTime.tryParse(publishedAtStr)
        : null;

    final assets = json['assets'] as List<dynamic>? ?? <dynamic>[];
    String? apkUrl;
    int? apkSize;

    for (final asset in assets) {
      if (asset is Map<String, dynamic>) {
        final name = (asset['name'] as String? ?? '').toLowerCase();
        if (name == 'aperture-grafik.apk' || name == 'aperture-grafik-release.apk') {
          apkUrl = asset['browser_download_url'] as String?;
          apkSize = (asset['size'] as num?)?.toInt();
          break;
        }
      }
    }

    if (apkUrl == null || apkUrl.isEmpty) return null;
    final expectedBase = 'https://github.com/$githubRepo/releases/download/$tagName/';
    if (apkUrl != '${expectedBase}aperture-grafik.apk' &&
        apkUrl != '${expectedBase}aperture-grafik-release.apk') {
      return null;
    }

    final remoteSemver = SemVer.parse(tagName);
    return _ReleaseCandidate(
      tag: tagName,
      version: remoteSemver.toString(),
      notes: body,
      downloadUrl: apkUrl,
      sizeBytes: apkSize,
      publishedAt: publishedAt,
    );
  }

  Stream<DownloadProgress> downloadApk({
    required String downloadUrl,
    required String targetPath,
    http.Client? client,
    String? expectedSha256,
    Duration requestTimeout = const Duration(seconds: 15),
    Duration chunkTimeout = const Duration(seconds: 30),
  }) async* {
    final httpClient = client ?? http.Client();
    var finalReceivedBytes = 0;
    var finalTotalBytes = 0;
    try {
      var currentUrl = Uri.parse(downloadUrl);
      _validateDownloadUri(currentUrl);
      http.StreamedResponse? streamedResponse;
      var redirectCount = 0;

      while (redirectCount <= 6) {
        final request = http.Request('GET', currentUrl);
        request.followRedirects = false;
        request.headers['User-Agent'] = 'ApertureGrafik-Updater';
        final response = await httpClient.send(request).timeout(requestTimeout);

        if (response.statusCode >= 300 && response.statusCode < 400) {
          final location = response.headers['location'];
          await _drainQuietly(response.stream);
          if (location != null && location.isNotEmpty) {
            currentUrl = currentUrl.resolve(location);
            _validateDownloadUri(currentUrl);
            redirectCount++;
            continue;
          }
          throw HttpException(
            'Redirect missing Location header: HTTP ${response.statusCode}',
          );
        }

        if (response.statusCode < 200 || response.statusCode >= 300) {
          await _drainQuietly(response.stream);
          throw HttpException(
            'Failed to download update: HTTP ${response.statusCode}',
          );
        }

        final contentType = (response.headers['content-type'] ?? '')
            .toLowerCase();
        if (contentType.contains('text/html') ||
            contentType.contains('text/plain') ||
            contentType.contains('application/json')) {
          await _drainQuietly(response.stream);
          throw HttpException(
            'Unexpected content type for APK download: $contentType',
          );
        }

        streamedResponse = response;
        break;
      }

      if (streamedResponse == null) {
        throw const HttpException(
          'Too many redirects while downloading update',
        );
      }

      final totalBytes = streamedResponse.contentLength ?? 0;
      var receivedBytes = 0;
      finalTotalBytes = totalBytes;
      final startTime = DateTime.now();

      final targetFile = File(targetPath);
      final tempFile = File('$targetPath.tmp');
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      await tempFile.create(recursive: true);

      final headerBytes = <int>[];
      final hasher = expectedSha256 != null ? _Sha256Accumulator() : null;
      final sink = tempFile.openWrite();
      var completed = false;
      try {
        await for (final chunk in streamedResponse.stream.timeout(
          chunkTimeout,
        )) {
          if (headerBytes.length < _zipMagicBytes.length) {
            final needed = _zipMagicBytes.length - headerBytes.length;
            headerBytes.addAll(
              chunk.length <= needed ? chunk : chunk.sublist(0, needed),
            );
          }
          hasher?.add(chunk);
          sink.add(chunk);
          receivedBytes += chunk.length;

          final fraction = totalBytes > 0
              ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
              : -1.0;
          final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
          int? remainingSec;
          if (elapsedMs > 400 && fraction > 0.02 && fraction < 1.0) {
            final totalEstimatedMs = elapsedMs / fraction;
            remainingSec = ((totalEstimatedMs - elapsedMs) / 1000).round();
          }

          yield DownloadProgress(
            fraction: fraction,
            receivedBytes: receivedBytes,
            totalBytes: totalBytes,
            remainingSeconds: remainingSec,
          );
        }
        await sink.flush();
        completed = true;
      } finally {
        await sink.close();
        if (!completed) {
          await _deleteQuietly(tempFile);
        }
      }

      finalReceivedBytes = receivedBytes;
      if (receivedBytes == 0) {
        await _deleteQuietly(tempFile);
        throw const HttpException('Update download was empty');
      }
      if (totalBytes > 0 && receivedBytes != totalBytes) {
        await _deleteQuietly(tempFile);
        throw HttpException(
          'Incomplete update download: received $receivedBytes of $totalBytes bytes',
        );
      }
      if (!_hasZipMagicHeader(headerBytes)) {
        await _deleteQuietly(tempFile);
        throw const HttpException('Downloaded file is not a valid APK archive');
      }
      if (hasher != null) {
        final actualHex = hasher.digestHex();
        final expectedHex = expectedSha256!.trim().toLowerCase();
        if (actualHex != expectedHex) {
          await _deleteQuietly(tempFile);
          throw HttpException(
            'APK checksum mismatch: expected $expectedHex, got $actualHex',
          );
        }
      }

      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await tempFile.rename(targetPath);
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }

    yield DownloadProgress(
      fraction: 1.0,
      receivedBytes: finalReceivedBytes,
      totalBytes: finalTotalBytes > 0 ? finalTotalBytes : finalReceivedBytes,
      remainingSeconds: 0,
    );
  }

  bool _hasZipMagicHeader(List<int> header) {
    if (header.length < _zipMagicBytes.length) return false;
    for (var i = 0; i < _zipMagicBytes.length; i++) {
      if (header[i] != _zipMagicBytes[i]) return false;
    }
    return true;
  }

  Future<void> _drainQuietly(Stream<List<int>> stream) async {
    try {
      await stream.drain<void>();
    } catch (_) {
      // Ignore errors while discarding redirect/error bodies.
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException {
      // Preserve the primary error.
    }
  }

  void _validateDownloadUri(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const HttpException(
        'Update downloads and redirects must use HTTPS',
      );
    }
    final host = uri.host.toLowerCase();
    final isAllowed =
        _allowedHosts.contains(host) ||
        (host.endsWith('.githubusercontent.com') &&
            host.length > '.githubusercontent.com'.length);
    if (!isAllowed) {
      throw HttpException('Untrusted update host: $host');
    }
  }

  Future<String> getLocalApkPath() async {
    if (Platform.isAndroid) {
      try {
        final extDirs = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        if (extDirs != null && extDirs.isNotEmpty) {
          final dir = extDirs.first;
          if (!await dir.exists()) {
            await dir.create(recursive: true);
          }
          return '${dir.path}/update_aperture_grafik.apk';
        }
      } catch (_) {}
      try {
        final extStorage = await getExternalStorageDirectory();
        if (extStorage != null) {
          if (!await extStorage.exists()) {
            await extStorage.create(recursive: true);
          }
          return '${extStorage.path}/update_aperture_grafik.apk';
        }
      } catch (_) {}
    }
    try {
      final supportDir = await getApplicationSupportDirectory();
      if (!await supportDir.exists()) {
        await supportDir.create(recursive: true);
      }
      return '${supportDir.path}/update_aperture_grafik.apk';
    } catch (_) {
      final tempDir = await getTemporaryDirectory();
      return '${tempDir.path}/update_aperture_grafik.apk';
    }
  }

  Future<void> cleanupDownloadedApk({String? path}) async {
    final targets = <String>{
      if (path != null && path.trim().isNotEmpty) path.trim(),
    };
    if (targets.isEmpty) {
      try {
        targets.add(await getLocalApkPath());
      } catch (_) {}
      if (Platform.isAndroid) {
        try {
          final extDirs = await getExternalStorageDirectories(
            type: StorageDirectory.downloads,
          );
          if (extDirs != null) {
            for (final dir in extDirs) {
              targets.add('${dir.path}/update_aperture_grafik.apk');
            }
          }
        } catch (_) {}
        try {
          final extStorage = await getExternalStorageDirectory();
          if (extStorage != null) {
            targets.add('${extStorage.path}/update_aperture_grafik.apk');
          }
        } catch (_) {}
      }
      try {
        final supportDir = await getApplicationSupportDirectory();
        targets.add('${supportDir.path}/update_aperture_grafik.apk');
      } catch (_) {}
    }
    for (final candidate in targets) {
      await _deleteQuietly(File(candidate));
      await _deleteQuietly(File('$candidate.tmp'));
    }
  }

  Future<bool> openUnknownAppSourcesSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final opened = await _updaterChannel.invokeMethod<bool>(
        'openUnknownAppSourcesSettings',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<OpenResult> installApk(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return OpenResult(
        type: ResultType.fileNotFound,
        message: 'APK file not found on disk',
      );
    }
    if (Platform.isAndroid) {
      try {
        final canInstall = await _updaterChannel.invokeMethod<bool>(
          'canRequestPackageInstalls',
        );
        if (canInstall == false) {
          return OpenResult(
            type: ResultType.permissionDenied,
            message: 'Install unknown apps permission is not granted',
          );
        }
      } catch (_) {
        // Channel may not be registered; fall through to OpenFilex.
      }
    }
    return OpenFilex.open(
      filePath,
      type: 'application/vnd.android.package-archive',
    );
  }
}

/// Minimal FIPS 180-4 SHA-256 accumulator to avoid extra direct dependencies.
class _Sha256Accumulator {
  static const List<int> _k = [
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  int _h0 = 0x6a09e667;
  int _h1 = 0xbb67ae85;
  int _h2 = 0x3c6ef372;
  int _h3 = 0xa54ff53a;
  int _h4 = 0x510e527f;
  int _h5 = 0x9b05688c;
  int _h6 = 0x1f83d9ab;
  int _h7 = 0x5be0cd19;

  final Uint8List _buffer = Uint8List(64);
  final Uint32List _w = Uint32List(64);
  int _bufferLength = 0;
  int _totalLength = 0;

  void add(List<int> data) {
    var offset = 0;
    _totalLength += data.length;
    while (offset < data.length) {
      final remaining = 64 - _bufferLength;
      final copyCount = (data.length - offset) < remaining
          ? (data.length - offset)
          : remaining;
      _buffer.setRange(_bufferLength, _bufferLength + copyCount, data, offset);
      _bufferLength += copyCount;
      offset += copyCount;
      if (_bufferLength == 64) {
        _processBlock(_buffer);
        _bufferLength = 0;
      }
    }
  }

  String digestHex() {
    final bitLength = _totalLength * 8;
    _buffer[_bufferLength++] = 0x80;
    if (_bufferLength > 56) {
      for (var i = _bufferLength; i < 64; i++) {
        _buffer[i] = 0;
      }
      _processBlock(_buffer);
      _bufferLength = 0;
    }
    for (var i = _bufferLength; i < 56; i++) {
      _buffer[i] = 0;
    }
    final high = (bitLength ~/ 0x100000000) & 0xffffffff;
    final low = bitLength & 0xffffffff;
    _buffer[56] = (high >>> 24) & 0xff;
    _buffer[57] = (high >>> 16) & 0xff;
    _buffer[58] = (high >>> 8) & 0xff;
    _buffer[59] = high & 0xff;
    _buffer[60] = (low >>> 24) & 0xff;
    _buffer[61] = (low >>> 16) & 0xff;
    _buffer[62] = (low >>> 8) & 0xff;
    _buffer[63] = low & 0xff;
    _processBlock(_buffer);

    final words = [_h0, _h1, _h2, _h3, _h4, _h5, _h6, _h7];
    return words.map((w) => w.toRadixString(16).padLeft(8, '0')).join();
  }

  void _processBlock(Uint8List block) {
    for (var i = 0; i < 16; i++) {
      final j = i * 4;
      _w[i] =
          ((block[j] << 24) |
              (block[j + 1] << 16) |
              (block[j + 2] << 8) |
              block[j + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final w15 = _w[i - 15];
      final w2 = _w[i - 2];
      final s0 = _rotr(w15, 7) ^ _rotr(w15, 18) ^ (w15 >>> 3);
      final s1 = _rotr(w2, 17) ^ _rotr(w2, 19) ^ (w2 >>> 10);
      _w[i] = (_w[i - 16] + s0 + _w[i - 7] + s1) & 0xffffffff;
    }

    var a = _h0;
    var b = _h1;
    var c = _h2;
    var d = _h3;
    var e = _h4;
    var f = _h5;
    var g = _h6;
    var h = _h7;

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + _k[i] + _w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    _h0 = (_h0 + a) & 0xffffffff;
    _h1 = (_h1 + b) & 0xffffffff;
    _h2 = (_h2 + c) & 0xffffffff;
    _h3 = (_h3 + d) & 0xffffffff;
    _h4 = (_h4 + e) & 0xffffffff;
    _h5 = (_h5 + f) & 0xffffffff;
    _h6 = (_h6 + g) & 0xffffffff;
    _h7 = (_h7 + h) & 0xffffffff;
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;
}
