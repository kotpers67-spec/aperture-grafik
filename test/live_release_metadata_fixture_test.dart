import 'dart:convert';
import 'dart:io';
import 'package:aperture_grafik/domain/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
void main() {
 test('published GitHub metadata triggers correct OTA for 0.6.3 and not 0.6.4', () async {
  final live=await File('test/fixtures/aperture-live-release-v0.6.4.json').readAsString();
  final manifest=jsonDecode(await File('test/fixtures/aperture-live-version-v0.6.4.json').readAsString()) as Map;
  const url='https://github.com/kotpers67-spec/aperture-grafik/releases/download/v0.6.4/aperture-grafik.apk';
  final client=MockClient((request) async {
   expect(request.url.toString(),'https://api.github.com/repos/kotpers67-spec/aperture-grafik/releases/latest');
   return http.Response(live,200,headers:{'content-type':'application/json; charset=utf-8'});
  });
  const svc=UpdateService();
  final old=await svc.checkForUpdates(currentVersion:'0.6.3',client:client);
  expect(old?.isNewer,isTrue);expect(old?.tag,'v0.6.4');expect(old?.sizeBytes,70086176);expect(old?.downloadUrl,url);
  final updated=await svc.checkForUpdates(currentVersion:'0.6.4',client:client);
  expect(updated?.isNewer,isFalse);
  expect(manifest['version'],'v0.6.4');expect(manifest['versionCode'],29);expect(manifest['apkDownloadUrl'],url);
 });
}