import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
  testWidgets('render actual native telemetry widgets using synthetic fixture (manual preview)',
      (tester) async {
    final output = Platform.environment['HDB_PREVIEW_DIR'];
    final fonts = Platform.environment['HDB_FLUTTER_FONT_DIR'];
    if (output == null || fonts == null) return;
    final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('diag-preview-fixture-')))!;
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
      final roboto = FontLoader('Roboto');
      for (final name in ['roboto-regular.ttf','roboto-medium.ttf','roboto-bold.ttf','roboto-black.ttf']) {
        final bytes = await File('$fonts${Platform.pathSeparator}$name').readAsBytes();
        roboto.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await roboto.load();
      final icons = FontLoader('MaterialIcons');
      final iconBytes = await File('$fonts${Platform.pathSeparator}materialicons-regular.otf').readAsBytes();
      icons.addFont(Future.value(ByteData.sublistView(iconBytes)));
      await icons.load();
    }, createHttpClient: (_) { attempts++; throw StateError('Network forbidden'); }));

    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final boundary = GlobalKey();
    for (final (label, mode, style) in [
      ('Swiss', AppThemeMode.standard, AppDesignStyle.swiss),
      ('Laboratory-Glass', AppThemeMode.laboratory, AppDesignStyle.liquidGlass),
      ('Neumorphism', AppThemeMode.aperture, AppDesignStyle.neumorphism),
    ]) {
      await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner:false,
          theme: AppTheme.forMode(mode,designStyle:style),
          home: Scaffold(
            appBar: AppBar(title:const Text('Профиль', style: TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700))),
            body: CraftBackdrop(child: Column(children: [
              const InstallTelemetryFirstRunNotice(isRussian:true),
              Expanded(child: ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  SectionTitle('Конфиденциальность'),
                  InstallTelemetrySection(isRussian:true),
                ],
              )),
            ])),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
      final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final img = await render.toImage(pixelRatio:2);
        final data = (await img.toByteData(format:ui.ImageByteFormat.png))!;
        final file = File('$output${Platform.pathSeparator}Aperture-telemetry-$label-375-preview.png');
        await file.parent.create(recursive:true);
        await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes),flush:true);
        img.dispose();
        expect(await file.length(),greaterThan(10000));
      });
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(attempts,0);
  });
}
