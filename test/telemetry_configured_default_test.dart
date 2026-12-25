import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
// The platform interface is an existing transitive dependency of path_provider;
// this fixture replaces it rather than touching any real application directory.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:aperture_grafik/core/telemetry/install_telemetry.dart';
import 'package:aperture_grafik/presentation/features/profile/install_telemetry_section.dart';

class _FixturePaths extends PathProviderPlatform {
  _FixturePaths(this.directory);
  final String directory;
  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  testWidgets('production endpoint available but never contacted before opt-in',
      (tester) async {
    final directory = await tester.runAsync(() => Directory.systemTemp.createTemp('diag-empty-fixture-'));
    expect(directory, isNotNull);
    final old = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FixturePaths(directory!.path);
    addTearDown(() async {
      PathProviderPlatform.instance = old;
      if (await directory.exists()) await directory.delete();
    });
    PackageInfo.setMockInitialValues(appName: 'Synthetic', packageName: 'test.fixture',
        version: '0.0.0', buildNumber: '1', buildSignature: '');

    var httpAttempts = 0;
    await tester.runAsync(() => HttpOverrides.runZoned(() async {
      final diagnostics = InstallTelemetry.instance;
      await diagnostics.initialize();
      expect(diagnostics.host, 'hdb-telemetry.kotpers67.workers.dev');
      expect(diagnostics.available, isTrue);
      expect(diagnostics.enabled, isFalse);
      diagnostics.foreground();
      diagnostics.error('CRASH');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await directory.list().toList(), isEmpty);
      expect(httpAttempts, 0);
    }, createHttpClient: (_) {
      httpAttempts++;
      throw StateError('Test forbids actual requests');
    }));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ListView(children: const [InstallTelemetrySection(isRussian: true)])),
    ));
    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.value, isFalse);
    expect(tile.onChanged, isNotNull);
    expect(find.textContaining('Сервер: hdb-telemetry.kotpers67.workers.dev'), findsOneWidget);
    expect(httpAttempts, 0);
    expect(tester.takeException(), isNull);
  });
}
