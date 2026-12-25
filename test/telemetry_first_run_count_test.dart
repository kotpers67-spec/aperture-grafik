import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:aperture_grafik/core/telemetry/install_telemetry.dart';
import 'package:aperture_grafik/presentation/features/profile/install_telemetry_first_run_notice.dart';
import 'package:aperture_grafik/shared/widgets/craft_surface.dart';

class _FixturePaths extends PathProviderPlatform {
  _FixturePaths(this.directory);
  final String directory;
  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  testWidgets('first-run optional count persists refusal, creates no ID and attempts only one request', (tester) async {
    final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('diag-decline-fixture-')))!;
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
      telemetry.error('CRASH');
      expect(telemetry.needsChoice, isTrue);
      expect(telemetry.enabled, isFalse);
      expect(await file.exists(), isFalse);
    }, createHttpClient: (_) { attempts++; throw StateError('Network forbidden'); }));

    var appAction = 0;
    tester.view.physicalSize = const Size(375,750);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      const InstallTelemetryFirstRunNotice(isRussian:true),
      TextButton(onPressed: () { appAction++; }, child: const Text('Regular app action')),
    ]))));
    expect(find.text('Разрешить'), findsOneWidget);
    expect(find.text('Нет'), findsOneWidget);
    await tester.tap(find.text('Regular app action'));
    expect(appAction,1);
    expect(tester.takeException(),isNull);

    final decline = tester.widget<CraftButton>(find.byWidgetPredicate((widget) => widget is CraftButton && widget.label == 'Учесть отказ')).onPressed!;
    await tester.runAsync(() => HttpOverrides.runZoned(() async {
      decline();
      for (var i=0; i<200 && telemetry.busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds:10));
      }
      expect(telemetry.busy,isFalse);
      expect(telemetry.needsChoice,isFalse);
      expect(telemetry.enabled,isFalse);
      telemetry.foreground();
      telemetry.error('CRASH');
      expect(jsonDecode(await file.readAsString()), {
        'consent':false, 'endpoint':'https://hdb-telemetry.kotpers67.workers.dev/v1/events',
      });
      expect(attempts,1);
      await telemetry.setAllowed(false, reportDecline: true);
      expect(attempts,1);
    }, createHttpClient: (_) { attempts++; throw StateError('Network forbidden'); }));
    await tester.pumpAndSettle();
    expect(find.text('Нет'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
