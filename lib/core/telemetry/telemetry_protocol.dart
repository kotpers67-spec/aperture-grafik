import 'package:uuid/uuid.dart';

class TelemetryProtocol {
  static const project = 'aperture-grafik';
  static const errors = {
    'UNHANDLED_EXCEPTION', 'STARTUP_FAILED', 'NETWORK_TIMEOUT', 'NETWORK_ERROR',
    'UPDATE_FAILED', 'AUTH_FAILED', 'DATABASE_ERROR', 'IO_ERROR', 'CONFIG_ERROR',
    'CRASH', 'VALIDATION_ERROR', 'UNKNOWN', 'OTHER',
  };
  static final _version = RegExp(r'^v?\d+(?:\.\d+)*(?:[-+][A-Za-z0-9.-]+)*$');
  static final _id = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  static Uri? endpoint(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.path != '/v1/events' ||
        uri.hasQuery || uri.hasFragment || uri.port != 443) {
      return null;
    }
    return uri;
  }

  static String newId() => const Uuid().v4();
  static bool validId(String id) => _id.hasMatch(id);

  static Map<String, Object>? payload({
    required String version, required String id, required String os,
    required String event, String? code,
  }) {
    if (version.length > 40 || !_version.hasMatch(version) || !validId(id)) return null;
    if (!{'android','ios','windows','linux','macos','web','other'}.contains(os)) return null;
    if (!{'startup', 'heartbeat', 'error'}.contains(event)) return null;
    if ((event == 'error') != (code != null) || (code != null && !errors.contains(code))) {
      return null;
    }
    return {
      'project': project, 'version': version, 'install_id': id,
      'event': event, 'consent': true, 'os': os,
      'error_code': ?code,
    };
  }
}


/// A refusal is a saved decision for one exact endpoint, with no installation ID.
class TelemetryChoice {
  const TelemetryChoice({required this.endpoint, this.installId});
  final String endpoint;
  final String? installId;
  bool get allowed => installId != null;

  static TelemetryChoice? parse(Object? data, Uri? configured) {
    if (configured == null || data is! Map ||
        data['endpoint'] != configured.toString()) {
      return null;
    }
    if (data['consent'] == false && !data.containsKey('install_id')) {
      return TelemetryChoice(endpoint: configured.toString());
    }
    final id = data['install_id'];
    if (data['consent'] == true && id is String && TelemetryProtocol.validId(id)) {
      return TelemetryChoice(endpoint: configured.toString(), installId: id);
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'consent': allowed, 'endpoint': endpoint, 'install_id': ?installId,
  };
}
