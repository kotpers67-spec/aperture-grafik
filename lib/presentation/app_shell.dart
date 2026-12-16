import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../application/app_controller.dart';
import '../core/formatting/currency_formatter.dart';
import '../core/l10n/strings.dart';
import '../core/motion/tactile_physics.dart';
import '../core/notifications/notification_service.dart';
import '../core/platform/launcher_icon_bridge.dart';
import '../core/security/app_lock_service.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/style_spec.dart';
import '../domain/finance_service.dart';
import '../domain/models.dart';
import '../domain/revenue_recommendation_service.dart';
import '../domain/schedule_service.dart';
import '../domain/update_backup_service.dart';
import '../domain/update_service.dart';
import '../shared/widgets/craft_selectors.dart';
import '../shared/widgets/craft_surface.dart';
import 'features/calendar/schedule_share_sheet.dart';
import 'features/expenses/expenses_sheet.dart';
import 'features/goals/goals_page.dart';
import 'features/profile/launcher_and_widgets_section.dart';
import 'features/reports/reports_sheet.dart';
import 'features/security/app_lock_screen.dart';
import 'features/settings/formula_builder_sheet.dart';
import 'features/shifts/live_shift_timer_card.dart';
import 'features/simulator/what_if_simulator_sheet.dart';
import 'features/workplaces/workplaces_sheet.dart';

String _paymentSubtitle(AppState data, Strings strings) {
  final pay = data.payment;
  final String rateStr;
  switch (pay.salaryMode) {
    case SalaryCalculationMode.hourly:
      rateStr = '${money(data, pay.hourlyRateMinor)}${strings.perHour}';
      break;
    case SalaryCalculationMode.daily:
      rateStr = money(data, pay.dailyRateMinor);
      break;
    case SalaryCalculationMode.combined:
      rateStr =
          '${money(data, pay.dailyRateMinor)} + ${money(data, pay.hourlyRateMinor)}${strings.perHour}';
      break;
    case SalaryCalculationMode.customFormula:
      rateStr = strings.salaryModeCustomFormula;
      break;
  }
  final revStr = pay.trackRevenue
      ? (pay.revenueTiers.isNotEmpty
            ? ' + ${strings.revenueTiersTitle}'
            : ' + ${pay.revenuePercent}%')
      : '';
  if (pay.payoutCycle == PayoutCycle.twiceMonthly) {
    if (strings.isRu) {
      return '$rateStr$revStr · Аванс: ${pay.advanceDay}-го, ЗП: ${pay.salaryDay}-го';
    }
    return '$rateStr$revStr · Adv: day ${pay.advanceDay}, Sal: day ${pay.salaryDay}';
  }
  return '$rateStr$revStr · ${strings.payoutCycleName(pay.payoutCycle)}';
}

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
      await _promptUpdate(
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

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  AppLanguage _language = AppLanguage.russian;
  ScheduleType _type = ScheduleType.twoTwo;
  WorkTime _start = const WorkTime(9, 0);
  WorkTime _end = const WorkTime(21, 0);
  final _rate = TextEditingController(text: '3000');
  final _percent = TextEditingController(text: '5');
  final _colleagues = TextEditingController();
  final _names = <String>[];
  final _weekdays = <int>{
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
  };

  @override
  void dispose() {
    _rate.dispose();
    _percent.dispose();
    _colleagues.dispose();
    super.dispose();
  }

  Future<void> _pickTime(bool start) async {
    final current = start ? _start : _end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked != null) {
      setState(
        () => start
            ? _start = WorkTime(picked.hour, picked.minute)
            : _end = WorkTime(picked.hour, picked.minute),
      );
    }
  }

  Future<void> _finish() async {
    final now = DateTime.now();
    final rate = ((num.tryParse(_rate.text.replaceAll(',', '.')) ?? 0) * 100)
        .round();
    final percent =
        num.tryParse(_percent.text.replaceAll(',', '.'))?.toDouble() ?? 0;
    await ref
        .read(appControllerProvider.notifier)
        .completeOnboarding(
          language: _language,
          schedule: Schedule(
            type: _type,
            anchorDate: DateTime(now.year, now.month, now.day),
            weekdays: _weekdays,
            start: _start,
            end: _end,
          ),
          payment: PaymentSettings(
            dailyRateMinor: rate,
            revenuePercent: percent,
            advanceDay: 30,
            salaryDay: 15,
            advancePercent: 30,
          ),
          colleagueNames: _names,
        );
  }

  @override
  Widget build(BuildContext context) {
    final isRu = _language == AppLanguage.russian;
    final titles = [
      'Aperture Grafik',
      isRu ? 'Ваш график' : 'Your schedule',
      isRu ? 'Ставка и выручка' : 'Rate and revenue',
      isRu ? 'Коллеги' : 'Colleagues',
      isRu ? 'Время работы' : 'Working hours',
    ];
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.local_cafe_rounded, size: 24),
            const SizedBox(width: 10),
            Expanded(child: Text(titles[_step])),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Center(
              child: Text(
                '${_step + 1}/5',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (_step + 1) / 5,
                minHeight: 6,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.of(context).disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(_step), child: _page(isRu)),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _step == 4
                  ? _finish
                  : () => setState(() => _step += 1),
              child: Text(
                _step == 4
                    ? (isRu ? 'Начать' : 'Start')
                    : (isRu ? 'Далее' : 'Next'),
              ),
            ),
            if (_step > 0)
              TextButton(
                onPressed: () => setState(() => _step -= 1),
                child: Text(isRu ? 'Назад' : 'Back'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _page(bool isRu) => switch (_step) {
    0 => ListView(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.schedule_rounded,
            size: 70,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
        const SizedBox(height: 28),
        Text(
          'APERTURE GRAFIK',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          isRu ? 'Смены и график — спокойно и по делу' : 'Work shifts, kept simple',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 10),
        Text(
          isRu ? 'График, смены, расчет зарплаты и аванса под рукой.' : 'Your schedule, shifts, salary, and earnings in one place.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 36),
        SegmentedButton<AppLanguage>(
          segments: const [
            ButtonSegment(value: AppLanguage.russian, label: Text('Русский')),
            ButtonSegment(value: AppLanguage.english, label: Text('English')),
          ],
          selected: {_language},
          onSelectionChanged: (set) => setState(() => _language = set.first),
        ),
      ],
    ),
    1 => ListView(
      children: [
        for (final type in ScheduleType.values)
          Card(
            child: ListTile(
              leading: Icon(
                type == _type
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
              ),
              title: Text(_scheduleName(type, isRu)),
              subtitle: Text(_scheduleDescription(type, isRu)),
              onTap: () => setState(() => _type = type),
            ),
          ),
        if (_type == ScheduleType.weekdays)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: CraftDayMatrixSelector(
              selectedWeekdays: _weekdays,
              onChanged: (next) => setState(() {
                _weekdays
                  ..clear()
                  ..addAll(next);
              }),
              isRussian: isRu,
            ),
          ),
      ],
    ),
    2 => ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        TextField(
          controller: _rate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: isRu
                ? 'Дневная ставка (${Currency.rub.symbol})'
                : 'Daily rate (${Currency.rub.symbol})',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _percent,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: isRu ? 'Процент от выручки' : 'Revenue percentage',
            suffixText: '%',
          ),
        ),
        const SizedBox(height: 20),
        _InfoCard(
          icon: Icons.calculate_outlined,
          title: isRu ? 'Пример расчёта' : 'Calculation example',
          text: isRu
              ? 'Ставка + процент от выручки за смену.'
              : 'Daily rate plus a percentage of shift revenue.',
        ),
      ],
    ),
    3 => ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Text(
          isRu ? 'С кем вы обычно работаете?' : 'Who do you usually work with?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _colleagues,
                decoration: InputDecoration(
                  hintText: isRu ? 'Имя коллеги' : 'Colleague name',
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: () => setState(() {
                if (_colleagues.text.trim().isNotEmpty) {
                  _names.add(_colleagues.text.trim());
                }
                _colleagues.clear();
              }),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _names
              .map(
                (name) => InputChip(
                  label: Text(name),
                  onDeleted: () => setState(() => _names.remove(name)),
                ),
              )
              .toList(),
        ),
      ],
    ),
    _ => ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        _TimeTile(
          label: isRu ? 'Начало' : 'Start',
          value: _start.format(),
          onTap: () => _pickTime(true),
        ),
        const SizedBox(height: 16),
        _TimeTile(
          label: isRu ? 'Конец' : 'End',
          value: _end.format(),
          onTap: () => _pickTime(false),
        ),
        const SizedBox(height: 16),
        Text(
          isRu
              ? 'Смена может заканчиваться на следующий день.'
              : 'A shift may end on the next day.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  };
}

