import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aperture_grafik/presentation/features/profile/install_telemetry_section.dart';

void main() {
  testWidgets('diagnostics default off and disabled when endpoint is absent, Russian phone layout',
      (tester) async {
    tester.view.physicalSize = const Size(375, 750);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ListView(children: const [InstallTelemetrySection(isRussian: true)])),
    ));
    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.value, isFalse);
    expect(tile.onChanged, isNull);
    expect(find.text('Добровольная диагностика'), findsOneWidget);
    expect(find.textContaining('Сервер сбора не настроен: данные не отправляются.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('English disclosure is explicit on desktop layout', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: InstallTelemetrySection(isRussian: false))),
    ));
    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.value, isFalse);
    expect(tile.onChanged, isNull);
    expect(find.text('Optional diagnostics'), findsOneWidget);
    expect(find.textContaining('Collection server is not configured; no data is sent.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
