import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formatting/currency_formatter.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/style_spec.dart';
import '../../domain/models.dart';
import '../../domain/revenue_recommendation_service.dart';
import '../../shared/widgets/craft_surface.dart';

String paymentSubtitle(AppState data, Strings strings) {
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

Future<void> openExternalUrl(String rawUrl) async {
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

class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions,
  });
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

class HomeGreeting extends StatelessWidget {
  const HomeGreeting({
    super.key,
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

class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.badgeLabel,
    this.badgeIcon,
    this.onBadgeTap,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final String? badgeLabel;
  final IconData? badgeIcon;
  final VoidCallback? onBadgeTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spec = StyleSpec.of(context);
    return Semantics(
      container: true,
      label: badgeLabel != null ? '$title, $badgeLabel, $subtitle' : '$title, $subtitle',
      child: CraftCard(
        elevated: true,
        backgroundColorOverride: scheme.primary,
        borderColorOverride: spec.physics == MaterialPhysics.neobrutalism
            ? spec.borderColor
            : scheme.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                CraftPill(
                  label: title,
                  icon: icon,
                  color: scheme.onPrimary.withValues(alpha: 0.16),
                  foregroundColor: scheme.onPrimary,
                ),
                if (badgeLabel != null && badgeLabel!.isNotEmpty)
                  GestureDetector(
                    onTap: onBadgeTap,
                    child: CraftPill(
                      label: badgeLabel!,
                      icon: badgeIcon,
                      color: scheme.onPrimary.withValues(alpha: 0.22),
                      foregroundColor: scheme.onPrimary,
                    ),
                  ),
              ],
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

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.hidden = false,
    this.currency,
  });
  final String label;
  final String value;
  final IconData icon;
  final bool hidden;
  final Currency? currency;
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
              currency: currency,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ],
      ),
    );
  }
}

class RevenueRecommendationCard extends StatelessWidget {
  const RevenueRecommendationCard({
    super.key,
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

class ShiftOriginBadges extends StatelessWidget {
  const ShiftOriginBadges({
    super.key,
    required this.shift,
    required this.strings,
    this.showOfflineBadge = false,
  });

  final Shift shift;
  final Strings strings;
  final bool showOfflineBadge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isOnline = shift.origin == DataOrigin.online;
    if (!isOnline && !showOfflineBadge && !shift.externalPlanned) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (isOnline || showOfflineBadge)
          CraftPill(
            label: isOnline
                ? ((shift.externalId?.startsWith('learned:') ?? false)
                      ? strings.dataOriginLearned
                      : strings.dataOriginOnline)
                : strings.dataOriginOffline,
            icon: isOnline
                ? ((shift.externalId?.startsWith('learned:') ?? false)
                      ? Icons.schema_outlined
                      : Icons.cloud_done_outlined)
                : Icons.smartphone_outlined,
            color: isOnline
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest,
            foregroundColor: isOnline
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        if (shift.externalPlanned)
          CraftPill(
            label: strings.plannedShiftBadge,
            icon: Icons.event_note_outlined,
            color: scheme.secondaryContainer,
            foregroundColor: scheme.onSecondaryContainer,
          ),
        if (shift.externalPartial)
          CraftPill(
            label: strings.partialShiftBadge,
            color: scheme.tertiaryContainer,
            foregroundColor: scheme.onTertiaryContainer,
          ),
      ],
    );
  }
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.shift, required this.data});
  final Shift shift;
  final AppState data;
  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    final scheme = Theme.of(context).colorScheme;
    final spec = StyleSpec.of(context);
    final hidden = data.settings.privacyHidden;
    final mask = '•••• ${data.settings.currency.symbol}';
    final showOffline =
        data.settings.onlineSyncEnabled ||
        data.shifts.any((s) => s.origin == DataOrigin.online);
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shift.externalPlanned
                          ? (strings.isRu ? 'Плановая смена' : 'Planned shift')
                          : (shift.kind == ShiftKind.scheduled
                                ? (strings.isRu
                                      ? 'Смена завершена'
                                      : 'Shift completed')
                                : strings.shiftKindName(shift.kind)),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (shift.origin == DataOrigin.online ||
                        showOffline ||
                        shift.externalPlanned) ...[
                      const SizedBox(height: 6),
                      ShiftOriginBadges(
                        shift: shift,
                        strings: strings,
                        showOfflineBadge: showOffline,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (data.payment.trackRevenue && shift.kind.isWorking) ...[
            SummaryLine(
              label: strings.revenue,
              value: money(data, shift.revenueMinor),
              hidden: hidden,
              mask: mask,
            ),
            const Divider(height: 22),
          ],
          SummaryLine(
            label: strings.earnings,
            value: shift.externalPlanned && shift.earningsMinor == 0
                ? '—'
                : money(data, shift.earningsMinor),
            emphasized: true,
            hidden: hidden && !(shift.externalPlanned && shift.earningsMinor == 0),
            mask: mask,
          ),
        ],
      ),
    );
  }
}