class HomePage extends ConsumerWidget {
  const HomePage({required this.data, super.key});
  final AppState data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final activeWorkplaceId = modules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    const finance = FinanceService();
    final activeSchedule = finance.scheduleForWorkplace(
      data,
      activeWorkplaceId,
    );
    final activePayment = finance.paymentForWorkplace(
      data,
      activeWorkplaceId,
    );
    final scopedShifts = activeWorkplaceId == null
        ? data.shifts
        : data.shifts.where((s) => s.workplaceId == activeWorkplaceId).toList();
    final animateShifts =
        data.settings.shiftAnimationsEnabled &&
        !MediaQuery.of(context).disableAnimations;
    final schedule = const ScheduleService();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final planned = schedule.isWorkDay(activeSchedule, today);
    final todayShifts = scopedShifts
        .where((shift) => _sameDay(shift.date, today))
        .toList();
    final existing = todayShifts.firstOrNull;
    final starts = schedule.startAt(activeSchedule, today);
    final ends = schedule.endAt(activeSchedule, today);
    final recommendation = const RevenueRecommendationService().recommend(
      shifts: scopedShifts,
      targetDate: today,
    );
    final yesterday = today.subtract(const Duration(days: 1));
    final yesterdayShift = scopedShifts
        .where((shift) => _sameDay(shift.date, yesterday))
        .firstOrNull;
    final yesterdayStart = schedule.startAt(activeSchedule, yesterday);
    final yesterdayEnd = schedule.endAt(activeSchedule, yesterday);
    final isYesterdayOvernightActive =
        schedule.isWorkDay(activeSchedule, yesterday) &&
        yesterdayEnd.day != yesterday.day &&
        now.isAfter(yesterdayStart) &&
        now.isBefore(yesterdayEnd) &&
        yesterdayShift == null;
    final active =
        (planned &&
            !now.isBefore(starts) &&
            !now.isAfter(ends) &&
            existing == null) ||
        isYesterdayOvernightActive;
    final pendingDay = planned && now.isAfter(ends) && existing == null
        ? today
        : (schedule.isWorkDay(activeSchedule, yesterday) &&
                  yesterdayEnd.day != yesterday.day &&
                  now.isAfter(yesterdayEnd) &&
                  yesterdayShift == null
              ? yesterday
              : null);
    final completionDate = isYesterdayOvernightActive
        ? yesterday
        : (planned && existing == null ? today : pendingDay);
    final primaryGoal = modules.goalsEnabled && data.goals.isNotEmpty
        ? data.goals.first
        : null;
    return _PageScaffold(
      title: strings.home,
      actions: [
        if (modules.securityAndPrivacyEnabled)
          IconButton(
            tooltip: strings.privacyHiddenLabel,
            onPressed: () =>
                ref.read(appControllerProvider.notifier).togglePrivacyHidden(),
            icon: Icon(
              data.settings.privacyHidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          StaggeredEntrance(
            index: 0,
            child: _HomeGreeting(
              date: DateFormat.yMMMMEEEEd(
                strings.isRu ? 'ru_RU' : 'en_US',
              ).format(now),
              hour: now.hour,
              isRussian: strings.isRu,
            ),
          ),
          if (modules.multiWorkplaceEnabled) ...[
            const SizedBox(height: 14),
            StaggeredEntrance(
              index: 1,
              child: WorkplaceSwitcherBar(
                workplaces: data.workplaces,
                activeWorkplaceId: data.settings.activeWorkplaceId,
                onSelected: (id) => ref
                    .read(appControllerProvider.notifier)
                    .setActiveWorkplace(id),
                onManage: () => showWorkplacesSheet(context, ref),
                isRussian: strings.isRu,
              ),
            ),
          ],
          const SizedBox(height: 18),
          StaggeredEntrance(
            index: 2,
            child: _HeroCard(
              title: planned
                  ? (active
                        ? (strings.isRu ? 'Смена идёт' : 'Shift in progress')
                        : (strings.isRu ? 'Рабочий день' : 'Work day'))
                  : (strings.isRu ? 'Сегодня выходной' : 'Day off'),
              subtitle: planned
                  ? '${activeSchedule.start.format()} – ${activeSchedule.end.format()}'
                  : (strings.isRu
                        ? 'Следующая смена появится в календаре'
                        : 'Your next shift is in the calendar'),
              icon: planned
                  ? Icons.work_history_outlined
                  : Icons.weekend_outlined,
            ),
          ),
          const SizedBox(height: 18),
          StaggeredEntrance(
            index: 3,
            child: PayoutSummaryCard(
              data: data,
              workplaceId: activeWorkplaceId,
              onAddPayout: () => showPayoutEditor(context, data: data),
            ),
          ),
          if (modules.timerEnabled) ...[
            const SizedBox(height: 14),
            StaggeredEntrance(
              index: 4,
              child: LiveShiftTimerCard(
                data: data,
                payment: activePayment,
                onFinishTimer: (start, end, breakMins) async {
                  await showShiftEditor(
                    context,
                    data: data,
                    date: DateTime(start.year, start.month, start.day),
                    kind: planned ? ShiftKind.scheduled : ShiftKind.extra,
                    initialStart: start,
                    initialEnd: end,
                    initialBreakMinutes: breakMins,
                    onSaved: () => ref
                        .read(appControllerProvider.notifier)
                        .stopAndClearShiftTimer(),
                  );
                },
              ),
            ),
          ],
          if (modules.simulatorEnabled) ...[
            const SizedBox(height: 10),
            CraftButton(
              secondary: true,
              expand: true,
              icon: Icons.science_outlined,
              label: strings.simulatorTitle,
              onPressed: () => showWhatIfSimulatorSheet(context, ref),
            ),
          ],
          if (modules.goalsEnabled) ...[
            const SizedBox(height: 18),
            StaggeredEntrance(
              index: 4,
              child: primaryGoal != null
                  ? GoalSummaryCard(
                      goal: primaryGoal,
                      progress: finance.calculateGoalProgress(
                        primaryGoal,
                        data,
                        now,
                      ),
                      hidden: data.settings.privacyHidden,
                      isRussian: strings.isRu,
                      currency: data.settings.currency,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoalsPage(),
                        ),
                      ),
                    )
                  : CraftCard(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoalsPage(),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.flag_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              strings.goalsTitle,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Text(
                            strings.addGoal,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right_rounded, size: 20),
                        ],
                      ),
                    ),
            ),
          ],
          const SizedBox(height: 20),
          _SectionTitle(
            existing != null
                ? (strings.isRu ? 'Итоги дня' : 'Today’s result')
                : (strings.isRu ? 'Данные смены' : 'Shift details'),
          ),
          AnimatedSwitcher(
            duration: animateShifts
                ? const Duration(milliseconds: 320)
                : Duration.zero,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .04),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: completionDate != null
                ? _InlineShiftCompletionForm(
                    key: ValueKey('fill-${completionDate.toIso8601String()}'),
                    data: data,
                    date: completionDate,
                    kind: ShiftKind.scheduled,
                  )
                : todayShifts.isNotEmpty
                ? Column(
                    key: ValueKey(
                      'summary-${todayShifts.map((s) => '${s.id}-${s.updatedAt}').join("_")}',
                    ),
                    children: [
                      for (final shiftItem in todayShifts) ...[
                        _SummaryCard(shift: shiftItem, data: data),
                        if (shiftItem != todayShifts.last)
                          const SizedBox(height: 8),
                      ],
                    ],
                  )
                : CraftButton(
                    key: const ValueKey('add-shift-action'),
                    expand: true,
                    onPressed: () => showShiftEditor(
                      context,
                      data: data,
                      date: today,
                      kind: planned ? ShiftKind.scheduled : ShiftKind.extra,
                    ),
                    icon: planned
                        ? Icons.check_circle_outline
                        : Icons.add_circle_outline,
                    label: planned
                        ? strings.completeDay
                        : (strings.isRu ? 'Добавить смену' : 'Add shift'),
                  ),
          ),
          if (activePayment.trackRevenue && recommendation != null) ...[
            const SizedBox(height: 20),
            _SectionTitle(
              strings.isRu ? 'Ориентир на сегодня' : 'Today’s outlook',
            ),
            _RevenueRecommendationCard(
              recommendation: recommendation,
              data: data,
              isRussian: strings.isRu,
            ),
          ],
          const SizedBox(height: 14),
          CraftButton(
            secondary: true,
            expand: true,
            onPressed: () => showShiftEditor(
              context,
              data: data,
              date: today,
              kind: ShiftKind.extra,
            ),
            icon: Icons.add_circle_outline_rounded,
            label: strings.isRu ? 'Внеплановая смена' : 'Extra shift',
          ),
        ],
      ),
    );
  }
}

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({required this.data, super.key});
  final AppState data;

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  int _monthDirection = 1;
  String _searchQuery = '';
  Set<ShiftKind> _filterKinds = <ShiftKind>{};
  bool _bulkMode = false;
  final Set<DateTime> _selectedBulkDays = <DateTime>{};

  Future<void> _openDayActions(
    BuildContext context,
    AppState data,
    DateTime date,
    bool planned,
    List<Shift> dayShifts,
  ) async {
    if (dayShifts.isEmpty) {
      await showShiftEditor(
        context,
        data: data,
        date: date,
        kind: planned ? ShiftKind.scheduled : ShiftKind.extra,
      );
      return;
    }
    if (dayShifts.length == 1) {
      final strings = Strings(data.settings.language);
      final single = dayShifts.first;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          decoration: BoxDecoration(
            color: StyleSpec.of(ctx).surfaceOverlay,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(StyleSpec.of(ctx).outerRadius),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.all(StyleSpec.of(ctx).cardPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    DateFormat.yMMMMd(
                      strings.isRu ? 'ru_RU' : 'en_US',
                    ).format(date),
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  _HistoryRow(
                    shift: single,
                    data: data,
                    onTap: () {
                      Navigator.pop(ctx);
                      showShiftEditor(
                        context,
                        data: data,
                        date: date,
                        kind: single.kind,
                        existing: single,
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  CraftButton(
                    secondary: true,
                    expand: true,
                    icon: Icons.add_rounded,
                    label: strings.addAnotherShift,
                    onPressed: () {
                      Navigator.pop(ctx);
                      showShiftEditor(
                        context,
                        data: data,
                        date: date,
                        kind: ShiftKind.extra,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return;
    }
    final strings = Strings(data.settings.language);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: StyleSpec.of(ctx).surfaceOverlay,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(StyleSpec.of(ctx).outerRadius),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.all(StyleSpec.of(ctx).cardPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${strings.splitShiftsDayTitle} · ${DateFormat.MMMd(strings.isRu ? 'ru_RU' : 'en_US').format(date)}',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                for (final s in dayShifts) ...[
                  _HistoryRow(
                    shift: s,
                    data: data,
                    onTap: () {
                      Navigator.pop(ctx);
                      showShiftEditor(
                        context,
                        data: data,
                        date: date,
                        kind: s.kind,
                        existing: s,
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                CraftButton(
                  secondary: true,
                  expand: true,
                  icon: Icons.add_rounded,
                  label: strings.addAnotherShift,
                  onPressed: () {
                    Navigator.pop(ctx);
                    showShiftEditor(
                      context,
                      data: data,
                      date: date,
                      kind: ShiftKind.extra,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _applyBulkKind(AppState data, Schedule activeSchedule) async {
    if (_selectedBulkDays.isEmpty) return;
    final strings = Strings(data.settings.language);
    final selectedKind = await showCraftSelectorSheet<ShiftKind>(
      context: context,
      title: strings.bulkApplyAction,
      subtitle: strings.bulkSelectedCount(_selectedBulkDays.length),
      items: [
        for (final k in ShiftKind.values)
          CraftOptionItem<ShiftKind>(
            value: k,
            title: strings.shiftKindName(k),
            icon: k.isWorking ? Icons.work_outline_rounded : Icons.event_busy_outlined,
          ),
      ],
    );
    if (selectedKind == null) return;
    final now = DateTime.now();
    const scheduleService = ScheduleService();
    const finance = FinanceService();
    final payment = finance.paymentForWorkplace(
      data,
      data.settings.featureModules.multiWorkplaceEnabled
          ? data.settings.activeWorkplaceId
          : null,
    );
    final batch = <Shift>[];
    for (final day in _selectedBulkDays) {
      final start = scheduleService.startAt(activeSchedule, day);
      final end = scheduleService.endAt(activeSchedule, day);
      final hrs = selectedKind.isWorking
          ? (end.difference(start).inMinutes / 60.0).clamp(0.0, 24.0)
          : 0.0;
      final earn = finance.earnings(
        revenueMinor: 0,
        payment: payment,
        kind: selectedKind,
        workedHours: hrs,
      );
      batch.add(
        Shift(
          id: 'bulk-${day.year}-${day.month}-${day.day}-${now.microsecondsSinceEpoch}',
          date: day,
          kind: selectedKind,
          actualStart: start,
          actualEnd: end,
          colleagueIds: const [],
          revenueMinor: 0,
          earningsMinor: earn,
          comment: '',
          workplaceId: data.settings.featureModules.multiWorkplaceEnabled
              ? data.settings.activeWorkplaceId
              : null,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    await ref.read(appControllerProvider.notifier).bulkSaveShifts(batch);
    if (mounted) {
      setState(() {
        _bulkMode = false;
        _selectedBulkDays.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final activeWorkplaceId = modules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    final activeSchedule = const FinanceService().scheduleForWorkplace(
      data,
      activeWorkplaceId,
    );
    final scopedShifts = activeWorkplaceId == null
        ? data.shifts
        : data.shifts.where((s) => s.workplaceId == activeWorkplaceId).toList();
    final animateShifts =
        data.settings.shiftAnimationsEnabled &&
        !MediaQuery.of(context).disableAnimations;
    final schedule = const ScheduleService();
    final first = DateTime(month.year, month.month, 1);
    final leading = first.weekday - 1;
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    final days = List<Widget>.generate(leading + lastDay, (index) {
      if (index < leading) return const SizedBox.shrink();
      final date = DateTime(month.year, month.month, index - leading + 1);
      final dayShifts = scopedShifts
          .where((item) => _sameDay(item.date, date))
          .toList();
      final shift = dayShifts.firstOrNull;
      final planned = schedule.isWorkDay(activeSchedule, date);
      final today = _sameDay(date, DateTime.now());
      final isBulkSelected = _selectedBulkDays.any((d) => _sameDay(d, date));
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          if (_bulkMode) {
            setState(() {
              final existingDay = _selectedBulkDays
                  .where((d) => _sameDay(d, date))
                  .firstOrNull;
              if (existingDay != null) {
                _selectedBulkDays.remove(existingDay);
              } else {
                _selectedBulkDays.add(date);
              }
            });
            return;
          }
          _openDayActions(context, data, date, planned, dayShifts);
        },
        child: AnimatedScale(
          duration: animateShifts
              ? const Duration(milliseconds: 260)
              : Duration.zero,
          scale: shift == null && !isBulkSelected ? 0.94 : 1,
          curve: Curves.easeOutBack,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: animateShifts
                      ? const Duration(milliseconds: 280)
                      : Duration.zero,
                  curve: Curves.easeOutCubic,
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isBulkSelected
                        ? Theme.of(context).colorScheme.primary
                        : shift != null
                        ? Theme.of(context).colorScheme.primaryContainer
                        : planned
                        ? Theme.of(context).colorScheme.secondaryContainer
                        : null,
                    borderRadius: BorderRadius.circular(14),
                    border: today
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          )
                        : null,
                  ),
                  child: Text(
                    '${date.day}',
                    style: TextStyle(
                      color: isBulkSelected
                          ? Theme.of(context).colorScheme.onPrimary
                          : null,
                      fontWeight: shift != null || today || isBulkSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ),
                if (dayShifts.length > 1)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.tertiary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '×${dayShifts.length}',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Theme.of(context).colorScheme.onTertiary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    });
    final history =
        scopedShifts
            .where((item) {
              if (item.date.year != month.year ||
                  item.date.month != month.month) {
                return false;
              }
              if (_filterKinds.isNotEmpty &&
                  !_filterKinds.contains(item.kind)) {
                return false;
              }
              if (_searchQuery.trim().isNotEmpty) {
                final q = _searchQuery.trim().toLowerCase();
                final matchComment = item.comment.toLowerCase().contains(q);
                final matchDay = '${item.date.day}'.contains(q);
                if (!matchComment && !matchDay) return false;
              }
              return true;
            })
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return _PageScaffold(
      title: strings.calendar,
      actions: [
        IconButton(
          tooltip: strings.bulkSelectMode,
          onPressed: () => setState(() {
            _bulkMode = !_bulkMode;
            if (!_bulkMode) _selectedBulkDays.clear();
          }),
          icon: Icon(
            _bulkMode ? Icons.checklist_rtl_rounded : Icons.checklist_rounded,
          ),
        ),
        if (modules.simulatorEnabled)
          IconButton(
            tooltip: strings.simulatorTitle,
            onPressed: () =>
                showWhatIfSimulatorSheet(context, ref, initialMonth: month),
            icon: const Icon(Icons.science_outlined),
          ),
        if (modules.scheduleShareEnabled)
          IconButton(
            tooltip: strings.isRu ? 'Поделиться графиком' : 'Share schedule',
            onPressed: () =>
                showScheduleShareSheet(context, ref, month: month),
            icon: const Icon(Icons.ios_share_rounded),
          ),
        IconButton(
          onPressed: () => showShiftEditor(
            context,
            data: data,
            date: DateTime.now(),
            kind: ShiftKind.extra,
          ),
          icon: const Icon(Icons.add),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          if (modules.multiWorkplaceEnabled) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: WorkplaceSwitcherBar(
                workplaces: data.workplaces,
                activeWorkplaceId: data.settings.activeWorkplaceId,
                onSelected: (id) => ref
                    .read(appControllerProvider.notifier)
                    .setActiveWorkplace(id),
                onManage: () => showWorkplacesSheet(context, ref),
                isRussian: strings.isRu,
              ),
            ),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () => setState(() {
                  _monthDirection = -1;
                  month = DateTime(month.year, month.month - 1);
                }),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  DateFormat.yMMMM(
                    strings.isRu ? 'ru_RU' : 'en_US',
                  ).format(month),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => setState(() {
                  _monthDirection = 1;
                  month = DateTime(month.year, month.month + 1);
                }),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children:
                (strings.isRu
                        ? ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс']
                        : ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'])
                    .map(
                      (item) => Expanded(
                        child: Center(
                          child: Text(
                            item,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                      ),
                    )
                    .toList(),
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: animateShifts
                ? const Duration(milliseconds: 300)
                : Duration.zero,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position:
                    Tween<Offset>(
                      begin: Offset(_monthDirection * .08, 0),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                child: child,
              ),
            ),
            child: GridView.count(
              key: ValueKey('${month.year}-${month.month}'),
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4,
              crossAxisSpacing: 0,
              children: days,
            ),
          ),
          const SizedBox(height: 14),
          if (_bulkMode) ...[
            CraftCard(
              elevated: true,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.bulkSelectedCount(_selectedBulkDays.length),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selectedBulkDays.clear()),
                    child: Text(strings.bulkClearSelection),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _selectedBulkDays.isEmpty
                        ? null
                        : () => _applyBulkKind(data, activeSchedule),
                    child: Text(strings.bulkApplyAction),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          _CalendarLegend(isRussian: strings.isRu),
          const SizedBox(height: 28),
          Text(
            strings.isRu ? 'Завершённые смены' : 'Completed shifts',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (modules.advancedAnalyticsEnabled) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: strings.isRu
                          ? 'Поиск по числу или комментарию'
                          : 'Search by day or note',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CraftButton(
                  secondary: _filterKinds.isEmpty,
                  icon: Icons.filter_list_rounded,
                  label: _filterKinds.isEmpty
                      ? (strings.isRu ? 'Фильтр' : 'Filter')
                      : '${_filterKinds.length}',
                  onPressed: () async {
                    final selected =
                        await showCraftMultiSelectorSheet<ShiftKind>(
                          context: context,
                          title: strings.isRu ? 'Типы смен' : 'Shift kinds',
                          items: [
                            for (final k in ShiftKind.values)
                              CraftOptionItem<ShiftKind>(
                                value: k,
                                title: strings.shiftKindName(k),
                                icon: k.isWorking
                                    ? Icons.work_outline_rounded
                                    : Icons.event_busy_outlined,
                              ),
                          ],
                          initialSelected: _filterKinds,
                          applyLabel: strings.isRu ? 'Применить' : 'Apply',
                          clearLabel: strings.bulkClearSelection,
                        );
                    if (selected != null) {
                      setState(() => _filterKinds = selected);
                    }
                  },
                ),
              ],
            ),
            if (_filterKinds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final k in _filterKinds)
                    InputChip(
                      label: Text(strings.shiftKindName(k)),
                      onDeleted: () => setState(() => _filterKinds.remove(k)),
                    ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 10),
          if (history.isEmpty)
            _EmptyCard(
              text: strings.isRu
                  ? 'В этом месяце пока нет записей.'
                  : 'No completed shifts this month.',
            ),
          ...history.map(
            (shift) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _HistoryRow(
                shift: shift,
                data: data,
                onTap: () => showShiftEditor(
                  context,
                  data: data,
                  date: shift.date,
                  kind: shift.kind,
                  existing: shift,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({required this.data, super.key});
  final AppState data;

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  int range = 1;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final activeWorkplaceId = modules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    const finance = FinanceService();
    final activePayment = finance.paymentForWorkplace(
      data,
      activeWorkplaceId,
    );
    final now = DateTime.now();
    final from = switch (range) {
      0 => now.subtract(const Duration(days: 7)),
      1 => DateTime(now.year, now.month, 1),
      _ => DateTime(now.year, 1, 1),
    };
    final shifts = data.shifts
        .where(
          (item) =>
              (activeWorkplaceId == null ||
                  item.workplaceId == activeWorkplaceId) &&
              !item.date.isBefore(DateTime(from.year, from.month, from.day)),
        )
        .toList();
    final workingShifts = shifts.where((s) => s.kind.isWorking).toList();
    final revenue = workingShifts.fold<int>(
      0,
      (sum, item) => sum + item.revenueMinor,
    );
    final earnings = shifts.fold<int>(
      0,
      (sum, item) => sum + item.earningsMinor,
    );
    final activeSchedule = finance.scheduleForWorkplace(
      data,
      activeWorkplaceId,
    );
    final monthStart = DateTime(now.year, now.month, 1);
    final nextMonthStart = DateTime(now.year, now.month + 1, 1);
    final prevMonthStart = DateTime(now.year, now.month - 1, 1);
    final thisMonthShifts = data.shifts.where((s) {
      if (activeWorkplaceId != null && s.workplaceId != activeWorkplaceId) {
        return false;
      }
      return !s.date.isBefore(monthStart) && s.date.isBefore(nextMonthStart);
    }).toList();
    final prevMonthEarnings = data.shifts
        .where((s) {
          if (activeWorkplaceId != null && s.workplaceId != activeWorkplaceId) {
            return false;
          }
          return !s.date.isBefore(prevMonthStart) &&
              s.date.isBefore(monthStart);
        })
        .fold<int>(0, (sum, s) => sum + s.earningsMinor);
    final thisMonthEarnings = thisMonthShifts.fold<int>(
      0,
      (sum, s) => sum + s.earningsMinor,
    );
    final workingThisMonth = thisMonthShifts
        .where((s) => s.kind.isWorking && s.earningsMinor > 0)
        .toList();
    final avgPerShiftMinor = workingThisMonth.isEmpty
        ? activePayment.dailyRateMinor
        : (workingThisMonth.fold<int>(0, (s, e) => s + e.earningsMinor) /
                  workingThisMonth.length)
              .round();
    const scheduleService = ScheduleService();
    var remainingScheduledShifts = 0;
    for (
      var d = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
      d.isBefore(nextMonthStart);
      d = d.add(const Duration(days: 1))
    ) {
      final hasShift = thisMonthShifts.any(
        (s) =>
            s.date.year == d.year &&
            s.date.month == d.month &&
            s.date.day == d.day,
      );
      if (!hasShift && scheduleService.isWorkDay(activeSchedule, d)) {
        remainingScheduledShifts++;
      }
    }
    final monthForecastMinor =
        thisMonthEarnings + remainingScheduledShifts * avgPerShiftMinor;
    final prevDeltaPercent = prevMonthEarnings > 0
        ? ((thisMonthEarnings - prevMonthEarnings) / prevMonthEarnings * 100)
        : null;
    final taxBreakdown = finance.calculateTax(earnings, activePayment);
    // Суммарные отработанные часы за период (с учётом перерыва)
    final totalHours = workingShifts.fold<double>(
      0.0,
      (sum, s) => sum + s.durationHours,
    );
    final points = <int, int>{};
    for (final shift in shifts) {
      final int key = switch (range) {
        0 =>
          shift.date
              .difference(DateTime(from.year, from.month, from.day))
              .inDays,
        1 => shift.date.day,
        _ => shift.date.month,
      };
      points.update(
        key,
        (value) => value + shift.earningsMinor,
        ifAbsent: () => shift.earningsMinor,
      );
    }
    final entries = points.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return _PageScaffold(
      title: strings.statistics,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          SegmentedButton<int>(
            segments: [
              ButtonSegment(
                value: 0,
                label: Text(strings.isRu ? 'Неделя' : 'Week'),
              ),
              ButtonSegment(
                value: 1,
                label: Text(strings.isRu ? 'Месяц' : 'Month'),
              ),
              ButtonSegment(
                value: 2,
                label: Text(strings.isRu ? 'Год' : 'Year'),
              ),
            ],
            selected: {range},
            onSelectionChanged: (set) => setState(() => range = set.first),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final scaledText = MediaQuery.textScalerOf(context).scale(16);
              final stackCards = constraints.maxWidth < 350 || scaledText > 21;
              final cardWidth = stackCards
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (activePayment.trackRevenue)
                    SizedBox(
                      width: cardWidth,
                      child: _MetricCard(
                        label: strings.revenue,
                        value: money(data, revenue),
                        icon: Icons.point_of_sale_rounded,
                        hidden: data.settings.privacyHidden,
                      ),
                    ),
                  SizedBox(
                    width: activePayment.trackRevenue
                        ? cardWidth
                        : constraints.maxWidth,
                    child: _MetricCard(
                      label: strings.earnings,
                      value: money(data, earnings),
                      icon: Icons.savings_outlined,
                      hidden: data.settings.privacyHidden,
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth,
                    child: _MetricCard(
                      label: strings.workedHours,
                      value: strings.hoursLabel(totalHours),
                      icon: Icons.schedule_rounded,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          CraftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.trending_up_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.isRu
                            ? 'Прогноз месяца и сравнение'
                            : 'Month Forecast & Comparison',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _SummaryLine(
                  label: strings.isRu
                      ? 'Осталось смен по графику'
                      : 'Scheduled shifts left',
                  value: '$remainingScheduledShifts',
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: strings.isRu ? 'Прогноз на конец месяца' : 'Month-end forecast',
                  value: money(data, monthForecastMinor),
                  emphasized: true,
                  hidden: data.settings.privacyHidden,
                ),
                const SizedBox(height: 6),
                _SummaryLine(
                  label: strings.isRu ? 'Прошлый месяц (итого)' : 'Previous month (total)',
                  value: prevDeltaPercent == null
                      ? money(data, prevMonthEarnings)
                      : '${money(data, prevMonthEarnings)} (${prevDeltaPercent >= 0 ? '+' : ''}${prevDeltaPercent.toStringAsFixed(0)}%)',
                  hidden: data.settings.privacyHidden,
                ),
              ],
            ),
          ),
          if (modules.reportsAndTaxEnabled) ...[
            const SizedBox(height: 16),
            if (activePayment.taxMode != TaxMode.none) ...[
              CraftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.account_balance_outlined,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${strings.taxSettingsTitle} · ${strings.taxModeName(activePayment.taxMode)}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _SummaryLine(
                      label: strings.grossAmount,
                      value: money(data, taxBreakdown.grossMinor),
                      hidden: data.settings.privacyHidden,
                    ),
                    const SizedBox(height: 6),
                    _SummaryLine(
                      label: strings.taxAmount,
                      value: money(data, taxBreakdown.taxMinor),
                      hidden: data.settings.privacyHidden,
                    ),
                    const Divider(height: 18),
                    _SummaryLine(
                      label: strings.netAmount,
                      value: money(data, taxBreakdown.netMinor),
                      emphasized: true,
                      hidden: data.settings.privacyHidden,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            CraftButton(
              secondary: true,
              expand: true,
              icon: Icons.picture_as_pdf_outlined,
              label: strings.exportReport,
              onPressed: () => showReportsSheet(context, ref),
            ),
          ],
          if (modules.expensesEnabled) ...[
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final fromDay = DateTime(from.year, from.month, from.day);
                final periodExpenses = data.expenses
                    .where((e) {
                      if (activeWorkplaceId != null &&
                          e.workplaceId != activeWorkplaceId) {
                        return false;
                      }
                      return !e.date.isBefore(fromDay);
                    })
                    .fold<int>(0, (sum, e) => sum + e.amountMinor);
                final netAfterExpenses =
                    (taxBreakdown.netMinor - periodExpenses) < 0
                    ? 0
                    : (taxBreakdown.netMinor - periodExpenses);
                return CraftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              strings.isRu ? 'Рабочие расходы' : 'Work expenses',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => showExpensesSheet(
                              context,
                              ref,
                              initialMonth: monthStart,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: Text(strings.isRu ? 'Открыть' : 'Open'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _SummaryLine(
                        label: strings.isRu
                            ? 'Расходы за период'
                            : 'Period expenses',
                        value: money(data, periodExpenses),
                        hidden: data.settings.privacyHidden,
                      ),
                      const SizedBox(height: 6),
                      _SummaryLine(
                        label: strings.isRu
                            ? 'Чистыми после расходов'
                            : 'Net after expenses',
                        value: money(data, netAfterExpenses),
                        emphasized: true,
                        hidden: data.settings.privacyHidden,
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          if (modules.advancedAnalyticsEnabled) ...[
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final weekdays = finance.weekdayBreakdown(
                  data,
                  from: from,
                  workplaceId: activeWorkplaceId,
                );
                final colleagues = finance.colleagueBreakdown(
                  data,
                  from: from,
                  workplaceId: activeWorkplaceId,
                );
                final dayLabels = strings.isRu
                    ? const {
                        1: 'Пн',
                        2: 'Вт',
                        3: 'Ср',
                        4: 'Чт',
                        5: 'Пт',
                        6: 'Сб',
                        7: 'Вс',
                      }
                    : const {
                        1: 'Mo',
                        2: 'Tu',
                        3: 'We',
                        4: 'Th',
                        5: 'Fr',
                        6: 'Sa',
                        7: 'Su',
                      };
                return Column(
                  children: [
                    if (weekdays.isNotEmpty)
                      CraftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.isRu
                                  ? 'Эффективность по дням недели'
                                  : 'Weekday breakdown',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 10),
                            for (final e in weekdays.entries) ...[
                              _SummaryLine(
                                label:
                                    '${dayLabels[e.key] ?? ''} · ${e.value.shiftsCount} ${strings.isRu ? 'см.' : 'sh.'}',
                                value: activePayment.trackRevenue
                                    ? '${money(data, e.value.averageRevenueMinor)} / ${money(data, e.value.averageEarningsMinor)}'
                                    : money(data, e.value.averageEarningsMinor),
                                hidden: data.settings.privacyHidden,
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),
                    if (colleagues.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      CraftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.isRu
                                  ? 'Средняя выручка с коллегами'
                                  : 'Average revenue with colleagues',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 10),
                            for (final c in colleagues.take(5)) ...[
                              _SummaryLine(
                                label:
                                    '${c.colleague.name} (${c.shiftsCount})',
                                value: activePayment.trackRevenue
                                    ? money(data, c.averageRevenueMinor)
                                    : money(data, c.averageEarningsMinor),
                                hidden: data.settings.privacyHidden,
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: SizedBox(
                height: 210,
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          strings.isRu
                              ? 'Нет данных за выбранный период'
                              : 'No data for this period',
                        ),
                      )
                    : BarChart(
                        BarChartData(
                          borderData: FlBorderData(show: false),
                          gridData: const FlGridData(show: false),
                          titlesData: const FlTitlesData(show: false),
                          barGroups: entries.asMap().entries.map((entry) {
                            return BarChartGroupData(
                              x: entry.key,
                              barRods: [
                                BarChartRodData(
                                  toY: entry.value.value / 100,
                                  color: Theme.of(context).colorScheme.primary,
                                  width: 14,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _InfoCard(
            icon: Icons.event_available_outlined,
            title: strings.isRu
                ? '${shifts.length} смен'
                : '${shifts.length} shifts',
            text: shifts.isEmpty
                ? (strings.isRu
                      ? 'Добавьте первую завершённую смену.'
                      : 'Add your first completed shift.')
                : (strings.isRu
                      ? 'Средний заработок: ${money(data, earnings ~/ shifts.length)}'
                      : 'Average earnings: ${money(data, earnings ~/ shifts.length)}'),
          ),
          const SizedBox(height: 20),
          _PayoutsSection(
            data: data,
            controller: ref.read(appControllerProvider.notifier),
          ),
        ],
      ),
    );
  }
}

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({required this.data, super.key});
  final AppState data;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  late final Future<PackageInfo> _packageInfoFuture =
      PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final controller = ref.read(appControllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    return _PageScaffold(
      title: strings.profile,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          _WorkProfileHeader(data: data, isRussian: strings.isRu),
          const SizedBox(height: 22),
          _SectionTitle(strings.appModulesTitle),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              strings.appModulesSubtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _SettingsSwitch(
            value: modules.reportsAndTaxEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(reportsAndTaxEnabled: value),
            ),
            icon: Icons.picture_as_pdf_outlined,
            title: strings.moduleReportsAndTax,
            subtitle: strings.exportReport,
          ),
          _SettingsSwitch(
            value: modules.goalsEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(goalsEnabled: value),
            ),
            icon: Icons.flag_outlined,
            title: strings.moduleGoals,
            subtitle: strings.goalsTitle,
          ),
          _SettingsSwitch(
            value: modules.multiWorkplaceEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(multiWorkplaceEnabled: value),
            ),
            icon: Icons.storefront_outlined,
            title: strings.moduleMultiWorkplace,
            subtitle: strings.workplacesTitle,
          ),
          _SettingsSwitch(
            value: modules.absencesAndOvertimeEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(absencesAndOvertimeEnabled: value),
            ),
            icon: Icons.timelapse_rounded,
            title: strings.moduleAbsencesAndOvertime,
            subtitle: strings.isRu
                ? 'Больничные, отпуск, перерывы и доплаты'
                : 'Sick leave, vacation, breaks & bonuses',
          ),
          _SettingsSwitch(
            value: modules.securityAndPrivacyEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(securityAndPrivacyEnabled: value),
            ),
            icon: Icons.shield_outlined,
            title: strings.moduleSecurityAndPrivacy,
            subtitle: strings.securityTitle,
          ),
          _SettingsSwitch(
            value: modules.expensesEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(expensesEnabled: value),
            ),
            icon: Icons.receipt_long_outlined,
            title: strings.isRu ? 'Рабочие расходы' : 'Work expenses',
            subtitle: strings.isRu
                ? 'Дорога, обеды, форма и чистый итог'
                : 'Transport, meals, uniform & net total',
          ),
          _SettingsSwitch(
            value: modules.scheduleShareEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(scheduleShareEnabled: value),
            ),
            icon: Icons.ios_share_rounded,
            title: strings.isRu ? 'Экспорт графика' : 'Schedule export',
            subtitle: strings.isRu
                ? '.ics для календаря, PNG-карточка и текст'
                : '.ics calendar, PNG card & text',
          ),
          _SettingsSwitch(
            value: modules.homeWidgetEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(homeWidgetEnabled: value),
            ),
            icon: Icons.widgets_outlined,
            title: strings.isRu ? 'Виджет рабочего стола' : 'Home screen widget',
            subtitle: strings.isRu
                ? 'Следующая смена и выплата на экране'
                : 'Next shift & payout on Android home screen',
          ),
          _SettingsSwitch(
            value: modules.advancedAnalyticsEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(advancedAnalyticsEnabled: value),
            ),
            icon: Icons.insights_outlined,
            title: strings.isRu ? 'Глубокая аналитика и поиск' : 'Deep analytics & search',
            subtitle: strings.isRu
                ? 'Дни недели, коллеги и фильтр смен'
                : 'Weekdays, colleagues & shift search',
          ),
          _SettingsSwitch(
            value: modules.simulatorEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(simulatorEnabled: value),
            ),
            icon: Icons.science_outlined,
            title: strings.moduleSimulator,
            subtitle: strings.simulatorSubtitle,
          ),
          _SettingsSwitch(
            value: modules.timerEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(timerEnabled: value),
            ),
            icon: Icons.timer_outlined,
            title: strings.moduleTimer,
            subtitle: strings.isRu
                ? 'Таймер смены с паузами и живым заработком'
                : 'Live shift timer with breaks and earnings',
          ),
          _SettingsSwitch(
            value: modules.recurringExpensesEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(recurringExpensesEnabled: value),
            ),
            icon: Icons.autorenew_rounded,
            title: strings.moduleRecurringExpenses,
            subtitle: strings.isRu
                ? 'Авто-расходы за смену и раз в месяц'
                : 'Auto-expenses per shift or monthly',
          ),
          if (modules.expensesEnabled)
            _SettingsTile(
              icon: Icons.receipt_long_outlined,
              title: strings.isRu ? 'Рабочие расходы' : 'Work expenses',
              subtitle: strings.isRu
                  ? 'Добавить, изменить или настроить авто-расходы'
                  : 'Add, edit or configure auto-expenses',
              onTap: () => showExpensesSheet(context, ref),
            ),
          if (modules.simulatorEnabled)
            _SettingsTile(
              icon: Icons.science_outlined,
              title: strings.simulatorTitle,
              subtitle: strings.simulatorSubtitle,
              onTap: () => showWhatIfSimulatorSheet(context, ref),
            ),
          if (modules.homeWidgetEnabled)
            _SettingsTile(
              icon: Icons.widgets_outlined,
              title: strings.isRu ? 'Приватность виджета' : 'Widget privacy',
              subtitle: switch (data.settings.widgetPrivacyMode) {
                WidgetPrivacyMode.respectPrivacy =>
                  strings.isRu ? 'Прятать суммы при «глазе»/PIN' : 'Respect eye/PIN privacy',
                WidgetPrivacyMode.alwaysShow =>
                  strings.isRu ? 'Показывать всё' : 'Always show everything',
                WidgetPrivacyMode.scheduleOnly =>
                  strings.isRu ? 'Только расписание' : 'Schedule only',
              },
              onTap: () => _selectWidgetPrivacyMode(context, data, controller),
            ),
          const SizedBox(height: 18),
          _SectionTitle(strings.isRu ? 'Оформление' : 'Appearance'),
          _SettingsTile(
            icon: Icons.currency_exchange_rounded,
            title: strings.isRu ? 'Валюта' : 'Currency',
            subtitle:
                '${data.settings.currency.symbol} ${data.settings.currency.code} · ${strings.isRu ? data.settings.currency.labelRu : data.settings.currency.labelEn}',
            onTap: () => _selectCurrency(context, data, controller),
          ),
          _SettingsTile(
            icon: Icons.language,
            title: strings.isRu ? 'Язык' : 'Language',
            subtitle: data.settings.language == AppLanguage.russian
                ? 'Русский'
                : 'English',
            onTap: () => _selectLanguage(context, data, controller),
          ),
          _SettingsTile(
            icon: Icons.palette_outlined,
            title: strings.isRu ? 'Цветовая палитра' : 'Color palette',
            subtitle: _themeName(data.settings.themeMode, strings.isRu),
            onTap: () => _selectTheme(context, data, controller),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: AppDesignStyle.values.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              mainAxisExtent: 108,
            ),
            itemBuilder: (context, i) {
              final style = AppDesignStyle.values[i];
              return StylePreviewTile(
                style: style,
                scheme: scheme,
                brightness: brightness,
                selected: data.settings.designStyle == style,
                subtitle: strings.designStyleDescription(style),
                onTap: () => controller.updateSettings(
                  data.settings.copyWith(designStyle: style),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          LauncherAndWidgetsSection(data: data),
          const SizedBox(height: 12),
          _SettingsSwitch(
            value: data.settings.shiftAnimationsEnabled,
            onChanged: (value) => controller.updateSettings(
              data.settings.copyWith(shiftAnimationsEnabled: value),
            ),
            icon: Icons.animation_rounded,
            title: strings.isRu ? 'Анимации смен' : 'Shift animations',
            subtitle: strings.isRu
                ? 'Плавное переключение дат и заполнение смен'
                : 'Animate date changes and completed shifts',
          ),
          _SettingsSwitch(
            value: data.settings.notificationsEnabled,
            onChanged: (value) => controller.updateSettings(
              data.settings.copyWith(notificationsEnabled: value),
            ),
            icon: Icons.notifications_outlined,
            title: strings.isRu
                ? 'Напоминание в конце смены'
                : 'End-of-shift reminder',
            subtitle: strings.isRu
                ? 'Повтор каждые 30 минут, пока смена не заполнена'
                : 'Every 30 minutes until the shift is completed',
          ),
          _SettingsSwitch(
            value: data.settings.payoutNotificationsEnabled,
            onChanged: (value) => controller.updateSettings(
              data.settings.copyWith(payoutNotificationsEnabled: value),
            ),
            icon: Icons.paid_outlined,
            title: strings.payoutNotifications,
            subtitle: strings.payoutNotificationsSubtitle,
          ),
          _SettingsSwitch(
            value: data.settings.adaptiveSalaryEnabled,
            onChanged: (value) => controller.updateSettings(
              data.settings.copyWith(adaptiveSalaryEnabled: value),
            ),
            icon: Icons.tune_rounded,
            title: strings.isRu ? 'Адаптивная зарплата' : 'Adaptive salary',
            subtitle: strings.isRu
                ? 'Пересчёт смен по фактической выплате'
                : 'Recalculate shifts from actual payout',
          ),
          if (modules.securityAndPrivacyEnabled) ...[
            const SizedBox(height: 18),
            _SectionTitle(strings.securityTitle),
            _SettingsSwitch(
              value: data.settings.privacyHidden,
              onChanged: (_) => controller.togglePrivacyHidden(),
              icon: Icons.visibility_off_outlined,
              title: strings.privacyHiddenLabel,
              subtitle: strings.isRu
                  ? 'Маскирует суммы на экранах как •••• ${data.settings.currency.symbol}'
                  : 'Masks amounts on screens as •••• ${data.settings.currency.symbol}',
            ),
            _SettingsSwitch(
              value: data.settings.appLockEnabled,
              onChanged: (value) async {
                final lockService = AppLockService();
                if (value) {
                  final hasPin = await lockService.hasPin();
                  if (!hasPin && context.mounted) {
                    final saved = await showPinSetupDialog(
                      context,
                      isRussian: strings.isRu,
                      lockService: lockService,
                    );
                    if (!saved) return;
                  }
                }
                await controller.setAppLockEnabled(value);
              },
              icon: Icons.lock_outline_rounded,
              title: strings.appLockLabel,
              subtitle: strings.isRu
                  ? 'Запрашивает 4-значный код при входе'
                  : 'Requires a 4-digit PIN on launch',
            ),
            if (data.settings.appLockEnabled) ...[
              _SettingsSwitch(
                value: data.settings.biometricsEnabled,
                onChanged: controller.setBiometricsEnabled,
                icon: Icons.fingerprint_rounded,
                title: strings.biometricsLabel,
                subtitle: strings.isRu
                    ? 'Face ID / отпечаток пальца'
                    : 'Face ID / fingerprint unlock',
              ),
              _SettingsTile(
                icon: Icons.password_rounded,
                title: strings.setupPinTitle,
                subtitle: strings.isRu ? 'Изменить PIN-код' : 'Change PIN',
                onTap: () => showPinSetupDialog(
                  context,
                  isRussian: strings.isRu,
                  lockService: AppLockService(),
                ),
              ),
            ],
          ],
          const SizedBox(height: 18),
          _SectionTitle(strings.isRu ? 'Работа' : 'Work'),
          if (modules.multiWorkplaceEnabled)
            _SettingsTile(
              icon: Icons.storefront_outlined,
              title: strings.workplacesTitle,
              subtitle: strings.isRu
                  ? '${data.workplaces.length} точек'
                  : '${data.workplaces.length} workplaces',
              onTap: () => showWorkplacesSheet(context, ref),
            ),
          if (modules.goalsEnabled)
            _SettingsTile(
              icon: Icons.flag_outlined,
              title: strings.goalsTitle,
              subtitle: strings.isRu
                  ? '${data.goals.length} целей'
                  : '${data.goals.length} goals',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const GoalsPage()),
              ),
            ),
          if (modules.reportsAndTaxEnabled)
            _SettingsTile(
              icon: Icons.picture_as_pdf_outlined,
              title: strings.exportReport,
              subtitle: strings.taxModeName(data.payment.taxMode),
              onTap: () => showReportsSheet(context, ref),
            ),
          _SettingsTile(
            icon: Icons.schedule,
            title: strings.isRu ? 'График' : 'Schedule',
            subtitle:
                '${_scheduleName(data.schedule.type, strings.isRu)} · ${data.schedule.start.format()}–${data.schedule.end.format()}',
            onTap: () => _editSchedule(context, data, controller),
          ),
          _SettingsTile(
            icon: Icons.payments_outlined,
            title: strings.isRu ? 'Ставка и выплаты' : 'Pay and payouts',
            subtitle: _paymentSubtitle(data, strings),
            onTap: () => _editPayment(context, data, controller),
          ),
          _SettingsTile(
            icon: Icons.functions_rounded,
            title: strings.formulaBuilderTitle,
            subtitle: data.payment.salaryMode == SalaryCalculationMode.customFormula
                ? (data.payment.customFormula ?? strings.salaryModeCustomFormula)
                : strings.salaryModeName(data.payment.salaryMode),
            onTap: () async {
              final updated = await showFormulaBuilderSheet(
                context,
                initialPayment: data.payment,
                currency: data.settings.currency,
                isRussian: strings.isRu,
                privacyHidden: data.settings.privacyHidden,
              );
              if (updated != null) {
                await controller.updatePayment(updated);
              }
            },
          ),
          _SettingsTile(
            icon: Icons.people_outline,
            title: strings.isRu ? 'Коллеги' : 'Colleagues',
            subtitle: strings.isRu
                ? '${data.colleagues.length} в справочнике'
                : '${data.colleagues.length} in directory',
            onTap: () => _manageColleagues(context, controller),
          ),
          const SizedBox(height: 18),
          _SectionTitle(
            strings.isRu ? 'Поддержка проекта' : 'Support the project',
          ),
          _SettingsTile(
            icon: Icons.star_rounded,
            title: strings.rateApp,
            subtitle: strings.rateAppSubtitle,
            onTap: () => _showRatingDialog(context, strings, controller, data),
          ),
          _SettingsTile(
            icon: Icons.volunteer_activism_outlined,
            title: strings.isRu
                ? 'Поддержать разработку'
                : 'Support development',
            subtitle: strings.isRu
                ? 'BTC, ETH, SOL и USDT (Solana)'
                : 'BTC, ETH, SOL, and USDT (Solana)',
            onTap: () => _showSupport(context, strings.isRu),
          ),
          const SizedBox(height: 18),
          _SectionTitle(strings.isRu ? 'Данные' : 'Data'),
          _SettingsTile(
            icon: Icons.upload_file_outlined,
            title: strings.isRu ? 'Экспорт backup' : 'Export backup',
            subtitle: strings.isRu
                ? 'JSON-файл без шифрования'
                : 'Unencrypted JSON file',
            onTap: () => _export(context, controller, strings.isRu),
          ),
          _SettingsTile(
            icon: Icons.backup_outlined,
            title: strings.isRu
                ? 'Автокопия перед обновлением'
                : 'Automatic pre-update backup',
            subtitle: strings.isRu
                ? 'Сохраняется перед установкой обновления · хранятся 8 последних'
                : 'Saved before an update is installed · keeps the latest 8',
            onTap: () => _showAutomaticBackupInfo(context, strings.isRu),
          ),
          _SettingsTile(
            icon: Icons.download_outlined,
            title: strings.isRu ? 'Импорт backup' : 'Import backup',
            subtitle: strings.isRu
                ? 'Заменит все локальные данные'
                : 'Replaces all local data',
            onTap: () => _import(context, controller, strings.isRu),
          ),
          const SizedBox(height: 18),
          _SectionTitle(strings.isRu ? 'О приложении' : 'About'),
          FutureBuilder<PackageInfo>(
            future: _packageInfoFuture,
            builder: (context, snap) {
              final ver = snap.hasData
                  ? 'Aperture Grafik ${displayVersion(snap.data!.version)}'
                  : 'Aperture Grafik';
              return _SettingsTile(
                icon: Icons.system_update_rounded,
                title: strings.checkUpdates,
                subtitle: ver,
                onTap: () => _handleCheckUpdates(context, strings, controller),
              );
            },
          ),
        ],
      ),
    );
  }
}

Future<void> _handleCheckUpdates(
  BuildContext context,
  Strings strings,
  AppController controller,
) async {
  PackageInfo? packageInfo;
  try {
    packageInfo = await PackageInfo.fromPlatform();
  } catch (_) {}
  final currentVersion = packageInfo?.version ?? '0.3.9';

  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(strings.checkingUpdates)),
        ],
      ),
      duration: const Duration(seconds: 4),
    ),
  );

  const updateService = UpdateService();
  AppReleaseInfo? release;
  try {
    release = await updateService.checkForUpdates(
      currentVersion: currentVersion,
    );
  } catch (_) {}

  if (!context.mounted) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();

  if (release == null || !release.isNewer) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${strings.appUpToDate} (v${displayVersion(currentVersion)})',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }

  await _promptUpdate(
    context,
    release,
    currentVersion,
    strings,
    exportBackup: controller.exportBackup,
  );
}

Future<void> _promptUpdate(
  BuildContext context,
  AppReleaseInfo release,
  String currentVersion,
  Strings strings, {
  required String Function() exportBackup,
}) async {
  const updateService = UpdateService();
  final proceed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.system_update_rounded,
            color: Theme.of(dialogContext).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text('${strings.updateAvailable} ${release.tag}')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${strings.currentVersion}: v${displayVersion(currentVersion)}\n${strings.newVersion}: v${displayVersion(release.version)}${release.displaySize.isNotEmpty ? ' (${release.displaySize})' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (release.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 6),
              Text(
                release.notes,
                style: Theme.of(dialogContext).textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(strings.cancel),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(dialogContext, true),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: Text(strings.downloadAndInstall),
        ),
      ],
    ),
  );

  if (proceed != true || !context.mounted) return;

  final progressNotifier = ValueNotifier<DownloadProgress>(
    const DownloadProgress(fraction: 0.0, receivedBytes: 0, totalBytes: 0),
  );
  final progressTitle = ValueNotifier<String>(strings.downloadingUpdate);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (progressContext) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: ValueListenableBuilder<String>(
          valueListenable: progressTitle,
          builder: (context, title, _) => Text(title),
        ),
        content: ValueListenableBuilder<DownloadProgress>(
          valueListenable: progressNotifier,
          builder: (context, progress, _) {
            final percent = progress.fraction >= 0
                ? (progress.fraction * 100).toInt().clamp(0, 100)
                : null;
            final eta = progress.etaString(strings.isRu);
            final statusText = percent != null
                ? (eta.isNotEmpty
                      ? '$percent% · ${strings.timeRemaining(eta)}'
                      : '$percent%')
                : strings.downloadingUpdate;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: progress.fraction >= 0 ? progress.fraction : null,
                ),
                const SizedBox(height: 12),
                Text(
                  statusText,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  var progressDialogOpen = true;
  try {
    final targetPath = await updateService.getLocalApkPath();
    var lastNotifPercent = -5;

    Object? lastDownloadError;
    var downloaded = false;
    final downloadUrls = [
      release.downloadUrl,
      ...release.alternateDownloadUrls,
    ];
    for (final downloadUrl in downloadUrls) {
      try {
        await for (final progress in updateService.downloadApk(
          downloadUrl: downloadUrl,
          targetPath: targetPath,
        )) {
          progressNotifier.value = progress;
          final percent = progress.fraction >= 0
              ? (progress.fraction * 100).toInt().clamp(0, 100)
              : 0;

          if (percent - lastNotifPercent >= 5 || percent == 100) {
            lastNotifPercent = percent;
            final eta = progress.etaString(strings.isRu);
            await NotificationService.instance.showDownloadProgress(
              percent: percent,
              etaText: eta.isNotEmpty
                  ? eta
                  : (strings.isRu ? 'рассчитывается...' : 'calculating...'),
              isRussian: strings.isRu,
            );
          }
        }
        downloaded = true;
        break;
      } catch (error) {
        lastDownloadError = error;
      }
    }
    if (!downloaded) {
      throw HttpException(
        strings.isRu
            ? 'Не удалось скачать APK ни с GitHub, ни с GitLab: $lastDownloadError'
            : 'Could not download the APK from GitHub or GitLab: $lastDownloadError',
      );
    }

    progressTitle.value = strings.isRu
        ? 'Сохраняю данные перед обновлением…'
        : 'Saving data before update…';
    try {
      final documentsDirectory = await getApplicationDocumentsDirectory();
      await const UpdateBackupService().createBackup(
        documentsDirectory: documentsDirectory,
        contents: exportBackup(),
      );
    } catch (error) {
      throw PreUpdateBackupException(error);
    }

    await NotificationService.instance.showDownloadCompleted(
      isRussian: strings.isRu,
    );

    if (context.mounted) {
      Navigator.pop(context);
      progressDialogOpen = false;
      final result = await updateService.installApk(targetPath);
      if (result.type != ResultType.done && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.isRu
                  ? 'Не удалось открыть установщик: ${result.message}. Разрешите установку неизвестных приложений для Aperture Grafik в настройках.'
                  : 'Could not open the installer: ${result.message}. Please enable installing unknown apps in settings.',
            ),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(
              label: strings.isRu ? 'Повторить' : 'Retry',
              onPressed: () => updateService.installApk(targetPath),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  } catch (e) {
    await NotificationService.instance.cancelDownloadNotification();
    if (context.mounted) {
      if (progressDialogOpen) Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is PreUpdateBackupException
                ? (strings.isRu
                      ? 'Не удалось сохранить резервную копию. Установка отменена: ${e.cause}'
                      : 'Could not save the backup. Installation was cancelled: ${e.cause}')
                : '${strings.updateFailed}: $e',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  } finally {
    progressNotifier.dispose();
    progressTitle.dispose();
  }
}

class PreUpdateBackupException implements Exception {
  const PreUpdateBackupException(this.cause);

  final Object cause;
}

Future<void> _openExternalUrl(String rawUrl) async {
  final uri = Uri.parse(rawUrl);
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
  } catch (_) {
    try {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    } catch (_) {}
  }
}

Future<void> _showRatingDialog(
  BuildContext context,
  Strings strings,
  AppController controller,
  AppState data,
) async {
  int selectedStars = 5;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (modalContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          final isHigh = selectedStars >= 4;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.star_rounded,
                      size: 34,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    strings.rateDialogTitle,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings.rateDialogSubtitle,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (starIndex) {
                      final starNumber = starIndex + 1;
                      final isFilled = starNumber <= selectedStars;
                      return IconButton(
                        iconSize: 42,
                        icon: Icon(
                          isFilled
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: isFilled
                              ? Colors.amber.shade600
                              : Theme.of(context).colorScheme.outlineVariant,
                        ),
                        onPressed: () {
                          setModalState(() {
                            selectedStars = starNumber;
                          });
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isHigh ? strings.ratingHighNotice : strings.ratingLowNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  if (isHigh) ...[
                    FilledButton.icon(
                      onPressed: () async {
                        controller.updateSettings(
                          data.settings.copyWith(hasRatedProject: true),
                        );
                        await _openExternalUrl(
                          'https://github.com/kotpers67-spec/aperture-grafik',
                        );
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.star_rounded),
                      label: Text(strings.starOnGitHub),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                      ),
                    ),

                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _openExternalUrl('https://t.me/SantiLA213');
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Telegram @SantiLA213'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _openExternalUrl('https://t.me/Spirit5449');
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Telegram @Spirit5449'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> showPayoutEditor(
  BuildContext context, {
  required AppState data,
  Payout? existing,
  PayoutKind? initialKind,
  DateTime? initialDate,
  int? initialAmountMinor,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _PayoutEditor(
      data: data,
      existing: existing,
      initialKind: initialKind,
      initialDate: initialDate,
      initialAmountMinor: initialAmountMinor,
    ),
  );
}

class _PayoutEditor extends ConsumerStatefulWidget {
  const _PayoutEditor({
    required this.data,
    this.existing,
    this.initialKind,
    this.initialDate,
    this.initialAmountMinor,
  });
  final AppState data;
  final Payout? existing;
  final PayoutKind? initialKind;
  final DateTime? initialDate;
  final int? initialAmountMinor;

  @override
  ConsumerState<_PayoutEditor> createState() => _PayoutEditorState();
}

class _PayoutEditorState extends ConsumerState<_PayoutEditor> {
  late DateTime date =
      widget.existing?.date ?? widget.initialDate ?? DateTime.now();
  late PayoutKind kind =
      widget.existing?.kind ?? widget.initialKind ?? PayoutKind.advance;
  late final TextEditingController amount = TextEditingController(
    text: widget.existing != null
        ? (widget.existing!.amountMinor / 100).toStringAsFixed(2)
        : (widget.initialAmountMinor != null && widget.initialAmountMinor! > 0
              ? (widget.initialAmountMinor! / 100).toStringAsFixed(2)
              : ''),
  );
  late final TextEditingController comment = TextEditingController(
    text: widget.existing?.comment ?? '',
  );

  @override
  void dispose() {
    amount.dispose();
    comment.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => date = picked);
    }
  }

  Future<void> _submit() async {
    final parsedAmount =
        ((num.tryParse(amount.text.replaceAll(',', '.')) ?? 0) * 100).round();
    if (parsedAmount <= 0) {
      final isRu = widget.data.settings.language == AppLanguage.russian;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRu
                ? 'Укажите сумму выплаты больше нуля'
                : 'Enter a payout amount greater than zero',
          ),
        ),
      );
      return;
    }

    await ref
        .read(appControllerProvider.notifier)
        .savePayout(
          id: widget.existing?.id,
          date: date,
          kind: kind,
          amountMinor: parsedAmount,
          comment: comment.text,
        );

    if (mounted) {
      Navigator.pop(context);
      final strings = Strings(widget.data.settings.language);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.isRu ? 'Выплата сохранена' : 'Payout saved'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);
    final locale = strings.isRu ? 'ru_RU' : 'en_US';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.existing == null
                        ? strings.addPayout
                        : (strings.isRu
                              ? 'Редактировать выплату'
                              : 'Edit payout'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SegmentedButton<PayoutKind>(
              segments: [
                ButtonSegment(
                  value: PayoutKind.advance,
                  label: Text(strings.advance),
                  icon: const Icon(Icons.savings_outlined),
                ),
                ButtonSegment(
                  value: PayoutKind.salary,
                  label: Text(strings.salary),
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                ),
              ],
              selected: {kind},
              onSelectionChanged: (set) => setState(() => kind = set.first),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_rounded),
              label: Text(
                '${strings.payoutDate}: ${DateFormat.yMMMMd(locale).format(date)}',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: amount,
              autofocus: widget.existing == null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: strings.payoutAmount,
                prefixIcon: const Icon(Icons.payments_outlined),
                suffixText: widget.data.settings.currency.symbol,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: comment,
              decoration: InputDecoration(
                labelText: strings.isRu
                    ? 'Комментарий (необязательно)'
                    : 'Comment (optional)',
                prefixIcon: const Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.check_circle_outline_rounded),
              label: Text(strings.save),
            ),
          ],
        ),
      ),
    );
  }
}

class PayoutSummaryCard extends StatelessWidget {
  const PayoutSummaryCard({
    super.key,
    required this.data,
    required this.onAddPayout,
    this.workplaceId,
    this.now,
    this.statusOverride,
  });

  final AppState data;
  final VoidCallback onAddPayout;
  final String? workplaceId;
  final DateTime? now;
  final PayoutStatus? statusOverride;

  Future<void> _showUnrecordedPayoutDialog(
    BuildContext context, {
    required Strings strings,
    required String locale,
    required PayoutStatus status,
  }) async {
    final unrecordedKind = status.unrecordedPayoutKind;
    if (unrecordedKind == null) return;
    final monthDate = status.unrecordedPayoutMonth ?? status.unrecordedPayoutDate;
    final monthName = monthDate != null
        ? DateFormat.MMMM(locale).format(monthDate)
        : '';
    final dateLabel = status.unrecordedPayoutDate != null
        ? DateFormat.yMMMMd(locale).format(status.unrecordedPayoutDate!)
        : null;
    final scheme = Theme.of(context).colorScheme;
    final shouldRecord = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        icon: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.schedule_rounded, color: scheme.error),
        ),
        title: Text(
          strings.unrecordedPayoutTitle(unrecordedKind, monthName),
          textAlign: TextAlign.center,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dateLabel != null) ...[
                Text(
                  '${strings.plannedDate}: $dateLabel',
                  style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                '${strings.estimatedAmount}: ${money(data, status.unrecordedPayoutAmountMinor)}',
                style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.error,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                strings.unrecordedPayoutExplanation(unrecordedKind),
                style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(strings.recordPayoutAction(unrecordedKind)),
          ),
        ],
      ),
    );
    if (shouldRecord == true && context.mounted) {
      await showPayoutEditor(
        context,
        data: data,
        initialKind: unrecordedKind,
        initialDate: status.unrecordedPayoutDate,
        initialAmountMinor: status.unrecordedPayoutAmountMinor,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    const finance = FinanceService();
    final status =
        statusOverride ??
        finance.calculatePayoutStatus(
          state: data,
          now: now ?? DateTime.now(),
          workplaceId: workplaceId,
        );
    final hidden = data.settings.privacyHidden;
    final scheme = Theme.of(context).colorScheme;
    final locale = strings.isRu ? 'ru_RU' : 'en_US';

    final kindTitle = status.nextKind == PayoutKind.advance
        ? strings.advance
        : strings.salary;
    final kindGenitive = status.nextKind == PayoutKind.advance
        ? (strings.isRu ? 'аванса' : strings.advance.toLowerCase())
        : (strings.isRu ? 'зарплаты' : strings.salary.toLowerCase());

    final String countdownText;
    if (status.isOverdue || status.daysLeft < 0) {
      final overdueDays = status.daysLeft.abs();
      countdownText = strings.isRu
          ? 'Просрочена выплата ($kindGenitive) на $overdueDays дн.'
          : '$kindTitle overdue by $overdueDays days';
    } else if (status.daysLeft == 0) {
      countdownText = status.nextKind == PayoutKind.advance
          ? strings.todayIsAdvanceDay
          : strings.todayIsSalaryDay;
    } else {
      countdownText = strings.isRu
          ? 'До $kindGenitive осталось ${status.daysLeft} дн.'
          : '${status.daysLeft} days until ${kindTitle.toLowerCase()}';
    }

    final dateFormatted = DateFormat.MMMMd(locale).format(status.nextDate);
    final periodMonthLabel = status.periodMonth != null
        ? DateFormat.MMMM(locale).format(status.periodMonth!)
        : null;
    final subtitleText = periodMonthLabel != null
        ? (strings.isRu
              ? '$kindTitle за $periodMonthLabel · ${strings.plannedDate}: $dateFormatted'
              : '$kindTitle for $periodMonthLabel · ${strings.plannedDate}: $dateFormatted')
        : '${strings.plannedDate}: $dateFormatted';

    final hasUnrecorded =
        status.unrecordedPayoutKind != null &&
        status.unrecordedPayoutAmountMinor > 0;
    final unrecordedKindLabel = status.unrecordedPayoutKind == PayoutKind.advance
        ? strings.advance.toLowerCase()
        : strings.salary.toLowerCase();

    return CraftCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.payments_rounded,
                    color: scheme.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        countdownText,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: status.isOverdue || status.daysLeft < 0
                                  ? scheme.error
                                  : (status.daysLeft == 0
                                        ? scheme.primary
                                        : scheme.onSurface),
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleText,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: onAddPayout,
                  icon: const Icon(Icons.add_rounded),
                  tooltip: strings.addPayout,
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.earnedSinceLastPayout,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 320),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.12),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: FittedBox(
                          key: ValueKey(status.earnedSinceLastPayoutMinor),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: CraftMoneyText(
                            money(data, status.earnedSinceLastPayoutMinor),
                            hidden: hidden,
                            maxLines: 1,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 36,
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.expectedNextPayout,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        switchInCurve: Curves.easeOutBack,
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                              scale: Tween<double>(
                                begin: 0.96,
                                end: 1,
                              ).animate(animation),
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                        child: FittedBox(
                          key: ValueKey(status.estimatedNextPayoutMinor),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: CraftMoneyText(
                            money(data, status.estimatedNextPayoutMinor),
                            hidden: hidden,
                            maxLines: 1,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.primary,
                                ),
                          ),
                        ),
                      ),
                      if (hasUnrecorded) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            Text(
                              hidden
                                  ? '+ •••• ${data.settings.currency.symbol} $unrecordedKindLabel'
                                  : '+ ${money(data, status.unrecordedPayoutAmountMinor)} $unrecordedKindLabel',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: scheme.error,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            Tooltip(
                              message: strings.unrecordedPayoutTooltip(
                                status.unrecordedPayoutKind!,
                              ),
                              child: Semantics(
                                button: true,
                                label: strings.unrecordedPayoutTooltip(
                                  status.unrecordedPayoutKind!,
                                ),
                                child: InkWell(
                                  key: const ValueKey(
                                    'unrecorded-payout-clock-badge',
                                  ),
                                  customBorder: const CircleBorder(),
                                  onTap: () => _showUnrecordedPayoutDialog(
                                    context,
                                    strings: strings,
                                    locale: locale,
                                    status: status,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: scheme.error,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        Icons.schedule_rounded,
                                        size: 13,
                                        color: scheme.onError,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (status.estimatedNextPayoutHours > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            strings.hoursLabel(status.estimatedNextPayoutHours),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (status.lastPayout != null) ...[
              const SizedBox(height: 12),
              Text(
                '${strings.isRu ? "Последняя выплата:" : "Last payout:"} ${status.lastPayout!.kind == PayoutKind.advance ? strings.advance : strings.salary} ${hidden ? "•••• ${data.settings.currency.symbol}" : money(data, status.lastPayout!.amountMinor)} (${DateFormat.MMMd(locale).format(status.lastPayout!.date)})',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.outline,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ],
        ),
    );
  }
}

class _PayoutsSection extends StatelessWidget {
  const _PayoutsSection({required this.data, required this.controller});

  final AppState data;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    final locale = strings.isRu ? 'ru_RU' : 'en_US';
    final scheme = Theme.of(context).colorScheme;
    final payouts = [...data.payouts]..sort((a, b) => b.date.compareTo(a.date));

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.history_rounded, color: scheme.primary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          strings.payoutHistory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => showPayoutEditor(context, data: data),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(strings.add),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (payouts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    strings.noPayoutsYet,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: payouts.length,
                separatorBuilder: (context, index) => Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.3),
                ),
                itemBuilder: (context, i) {
                  final item = payouts[i];
                  final kindName = item.kind == PayoutKind.advance
                      ? strings.advance
                      : strings.salary;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: item.kind == PayoutKind.advance
                          ? scheme.tertiaryContainer
                          : scheme.primaryContainer,
                      child: Icon(
                        item.kind == PayoutKind.advance
                            ? Icons.savings_outlined
                            : Icons.account_balance_wallet_outlined,
                        color: item.kind == PayoutKind.advance
                            ? scheme.onTertiaryContainer
                            : scheme.onPrimaryContainer,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      '$kindName: ${money(data, item.amountMinor)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${DateFormat.yMMMMd(locale).format(item.date)}${item.comment.isNotEmpty ? " · ${item.comment}" : ""}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data.settings.adaptiveSalaryEnabled &&
                            item.kind == PayoutKind.advance)
                          IconButton(
                            icon: const Icon(Icons.tune_rounded, size: 20),
                            tooltip: strings.isRu
                                ? 'Адаптивная зарплата'
                                : 'Adaptive salary',
                            onPressed: () =>
                                _showAdaptiveSalarySheet(context, item),
                          ),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => showPayoutEditor(
                            context,
                            data: data,
                            existing: item,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text(
                                  strings.isRu
                                      ? 'Удалить выплату?'
                                      : 'Delete payout?',
                                ),
                                content: Text(
                                  strings.isRu
                                      ? 'Вы уверены, что хотите удалить запись о выплате $kindName на ${money(data, item.amountMinor)}?'
                                      : 'Are you sure you want to delete this $kindName payout?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: Text(strings.cancel),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: Text(
                                      strings.isRu ? 'Удалить' : 'Delete',
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (confirm == true) {
                              await controller.deletePayout(item.id);
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showAdaptiveSalarySheet(BuildContext context, Payout payout) {
    final strings = Strings(data.settings.language);
    final scheme = Theme.of(context).colorScheme;
    final periodMonth = const FinanceService().advanceAccrualMonth(
      payout.date,
      advanceDay: data.payment.advanceDay,
      salaryDay: data.payment.salaryDay,
    );
    final periodStart = DateTime(
      periodMonth.year,
      periodMonth.month,
      1,
    ).subtract(const Duration(days: 1));
    final periodEnd = DateTime(periodMonth.year, periodMonth.month + 1, 0);
    final periodShifts = data.shifts.where((s) {
      final shiftDate = DateTime(s.date.year, s.date.month, s.date.day);
      return shiftDate.isAfter(periodStart) && !shiftDate.isAfter(periodEnd);
    }).toList();
    final excludedCount = periodShifts
        .where(
          (s) =>
              s.manualEarningsMinor != null || s.customDailyRateMinor != null,
        )
        .length;
    final includedCount = periodShifts.length - excludedCount;
    final amountCtrl = TextEditingController(
      text: (payout.amountMinor / 100).toStringAsFixed(0),
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          20,
          24,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.isRu ? 'Адаптивная зарплата' : 'Adaptive Salary',
              style: Theme.of(
                ctx,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              strings.isRu
                  ? 'Аванс — ${data.payment.advancePercent}% от заработка за месяц. Укажи фактически полученную сумму: пересчёт распределит её долю между $includedCount рабочими сменами месяца; обычная дневная ставка останется не выше ${money(data, data.payment.dailyRateMinor)}.'
                  : 'Advance is ${data.payment.advancePercent}% of monthly earnings. Enter the actual amount received to adjust $includedCount shifts in the accrual month.',
              style: Theme.of(
                ctx,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (excludedCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                strings.isRu
                    ? '⚠ $excludedCount смен с индивидуальной ставкой — не изменятся.'
                    : '⚠ $excludedCount shift${excludedCount == 1 ? "" : "s"} with custom rate — unchanged.',
                style: Theme.of(
                  ctx,
                ).textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: strings.isRu
                    ? 'Сумма аванса (${data.settings.currency.symbol})'
                    : 'Advance amount (${data.settings.currency.symbol})',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.payments_outlined),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(strings.cancel),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(strings.isRu ? 'Применить' : 'Apply'),
                    onPressed: includedCount == 0
                        ? null
                        : () async {
                            final raw = amountCtrl.text.trim().replaceAll(
                              ',',
                              '.',
                            );
                            final amount = double.tryParse(raw);
                            if (amount == null || amount <= 0) return;
                            Navigator.pop(ctx);
                            final newRate = await controller
                                .recalculateShiftsForPayout(
                                  payout: payout,
                                  actualAmountMinor: (amount * 100).round(),
                                );
                            if (context.mounted && newRate > 0) {
                              final rateStr = money(data, newRate);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    strings.isRu
                                        ? '✓ Пересчитано. Ставка за день: $rateStr'
                                        : '✓ Recalculated. Daily rate: $rateStr',
                                  ),
                                  duration: const Duration(seconds: 4),
                                ),
                              );
                            }
                          },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ).whenComplete(amountCtrl.dispose);
  }
}

Future<void> showShiftEditor(
  BuildContext context, {
  required AppState data,
  required DateTime date,
  required ShiftKind kind,
  Shift? existing,
  DateTime? initialStart,
  DateTime? initialEnd,
  int? initialBreakMinutes,
  VoidCallback? onSaved,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _ShiftEditor(
      data: data,
      date: date,
      kind: kind,
      existing: existing,
      initialStart: initialStart,
      initialEnd: initialEnd,
      initialBreakMinutes: initialBreakMinutes,
      onSaved: onSaved,
    ),
  );
}

class _ShiftEditor extends ConsumerStatefulWidget {
  const _ShiftEditor({
    required this.data,
    required this.date,
    required this.kind,
    this.existing,
    this.initialStart,
    this.initialEnd,
    this.initialBreakMinutes,
    this.onSaved,
  });
  final AppState data;
  final DateTime date;
  final ShiftKind kind;
  final Shift? existing;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final int? initialBreakMinutes;
  final VoidCallback? onSaved;

  @override
  ConsumerState<_ShiftEditor> createState() => _ShiftEditorState();
}

class _ShiftEditorState extends ConsumerState<_ShiftEditor> {
  late final TextEditingController revenue = TextEditingController(
    text: widget.existing == null
        ? ''
        : (widget.existing!.revenueMinor / 100).toStringAsFixed(2),
  );
  late final TextEditingController comment = TextEditingController(
    text: widget.existing?.comment ?? '',
  );
  late final TextEditingController customPercent = TextEditingController(
    text: widget.existing?.customRevenuePercent != null
        ? widget.existing!.customRevenuePercent.toString()
        : '',
  );
  late final TextEditingController customDailyRate = TextEditingController(
    text: widget.existing?.customDailyRateMinor != null
        ? (widget.existing!.customDailyRateMinor! / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController customHourlyRate = TextEditingController(
    text: widget.existing?.customHourlyRateMinor != null
        ? (widget.existing!.customHourlyRateMinor! / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController breakMinutesCtrl = TextEditingController(
    text: (widget.existing?.breakMinutes ?? widget.initialBreakMinutes ?? 0) > 0
        ? (widget.existing?.breakMinutes ?? widget.initialBreakMinutes ?? 0)
              .toString()
        : '',
  );
  late final TextEditingController tipsCtrl = TextEditingController(
    text: (widget.existing?.tipsMinor ?? 0) > 0
        ? (widget.existing!.tipsMinor / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController bonusCtrl = TextEditingController(
    text: (widget.existing?.bonusMinor ?? 0) > 0
        ? (widget.existing!.bonusMinor / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController penaltyCtrl = TextEditingController(
    text: (widget.existing?.penaltyMinor ?? 0) > 0
        ? (widget.existing!.penaltyMinor / 100).toStringAsFixed(2)
        : '',
  );
  late final TextEditingController rateMultiplierCtrl = TextEditingController(
    text: widget.existing?.rateMultiplier != null
        ? widget.existing!.rateMultiplier.toString()
        : '',
  );
  late ShiftKind shiftKind = widget.existing?.kind ?? widget.kind;
  late bool isNightShift = widget.existing?.isNightShift ?? false;
  late bool isHoliday = widget.existing?.isHoliday ?? false;
  late DateTime start =
      widget.existing?.actualStart ??
      widget.initialStart ??
      const ScheduleService().startAt(widget.data.schedule, widget.date);
  late DateTime end =
      widget.existing?.actualEnd ??
      widget.initialEnd ??
      const ScheduleService().endAt(widget.data.schedule, widget.date);
  late Set<String> people = widget.existing?.colleagueIds.toSet() ?? <String>{};

  @override
  void initState() {
    super.initState();
    revenue.addListener(_onFieldChanged);
    customPercent.addListener(_onFieldChanged);
    customDailyRate.addListener(_onFieldChanged);
    customHourlyRate.addListener(_onFieldChanged);
    breakMinutesCtrl.addListener(_onFieldChanged);
    tipsCtrl.addListener(_onFieldChanged);
    bonusCtrl.addListener(_onFieldChanged);
    penaltyCtrl.addListener(_onFieldChanged);
    rateMultiplierCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    revenue.removeListener(_onFieldChanged);
    customPercent.removeListener(_onFieldChanged);
    customDailyRate.removeListener(_onFieldChanged);
    customHourlyRate.removeListener(_onFieldChanged);
    breakMinutesCtrl.removeListener(_onFieldChanged);
    tipsCtrl.removeListener(_onFieldChanged);
    bonusCtrl.removeListener(_onFieldChanged);
    penaltyCtrl.removeListener(_onFieldChanged);
    rateMultiplierCtrl.removeListener(_onFieldChanged);
    revenue.dispose();
    comment.dispose();
    customPercent.dispose();
    customDailyRate.dispose();
    customHourlyRate.dispose();
    breakMinutesCtrl.dispose();
    tipsCtrl.dispose();
    bonusCtrl.dispose();
    penaltyCtrl.dispose();
    rateMultiplierCtrl.dispose();
    super.dispose();
  }

  Future<void> _time(bool isStart) async {
    final value = isStart ? start : end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(value),
    );
    if (picked != null) {
      setState(() {
        final result = DateTime(
          widget.date.year,
          widget.date.month,
          widget.date.day,
          picked.hour,
          picked.minute,
        );
        if (isStart) {
          start = result;
        } else {
          end = result;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);

    final parsedRevenue =
        ((num.tryParse(revenue.text.replaceAll(',', '.')) ?? 0) * 100).round();
    final parsedCustomPercent = num.tryParse(
      customPercent.text.replaceAll(',', '.'),
    )?.toDouble();
    final parsedCustomRate = customDailyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(customDailyRate.text.replaceAll(',', '.')) ?? 0) * 100)
              .round();
    final parsedCustomHourlyRate = customHourlyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(customHourlyRate.text.replaceAll(',', '.')) ?? 0) * 100)
              .round();

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (int.tryParse(breakMinutesCtrl.text.trim()) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? ((num.tryParse(tipsCtrl.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? ((num.tryParse(bonusCtrl.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? ((num.tryParse(penaltyCtrl.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? num.tryParse(rateMultiplierCtrl.text.replaceAll(',', '.'))?.toDouble()
        : null;
    final rawWorkedMinutes = end.difference(start).inMinutes;
    final workedHours = (_computeWorkedHours(start, end) - parsedBreakMinutes / 60.0)
        .clamp(0.0, 24.0);
    final effectiveEnd = rawWorkedMinutes < 0
        ? end.add(const Duration(days: 1))
        : end;
    final liveEarningsMinor = const FinanceService().earnings(
      revenueMinor: widget.data.payment.trackRevenue ? parsedRevenue : 0,
      payment: widget.data.payment,
      kind: shiftKind,
      customRevenuePercent: parsedCustomPercent,
      customDailyRateMinor: parsedCustomRate,
      customHourlyRateMinor: parsedCustomHourlyRate,
      workedHours: workedHours,
      tipsMinor: parsedTipsMinor,
      bonusMinor: parsedBonusMinor,
      penaltyMinor: parsedPenaltyMinor,
      rateMultiplier: parsedRateMultiplier,
      isNightShift: absencesEnabled && isNightShift,
      isHoliday: absencesEnabled && isHoliday,
    );

    final showRevenueWarning =
        widget.data.payment.trackRevenue &&
        parsedCustomPercent != null &&
        parsedCustomPercent > 0 &&
        parsedRevenue <= 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.existing == null
                      ? strings.completeDay
                      : (strings.isRu ? 'Изменить смену' : 'Edit shift'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            DateFormat.yMMMMd(
              strings.isRu ? 'ru_RU' : 'en_US',
            ).format(widget.date),
          ),
          if (widget.existing == null &&
              widget.data.shifts.any((s) => s.kind.isWorking)) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.history_rounded, size: 16),
                label: Text(
                  strings.isRu ? 'Как в прошлую смену' : 'Copy last shift',
                ),
                onPressed: () {
                  final last = [...widget.data.shifts]
                    ..sort((a, b) => b.date.compareTo(a.date));
                  final src = last.where((s) => s.kind.isWorking).firstOrNull;
                  if (src == null) return;
                  setState(() {
                    start = DateTime(
                      widget.date.year,
                      widget.date.month,
                      widget.date.day,
                      src.actualStart.hour,
                      src.actualStart.minute,
                    );
                    end = DateTime(
                      widget.date.year,
                      widget.date.month,
                      widget.date.day,
                      src.actualEnd.hour,
                      src.actualEnd.minute,
                    );
                    revenue.text = src.revenueMinor > 0
                        ? (src.revenueMinor / 100).toStringAsFixed(2)
                        : '';
                    breakMinutesCtrl.text = src.breakMinutes > 0
                        ? '${src.breakMinutes}'
                        : '';
                    tipsCtrl.text = src.tipsMinor > 0
                        ? (src.tipsMinor / 100).toStringAsFixed(2)
                        : '';
                  });
                },
              ),
            ),
          ],
          if (absencesEnabled) ...[
            const SizedBox(height: 12),
            CraftInlineSelectorGrid<ShiftKind>(
              items: [
                for (final k in ShiftKind.values)
                  CraftOptionItem<ShiftKind>(
                    value: k,
                    title: strings.shiftKindName(k),
                    icon: k.isWorking
                        ? Icons.work_outline_rounded
                        : Icons.event_busy_outlined,
                  ),
              ],
              selectedValue: shiftKind,
              onChanged: (k) => setState(() => shiftKind = k),
            ),
          ],
          const SizedBox(height: 16),
          _AdaptiveTimeFields(
            start: _TimeTile(
              label: strings.isRu ? 'Начало' : 'Start',
              value: DateFormat.Hm().format(start),
              onTap: () => _time(true),
            ),
            end: _TimeTile(
              label: strings.isRu ? 'Конец' : 'End',
              value: DateFormat.Hm().format(end),
              onTap: () => _time(false),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            strings.isRu ? 'С кем работали' : 'Who worked with you',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          ...widget.data.colleagues.map(
            (person) => CheckboxListTile(
              value: people.contains(person.id),
              onChanged: (selected) => setState(
                () => selected == true
                    ? people.add(person.id)
                    : people.remove(person.id),
              ),
              title: Text(person.name),
              secondary: _Avatar(person: person),
              controlAffinity: ListTileControlAffinity.trailing,
            ),
          ),
          if (widget.data.payment.trackRevenue) ...[
            TextField(
              controller: revenue,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: strings.revenue,
                prefixIcon: const Icon(Icons.point_of_sale_rounded),
                suffixText: widget.data.settings.currency.symbol,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: comment,
            maxLines: 3,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.notes_rounded),
              labelText: strings.isRu
                  ? 'Комментарий (необязательно)'
                  : 'Comment (optional)',
            ),
          ),
          const SizedBox(height: 12),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: false,
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
              leading: const Icon(Icons.tune_rounded),
              title: Text(
                strings.additional,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              children: [
                if (widget.data.payment.trackRevenue) ...[
                  TextField(
                    controller: customPercent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.customPercentLabel,
                      prefixIcon: const Icon(Icons.percent_rounded),
                      suffixText: '%',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.data.payment.salaryMode != SalaryCalculationMode.daily) ...[
                  TextField(
                    controller: customHourlyRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.customHourlyRateLabelFor(
                        widget.data.settings.currency,
                      ),
                      prefixIcon: const Icon(Icons.schedule_rounded),
                      suffixText:
                          '${widget.data.settings.currency.symbol}/${strings.isRu ? "ч" : "h"}',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: customDailyRate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: strings.customDailyRateLabelFor(
                      widget.data.settings.currency,
                    ),
                    prefixIcon: const Icon(Icons.payments_outlined),
                    suffixText: widget.data.settings.currency.symbol,
                  ),
                ),
                if (absencesEnabled) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: breakMinutesCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: strings.breakMinutesLabel,
                      prefixIcon: const Icon(Icons.free_breakfast_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: rateMultiplierCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.rateMultiplierLabel,
                      prefixIcon: const Icon(Icons.close_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: tipsCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.tipsLabel,
                      prefixIcon: const Icon(Icons.volunteer_activism_outlined),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bonusCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.bonusLabel,
                      prefixIcon: const Icon(Icons.add_circle_outline_rounded),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: penaltyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.penaltyLabel,
                      prefixIcon: const Icon(
                        Icons.remove_circle_outline_rounded,
                      ),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.nightShiftLabel),
                    value: isNightShift,
                    onChanged: (v) => setState(() => isNightShift = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.holidayShiftLabel),
                    value: isHoliday,
                    onChanged: (v) => setState(() => isHoliday = v),
                  ),
                ],
              ],
            ),
          ),
          if (showRevenueWarning) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.errorContainer.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.revenueRequiredForPercentNotice,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.calculate_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.shiftTotalEarnings,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                      ),
                      Text(
                        money(widget.data, liveEarningsMinor),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () async {
              final amount =
                  ((num.tryParse(revenue.text.replaceAll(',', '.')) ?? 0) * 100)
                      .round();
              final percent = num.tryParse(
                customPercent.text.replaceAll(',', '.'),
              )?.toDouble();
              final rate = customDailyRate.text.trim().isEmpty
                  ? null
                  : ((num.tryParse(customDailyRate.text.replaceAll(',', '.')) ??
                                0) *
                            100)
                        .round();

              if (widget.data.payment.trackRevenue && percent != null && percent > 0 && amount <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(strings.revenueRequiredForPercentNotice),
                  ),
                );
              }

              await ref
                  .read(appControllerProvider.notifier)
                  .saveShift(
                    id: widget.existing?.id,
                    date: widget.date,
                    kind: shiftKind,
                    start: start,
                    end: effectiveEnd,
                    colleagueIds: people.toList(),
                    revenueMinor: widget.data.payment.trackRevenue ? amount : 0,
                    comment: comment.text,
                    customRevenuePercent: widget.data.payment.trackRevenue ? percent : null,
                    customDailyRateMinor: rate,
                    customHourlyRateMinor: customHourlyRate.text.trim().isEmpty
                        ? null
                        : ((num.tryParse(customHourlyRate.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                    breakMinutes: parsedBreakMinutes,
                    tipsMinor: parsedTipsMinor,
                    bonusMinor: parsedBonusMinor,
                    penaltyMinor: parsedPenaltyMinor,
                    rateMultiplier: parsedRateMultiplier,
                    isNightShift: absencesEnabled && isNightShift,
                    isHoliday: absencesEnabled && isHoliday,
                  );
              widget.onSaved?.call();
              if (context.mounted) Navigator.pop(context);
            },
            child: Text(strings.save),
          ),
          if (widget.existing != null)
            TextButton.icon(
              onPressed: () async {
                await ref
                    .read(appControllerProvider.notifier)
                    .deleteShift(widget.existing!.id);
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.delete_outline),
              label: Text(strings.isRu ? 'Удалить смену' : 'Delete shift'),
            ),
        ],
      ),
    );
  }
}

class _PageScaffold extends StatelessWidget {
  const _PageScaffold({required this.title, required this.child, this.actions});
  final String title;
  final Widget child;
  final List<Widget>? actions;
  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(spec.innerRadius(8)),
              ),
              child: Icon(
                Icons.local_cafe_rounded,
                size: 20,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title)),
          ],
        ),
        actions: actions,
      ),
      body: child,
    );
  }
}

class _HomeGreeting extends StatelessWidget {
  const _HomeGreeting({
    required this.date,
    required this.hour,
    required this.isRussian,
  });

  final String date;
  final int hour;
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final greeting = hour < 12
        ? (isRussian ? 'Доброе утро' : 'Good morning')
        : hour < 18
        ? (isRussian ? 'Добрый день' : 'Good afternoon')
        : (isRussian ? 'Добрый вечер' : 'Good evening');
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(greeting, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 5),
              Text(
                date,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(Icons.work_outline_rounded, color: scheme.onSecondaryContainer),
        ),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spec = StyleSpec.of(context);
    return Semantics(
      container: true,
      label: '$title, $subtitle',
      child: CraftCard(
        elevated: true,
        backgroundColorOverride: scheme.primary,
        borderColorOverride: spec.physics == MaterialPhysics.neobrutalism
            ? spec.borderColor
            : scheme.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CraftPill(
              label: title,
              icon: icon,
              color: scheme.onPrimary.withValues(alpha: 0.16),
              foregroundColor: scheme.onPrimary,
            ),
            const SizedBox(height: 22),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: scheme.onPrimary,
                fontFeatures: spec.numericFeatures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    this.hidden = false,
  });
  final String label;
  final String value;
  final IconData icon;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    return CraftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(spec.innerRadius(10)),
            ),
            child: Icon(
              icon,
              size: 20,
              color: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: CraftMoneyText(
              value,
              hidden: hidden,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineShiftCompletionForm extends ConsumerStatefulWidget {
  const _InlineShiftCompletionForm({
    super.key,
    required this.data,
    required this.date,
    required this.kind,
  });

  final AppState data;
  final DateTime date;
  final ShiftKind kind;

  @override
  ConsumerState<_InlineShiftCompletionForm> createState() =>
      _InlineShiftCompletionFormState();
}

class _InlineShiftCompletionFormState
    extends ConsumerState<_InlineShiftCompletionForm> {
  late final TextEditingController _revenue = TextEditingController();
  late final TextEditingController _comment = TextEditingController();
  late final TextEditingController _customPercent = TextEditingController();
  late final TextEditingController _customDailyRate = TextEditingController();
  late final TextEditingController _customHourlyRate = TextEditingController();
  late final TextEditingController _breakMinutes = TextEditingController();
  late final TextEditingController _tips = TextEditingController();
  late final TextEditingController _bonus = TextEditingController();
  late final TextEditingController _penalty = TextEditingController();
  late final TextEditingController _rateMultiplier = TextEditingController();
  late ShiftKind _shiftKind = widget.kind;
  bool _isNightShift = false;
  bool _isHoliday = false;
  late DateTime _start = const ScheduleService().startAt(
    widget.data.schedule,
    widget.date,
  );
  late DateTime _end = const ScheduleService().endAt(
    widget.data.schedule,
    widget.date,
  );
  final Set<String> _colleagueIds = <String>{};

  @override
  void initState() {
    super.initState();
    _revenue.addListener(_onFieldChanged);
    _customPercent.addListener(_onFieldChanged);
    _customDailyRate.addListener(_onFieldChanged);
    _customHourlyRate.addListener(_onFieldChanged);
    _breakMinutes.addListener(_onFieldChanged);
    _tips.addListener(_onFieldChanged);
    _bonus.addListener(_onFieldChanged);
    _penalty.addListener(_onFieldChanged);
    _rateMultiplier.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _revenue.removeListener(_onFieldChanged);
    _customPercent.removeListener(_onFieldChanged);
    _customDailyRate.removeListener(_onFieldChanged);
    _customHourlyRate.removeListener(_onFieldChanged);
    _breakMinutes.removeListener(_onFieldChanged);
    _tips.removeListener(_onFieldChanged);
    _bonus.removeListener(_onFieldChanged);
    _penalty.removeListener(_onFieldChanged);
    _rateMultiplier.removeListener(_onFieldChanged);
    _revenue.dispose();
    _comment.dispose();
    _customPercent.dispose();
    _customDailyRate.dispose();
    _customHourlyRate.dispose();
    _breakMinutes.dispose();
    _tips.dispose();
    _bonus.dispose();
    _penalty.dispose();
    _rateMultiplier.dispose();
    super.dispose();
  }

  Future<void> _pickTime(bool isStart) async {
    final current = isStart ? _start : _end;
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (selected == null) return;
    setState(() {
      final result = DateTime(
        widget.date.year,
        widget.date.month,
        widget.date.day,
        selected.hour,
        selected.minute,
      );
      if (isStart) {
        _start = result;
      } else {
        _end = result;
      }
    });
  }

  Future<void> _save() async {
    final revenueMinor =
        ((num.tryParse(_revenue.text.replaceAll(',', '.')) ?? 0) * 100).round();
    final percent = num.tryParse(
      _customPercent.text.replaceAll(',', '.'),
    )?.toDouble();
    final rate = _customDailyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customDailyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();
    final hourly = _customHourlyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customHourlyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();

    if (widget.data.payment.trackRevenue && percent != null && percent > 0 && revenueMinor <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Strings(
              widget.data.settings.language,
            ).revenueRequiredForPercentNotice,
          ),
        ),
      );
    }

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (int.tryParse(_breakMinutes.text.trim()) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? ((num.tryParse(_tips.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? ((num.tryParse(_bonus.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? ((num.tryParse(_penalty.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? num.tryParse(_rateMultiplier.text.replaceAll(',', '.'))?.toDouble()
        : null;

    final effectiveEnd = _end.isBefore(_start)
        ? _end.add(const Duration(days: 1))
        : _end;
    await ref
        .read(appControllerProvider.notifier)
        .saveShift(
          date: widget.date,
          kind: _shiftKind,
          start: _start,
          end: effectiveEnd,
          colleagueIds: _colleagueIds.toList(),
          revenueMinor: widget.data.payment.trackRevenue ? revenueMinor : 0,
          comment: _comment.text,
          customRevenuePercent: widget.data.payment.trackRevenue ? percent : null,
          customDailyRateMinor: rate,
          customHourlyRateMinor: hourly,
          breakMinutes: parsedBreakMinutes,
          tipsMinor: parsedTipsMinor,
          bonusMinor: parsedBonusMinor,
          penaltyMinor: parsedPenaltyMinor,
          rateMultiplier: parsedRateMultiplier,
          isNightShift: absencesEnabled && _isNightShift,
          isHoliday: absencesEnabled && _isHoliday,
        );
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings(widget.data.settings.language);

    final parsedRevenue =
        ((num.tryParse(_revenue.text.replaceAll(',', '.')) ?? 0) * 100).round();
    final parsedCustomPercent = num.tryParse(
      _customPercent.text.replaceAll(',', '.'),
    )?.toDouble();
    final parsedCustomRate = _customDailyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customDailyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();
    final parsedCustomHourlyRate = _customHourlyRate.text.trim().isEmpty
        ? null
        : ((num.tryParse(_customHourlyRate.text.replaceAll(',', '.')) ?? 0) *
                  100)
              .round();

    final absencesEnabled =
        widget.data.settings.featureModules.absencesAndOvertimeEnabled;
    final parsedBreakMinutes = absencesEnabled
        ? (int.tryParse(_breakMinutes.text.trim()) ?? 0).clamp(0, 720)
        : 0;
    final parsedTipsMinor = absencesEnabled
        ? ((num.tryParse(_tips.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedBonusMinor = absencesEnabled
        ? ((num.tryParse(_bonus.text.replaceAll(',', '.')) ?? 0) * 100).round()
        : 0;
    final parsedPenaltyMinor = absencesEnabled
        ? ((num.tryParse(_penalty.text.replaceAll(',', '.')) ?? 0) * 100)
              .round()
        : 0;
    final parsedRateMultiplier = absencesEnabled
        ? num.tryParse(_rateMultiplier.text.replaceAll(',', '.'))?.toDouble()
        : null;
    final cardHours = (_computeWorkedHours(_start, _end) - parsedBreakMinutes / 60.0)
        .clamp(0.0, 24.0);
    final liveEarningsMinor = const FinanceService().earnings(
      revenueMinor: widget.data.payment.trackRevenue ? parsedRevenue : 0,
      payment: widget.data.payment,
      kind: _shiftKind,
      customRevenuePercent: parsedCustomPercent,
      customDailyRateMinor: parsedCustomRate,
      customHourlyRateMinor: parsedCustomHourlyRate,
      workedHours: cardHours,
      tipsMinor: parsedTipsMinor,
      bonusMinor: parsedBonusMinor,
      penaltyMinor: parsedPenaltyMinor,
      rateMultiplier: parsedRateMultiplier,
      isNightShift: absencesEnabled && _isNightShift,
      isHoliday: absencesEnabled && _isHoliday,
    );

    final showRevenueWarning =
        widget.data.payment.trackRevenue &&
        parsedCustomPercent != null &&
        parsedCustomPercent > 0 &&
        parsedRevenue <= 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    Icons.receipt_long_rounded,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.isRu ? 'Заполните смену' : 'Fill in shift',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.data.payment.trackRevenue
                            ? strings.shiftTimeTeamRevenue
                            : strings.shiftTimeAndTeam,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (absencesEnabled) ...[
              CraftInlineSelectorGrid<ShiftKind>(
                items: [
                  for (final k in ShiftKind.values)
                    CraftOptionItem<ShiftKind>(
                      value: k,
                      title: strings.shiftKindName(k),
                      icon: k.isWorking
                          ? Icons.work_outline_rounded
                          : Icons.event_busy_outlined,
                    ),
                ],
                selectedValue: _shiftKind,
                onChanged: (k) => setState(() => _shiftKind = k),
              ),
              const SizedBox(height: 16),
            ],
            _AdaptiveTimeFields(
              start: _TimeTile(
                label: strings.isRu ? 'Начало' : 'Start',
                value: DateFormat.Hm().format(_start),
                onTap: () => _pickTime(true),
              ),
              end: _TimeTile(
                label: strings.isRu ? 'Конец' : 'End',
                value: DateFormat.Hm().format(_end),
                onTap: () => _pickTime(false),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              strings.isRu ? 'С кем работали' : 'Who worked with you',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 10),
            if (widget.data.colleagues.isEmpty)
              Text(
                strings.isRu
                    ? 'Добавьте коллег в профиле.'
                    : 'Add colleagues from Profile.',
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.data.colleagues.map((person) {
                  final selected = _colleagueIds.contains(person.id);
                  return FilterChip(
                    selected: selected,
                    onSelected: (value) => setState(
                      () => value
                          ? _colleagueIds.add(person.id)
                          : _colleagueIds.remove(person.id),
                    ),
                    avatar: _Avatar(person: person),
                    label: Text(person.name),
                  );
                }).toList(),
              ),
            const SizedBox(height: 20),
            if (widget.data.payment.trackRevenue) ...[
              TextField(
                controller: _revenue,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: strings.revenue,
                  prefixIcon: const Icon(Icons.point_of_sale_rounded),
                  suffixText: widget.data.settings.currency.symbol,
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _comment,
              maxLines: 2,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.notes_rounded),
                labelText: strings.isRu
                    ? 'Комментарий (необязательно)'
                    : 'Comment (optional)',
              ),
            ),
            const SizedBox(height: 12),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
                leading: const Icon(Icons.tune_rounded),
                title: Text(
                  strings.additional,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                children: [
                  if (widget.data.payment.trackRevenue) ...[
                    TextField(
                      controller: _customPercent,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.customPercentLabel,
                        prefixIcon: const Icon(Icons.percent_rounded),
                        suffixText: '%',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (widget.data.payment.salaryMode != SalaryCalculationMode.daily) ...[
                    TextField(
                      controller: _customHourlyRate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.customHourlyRateLabelFor(
                          widget.data.settings.currency,
                        ),
                        prefixIcon: const Icon(Icons.schedule_rounded),
                        suffixText:
                            '${widget.data.settings.currency.symbol}/${strings.isRu ? "ч" : "h"}',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _customDailyRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: strings.customDailyRateLabelFor(
                        widget.data.settings.currency,
                      ),
                      prefixIcon: const Icon(Icons.payments_outlined),
                      suffixText: widget.data.settings.currency.symbol,
                    ),
                  ),
                  if (absencesEnabled) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _breakMinutes,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: strings.breakMinutesLabel,
                        prefixIcon: const Icon(Icons.free_breakfast_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _rateMultiplier,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.rateMultiplierLabel,
                        prefixIcon: const Icon(Icons.close_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _tips,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.tipsLabel,
                        prefixIcon: const Icon(
                          Icons.volunteer_activism_outlined,
                        ),
                        suffixText: widget.data.settings.currency.symbol,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _bonus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.bonusLabel,
                        prefixIcon: const Icon(Icons.add_circle_outline_rounded),
                        suffixText: widget.data.settings.currency.symbol,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _penalty,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.penaltyLabel,
                        prefixIcon: const Icon(
                          Icons.remove_circle_outline_rounded,
                        ),
                        suffixText: widget.data.settings.currency.symbol,
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(strings.nightShiftLabel),
                      value: _isNightShift,
                      onChanged: (v) => setState(() => _isNightShift = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(strings.holidayShiftLabel),
                      value: _isHoliday,
                      onChanged: (v) => setState(() => _isHoliday = v),
                    ),
                  ],
                ],
              ),
            ),
            if (showRevenueWarning) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.errorContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.revenueRequiredForPercentNotice,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calculate_outlined,
                    color: Theme.of(context).colorScheme.primary,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.shiftTotalEarnings,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        Text(
                          money(widget.data, liveEarningsMinor),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(strings.isRu ? 'Заполнить' : 'Complete'),
            ),
          ],
        ),
      ),
    );
  }
}

class _RevenueRecommendationCard extends StatelessWidget {
  const _RevenueRecommendationCard({
    required this.recommendation,
    required this.data,
    required this.isRussian,
  });

  final RevenueRecommendation recommendation;
  final AppState data;
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = recommendation.hasEnoughData
        ? (isRussian ? 'Рекомендация по выручке' : 'Revenue recommendation')
        : (isRussian
              ? 'Рекомендация появится после 3 заполненных смен'
              : 'Recommendation is available after 3 completed shifts');
    return Card(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: scheme.tertiary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.trending_up_rounded,
                    color: scheme.onTertiary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (recommendation.hasEnoughData) ...[
              Text(
                money(data, recommendation.referenceMinor),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                isRussian
                    ? 'Обычный диапазон: ${money(data, recommendation.lowerMinor)} – ${money(data, recommendation.upperMinor)}'
                    : 'Typical range: ${money(data, recommendation.lowerMinor)} – ${money(data, recommendation.upperMinor)}',
              ),
              if (recommendation.usuallyHigherOnThisWeekday ||
                  recommendation.latestWasUnusuallyHigh) ...[
                const SizedBox(height: 12),
                _RecommendationAlert(
                  isRussian: isRussian,
                  usuallyHigherOnThisWeekday:
                      recommendation.usuallyHigherOnThisWeekday,
                  latestWasUnusuallyHigh: recommendation.latestWasUnusuallyHigh,
                ),
              ],
            ] else
              Text(
                isRussian
                    ? 'Уже учтено смен: ${recommendation.sampleSize}. Заполняйте выручку после каждой смены.'
                    : 'Completed shifts recorded: ${recommendation.sampleSize}. Add revenue after each shift.',
              ),
          ],
        ),
      ),
    );
  }
}

class _RecommendationAlert extends StatelessWidget {
  const _RecommendationAlert({
    required this.isRussian,
    required this.usuallyHigherOnThisWeekday,
    required this.latestWasUnusuallyHigh,
  });

  final bool isRussian;
  final bool usuallyHigherOnThisWeekday;
  final bool latestWasUnusuallyHigh;

  @override
  Widget build(BuildContext context) {
    final message = usuallyHigherOnThisWeekday
        ? (isRussian
              ? 'В этот день недели обычно выручка заметно выше средней.'
              : 'This weekday usually has noticeably higher revenue.')
        : latestWasUnusuallyHigh
        ? (isRussian
              ? 'Последняя заполненная смена была выше обычного диапазона.'
              : 'The latest completed shift was above the usual range.')
        : '';
    return Row(
      children: [
        const Icon(Icons.trending_up_rounded),
        const SizedBox(width: 8),
        Expanded(child: Text(message)),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.shift, required this.data});
  final Shift shift;
  final AppState data;
  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    final scheme = Theme.of(context).colorScheme;
    final spec = StyleSpec.of(context);
    final hidden = data.settings.privacyHidden;
    return CraftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(spec.innerRadius(10)),
                ),
                child: Icon(
                  Icons.check_rounded,
                  color: scheme.onTertiaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  shift.kind == ShiftKind.scheduled
                      ? (strings.isRu ? 'Смена завершена' : 'Shift completed')
                      : strings.shiftKindName(shift.kind),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (data.payment.trackRevenue && shift.kind.isWorking) ...[
            _SummaryLine(
              label: strings.revenue,
              value: money(data, shift.revenueMinor),
              hidden: hidden,
            ),
            const Divider(height: 22),
          ],
          _SummaryLine(
            label: strings.earnings,
            value: money(data, shift.earningsMinor),
            emphasized: true,
            hidden: hidden,
          ),
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.value,
    this.emphasized = false,
    this.hidden = false,
  });

  final String label;
  final String value;
  final bool emphasized;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      const SizedBox(width: 12),
      CraftMoneyText(
        value,
        hidden: hidden,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: emphasized ? Theme.of(context).colorScheme.primary : null,
        ),
      ),
    ],
  );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.shift,
    required this.data,
    required this.onTap,
  });
  final Shift shift;
  final AppState data;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    final hidden = data.settings.privacyHidden;
    final spec = StyleSpec.of(context);
    return CraftCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(spec.innerRadius(10)),
            ),
            child: Icon(
              data.payment.trackRevenue && shift.kind.isWorking
                  ? Icons.payments_outlined
                  : Icons.schedule_rounded,
              color: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat.MMMMd(
                    strings.isRu ? 'ru_RU' : 'en_US',
                  ).format(shift.date),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  !shift.kind.isWorking
                      ? strings.shiftKindName(shift.kind)
                      : (data.payment.trackRevenue
                            ? '${strings.revenue}: ${hidden ? "•••• ${data.settings.currency.symbol}" : money(data, shift.revenueMinor)}'
                            : strings.hoursLabel(shift.durationHours)),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          CraftMoneyText(
            money(data, shift.earningsMinor),
            hidden: hidden,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.text,
  });
  final IconData icon;
  final String title;
  final String text;
  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    return CraftCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(spec.innerRadius(10)),
            ),
            child: Icon(
              icon,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(text),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) =>
      CraftCard(child: Text(text, textAlign: TextAlign.center));
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.person});
  final Colleague person;
  @override
  Widget build(BuildContext context) {
    final bg = Color(person.colorValue);
    final fg = ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return CircleAvatar(
      backgroundColor: bg,
      child: Text(
        person.name.isEmpty ? '?' : person.name.characters.first.toUpperCase(),
        style: TextStyle(color: fg, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final String value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(18),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.schedule_rounded),
      ),
      child: Text(value, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _AdaptiveTimeFields extends StatelessWidget {
  const _AdaptiveTimeFields({required this.start, required this.end});

  final Widget start;
  final Widget end;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaledText = MediaQuery.textScalerOf(context).scale(16);
      if (constraints.maxWidth < 340 || scaledText > 21) {
        return Column(children: [start, const SizedBox(height: 12), end]);
      }
      return Row(
        children: [
          Expanded(child: start),
          const SizedBox(width: 12),
          Expanded(child: end),
        ],
      );
    },
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.value);
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      value.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.1,
      ),
    ),
  );
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      onTap: onTap,
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(
          icon,
          size: 22,
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    required this.value,
    required this.onChanged,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Card(
    child: SwitchListTile.adaptive(
      value: value,
      onChanged: onChanged,
      secondary: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(
          icon,
          size: 22,
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
    ),
  );
}

final Map<String, ThemeData> _cachedThemes = <String, ThemeData>{};

ThemeData _themeForCached(
  AppThemeMode mode, {
  AppDesignStyle designStyle = AppDesignStyle.swiss,
}) => _cachedThemes.putIfAbsent(
  '${mode.name}-${designStyle.name}',
  () => AppTheme.forMode(mode, designStyle: designStyle),
);

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.mode});

  final AppThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final scheme = _themeForCached(mode).colorScheme;
    return SizedBox(
      width: 54,
      height: 30,
      child: Stack(
        children: [
          _ThemeDot(color: scheme.surface, left: 0),
          _ThemeDot(color: scheme.primaryContainer, left: 12),
          _ThemeDot(color: scheme.primary, left: 24),
        ],
      ),
    );
  }
}

class _ThemeDot extends StatelessWidget {
  const _ThemeDot({required this.color, required this.left});

  final Color color;
  final double left;

  @override
  Widget build(BuildContext context) => Positioned(
    left: left,
    top: 2,
    child: Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
  );
}

class _WorkProfileHeader extends StatelessWidget {
  const _WorkProfileHeader({required this.data, required this.isRussian});

  final AppState data;
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: scheme.secondary,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.badge_outlined, color: scheme.onSecondary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isRussian ? 'Мой график' : 'My schedule',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${_scheduleName(data.schedule.type, isRussian)} · '
                  '${data.schedule.start.format()}–${data.schedule.end.format()}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend({required this.isRussian});

  final bool isRussian;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 8,
    children: [
      _LegendItem(
        color: Theme.of(context).colorScheme.secondaryContainer,
        label: isRussian ? 'По графику' : 'Scheduled',
      ),
      _LegendItem(
        color: Theme.of(context).colorScheme.primaryContainer,
        label: isRussian ? 'Заполнено' : 'Completed',
      ),
    ],
  );
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      const SizedBox(width: 7),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
    ],
  );
}

Future<void> _selectLanguage(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final strings = Strings(data.settings.language);
  final result = await showCraftSelectorSheet<AppLanguage>(
    context: context,
    title: strings.languageDialogTitle,
    selectedValue: data.settings.language,
    items: const [
      CraftOptionItem<AppLanguage>(
        value: AppLanguage.russian,
        title: 'Русский',
        subtitle: 'Russian · Основной интерфейс и расчёты',
        badge: 'RU',
        icon: Icons.translate_rounded,
      ),
      CraftOptionItem<AppLanguage>(
        value: AppLanguage.english,
        title: 'English',
        subtitle: 'English · Full UI and payroll reports',
        badge: 'EN',
        icon: Icons.language_rounded,
      ),
    ],
  );
  if (result != null) {
    await controller.updateSettings(data.settings.copyWith(language: result));
  }
}

Future<void> _selectTheme(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final ru = data.settings.language == AppLanguage.russian;
  final result = await showCraftSelectorSheet<AppThemeMode>(
    context: context,
    title: ru ? 'Цветовая палитра' : 'Color palette',
    searchable: true,
    searchHint: ru ? 'Поиск палитры...' : 'Search palette...',
    selectedValue: data.settings.themeMode,
    items: [
      for (final item in AppThemeMode.values)
        CraftOptionItem<AppThemeMode>(
          value: item,
          title: _themeName(item, ru),
          subtitle: item == AppThemeMode.chamber
              ? (ru ? 'Тёмная палитра' : 'Dark palette')
              : (ru ? 'Светлая палитра' : 'Light palette'),
          leading: _ThemePreview(mode: item),
        ),
    ],
  );
  if (result != null) {
    await controller.updateSettings(data.settings.copyWith(themeMode: result));
  }
}

Future<void> _showSupport(BuildContext context, bool isRussian) async {
  const endpoints = [
    _SupportAddress(
      titleRu: 'Bitcoin (BTC)',
      titleEn: 'Bitcoin (BTC)',
      networkRu: 'Сеть Bitcoin',
      networkEn: 'Bitcoin network',
      value: 'bc1qhft9dxkn0g07zm9ht8zrfqyrh85djhueu4q49k',
    ),
    _SupportAddress(
      titleRu: 'Ethereum (ETH)',
      titleEn: 'Ethereum (ETH)',
      networkRu: 'Сеть Ethereum',
      networkEn: 'Ethereum network',
      value: '0x5311B0318A24F63196A572b447609bc336A4C7b2',
    ),
    _SupportAddress(
      titleRu: 'Solana (SOL)',
      titleEn: 'Solana (SOL)',
      networkRu: 'Сеть Solana',
      networkEn: 'Solana network',
      value: '9i76uPGouNh8KVB8LtippfFY7p6kG2ZSLbtLwPqb6i76',
    ),
    _SupportAddress(
      titleRu: 'USDT (Tether)',
      titleEn: 'USDT (Tether)',
      networkRu: 'Только сеть Solana (SPL)',
      networkEn: 'Solana network (SPL) only',
      value: '9i76uPGouNh8KVB8LtippfFY7p6kG2ZSLbtLwPqb6i76',
    ),
  ];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(isRussian ? 'Поддержать разработку' : 'Support development'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isRussian
                    ? 'Проверяйте сеть перед отправкой. Нажмите на значок, чтобы скопировать адрес.'
                    : 'Verify the network before sending. Tap the icon to copy an address.',
              ),
              const SizedBox(height: 12),
              ...endpoints.map(
                (endpoint) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(isRussian ? endpoint.titleRu : endpoint.titleEn),
                  subtitle: Text(
                    '${isRussian ? endpoint.networkRu : endpoint.networkEn}\n${endpoint.value}',
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: isRussian ? 'Скопировать адрес' : 'Copy address',
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: endpoint.value),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isRussian ? 'Адрес скопирован' : 'Address copied',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_outlined),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(isRussian ? 'Закрыть' : 'Close'),
        ),
      ],
    ),
  );
}

class _SupportAddress {
  const _SupportAddress({
    required this.titleRu,
    required this.titleEn,
    required this.networkRu,
    required this.networkEn,
    required this.value,
  });

  final String titleRu;
  final String titleEn;
  final String networkRu;
  final String networkEn;
  final String value;
}

Future<void> _editSchedule(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  ScheduleType type = data.schedule.type;
  WorkTime start = data.schedule.start;
  WorkTime end = data.schedule.end;
  final days = {...data.schedule.weekdays};
  int customWorkDays = data.schedule.customWorkDays;
  int customRestDays = data.schedule.customRestDays;
  final strings = Strings(data.settings.language);
  final isRu = strings.isRu;
  final workDaysCtrl = TextEditingController(text: '$customWorkDays');
  final restDaysCtrl = TextEditingController(text: '$customRestDays');
  final result = await showDialog<Schedule>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(strings.scheduleTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CraftCard(
                onTap: () async {
                  final picked = await showCraftSelectorSheet<ScheduleType>(
                    context: context,
                    title: strings.scheduleTitle,
                    selectedValue: type,
                    items: [
                      for (final item in ScheduleType.values)
                        CraftOptionItem<ScheduleType>(
                          value: item,
                          title: _scheduleName(item, isRu),
                          subtitle: _scheduleDescription(item, isRu),
                          icon: Icons.calendar_view_week_outlined,
                        ),
                    ],
                  );
                  if (picked != null) {
                    setState(() => type = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_view_week_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _scheduleName(type, isRu),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            _scheduleDescription(type, isRu),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _AdaptiveTimeFields(
                start: _TimeTile(
                  label: strings.startLabel,
                  value: start.format(),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: start.hour,
                        minute: start.minute,
                      ),
                    );
                    if (value != null) {
                      setState(() => start = WorkTime(value.hour, value.minute));
                    }
                  },
                ),
                end: _TimeTile(
                  label: strings.endLabel,
                  value: end.format(),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: end.hour,
                        minute: end.minute,
                      ),
                    );
                    if (value != null) {
                      setState(() => end = WorkTime(value.hour, value.minute));
                    }
                  },
                ),
              ),
              if (type == ScheduleType.weekdays)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: CraftDayMatrixSelector(
                    selectedWeekdays: days,
                    onChanged: (next) => setState(() {
                      days
                        ..clear()
                        ..addAll(next);
                    }),
                    isRussian: isRu,
                  ),
                ),
              if (type == ScheduleType.customCycle) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: workDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: strings.customWorkDaysLabel,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: restDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: strings.customRestDaysLabel,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              final w = (int.tryParse(workDaysCtrl.text.trim()) ?? customWorkDays).clamp(1, 365);
              final r = (int.tryParse(restDaysCtrl.text.trim()) ?? customRestDays).clamp(1, 365);
              Navigator.pop(
                context,
                data.schedule.copyWith(
                  type: type,
                  start: start,
                  end: end,
                  weekdays: days,
                  customWorkDays: w,
                  customRestDays: r,
                ),
              );
            },
            child: Text(strings.save),
          ),
        ],
      ),
    ),
  );
  workDaysCtrl.dispose();
  restDaysCtrl.dispose();
  if (result != null) {
    await controller.updateSchedule(result);
  }
}

Future<void> _editPayment(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final strings = Strings(data.settings.language);
  final currency = data.settings.currency;
  final rate = TextEditingController(
    text: (data.payment.dailyRateMinor / 100).toStringAsFixed(2),
  );
  final hourlyRate = TextEditingController(
    text: (data.payment.hourlyRateMinor / 100).toStringAsFixed(2),
  );
  final percent = TextEditingController(
    text: data.payment.revenuePercent.toString(),
  );
  final advanceDay = TextEditingController(
    text: data.payment.advanceDay.toString(),
  );
  final salaryDay = TextEditingController(
    text: data.payment.salaryDay.toString(),
  );
  final advancePercent = TextEditingController(
    text: data.payment.advancePercent.toString(),
  );
  final fixedAdvance = TextEditingController(
    text: (data.payment.fixedAdvanceMinor / 100).toStringAsFixed(2),
  );
  bool trackRevenue = data.payment.trackRevenue;
  SalaryCalculationMode salaryMode = data.payment.salaryMode;
  AdvanceCalculationMode advanceMode = data.payment.advanceMode;
  PayoutCycle payoutCycle = data.payment.payoutCycle;
  bool shiftWeekendPayout = data.payment.shiftWeekendPayout;

  final result = await showDialog<PaymentSettings>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(strings.isRu ? 'Ставка и выплаты' : 'Rate and payouts'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CraftButton(
                secondary: true,
                expand: true,
                icon: Icons.functions_rounded,
                label: strings.formulaBuilderTitle,
                onPressed: () async {
                  final customResult = await showFormulaBuilderSheet(
                    context,
                    initialPayment: data.payment.copyWith(
                      salaryMode: salaryMode,
                      trackRevenue: trackRevenue,
                    ),
                    currency: currency,
                    isRussian: strings.isRu,
                    privacyHidden: data.settings.privacyHidden,
                  );
                  if (customResult != null && context.mounted) {
                    Navigator.pop(context, customResult);
                  }
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  strings.trackRevenueLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                subtitle: Text(
                  strings.trackRevenueSubtitle,
                  style: const TextStyle(fontSize: 12),
                ),
                value: trackRevenue,
                onChanged: (val) {
                  setDialogState(() => trackRevenue = val);
                },
              ),
              const Divider(height: 20),
              Text(
                strings.salaryModeLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftInlineSelectorGrid<SalaryCalculationMode>(
                items: [
                  for (final m in SalaryCalculationMode.values)
                    CraftOptionItem<SalaryCalculationMode>(
                      value: m,
                      title: strings.salaryModeName(m),
                      icon: m == SalaryCalculationMode.customFormula
                          ? Icons.functions_rounded
                          : Icons.payments_outlined,
                    ),
                ],
                selectedValue: salaryMode,
                onChanged: (m) => setDialogState(() => salaryMode = m),
              ),
              const SizedBox(height: 14),
              if (salaryMode == SalaryCalculationMode.daily ||
                  salaryMode == SalaryCalculationMode.combined) ...[
                TextField(
                  controller: rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.isRu ? 'Оклад за смену' : 'Shift rate',
                    suffixText: currency.symbol,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (salaryMode == SalaryCalculationMode.hourly ||
                  salaryMode == SalaryCalculationMode.combined) ...[
                TextField(
                  controller: hourlyRate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.hourlyRateLabel,
                    suffixText: '${currency.symbol}/${strings.isRu ? "ч" : "h"}',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (trackRevenue) ...[
                TextField(
                  controller: percent,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.isRu ? 'Процент от выручки' : 'Revenue percent',
                    suffixText: '%',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const Divider(height: 20),
              Text(
                strings.payoutCycleLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftCard(
                onTap: () async {
                  final picked = await showCraftSelectorSheet<PayoutCycle>(
                    context: context,
                    title: strings.payoutCycleLabel,
                    selectedValue: payoutCycle,
                    items: [
                      for (final c in PayoutCycle.values)
                        CraftOptionItem<PayoutCycle>(
                          value: c,
                          title: strings.payoutCycleName(c),
                          subtitle: strings.payoutCycleDescription(c),
                          icon: Icons.event_repeat_rounded,
                        ),
                    ],
                  );
                  if (picked != null) {
                    setDialogState(() => payoutCycle = picked);
                  }
                },
                child: Row(
                  children: [
                    Icon(
                      Icons.event_repeat_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(strings.payoutCycleName(payoutCycle))),
                    const Icon(Icons.expand_more_rounded),
                  ],
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.shiftWeekendPayoutLabel),
                subtitle: Text(strings.shiftWeekendPayoutSubtitle),
                value: shiftWeekendPayout,
                onChanged: (v) => setDialogState(() => shiftWeekendPayout = v),
              ),
              const Divider(height: 20),
              Text(
                strings.advanceModeLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              CraftInlineSelectorGrid<AdvanceCalculationMode>(
                items: [
                  CraftOptionItem(value: AdvanceCalculationMode.percent, title: strings.modePercent),
                  CraftOptionItem(value: AdvanceCalculationMode.shiftsWorked, title: strings.modeShiftsWorked),
                  CraftOptionItem(value: AdvanceCalculationMode.fixedAmount, title: strings.modeFixedAmount),
                  CraftOptionItem(value: AdvanceCalculationMode.hourly, title: strings.modeHourly),
                ],
                selectedValue: advanceMode,
                onChanged: (m) => setDialogState(() => advanceMode = m),
              ),
              const SizedBox(height: 14),
              if (advanceMode == AdvanceCalculationMode.percent) ...[
                TextField(
                  controller: advancePercent,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: strings.isRu ? 'Аванс от заработка' : 'Advance share',
                    suffixText: '%',
                    helperText: strings.isRu
                        ? 'Зарплата автоматически: ${(100 - (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100))}%'
                        : 'Salary remainder: ${(100 - (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100))}%',
                  ),
                ),
                const SizedBox(height: 12),
              ] else if (advanceMode == AdvanceCalculationMode.fixedAmount) ...[
                TextField(
                  controller: fixedAdvance,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.fixedAdvanceLabel,
                    suffixText: currency.symbol,
                    helperText: strings.isRu
                        ? 'Точная сумма выплачиваемого аванса'
                        : 'Exact advance payout amount',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: advanceDay,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.advanceDayLabel,
                  helperText: strings.isRu ? 'Число месяца (1–31)' : 'Day of month (1–31)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: salaryDay,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.salaryDayLabel,
                  helperText: strings.isRu ? 'Число месяца (1–31)' : 'Day of month (1–31)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () {
              final parsedAdv = int.tryParse(advanceDay.text.trim()) ?? data.payment.advanceDay;
              final parsedSal = int.tryParse(salaryDay.text.trim()) ?? data.payment.salaryDay;
              Navigator.pop(
                context,
                data.payment.copyWith(
                  dailyRateMinor: ((num.tryParse(rate.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                  hourlyRateMinor: ((num.tryParse(hourlyRate.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                  salaryMode: salaryMode,
                  revenuePercent: trackRevenue
                      ? (num.tryParse(percent.text.replaceAll(',', '.'))?.toDouble() ?? 0)
                      : 0,
                  advanceDay: parsedAdv.clamp(1, 31),
                  salaryDay: parsedSal.clamp(1, 31),
                  advancePercent: (int.tryParse(advancePercent.text.trim()) ?? data.payment.advancePercent).clamp(0, 100),
                  trackRevenue: trackRevenue,
                  advanceMode: advanceMode,
                  fixedAdvanceMinor: ((num.tryParse(fixedAdvance.text.replaceAll(',', '.')) ?? 0) * 100).round(),
                  payoutCycle: payoutCycle,
                  shiftWeekendPayout: shiftWeekendPayout,
                ),
              );
            },
            child: Text(strings.save),
          ),
        ],
      ),
    ),
  );
  rate.dispose();
  hourlyRate.dispose();
  percent.dispose();
  advanceDay.dispose();
  salaryDay.dispose();
  advancePercent.dispose();
  fixedAdvance.dispose();
  if (result != null) {
    await controller.updatePayment(result);
  }
}

Future<void> _manageColleagues(
  BuildContext context,
  AppController controller,
) async {
  final text = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Consumer(
        builder: (context, ref, _) {
          final latest = ref.watch(appControllerProvider).requireValue;
          final strings = Strings(latest.settings.language);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.colleaguesTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: latest.colleagues
                      .map(
                        (person) => ListTile(
                          leading: _Avatar(person: person),
                          title: Text(person.name),
                          trailing: IconButton(
                            onPressed: () =>
                                controller.deleteColleague(person.id),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: text,
                      decoration: InputDecoration(
                        hintText: strings.colleagueNameHint,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: () async {
                      await controller.addColleague(text.text);
                      text.clear();
                    },
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
  text.dispose();
}

Future<void> _export(
  BuildContext context,
  AppController controller,
  bool ru,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(ru ? 'Экспорт backup' : 'Export backup'),
      content: Text(
        ru
            ? 'Резервная копия создаётся в незашифрованном JSON-файле. Не передавайте его посторонним.'
            : 'The backup is an unencrypted JSON file. Do not share it with people you do not trust.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(ru ? 'Продолжить' : 'Continue'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}aperture_grafik_backup_${DateTime.now().toIso8601String().replaceAll(':', '-')}.json',
    );
    await file.writeAsString(controller.exportBackup());
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: ru
            ? 'Резервная копия Aperture Grafik. Файл не зашифрован.'
            : 'Aperture Grafik backup. This file is unencrypted.',
      ),
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Не удалось экспортировать backup.'
                : 'Could not export backup.',
          ),
        ),
      );
    }
  }
}

Future<void> _showAutomaticBackupInfo(BuildContext context, bool ru) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.backup_outlined),
      title: Text(ru ? 'Автокопия перед обновлением' : 'Automatic backup'),
      content: Text(
        ru
            ? 'Перед запуском установки приложение автоматически сохраняет полный JSON-файл во внутреннюю папку данных. Если создать копию не удастся, установка обновления не начнётся. Хранятся 8 последних копий.'
            : 'Before opening the installer, the app saves a full JSON file in its local app data. If saving fails, installation will not start. The 8 latest copies are kept.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(ru ? 'Понятно' : 'Got it'),
        ),
      ],
    ),
  );
}

Future<void> _import(
  BuildContext context,
  AppController controller,
  bool ru,
) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['json'],
    withData: true,
  );
  if (!context.mounted) return;
  if (picked == null ||
      picked.files.isEmpty ||
      picked.files.first.bytes == null) {
    return;
  }
  final bytes = picked.files.first.bytes!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(ru ? 'Заменить данные?' : 'Replace data?'),
      content: Text(
        ru
            ? 'Текущие локальные данные будут заменены содержимым backup.'
            : 'Current local data will be replaced by this backup.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(ru ? 'Импортировать' : 'Import'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await controller.importBackup(utf8.decode(bytes));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ru ? 'Данные восстановлены.' : 'Data restored.'),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Неверный или несовместимый backup.'
                : 'Invalid or incompatible backup.',
          ),
        ),
      );
    }
  }
}

double _computeWorkedHours(DateTime start, DateTime end) {
  final effectiveEnd = end.isBefore(start)
      ? end.add(const Duration(days: 1))
      : end;
  final minutes = effectiveEnd.difference(start).inMinutes;
  return minutes <= 0 ? 0.0 : minutes / 60.0;
}

bool _sameDay(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

/// "0.3.3+9" → "3.3"  |  "1.2.0" → "1.2.0"
String displayVersion(String raw) {
  final v = raw.split('+').first; // strip build number
  final parts = v.split('.');
  if (parts.length >= 3 && parts[0] == '0') {
    return '${parts[1]}.${parts[2]}';
  }
  return v;
}

String money(AppState data, int minor) => formatMoneyMinor(
  minor,
  currency: data.settings.currency,
  isRussian: data.settings.language == AppLanguage.russian,
  showDecimalsIfWhole: true,
);

Future<void> _selectCurrency(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final isRu = data.settings.language == AppLanguage.russian;
  final selected = await showCraftSelectorSheet<Currency>(
    context: context,
    title: isRu ? 'Выберите валюту' : 'Select currency',
    selectedValue: data.settings.currency,
    items: [
      for (final c in Currency.values)
        CraftOptionItem<Currency>(
          value: c,
          title: '${c.symbol} · ${isRu ? c.labelRu : c.labelEn}',
          subtitle: formatMoneyMinor(
            150000,
            currency: c,
            isRussian: isRu,
          ),
          badge: c.code,
          icon: Icons.currency_exchange_rounded,
        ),
    ],
  );
  if (selected != null) {
    await controller.setCurrency(selected);
  }
}

Future<void> _selectWidgetPrivacyMode(
  BuildContext context,
  AppState data,
  AppController controller,
) async {
  final isRu = data.settings.language == AppLanguage.russian;
  final selected = await showCraftSelectorSheet<WidgetPrivacyMode>(
    context: context,
    title: isRu ? 'Приватность виджета' : 'Widget privacy mode',
    selectedValue: data.settings.widgetPrivacyMode,
    items: [
      CraftOptionItem<WidgetPrivacyMode>(
        value: WidgetPrivacyMode.respectPrivacy,
        title: isRu ? 'Уважать «глаз» и PIN' : 'Respect eye & PIN privacy',
        subtitle: isRu
            ? 'Прячет суммы как •••• при активной защите'
            : 'Hides amounts as •••• when privacy is active',
        icon: Icons.visibility_off_outlined,
      ),
      CraftOptionItem<WidgetPrivacyMode>(
        value: WidgetPrivacyMode.alwaysShow,
        title: isRu ? 'Всегда показывать суммы' : 'Always show amounts',
        subtitle: isRu
            ? 'На виджете всегда видны смена, месяц и выплата'
            : 'Always shows shift, month earnings and payout',
        icon: Icons.visibility_outlined,
      ),
      CraftOptionItem<WidgetPrivacyMode>(
        value: WidgetPrivacyMode.scheduleOnly,
        title: isRu ? 'Только расписание (без денег)' : 'Schedule only (no money)',
        subtitle: isRu
            ? 'Показывает только дату и время ближайшей смены'
            : 'Shows only next shift date and time',
        icon: Icons.calendar_today_outlined,
      ),
    ],
  );
  if (selected != null) {
    await controller.setWidgetPrivacyMode(selected);
  }
}

String _scheduleName(ScheduleType type, bool ru) =>
    Strings(ru ? AppLanguage.russian : AppLanguage.english).scheduleTypeName(type);
String _scheduleDescription(ScheduleType type, bool ru) =>
    Strings(ru ? AppLanguage.russian : AppLanguage.english).scheduleTypeDescription(type);
String _themeName(AppThemeMode mode, bool ru) => switch (mode) {
  AppThemeMode.standard => ru ? 'Графит' : 'Graphite',
  AppThemeMode.laboratory => ru ? 'Песок' : 'Sand',
  AppThemeMode.aperture => ru ? 'Янтарь' : 'Amber',
  AppThemeMode.chamber => ru ? 'Обсидиан' : 'Obsidian',
  AppThemeMode.ocean => ru ? 'Океан' : 'Ocean',
  AppThemeMode.forest => ru ? 'Хвоя' : 'Forest',
  AppThemeMode.sakura => ru ? 'Брусника' : 'Berry',
  AppThemeMode.sunset => ru ? 'Терракота' : 'Terracotta',
  AppThemeMode.slate => ru ? 'Индиго' : 'Indigo',
};
