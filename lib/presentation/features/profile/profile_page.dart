import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/security/app_lock_service.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';
import '../expenses/expenses_sheet.dart';
import '../goals/goals_page.dart';
import '../reports/reports_sheet.dart';
import '../security/app_lock_screen.dart';
import '../settings/app_settings_dialogs.dart';
import '../settings/formula_builder_sheet.dart';
import '../simulator/what_if_simulator_sheet.dart';
import '../sync/aqsi_sync_sheet.dart';
import '../sync/learned_shift_sheet.dart';
import '../updates/app_update_flows.dart';
import '../workplaces/workplaces_sheet.dart';
import 'launcher_and_widgets_section.dart';
import 'about_version_tile.dart';
import 'install_telemetry_section.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({required this.data, super.key});
  final AppState data;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  late final Future<PackageInfo> _packageInfoFuture =
      PackageInfo.fromPlatform();

  Future<bool> _verifyLockBeforeDisable(
    BuildContext context,
    AppState data,
    Strings strings,
    AppLockService lockService,
  ) async {
    final hasPin = await lockService.hasPin();
    if (!hasPin) return true;
    if (data.settings.biometricsEnabled) {
      final canBio = await lockService.canUseBiometrics();
      if (canBio) {
        final bioOk = await lockService.authenticateBiometric(
          reason: strings.confirmPinToDisableLock,
        );
        if (bioOk) return true;
      }
    }
    if (!context.mounted) return false;
    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => Dialog.fullscreen(
        child: Stack(
          children: [
            AppLockScreen(
              isRussian: strings.isRu,
              biometricsEnabled: false,
              lockService: lockService,
              onUnlocked: () => Navigator.of(dialogCtx).pop(true),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: SafeArea(
                child: IconButton(
                  tooltip: strings.cancel,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(dialogCtx).pop(false),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return verified == true;
  }

  String _aqsiTileSubtitle(AppState data, Strings strings) {
    final hasOnlineShifts = data.shifts.any(
      (s) => s.origin == DataOrigin.online,
    );
    final isConnected =
        data.settings.aqsiOriginUrl != null ||
        data.settings.aqsiStaffName != null;
    final visLabel = switch (data.settings.dataVisibilityMode) {
      DataVisibilityMode.combined => strings.dataVisibilityAllShort,
      DataVisibilityMode.offlineOnly => strings.dataOriginOffline,
      DataVisibilityMode.onlineOnly => strings.dataOriginOnline,
    };
    if (!isConnected && !hasOnlineShifts) {
      return strings.aqsiSyncSubtitle;
    }
    final who = data.settings.aqsiStaffName?.isNotEmpty == true
        ? data.settings.aqsiStaffName!
        : strings.aqsiConnectedStatus;
    final syncTime = data.settings.aqsiLastSyncAt != null
        ? DateFormat(
            strings.isRu ? 'dd.MM HH:mm' : 'MM/dd HH:mm',
          ).format(data.settings.aqsiLastSyncAt!)
        : null;
    final timePart = syncTime != null ? ' · $syncTime' : '';
    return '$who$timePart · $visLabel';
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final strings = Strings(data.settings.language);
    final modules = data.settings.featureModules;
    final controller = ref.read(appControllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final styleTileExtent =
        (96.0 + 24.0 * textScale.clamp(1.0, 2.2)).ceilToDouble();
    return PageScaffold(
      title: strings.profile,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          WorkProfileHeader(data: data, isRussian: strings.isRu),
          const SizedBox(height: 22),
          InstallTelemetrySection(isRussian: strings.isRu),
          const SizedBox(height: 18),
          SectionTitle(strings.appModulesTitle),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              strings.appModulesSubtitle,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          SettingsSwitch(
            value: modules.reportsAndTaxEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(reportsAndTaxEnabled: value),
            ),
            icon: Icons.picture_as_pdf_outlined,
            title: strings.moduleReportsAndTax,
            subtitle: strings.exportReport,
          ),
          SettingsSwitch(
            value: modules.goalsEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(goalsEnabled: value),
            ),
            icon: Icons.flag_outlined,
            title: strings.moduleGoals,
            subtitle: strings.goalsTitle,
          ),
          SettingsSwitch(
            value: modules.multiWorkplaceEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(multiWorkplaceEnabled: value),
            ),
            icon: Icons.storefront_outlined,
            title: strings.moduleMultiWorkplace,
            subtitle: strings.workplacesTitle,
          ),
          SettingsSwitch(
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
          SettingsSwitch(
            value: modules.securityAndPrivacyEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(securityAndPrivacyEnabled: value),
            ),
            icon: Icons.shield_outlined,
            title: strings.moduleSecurityAndPrivacy,
            subtitle: strings.securityTitle,
          ),
          SettingsSwitch(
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
          SettingsSwitch(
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
          SettingsSwitch(
            value: modules.homeWidgetEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(homeWidgetEnabled: value),
            ),
            icon: Icons.widgets_outlined,
            title: strings.isRu
                ? 'Виджет рабочего стола'
                : 'Home screen widget',
            subtitle: strings.isRu
                ? 'Следующая смена и выплата на экране'
                : 'Next shift & payout on Android home screen',
          ),
          SettingsSwitch(
            value: modules.advancedAnalyticsEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(advancedAnalyticsEnabled: value),
            ),
            icon: Icons.insights_outlined,
            title: strings.isRu
                ? 'Глубокая аналитика и поиск'
                : 'Deep analytics & search',
            subtitle: strings.isRu
                ? 'Дни недели, коллеги и фильтр смен'
                : 'Weekdays, colleagues & shift search',
          ),
          SettingsSwitch(
            value: modules.simulatorEnabled,
            onChanged: (value) => controller.updateFeatureModules(
              modules.copyWith(simulatorEnabled: value),
            ),
            icon: Icons.science_outlined,
            title: strings.moduleSimulator,
            subtitle: strings.simulatorSubtitle,
          ),
          SettingsSwitch(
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
          SettingsSwitch(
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
            SettingsTile(
              icon: Icons.receipt_long_outlined,
              title: strings.isRu ? 'Рабочие расходы' : 'Work expenses',
              subtitle: strings.isRu
                  ? 'Добавить, изменить или настроить авто-расходы'
                  : 'Add, edit or configure auto-expenses',
              onTap: () => showExpensesSheet(context, ref),
            ),
          if (modules.simulatorEnabled)
            SettingsTile(
              icon: Icons.science_outlined,
              title: strings.simulatorTitle,
              subtitle: strings.simulatorSubtitle,
              onTap: () => showWhatIfSimulatorSheet(context, ref),
            ),
          if (modules.homeWidgetEnabled)
            SettingsTile(
              icon: Icons.widgets_outlined,
              title: strings.isRu ? 'Приватность виджета' : 'Widget privacy',
              subtitle: switch (data.settings.widgetPrivacyMode) {
                WidgetPrivacyMode.respectPrivacy =>
                  strings.isRu
                      ? 'Прятать суммы при «глазе»/PIN'
                      : 'Respect eye/PIN privacy',
                WidgetPrivacyMode.alwaysShow =>
                  strings.isRu ? 'Показывать всё' : 'Always show everything',
                WidgetPrivacyMode.scheduleOnly =>
                  strings.isRu ? 'Только расписание' : 'Schedule only',
              },
              onTap: () => selectWidgetPrivacyMode(context, data, controller),
            ),
          const SizedBox(height: 18),
          SectionTitle(strings.isRu ? 'Оформление' : 'Appearance'),
          SettingsTile(
            icon: Icons.currency_exchange_rounded,
            title: strings.isRu ? 'Валюта' : 'Currency',
            subtitle:
                '${data.settings.currency.symbol} ${data.settings.currency.code} · ${strings.isRu ? data.settings.currency.labelRu : data.settings.currency.labelEn}',
            onTap: () => selectCurrency(context, data, controller),
          ),
          SettingsTile(
            icon: Icons.language,
            title: strings.isRu ? 'Язык' : 'Language',
            subtitle: data.settings.language == AppLanguage.russian
                ? 'Русский'
                : 'English',
            onTap: () => selectLanguage(context, data, controller),
          ),
          SettingsTile(
            icon: Icons.palette_outlined,
            title: strings.isRu ? 'Цветовая палитра' : 'Color palette',
            subtitle: themeName(data.settings.themeMode, strings.isRu),
            onTap: () => selectTheme(context, data, controller),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: AppDesignStyle.values.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              mainAxisExtent: styleTileExtent,
            ),
            itemBuilder: (context, i) {
              final style = AppDesignStyle.values[i];
              return StylePreviewTile(
                style: style,
                scheme: scheme,
                brightness: brightness,
                currency: data.settings.currency,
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
          SettingsSwitch(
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
          SettingsSwitch(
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
          SettingsSwitch(
            value: data.settings.payoutNotificationsEnabled,
            onChanged: (value) => controller.updateSettings(
              data.settings.copyWith(payoutNotificationsEnabled: value),
            ),
            icon: Icons.paid_outlined,
            title: strings.payoutNotifications,
            subtitle: strings.payoutNotificationsSubtitle,
          ),
          SettingsSwitch(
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
            SectionTitle(strings.securityTitle),
            SettingsSwitch(
              value: data.settings.privacyHidden,
              onChanged: (_) => controller.togglePrivacyHidden(),
              icon: Icons.visibility_off_outlined,
              title: strings.privacyHiddenLabel,
              subtitle: strings.isRu
                  ? 'Маскирует суммы на экранах как •••• ${data.settings.currency.symbol}'
                  : 'Masks amounts on screens as •••• ${data.settings.currency.symbol}',
            ),
            SettingsSwitch(
              value: data.settings.appLockEnabled,
              onChanged: (value) async {
                final lockService = AppLockService.instance;
                if (value) {
                  final hasPin = await lockService.hasPin();
                  if (!hasPin) {
                    if (!context.mounted) return;
                    final saved = await showPinSetupDialog(
                      context,
                      isRussian: strings.isRu,
                      lockService: lockService,
                    );
                    if (!saved || !context.mounted) return;
                  }
                } else {
                  final verified = await _verifyLockBeforeDisable(
                    context,
                    data,
                    strings,
                    lockService,
                  );
                  if (!verified || !context.mounted) return;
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
              SettingsSwitch(
                value: data.settings.biometricsEnabled,
                onChanged: controller.setBiometricsEnabled,
                icon: Icons.fingerprint_rounded,
                title: strings.biometricsLabel,
                subtitle: strings.isRu
                    ? 'Face ID / отпечаток пальца'
                    : 'Face ID / fingerprint unlock',
              ),
              SettingsTile(
                icon: Icons.password_rounded,
                title: strings.setupPinTitle,
                subtitle: strings.isRu ? 'Изменить PIN-код' : 'Change PIN',
                onTap: () => showPinSetupDialog(
                  context,
                  isRussian: strings.isRu,
                  lockService: AppLockService.instance,
                ),
              ),
            ],
          ],
          const SizedBox(height: 18),
          SectionTitle(strings.isRu ? 'Работа' : 'Work'),
          if (modules.multiWorkplaceEnabled)
            SettingsTile(
              icon: Icons.storefront_outlined,
              title: strings.workplacesTitle,
              subtitle: strings.isRu
                  ? '${data.workplaces.length} точек'
                  : '${data.workplaces.length} workplaces',
              onTap: () => showWorkplacesSheet(context, ref),
            ),
          if (modules.goalsEnabled)
            SettingsTile(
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
            SettingsTile(
              icon: Icons.picture_as_pdf_outlined,
              title: strings.exportReport,
              subtitle: strings.taxModeName(data.payment.taxMode),
              onTap: () => showReportsSheet(context, ref),
            ),
          SettingsTile(
            icon: Icons.schedule,
            title: strings.isRu ? 'График' : 'Schedule',
            subtitle:
                '${scheduleName(data.schedule.type, strings.isRu)} · ${data.schedule.start.format()}–${data.schedule.end.format()}',
            onTap: () => editScheduleDialog(context, data, controller),
          ),
          SettingsTile(
            icon: Icons.payments_outlined,
            title: strings.isRu ? 'Ставка и выплаты' : 'Pay and payouts',
            subtitle: paymentSubtitle(data, strings),
            onTap: () => editPaymentDialog(context, data, controller),
          ),
          SettingsTile(
            icon: Icons.functions_rounded,
            title: strings.formulaBuilderTitle,
            subtitle:
                data.payment.salaryMode == SalaryCalculationMode.customFormula
                ? (data.payment.customFormula ??
                      strings.salaryModeCustomFormula)
                : strings.salaryModeName(data.payment.salaryMode),
            onTap: () async {
              final updated = await showFormulaBuilderSheet(
                context,
                initialPayment: data.payment,
                currency: data.settings.currency,
                isRussian: strings.isRu,
                privacyHidden: data.settings.privacyHidden,
              );
              if (!mounted) return;
              if (updated != null) {
                await controller.updatePayment(updated);
              }
            },
          ),
          SettingsTile(
            icon: Icons.people_outline,
            title: strings.isRu ? 'Коллеги' : 'Colleagues',
            subtitle: strings.isRu
                ? '${data.colleagues.length} в справочнике'
                : '${data.colleagues.length} in directory',
            onTap: () => manageColleaguesDialog(context, controller),
          ),
          const SizedBox(height: 18),
          SectionTitle(
            strings.isRu ? 'Поддержка проекта' : 'Support the project',
          ),
          SettingsTile(
            icon: Icons.star_rounded,
            title: strings.rateApp,
            subtitle: strings.rateAppSubtitle,
            onTap: () => showRatingDialog(context, strings, controller, data),
          ),
          SettingsTile(
            icon: Icons.volunteer_activism_outlined,
            title: strings.isRu
                ? 'Поддержать разработку'
                : 'Support development',
            subtitle: strings.isRu
                ? 'BTC, ETH, SOL и USDT (Solana)'
                : 'BTC, ETH, SOL, and USDT (Solana)',
            onTap: () => showSupportDialog(context, strings.isRu),
          ),
          const SizedBox(height: 18),
          SectionTitle(strings.isRu ? 'Данные' : 'Data'),
          SettingsTile(
            icon: data.settings.aqsiOriginUrl != null
                ? Icons.cloud_done_outlined
                : Icons.cloud_sync_outlined,
            title: strings.aqsiSyncTitle,
            subtitle: _aqsiTileSubtitle(data, strings),
            onTap: () => showAqsiSyncSheet(context, ref),
          ),
          SettingsTile(
            icon: Icons.schema_outlined,
            title: strings.learnedSyncTitle,
            subtitle: strings.learnedSyncSubtitle,
            onTap: () => showLearnedShiftSheet(context, ref),
          ),
          SettingsTile(
            icon: Icons.upload_file_outlined,
            title: strings.isRu ? 'Экспорт backup' : 'Export backup',
            subtitle: strings.isRu
                ? 'JSON-файл без шифрования'
                : 'Unencrypted JSON file',
            onTap: () => exportBackup(context, controller, strings.isRu),
          ),
          SettingsTile(
            icon: Icons.backup_outlined,
            title: strings.isRu
                ? 'Автокопия перед обновлением'
                : 'Automatic pre-update backup',
            subtitle: strings.isRu
                ? 'Сохраняется перед установкой обновления · хранятся 8 последних'
                : 'Saved before an update is installed · keeps the latest 8',
            onTap: () => showAutomaticBackupInfo(context, strings.isRu),
          ),
          SettingsTile(
            icon: Icons.download_outlined,
            title: strings.isRu ? 'Импорт backup' : 'Import backup',
            subtitle: strings.isRu
                ? 'Заменит все локальные данные'
                : 'Replaces all local data',
            onTap: () => importBackup(context, controller, strings.isRu),
          ),
          const SizedBox(height: 18),
          SectionTitle(strings.isRu ? 'О приложении' : 'About'),
          FutureBuilder<PackageInfo>(
            future: _packageInfoFuture,
            builder: (context, snap) {
              final ver = snap.hasData
                  ? 'Aperture Grafik ${displayVersion(snap.data!.version)}'
                  : 'Aperture Grafik';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingsTile(
                    icon: Icons.system_update_rounded,
                    title: strings.checkUpdates,
                    subtitle: ver,
                    onTap: () =>
                        handleCheckUpdates(context, strings, controller),
                  ),
                  AboutVersionTile(info: snap.data, isRussian: strings.isRu),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
