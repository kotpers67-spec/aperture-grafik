import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:aperture_grafik/core/telemetry/install_telemetry.dart';
import 'package:aperture_grafik/core/telemetry/telemetry_protocol.dart';
import 'package:aperture_grafik/presentation/features/profile/install_telemetry_first_run_notice.dart';
import 'package:aperture_grafik/shared/widgets/craft_surface.dart';

class _FixturePaths extends PathProviderPlatform {
  _FixturePaths(this.directory);
  final String directory;
  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  testWidgets('first-run allow creates random local ID and only then schedules startup', (tester) async {
    final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('diag-allow-fixture-')))!;
    final old = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FixturePaths(directory.path);
    final file = File('${directory.path}${Platform.pathSeparator}hdb-telemetry-consent-v1.json');
    addTearDown(() async {
      PathProviderPlatform.instance = old;
      if (await file.exists()) await file.delete();
      if (await directory.exists()) await directory.delete();
    });
    PackageInfo.setMockInitialValues(appName:'Synthetic', packageName:'test.fixture',
        version:'0.0.0',buildNumber:'1',buildSignature:'');
    var attempts = 0;
    final telemetry = InstallTelemetry.instance;
    await tester.runAsync(() => HttpOverrides.runZoned(() async {
      await telemetry.initialize();
      telemetry.foreground();
      expect(telemetry.needsChoice,isTrue);
      expect(telemetry.enabled,isFalse);
      expect(await file.exists(),isFalse);
    }, createHttpClient: (_) { attempts++; throw StateError('Network forbidden'); }));

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [
      InstallTelemetryFirstRunNotice(isRussian:false),
    ]))));
    expect(find.text('Allow'),findsOneWidget);
    expect(find.text('No'),findsOneWidget);
    expect(attempts,0);

    final allow = tester.widget<CraftButton>(find.byWidgetPredicate((widget) => widget is CraftButton && widget.label == 'Allow')).onPressed!;
    await tester.runAsync(() => HttpOverrides.runZoned(() async {
      allow();
      for (var i=0; i<200 && telemetry.busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds:10));
      }
      expect(telemetry.busy,isFalse);
      expect(telemetry.needsChoice,isFalse);
      expect(telemetry.enabled,isTrue);
      final saved = jsonDecode(await file.readAsString()) as Map;
      expect(saved['consent'],isTrue);
      expect(saved['endpoint'],'https://hdb-telemetry.kotpers67.workers.dev/v1/events');
      expect(TelemetryProtocol.validId(saved['install_id'] as String),isTrue);
      expect(attempts,1); // factory intercepted; no real client or request.
      await telemetry.setAllowed(false);
      expect(telemetry.enabled,isFalse);
      expect(jsonDecode(await file.readAsString()), {
        'consent':false,'endpoint':'https://hdb-telemetry.kotpers67.workers.dev/v1/events',
      });
    }, createHttpClient: (_) { attempts++; throw StateError('Network forbidden'); }));
    await tester.pumpAndSettle();
    expect(find.text('Allow'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