class SummaryLine extends StatelessWidget {
  const SummaryLine({
    super.key,
    required this.label,
    required this.value,
    this.emphasized = false,
    this.hidden = false,
    this.mask,
    this.currency,
  });

  final String label;
  final String value;
  final bool emphasized;
  final bool hidden;
  final String? mask;
  final Currency? currency;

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
        mask: mask,
        currency: currency,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: emphasized ? Theme.of(context).colorScheme.primary : null,
        ),
      ),
    ],
  );
}

class HistoryRow extends StatelessWidget {
  const HistoryRow({
    super.key,
    required this.shift,
    required this.data,
    required this.onTap,
    this.showOriginBadge,
  });
  final Shift shift;
  final AppState data;
  final VoidCallback onTap;
  final bool? showOriginBadge;
  @override
  Widget build(BuildContext context) {
    final strings = Strings(data.settings.language);
    final hidden = data.settings.privacyHidden;
    final spec = StyleSpec.of(context);
    final mask = '•••• ${data.settings.currency.symbol}';
    final hasOnlineContext =
        showOriginBadge ??
        (data.settings.onlineSyncEnabled ||
            data.shifts.any((s) => s.origin == DataOrigin.online));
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
              shift.origin == DataOrigin.online
                  ? Icons.cloud_done_outlined
                  : (data.payment.trackRevenue && shift.kind.isWorking
                        ? Icons.payments_outlined
                        : Icons.schedule_rounded),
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
                      : (shift.origin == DataOrigin.online &&
                                shift.externalPlanned
                            ? strings.plannedShiftBadge
                            : (data.payment.trackRevenue
                                  ? '${strings.revenue}: ${hidden ? mask : money(data, shift.revenueMinor)}'
                                  : strings.hoursLabel(shift.durationHours))),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (shift.origin == DataOrigin.online ||
                    hasOnlineContext ||
                    shift.externalPlanned) ...[
                  const SizedBox(height: 6),
                  ShiftOriginBadges(
                    shift: shift,
                    strings: strings,
                    showOfflineBadge: hasOnlineContext,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          CraftMoneyText(
            shift.externalPlanned && shift.earningsMinor == 0
                ? '—'
                : money(data, shift.earningsMinor),
            hidden: hidden && !(shift.externalPlanned && shift.earningsMinor == 0),
            mask: mask,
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

class InfoCard extends StatelessWidget {
  const InfoCard({
    super.key,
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

class EmptyCard extends StatelessWidget {
  const EmptyCard({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) =>
      CraftCard(child: Text(text, textAlign: TextAlign.center));
}

class WorkAvatar extends StatelessWidget {
  const WorkAvatar({super.key, required this.person});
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

class TimeTile extends StatelessWidget {
  const TimeTile({
    super.key,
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

class AdaptiveTimeFields extends StatelessWidget {
  const AdaptiveTimeFields({super.key, required this.start, required this.end});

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

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.value, {super.key});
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

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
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

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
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

class ThemePreview extends StatelessWidget {
  const ThemePreview({super.key, required this.mode});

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

class WorkProfileHeader extends StatelessWidget {
  const WorkProfileHeader({
    super.key,
    required this.data,
    required this.isRussian,
  });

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
                  '${scheduleName(data.schedule.type, isRussian)} · '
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

class CalendarLegend extends StatelessWidget {
  const CalendarLegend({super.key, required this.isRussian});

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

double computeWorkedHours(DateTime start, DateTime end) {
  final effectiveEnd = end.isBefore(start)
      ? end.add(const Duration(days: 1))
      : end;
  final minutes = effectiveEnd.difference(start).inMinutes;
  return minutes <= 0 ? 0.0 : minutes / 60.0;
}

bool sameDay(DateTime left, DateTime right) =>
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

String scheduleName(ScheduleType type, bool ru) =>
    Strings(ru ? AppLanguage.russian : AppLanguage.english).scheduleTypeName(type);
String scheduleDescription(ScheduleType type, bool ru) =>
    Strings(ru ? AppLanguage.russian : AppLanguage.english).scheduleTypeDescription(type);
String themeName(AppThemeMode mode, bool ru) => switch (mode) {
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
