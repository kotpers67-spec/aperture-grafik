import 'package:aperture_grafik/core/theme/app_theme.dart';
import 'package:aperture_grafik/domain/models.dart';
import 'package:aperture_grafik/presentation/features/profile/about_version_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets(
    'about version shows actual package metadata and bundled history in all design styles',
    (tester) async {
      tester.view.physicalSize = const Size(320, 620);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final info = PackageInfo(
        appName: 'Aperture Grafik',
        packageName: 'app.aperturegrafik.mobile',
        version: '0.6.6',
        buildNumber: '31',
        buildSignature: '',
      );
      for (final style in AppDesignStyle.values) {
        for (final ru in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.forMode(
                AppThemeMode.standard,
                designStyle: style,
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.35)),
                child: child!,
              ),
              home: Scaffold(
                body: ListView(
                  children: [AboutVersionTile(info: info, isRussian: ru)],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(
              ru
                  ? '\u041e \u0432\u0435\u0440\u0441\u0438\u0438'
                  : 'About version',
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(
              ru
                  ? '\u0412\u0435\u0440\u0441\u0438\u044f: 0.6.6'
                  : 'Version: 0.6.6',
            ),
            findsOneWidget,
          );
          expect(
            find.text(
              ru
                  ? '\u041d\u043e\u043c\u0435\u0440 \u0441\u0431\u043e\u0440\u043a\u0438: 31'
                  : 'Build number: 31',
            ),
            findsOneWidget,
          );
          expect(find.text('0.6.10 (35)'), findsOneWidget);
          expect(find.text('0.6.9 (34)'), findsOneWidget);
          expect(find.text('6.6 (31)'), findsOneWidget);
          expect(find.text('6.5 (30)'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(
            find.text(
              ru ? '\u0417\u0430\u043a\u0440\u044b\u0442\u044c' : 'Close',
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(AboutVersionDialog), findsNothing);
        }
      }
    },
  );
  testWidgets('metadata unavailable does not invent an installed version', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AboutVersionDialog(info: null, isRussian: false)),
      ),
    );
    expect(find.text('Version: Unavailable'), findsOneWidget);
    expect(find.text('Build number: Unavailable'), findsOneWidget);
  });
}
