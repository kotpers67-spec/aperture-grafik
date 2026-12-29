import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/app_controller.dart';
import '../core/l10n/strings.dart';
import '../core/notifications/notification_service.dart';
import '../core/platform/home_widget_bridge.dart';
import '../core/platform/launcher_icon_bridge.dart';
import '../core/security/app_lock_service.dart';
import '../core/theme/style_spec.dart';
import '../domain/models.dart';
import '../shared/widgets/craft_surface.dart';
import 'features/calendar/calendar_page.dart';
import 'features/expenses/expenses_sheet.dart';
import 'features/home/home_page.dart';
import 'features/payouts/payout_editor.dart';
import 'features/profile/profile_page.dart';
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
  StreamSubscription<String>? _quickActionSub;
  String? _pendingQuickAction;
  bool _processingShiftReminder = false;
  bool _shiftReminderCallbackQueued = false;
  DateTime _currentDay = _dayOnly(DateTime.now());

  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLockService.lockState.addListener(_onLockStateChanged);
    NotificationService.instance.pendingShiftAction.addListener(_scheduleShiftReminderAction);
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

  void _onLockStateChanged() {
    if (!AppLockService.isLocked) _scheduleShiftReminderAction();
    if (!mounted) return;
    if (!AppLockService.isLocked && _pendingQuickAction != null) {
      final action = _pendingQuickAction!;
      _pendingQuickAction = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleQuickAction(action);
      });
    }
  }

  void _handleQuickAction(String action) {
    if (!mounted) return;
    final data = ref.read(appControllerProvider).asData?.value;
    if (data == null ||
        (AppLockService.isLocked &&
            data.settings.featureModules.securityAndPrivacyEnabled &&
            data.settings.appLockEnabled)) {
      _pendingQuickAction = action;
      return;
    }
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

  // Foreground action routing intentionally uses the existing app lock. A
  // notification payload is not authority to change financial records silently.
  void _scheduleShiftReminderAction() {
    if (!mounted ||
        _shiftReminderCallbackQueued ||
        NotificationService.instance.pendingShiftAction.value == null) {
      return;
    }
    _shiftReminderCallbackQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shiftReminderCallbackQueued = false;
      if (mounted) unawaited(_consumeShiftReminderAction());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _consumeShiftReminderAction() async {
    if (!mounted || AppLockService.isLocked || _processingShiftReminder) {
      return;
    }
    final pending = NotificationService.instance.pendingShiftAction;
    final action = pending.value;
    final data = ref.read(appControllerProvider).asData?.value;
    if (action == null || data == null || !data.settings.onboardingComplete) {
      return;
    }
    final target = action.target;
    pending.value = null;
    if (!target.canResolve(data, DateTime.now())) return;
    final ru = Strings(data.settings.language).isRu;
    final schedule = target.schedule(data);
    if (schedule == null) return;
    final workplace = target.workplace(data);
    _processingShiftReminder = true;
    try {
      if (action.dayOff) {
        final dateLabel =
            '${target.date.day.toString().padLeft(2, '0')}.${target.date.month.toString().padLeft(2, '0')}.${target.date.year}';
        final label = workplace == null
            ? dateLabel
            : '$dateLabel · ${workplace.name}';
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(ru ? 'Смены не было?' : 'No shift?'),
            content: Text(
              ru
                  ? '$label — отметить выходной без начисления зарплаты и отключить напоминания за эту смену?'
                  : '$label — mark as a day off without earnings and stop reminders for this shift?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(ru ? 'Отмена' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(ru ? 'Отметить выходной' : 'Mark day off'),
              ),
            ],
          ),
        );
        if (ok == true && mounted && !AppLockService.isLocked) {
          final saved = await ref
              .read(appControllerProvider.notifier)
              .markReminderDayOff(target);
          if (mounted && saved) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(ru ? 'Выходной отмечен' : 'Day off recorded'),
              ),
            );
          }
        }
      } else {
        await showShiftEditor(
          context,
          data: data.copyWith(
            schedule: schedule,
            payment: workplace?.payment ?? data.payment,
          ),
          date: target.date,
          kind: ShiftKind.scheduled,
          initialStart: target.start,
          initialEnd: target.end,
          initialWorkplaceId: target.workplaceId,
          reminderTarget: target,
        );
      }
    } finally {
      _processingShiftReminder = false;
      final duplicate = pending.value;
      if (duplicate?.target.payload == target.payload &&
          duplicate?.dayOff == action.dayOff) {
        pending.value = null;
      }
      _scheduleShiftReminderAction();
    }
  }

  @override
  void dispose() {
    NotificationService.instance.pendingShiftAction.removeListener(_scheduleShiftReminderAction);
    AppLockService.lockState.removeListener(_onLockStateChanged);
    _quickActionSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleShiftReminderAction();
      final nowDay = _dayOnly(DateTime.now());
      if (nowDay != _currentDay && mounted) {
        setState(() => _currentDay = nowDay);
      }
      final data = ref.read(appControllerProvider).asData?.value;
      if (data != null && data.settings.onboardingComplete) {
        unawaited(HomeWidgetBridge.updateFromState(data));
      }
      if (!AppLockService.isLocked && _pendingQuickAction != null) {
        final action = _pendingQuickAction!;
        _pendingQuickAction = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleQuickAction(action);
        });
      }
    }
  }

  Future<void> _silentCheckUpdates() => silentCheckUpdates(
    context,
    isMounted: () => mounted,
    readState: () => ref.read(appControllerProvider).asData?.value,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(appSaveErrorProvider, (_, error) {
      if (error == null) return;
      final language =
          ref.read(appControllerProvider).asData?.value.settings.language ??
          AppLanguage.russian;
      final strings = Strings(language);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(strings.saveFailedError),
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
    final strings = Strings(data.settings.language);
    _scheduleShiftReminderAction();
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
                color: (spec.borderWidth > 0
                        ? spec.borderColor
                        : Theme.of(context).colorScheme.outlineVariant)
                    .withValues(alpha: .7),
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
