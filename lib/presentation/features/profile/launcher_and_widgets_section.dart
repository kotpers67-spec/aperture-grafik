import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/platform/launcher_icon_bridge.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

class LauncherAndWidgetsSection extends ConsumerWidget {
  const LauncherAndWidgetsSection({super.key, required this.data});

  final AppState data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings(data.settings.language);
    final controller = ref.read(appControllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final modules = data.settings.featureModules;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.launcherIconTitle,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.primary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          strings.launcherIconSubtitle,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final crossAxisCount =
                constraints.maxWidth < 300 || textScale > 1.7 ? 2 : 3;
            final extent =
                (92.0 + 26.0 * textScale.clamp(1.0, 2.2)).ceilToDouble();
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: LauncherIconStyle.values.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: extent,
              ),
              itemBuilder: (context, idx) {
                final iconStyle = LauncherIconStyle.values[idx];
                final selected = data.settings.launcherIcon == iconStyle;
                return _LauncherIconTile(
                  iconStyle: iconStyle,
                  label: strings.launcherIconName(iconStyle),
                  selected: selected,
                  onTap: () async {
                    final applied =
                        await LauncherIconBridge.setActiveIcon(iconStyle);
                    if (!applied) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(strings.launcherIconApplyFailed),
                            backgroundColor: scheme.error,
                          ),
                        );
                      }
                      return;
                    }
                    await controller.setLauncherIcon(iconStyle);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            strings.isRu
                                ? 'Ярлык «${strings.launcherIconName(iconStyle)}» применён'
                                : 'Launcher icon "${strings.launcherIconName(iconStyle)}" applied',
                          ),
                        ),
                      );
                    }
                  },
                );
              },
            );
          },
        ),
        if (modules.homeWidgetEnabled) ...[
          const SizedBox(height: 18),
          Text(
            strings.isRu ? 'Виджеты рабочего стола (4 вида)' : 'Home Screen Widgets (4 types)',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            strings.isRu
                ? '2×1 Смена, 4×2 Выплата, 4×3 Календарь+Цель, 2×2 Статистика'
                : '2×1 Shift, 4×2 Payout, 4×3 Calendar+Goal, 2×2 Stats',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _WidgetLivePreview(data: data, strings: strings),
          const SizedBox(height: 10),
          CraftCard(
            onTap: () => _pickWidgetStyle(context, data, controller, strings),
            child: Row(
              children: [
                Icon(Icons.style_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.widgetStyleTitle,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        strings.widgetStyleSyncName(data.settings.widgetStyleSync),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
          const SizedBox(height: 8),
          CraftCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.dark_mode_outlined, color: scheme.primary),
                title: Text(strings.widgetDarkFollowAppLabel),
                value: data.settings.widgetDarkModeFollowApp,
                onChanged: (v) => controller.setWidgetStyleSync(
                  data.settings.widgetStyleSync,
                  darkFollowApp: v,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pickWidgetStyle(
    BuildContext context,
    AppState data,
    AppController controller,
    Strings strings,
  ) async {
    final items = [
      for (final ws in WidgetStyleSync.values)
        CraftOptionItem<WidgetStyleSync>(
          value: ws,
          title: strings.widgetStyleSyncName(ws),
          subtitle: ws == WidgetStyleSync.followApp
              ? (strings.isRu
                    ? 'Синхронизация с выбранным стилем приложения'
                    : 'Auto-synced with active app material')
              : strings.designStyleDescription(_mapSyncToDesign(ws)),
          icon: ws == WidgetStyleSync.followApp
              ? Icons.sync_rounded
              : Icons.layers_outlined,
        ),
    ];
    final selected = await showCraftSelectorSheet<WidgetStyleSync>(
      context: context,
      title: strings.widgetStyleTitle,
      items: items,
      selectedValue: data.settings.widgetStyleSync,
    );
    if (selected != null) {
      await controller.setWidgetStyleSync(selected);
    }
  }

  static AppDesignStyle _mapSyncToDesign(WidgetStyleSync sync) => switch (sync) {
    WidgetStyleSync.followApp => AppDesignStyle.swiss,
    WidgetStyleSync.swiss => AppDesignStyle.swiss,
    WidgetStyleSync.liquidGlass => AppDesignStyle.liquidGlass,
    WidgetStyleSync.skeuomorphism => AppDesignStyle.skeuomorphism,
    WidgetStyleSync.neumorphism => AppDesignStyle.neumorphism,
    WidgetStyleSync.neobrutalism => AppDesignStyle.neobrutalism,
    WidgetStyleSync.claymorphism => AppDesignStyle.claymorphism,
  };
}

class _LauncherIconTile extends StatelessWidget {
  const _LauncherIconTile({
    required this.iconStyle,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final LauncherIconStyle iconStyle;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StyleSpec.of(context);
    final unselectedBorder = style.borderWidth > 0 && style.borderColor.a > 0
        ? style.borderColor
        : scheme.outlineVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: TactilePressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer.withValues(alpha: 0.55)
                : style.surfaceCard,
            borderRadius: BorderRadius.circular(style.controlRadius),
            border: Border.all(
              color: selected ? scheme.primary : unselectedBorder,
              width: selected ? 2 : style.borderWidth.clamp(1.0, 2.5),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _MiniLauncherIconArt(iconStyle: iconStyle),
              const SizedBox(height: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniLauncherIconArt extends StatelessWidget {
  const _MiniLauncherIconArt({required this.iconStyle});

  final LauncherIconStyle iconStyle;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, accent, border) = switch (iconStyle) {
      LauncherIconStyle.swiss => (
        const Color(0xFF0F1012),
        const Color(0xFFF5F4F0),
        const Color(0xFFD92B2B),
        null,
      ),
      LauncherIconStyle.swissPaper => (
        const Color(0xFFF5F4F0),
        const Color(0xFF111111),
        const Color(0xFFD92B2B),
        const Color(0xFF111111),
      ),
      LauncherIconStyle.liquidGlass => (
        const Color(0xFF132D54),
        const Color(0xFFFFFFFF),
        const Color(0xFF38BDF8),
        const Color(0xAAFFFFFF),
      ),
      LauncherIconStyle.braun => (
        const Color(0xFF232528),
        const Color(0xFFD1D5DB),
        const Color(0xFFF59E0B),
        const Color(0xFF4B5563),
      ),
      LauncherIconStyle.neobrutal => (
        const Color(0xFFFFF4D6),
        const Color(0xFF111111),
        const Color(0xFFFFE500),
        const Color(0xFF111111),
      ),
      LauncherIconStyle.clay => (
        const Color(0xFF4F46E5),
        const Color(0xFFFFFFFF),
        const Color(0xFFA5B4FC),
        null,
      ),
    };

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(
          iconStyle == LauncherIconStyle.neobrutal ? 6 : 12,
        ),
        border: border == null
            ? null
            : Border.all(
                color: border,
                width: iconStyle == LauncherIconStyle.neobrutal ? 2.2 : 1,
              ),
        boxShadow: iconStyle == LauncherIconStyle.neobrutal
            ? const [BoxShadow(color: Color(0xFF111111), offset: Offset(2, 2))]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      alignment: Alignment.center,
      child: SizedBox(
        width: 24,
        height: 24,
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 2.5,
          crossAxisSpacing: 2.5,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < 9; i++)
              Container(
                decoration: BoxDecoration(
                  color: i == 5 ? accent : fg,
                  borderRadius: BorderRadius.circular(
                    iconStyle == LauncherIconStyle.clay ? 2 : 0.8,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WidgetLivePreview extends StatelessWidget {
  const _WidgetLivePreview({required this.data, required this.strings});

  final AppState data;
  final Strings strings;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = data.settings.widgetStyleSync == WidgetStyleSync.followApp
        ? data.settings.designStyle
        : LauncherAndWidgetsSection._mapSyncToDesign(data.settings.widgetStyleSync);
    final previewTheme = AppTheme.forMode(
      data.settings.widgetDarkModeFollowApp
          ? data.settings.themeMode
          : AppThemeMode.chamber,
      designStyle: effectiveStyle,
    );
    final spec = previewTheme.extension<StyleSpec>()!;
    final scheme = previewTheme.colorScheme;
    final hide = data.settings.widgetPrivacyMode == WidgetPrivacyMode.scheduleOnly ||
        (data.settings.widgetPrivacyMode == WidgetPrivacyMode.respectPrivacy &&
            (data.settings.privacyHidden || data.settings.appLockEnabled));

    return Theme(
      data: previewTheme,
      child: Container(
        padding: EdgeInsets.all(spec.cardPadding * 0.8),
        decoration: BoxDecoration(
          color: spec.surfaceCard,
          gradient: spec.surfaceGradient,
          borderRadius: BorderRadius.circular(spec.outerRadius),
          border: spec.borderWidth > 0
              ? Border.all(color: spec.borderColor, width: spec.borderWidth)
              : null,
          boxShadow: spec.cardShadows,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'APERTURE GRAFIK',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: scheme.primary,
                  ),
                ),
                const Spacer(),
                Text(
                  strings.designStyleName(effectiveStyle),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              strings.isRu
                  ? 'Смена: ${data.schedule.start.format()}–${data.schedule.end.format()}'
                  : 'Shift: ${data.schedule.start.format()}–${data.schedule.end.format()}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              data.settings.widgetPrivacyMode == WidgetPrivacyMode.scheduleOnly
                  ? (strings.isRu ? 'Режим: только расписание' : 'Mode: schedule only')
                  : hide
                  ? '${strings.isRu ? "Выплата" : "Payout"}: •••• ${data.settings.currency.symbol}'
                  : (data.payment.payoutCycle == PayoutCycle.twiceMonthly
                        ? '${strings.isRu ? "Выплата" : "Payout"}: ${strings.ordinalDay(data.payment.advanceDay)} / ${strings.ordinalDay(data.payment.salaryDay)}'
                        : '${strings.isRu ? "Выплата" : "Payout"}: ${strings.payoutCycleName(data.payment.payoutCycle)}'),
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
