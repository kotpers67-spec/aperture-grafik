import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:aperture_grafik/core/theme/app_theme.dart';
import 'package:aperture_grafik/core/telemetry/install_telemetry.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/presentation/features/profile/install_telemetry_first_run_notice.dart';
import 'package:aperture_grafik/presentation/features/profile/install_telemetry_section.dart';
import 'package:aperture_grafik/presentation/shared/app_ui_helpers.dart';
import 'package:aperture_grafik/shared/widgets/craft_surface.dart';

class _FixturePaths extends PathProviderPlatform {
  _FixturePaths(this.directory);
  final String directory;
  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  testWidgets('native six design styles: narrow large-text and wide layouts, equal readable choices',
      (tester) async {
    final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('diag-theme-fixture-')))!;
    final old = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FixturePaths(directory.path);
    addTearDown(() async {
      PathProviderPlatform.instance = old;
      if (await directory.exists()) await directory.delete();
    });
    PackageInfo.setMockInitialValues(appName:'Synthetic', packageName:'test.fixture',
        version:'0.0.0',buildNumber:'1',buildSignature:'');
    var attempts = 0;
    await tester.runAsync(() => HttpOverrides.runZoned(() async {
      await InstallTelemetry.instance.initialize();
      expect(InstallTelemetry.instance.needsChoice,isTrue);
      InstallTelemetry.instance.foreground();
      expect(await directory.list().toList(),isEmpty);
      expect(attempts,0);
    }, createHttpClient: (_) { attempts++; throw StateError('Network forbidden'); }));

    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final style in AppDesignStyle.values) {
      for (final width in [320.0, 800.0]) {
        final narrow = width < 400;
        tester.view.physicalSize = Size(width, 700);
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.forMode(narrow ? AppThemeMode.standard : AppThemeMode.laboratory, designStyle: style),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(narrow ? 1.35 : 1)),
            child: child!,
          ),
          home: Scaffold(body: Column(children: [
            InstallTelemetryFirstRunNotice(isRussian:narrow),
            Expanded(child:ListView(children:[InstallTelemetrySection(isRussian:narrow)])),
          ])),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(CraftCard),findsOneWidget,reason:'${style.name}/$width');
        expect(find.byType(SettingsSwitch),findsOneWidget,reason:'${style.name}/$width');
        final buttons = find.byType(CraftButton);
        expect(buttons,findsNWidgets(3));
        final a = tester.widget<CraftButton>(buttons.at(0)), b = tester.widget<CraftButton>(buttons.at(1));
        expect(a.secondary,isTrue);
        expect(b.secondary,isTrue);
        expect(a.expand,isTrue);
        expect(b.expand,isTrue);
        expect(tester.getSize(buttons.at(0)).width,closeTo(tester.getSize(buttons.at(1)).width,0.5));
        for (final label in [a.label,b.label,tester.widget<CraftButton>(buttons.at(2)).label]) {
          final textFinder=find.text(label);
          expect(textFinder,findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(textFinder);
          expect(paragraph.didExceedMaxLines,isFalse,
            reason:'${style.name}/$width: $label textSize=${paragraph.size} constraints=${paragraph.constraints} style=${paragraph.text.style} button=${tester.getSize(buttons.at(1))}');
        }
        final toggle=tester.widget<SwitchListTile>(find.byType(SwitchListTile));
        expect(toggle.value,isFalse);
        expect(tester.takeException(),isNull,reason:'${style.name}/$width');
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(attempts,0);
  });
}
