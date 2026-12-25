import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:aperture_grafik/core/telemetry/install_telemetry.dart';
class FixturePaths extends PathProviderPlatform {
 FixturePaths(this.directory);
 final String directory;
 @override Future<String?> getApplicationSupportPath() async => directory;
}
void main() {
 TestWidgetsFlutterBinding.ensureInitialized();
 test('upgrade preserves existing explicit consent and stable random ID', () async {
  const endpoint='https://hdb-telemetry.kotpers67.workers.dev/v1/events';
  const id='00000000-0000-4000-8000-000000000001';
  final dir=await Directory.systemTemp.createTemp('diag-upgrade-');
  final old=PathProviderPlatform.instance;
  PathProviderPlatform.instance=FixturePaths(dir.path);
  final file=File('${dir.path}${Platform.pathSeparator}hdb-telemetry-consent-v1.json');
  addTearDown(() async {PathProviderPlatform.instance=old; await dir.delete(recursive:true);});
  final existing={'consent':true,'endpoint':endpoint,'install_id':id};
  await file.writeAsString(jsonEncode(existing));
  PackageInfo.setMockInitialValues(appName:'Synthetic',packageName:'app.aperturegrafik.mobile',version:'0.6.4',buildNumber:'29',buildSignature:'');
  var attempts=0;
  await HttpOverrides.runZoned(() async {
    final service=InstallTelemetry.instance;
    await service.initialize();
    expect(service.enabled,isTrue);
    expect(service.needsChoice,isFalse);
    expect(jsonDecode(await file.readAsString()),existing);
    expect(attempts,0);
    await service.setAllowed(false);
    expect(service.enabled,isFalse);
    expect(jsonDecode(await file.readAsString()),{'consent':false,'endpoint':endpoint});
    expect(attempts,0);
  },createHttpClient:(_){attempts++;throw StateError('Network forbidden');});
 });
}