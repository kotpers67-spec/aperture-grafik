import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'application/app_controller.dart';
import 'core/notifications/notification_service.dart';
import 'core/platform/home_widget_bridge.dart';
import 'core/security/app_lock_service.dart';
import 'core/telemetry/install_telemetry.dart';
import 'core/theme/app_theme.dart';
import 'domain/models.dart';
import 'presentation/app_shell.dart';
import 'presentation/features/profile/install_telemetry_first_run_notice.dart';
import 'presentation/features/security/app_lock_screen.dart';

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

class _ApertureAppState extends ConsumerState<ApertureApp>
    with WidgetsBindingObserver {
  late final ProviderSubscription<AsyncValue<AppState>> _stateSubscription;
  bool _initialLockSynced = false;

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
      if (data == null) return;

      if (!_initialLockSynced) {
        _initialLockSynced = true;
        final shouldLockOnBoot =
            data.settings.onboardingComplete &&
            data.settings.featureModules.securityAndPrivacyEnabled &&
            data.settings.appLockEnabled;
        AppLockService.setLocked(shouldLockOnBoot);
      } else if (!data.settings.featureModules.securityAndPrivacyEnabled ||
          !data.settings.appLockEnabled) {
        AppLockService.unlock();
      }

      if (data.settings.onboardingComplete) {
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
          NotificationService.instance.scheduleAll(data).catchError((
            Object error,
          ) {
            debugPrint('Notification scheduling failed: $error');
          }),
        );
      }
    }, fireImmediately: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final data = ref.read(appControllerProvider).asData?.value;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (data != null &&
          data.settings.onboardingComplete &&
          data.settings.featureModules.securityAndPrivacyEnabled &&
          data.settings.appLockEnabled &&
          !AppLockService.isAuthenticatingBiometric) {
        AppLockService.lock();
      }
    } else if (state == AppLifecycleState.resumed) {
      InstallTelemetry.instance.foreground();
      NotificationService.instance.refreshLocalTimezone();
      if (data != null && data.settings.onboardingComplete) {
        unawaited(HomeWidgetBridge.updateFromState(data));
      }
    }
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
    final isRussian = data != null
        ? data.settings.language != AppLanguage.english
        : PlatformDispatcher.instance.locale.languageCode == 'ru';
    if (data != null) {
      InstallTelemetry.instance.trackFeature(
        'design_${data.settings.designStyle.name.toLowerCase()}',
      );
    }
    final lockGuardEnabled =
        data != null &&
        data.settings.onboardingComplete &&
        data.settings.featureModules.securityAndPrivacyEnabled &&
        data.settings.appLockEnabled;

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
          InstallTelemetryFirstRunNotice(isRussian: isRussian),
          Expanded(
            child: ValueListenableBuilder<bool>(
              valueListenable: AppLockService.lockState,
              builder: (context, locked, _) {
                final showLock = locked && lockGuardEnabled;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ExcludeSemantics(
                      excluding: showLock,
                      child: AbsorbPointer(
                        absorbing: showLock,
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                    if (showLock)
                      Positioned.fill(
                        child: AppLockScreen(
                          isRussian: isRussian,
                          biometricsEnabled: data.settings.biometricsEnabled,
                          lockService: AppLockService.instance,
                          onUnlocked: AppLockService.unlock,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      home: state.when(
        loading: () => const _Splash(),
        error: (error, _) => _StartupError(error: error, isRussian: isRussian),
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

class _StartupError extends ConsumerStatefulWidget {
  const _StartupError({required this.error, required this.isRussian});

  final Object error;
  final bool isRussian;

  @override
  ConsumerState<_StartupError> createState() => _StartupErrorState();
}

class _StartupErrorState extends ConsumerState<_StartupError> {
  bool _busy = false;
  String? _statusMessage;

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await ref.read(appControllerProvider.notifier).initialize();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (_busy) return;
    final ru = widget.isRussian;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (!mounted) return;
      if (picked == null || picked.files.isEmpty) {
        return;
      }
      final bytes = picked.files.first.bytes;
      if (bytes == null) {
        setState(() {
          _statusMessage = ru
              ? 'Не удалось прочитать выбранный файл.'
              : 'Could not read the selected file.';
        });
        return;
      }
      final raw = utf8.decode(bytes);
      await ref.read(appControllerProvider.notifier).importBackup(raw);
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusMessage = ru
              ? 'Неверный или повреждённый JSON-бэкап.'
              : 'Invalid or corrupted JSON backup.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetState() async {
    if (_busy) return;
    final ru = widget.isRussian;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ru ? 'Сбросить локальные данные?' : 'Reset local data?'),
        content: Text(
          ru
              ? 'Приложение создаст чистую базу. Повреждённая копия уже сохранена в карантине SQLite (app_state_quarantine).'
              : 'The app will initialize a clean database. The corrupted snapshot is already saved in SQLite quarantine (app_state_quarantine).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(ru ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(ru ? 'Сбросить' : 'Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await ref.read(appControllerProvider.notifier).resetState();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = widget.isRussian;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 48, color: scheme.error),
                  const SizedBox(height: 16),
                  Text(
                    ru
                        ? 'Не удалось открыть локальные данные.'
                        : 'Failed to open local data.',
                    style: Theme.of(context).textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ru
                        ? 'Повреждённый снимок автоматически сохранён в карантине (app_state_quarantine).\n${widget.error}'
                        : 'The corrupted snapshot was automatically quarantined (app_state_quarantine).\n${widget.error}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _statusMessage!,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: scheme.error),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _retry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(ru ? 'Повторить' : 'Retry'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _restoreBackup,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(
                        ru
                            ? 'Восстановить из backup JSON'
                            : 'Restore backup JSON',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _resetState,
                      icon: Icon(
                        Icons.restart_alt_rounded,
                        color: scheme.error,
                      ),
                      label: Text(
                        ru ? 'Сбросить состояние' : 'Reset state',
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
