import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../application/app_controller.dart';
import '../core/l10n/strings.dart';
import '../core/platform/launcher_icon_bridge.dart';
import '../core/security/app_lock_service.dart';
import '../core/theme/style_spec.dart';
import '../domain/models.dart';
import '../domain/update_service.dart';
import '../shared/widgets/craft_surface.dart';
import 'features/calendar/calendar_page.dart';
import 'features/expenses/expenses_sheet.dart';
import 'features/home/home_page.dart';
import 'features/payouts/payout_editor.dart';
import 'features/profile/profile_page.dart';
import 'features/security/app_lock_screen.dart';
import 'features/shifts/shift_editor.dart';
import 'features/statistics/statistics_page.dart';
import 'features/updates/app_update_flows.dart';

export 'features/calendar/calendar_page.dart' show CalendarPage;
export 'features/home/home_page.dart' show HomePage;
export 'features/onboarding/onboarding_screen.dart' show OnboardingScreen;
export 'features/payouts/payout_editor.dart'
    show PayoutSummaryCard, PayoutsSection, showPayoutEditor;
export 'features/profile/profile_page.dart' show ProfilePage;
export 'features/shifts/shift_editor.dart' show showShiftEditor;
export 'features/statistics/statistics_page.dart' show StatisticsPage;
export 'features/updates/app_update_flows.dart' show PreUpdateBackupException;
export 'shared/app_ui_helpers.dart' show displayVersion, money;

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  int index = 0;
  static bool _hasCheckedUpdatesOnStartup = false;
  final AppLockService _lockService = AppLockService();
  bool _locked = false;
  bool _lockInitialized = false;
  StreamSubscription<String>? _quickActionSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _quickActionSub = LauncherIconBridge.onQuickAction.listen(
      _handleQuickAction,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initialAction = await LauncherIconBridge.getInitialQuickAction();
      if (initialAction != null && mounted) {
        _handleQuickAction(initialAction);
      }
      final nativeIcon = await LauncherIconBridge.getActiveIcon();
      final data = ref.read(appControllerProvider).asData?.value;
      if (nativeIcon != null &&
          data != null &&
          data.settings.launcherIcon != nativeIcon) {
        await ref.read(appControllerProvider.notifier).setLauncherIcon(nativeIcon);
      }
    });
    if (!_hasCheckedUpdatesOnStartup) {
      _hasCheckedUpdatesOnStartup = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _silentCheckUpdates();
      });
    }
  }

  void _handleQuickAction(String action) {
    if (!mounted || _locked) return;
    final data = ref.read(appControllerProvider).asData?.value;
    if (data == null) return;
    switch (action) {
      case 'add_shift':
        showShiftEditor(
          context,
          data: data,
          date: DateTime.now(),
          kind: ShiftKind.extra,
        );
        break;
      case 'add_payout':
        showPayoutEditor(context, data: data);
        break;
      case 'add_expense':
        if (data.settings.featureModules.expensesEnabled) {
          showExpensesSheet(context, ref);
        }
        break;
    }
  }

  @override
  void dispose() {
    _quickActionSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final data = ref.read(appControllerProvider).asData?.value;
      if (data != null &&
          data.settings.featureModules.securityAndPrivacyEnabled &&
          data.settings.appLockEnabled) {
        if (mounted && !_locked) {
          setState(() => _locked = true);
        }
      }
    }
  }

  void _ensureInitialLockState(AppState data) {
    if (_lockInitialized) return;
    _lockInitialized = true;
    if (data.settings.featureModules.securityAndPrivacyEnabled &&
        data.settings.appLockEnabled) {
      _locked = true;
    }
  }

  Future<void> _silentCheckUpdates() async {
    try {
      PackageInfo? packageInfo;
      try {
        packageInfo = await PackageInfo.fromPlatform();
      } catch (_) {}
      final currentVersion = packageInfo?.version ?? '0.3.9';

      const updateService = UpdateService();
      final release = await updateService.checkForUpdates(
        currentVersion: currentVersion,
      );

      if (!mounted || release == null || !release.isNewer) return;
      final data = ref.read(appControllerProvider).asData?.value;
      if (data == null) return;
      final strings = Strings(data.settings.language);
      await promptUpdate(
        context,
        release,
        currentVersion,
        strings,
        exportBackup: () =>
            ref.read(appControllerProvider).requireValue.toBackupJson(),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appSaveErrorProvider, (_, error) {
      if (error == null) return;
      final language =
          ref.read(appControllerProvider).asData?.value.settings.language ??
          AppLanguage.russian;
      final ru = language == AppLanguage.russian;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Не удалось сохранить изменения. Проверьте свободное место и повторите попытку.'
                : 'Could not save changes. Check available storage and try again.',
          ),
        ),
      );
    });
    final asyncState = ref.watch(appControllerProvider);
    if (asyncState.isLoading && !asyncState.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (asyncState.hasError && !asyncState.hasValue) {
      final isRuError =
          WidgetsBinding.instance.platformDispatcher.locale.languageCode ==
              'ru';
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              isRuError
                  ? 'Не удалось загрузить данные: ${asyncState.error}'
                  : 'Failed to load data: ${asyncState.error}',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final data = asyncState.requireValue;
    _ensureInitialLockState(data);
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    if (_locked &&
        modules.securityAndPrivacyEnabled &&
        data.settings.appLockEnabled) {
      return AppLockScreen(
        isRussian: strings.isRu,
        biometricsEnabled: data.settings.biometricsEnabled,
        lockService: _lockService,
        onUnlocked: () {
          if (mounted) setState(() => _locked = false);
        },
      );
    }
    final pages = [
      HomePage(data: data),
      CalendarPage(data: data),
      StatisticsPage(data: data),
      ProfilePage(data: data),
    ];
    final spec = StyleSpec.of(context);
    final animateNavigation =
        data.settings.shiftAnimationsEnabled &&
        !MediaQuery.of(context).disableAnimations;
    final navigationDuration = animateNavigation
        ? const Duration(milliseconds: 260)
        : Duration.zero;
    return CraftBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            for (var pageIndex = 0; pageIndex < pages.length; pageIndex++)
              Positioned.fill(
                child: ExcludeSemantics(
                  excluding: pageIndex != index,
                  child: IgnorePointer(
                    ignoring: pageIndex != index,
                    child: AnimatedSlide(
                      duration: navigationDuration,
                      curve: Curves.easeOutCubic,
                      offset: pageIndex == index
                          ? Offset.zero
                          : const Offset(0, .018),
                      child: AnimatedOpacity(
                        duration: navigationDuration,
                        curve: Curves.easeOutCubic,
                        opacity: pageIndex == index ? 1 : 0,
                        child: TickerMode(
                          enabled: pageIndex == index,
                          child: pages[pageIndex],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: spec.surfaceElevated,
            border: Border(
              top: BorderSide(
                color: spec.borderColor.withValues(alpha: .7),
                width: spec.physics == MaterialPhysics.neobrutalism
                    ? spec.borderWidth
                    : 1,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: NavigationBar(
              backgroundColor: Colors.transparent,
              selectedIndex: index,
              onDestinationSelected: (value) => setState(() => index = value),
              destinations: [
                NavigationDestination(
                  icon: _AnimatedNavigationIcon(
                    selected: index == 0,
                    enabled: animateNavigation,
                    idleIcon: Icons.local_cafe_outlined,
                    activeIcon: Icons.local_cafe_rounded,
                  ),
                  label: strings.home,
                ),
                NavigationDestination(
                  icon: _AnimatedNavigationIcon(
                    selected: index == 1,
                    enabled: animateNavigation,
                    idleIcon: Icons.calendar_month_outlined,
                    activeIcon: Icons.calendar_month_rounded,
                  ),
                  label: strings.calendar,
                ),
                NavigationDestination(
                  icon: _AnimatedNavigationIcon(
                    selected: index == 2,
                    enabled: animateNavigation,
                    idleIcon: Icons.insights_outlined,
                    activeIcon: Icons.insights_rounded,
                  ),
                  label: strings.statistics,
                ),
                NavigationDestination(
                  icon: _AnimatedNavigationIcon(
                    selected: index == 3,
                    enabled: animateNavigation,
                    idleIcon: Icons.tune_outlined,
                    activeIcon: Icons.tune_rounded,
                  ),
                  label: strings.profile,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedNavigationIcon extends StatelessWidget {
  const _AnimatedNavigationIcon({
    required this.selected,
    required this.enabled,
    required this.idleIcon,
    required this.activeIcon,
  });

  final bool selected;
  final bool enabled;
  final IconData idleIcon;
  final IconData activeIcon;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    duration: enabled ? const Duration(milliseconds: 220) : Duration.zero,
    curve: Curves.easeOutBack,
    scale: selected ? 1.12 : 1,
    child: AnimatedRotation(
      duration: enabled ? const Duration(milliseconds: 220) : Duration.zero,
      curve: Curves.easeOutCubic,
      turns: selected ? .025 : 0,
      child: Icon(selected ? activeIcon : idleIcon),
    ),
  );
}
