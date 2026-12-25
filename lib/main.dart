import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'application/app_controller.dart';
import 'core/notifications/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/telemetry/install_telemetry.dart';
import 'domain/models.dart';
import 'presentation/app_shell.dart';
import 'presentation/features/profile/install_telemetry_first_run_notice.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  await InstallTelemetry.instance.initialize();
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    InstallTelemetry.instance.error('UNHANDLED_EXCEPTION');
    previousFlutterError?.call(details);
  };
  try {
    await NotificationService.instance.initialize();
  } catch (error) {
    debugPrint('Notification initialization failed: $error');
  }
  runApp(const ProviderScope(child: ApertureApp()));
}

class ApertureApp extends ConsumerStatefulWidget {
  const ApertureApp({super.key});

  @override
  ConsumerState<ApertureApp> createState() => _ApertureAppState();
}

class _ApertureAppState extends ConsumerState<ApertureApp> with WidgetsBindingObserver {
  late final ProviderSubscription<AsyncValue<AppState>> _stateSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    InstallTelemetry.instance.foreground();
    _stateSubscription = ref.listenManual(appControllerProvider, (
      previous,
      next,
    ) {
      if (next.hasError && previous?.hasError != true) {
        InstallTelemetry.instance.error('STARTUP_FAILED');
      }
      final data = next.asData?.value;
      if (data != null && data.settings.onboardingComplete) {
        final previousData = previous?.asData?.value;
        if (previousData != null &&
            previousData.settings.onboardingComplete &&
            !NotificationService.shouldRescheduleForStateChange(
              previousData,
              data,
            )) {
          return;
        }
        unawaited(
          NotificationService.instance.scheduleAll(data).catchError((Object error) {
            debugPrint('Notification scheduling failed: $error');
          }),
        );
      }
    }, fireImmediately: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) InstallTelemetry.instance.foreground();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stateSubscription.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final data = state.asData?.value;
    return MaterialApp(
      title: 'Aperture Grafik',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.forMode(
        data?.settings.themeMode ?? AppThemeMode.standard,
        designStyle: data?.settings.designStyle ?? AppDesignStyle.swiss,
      ),
      themeAnimationDuration: data?.settings.shiftAnimationsEnabled == false
          ? Duration.zero
          : const Duration(milliseconds: 420),
      themeAnimationCurve: Curves.easeInOutCubicEmphasized,
      locale: data?.settings.language == AppLanguage.english
          ? const Locale('en')
          : const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => Column(
        children: [
          InstallTelemetryFirstRunNotice(isRussian: data?.settings.language != AppLanguage.english),
          Expanded(child: child ?? const SizedBox.shrink()),
        ],
      ),
      home: state.when(
        loading: () => const _Splash(),
        error: (error, _) => _StartupError(error: error),
        data: (loaded) => loaded.settings.onboardingComplete
            ? const AppShell()
            : const OnboardingScreen(),
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class _StartupError extends ConsumerWidget {
  const _StartupError({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 16),
            Text(
              'Не удалось открыть локальные данные.\n$error',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () =>
                  ref.read(appControllerProvider.notifier).initialize(),
              child: const Text('Повторить'),
            ),
          ],
        ),
      ),
    ),
  );
}
