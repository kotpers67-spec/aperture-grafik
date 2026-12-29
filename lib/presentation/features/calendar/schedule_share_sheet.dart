import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/app_controller.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../domain/schedule_service.dart';
import '../../../domain/schedule_share_service.dart';
import '../../../shared/widgets/craft_surface.dart';

Future<void> showScheduleShareSheet(
  BuildContext context,
  WidgetRef ref, {
  required DateTime month,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ScheduleShareSheetBody(month: month),
  );
}

class _ScheduleShareSheetBody extends ConsumerStatefulWidget {
  const _ScheduleShareSheetBody({required this.month});

  final DateTime month;

  @override
  ConsumerState<_ScheduleShareSheetBody> createState() =>
      _ScheduleShareSheetBodyState();
}

class _ScheduleShareSheetBodyState
    extends ConsumerState<_ScheduleShareSheetBody> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;

  Future<void> _shareIcs(AppState state, String? workplaceId, bool isRu) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      const shareService = ScheduleShareService();
      final ics = shareService.buildIcsCalendar(
        state,
        widget.month,
        workplaceId: workplaceId,
        isRussian: isRu,
      );
      final dir = await getTemporaryDirectory();
      final stamp = DateFormat('yyyy-MM').format(widget.month);
      final file = File(
        '${dir.path}${Platform.pathSeparator}aperture_grafik_$stamp.ics',
      );
      await file.writeAsString(ics);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/calendar')],
          text: isRu
              ? 'График смен за $stamp (.ics для календаря)'
              : 'Work schedule $stamp (.ics calendar)',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isRu
                  ? 'Не удалось экспортировать .ics'
                  : 'Failed to export .ics',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePng(bool isRu) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      final dir = await getTemporaryDirectory();
      final stamp = DateFormat('yyyy-MM').format(widget.month);
      final file = File(
        '${dir.path}${Platform.pathSeparator}aperture_schedule_$stamp.png',
      );
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: isRu
              ? 'График смен за $stamp'
              : 'Work schedule $stamp',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isRu
                  ? 'Не удалось создать PNG-карточку'
                  : 'Failed to render PNG card',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyText(AppState state, String? workplaceId, bool isRu) async {
    const shareService = ScheduleShareService();
    final text = shareService.buildReadableScheduleText(
      state,
      widget.month,
      workplaceId: workplaceId,
      isRussian: isRu,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRu
                ? 'График скопирован в буфер обмена.'
                : 'Schedule copied to clipboard.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(appControllerProvider);
    final style = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;

    return asyncState.when(
      loading: () => const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => SizedBox(
        height: 200,
        child: Center(child: Text(err.toString())),
      ),
      data: (state) {
        final isRu = state.settings.language == AppLanguage.russian;
        final activeWorkplaceId =
            state.settings.featureModules.multiWorkplaceEnabled
            ? state.settings.activeWorkplaceId
            : null;
        const finance = FinanceService();
        const scheduleService = ScheduleService();
        final schedule = finance.scheduleForWorkplace(state, activeWorkplaceId);
        final monthStart = DateTime(widget.month.year, widget.month.month, 1);
        final nextMonth = DateTime(widget.month.year, widget.month.month + 1, 1);
        final monthTitle = DateFormat(
          'LLLL yyyy',
          isRu ? 'ru_RU' : 'en_US',
        ).format(monthStart);

        final workDays = <int>{};
        final splitDays = <int, int>{};
        var totalShiftsCount = 0;
        for (
          var d = monthStart;
          d.isBefore(nextMonth);
          d = DateTime(d.year, d.month, d.day + 1)
        ) {
          final dayShifts = state.shifts.where((s) {
            if (activeWorkplaceId != null &&
                s.workplaceId != activeWorkplaceId) {
              return false;
            }
            return s.date.year == d.year &&
                s.date.month == d.month &&
                s.date.day == d.day;
          }).toList();
          if (dayShifts.isNotEmpty) {
            final workingCount =
                dayShifts.where((s) => s.kind.isWorking).length;
            if (workingCount > 0) {
              workDays.add(d.day);
              totalShiftsCount += workingCount;
              if (workingCount > 1) {
                splitDays[d.day] = workingCount;
              }
            }
          } else if (scheduleService.isWorkDay(schedule, d)) {
            workDays.add(d.day);
            totalShiftsCount++;
          }
        }
        final daysInMonth = nextMonth.difference(monthStart).inDays;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final exportCardBg = isDark
            ? const Color(0xFF161B22)
            : const Color(0xFFFFFFFF);
        final exportBorderColor =
            style.borderWidth > 0 && style.borderColor.a > 0
            ? style.borderColor
            : scheme.outlineVariant;
        final exportCellBg = isDark
            ? const Color(0xFF222934)
            : const Color(0xFFEEF1F5);

        return Container(
          decoration: BoxDecoration(
            color: style.surfaceOverlay,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(style.outerRadius),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.all(style.cardPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.share_outlined, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isRu ? 'Поделиться графиком' : 'Share schedule',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: style.headingWeight),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  SizedBox(height: style.elementGap),
                  // Solid opaque card inside RepaintBoundary so PNG export never
                  // captures translucent BackdropFilter artifacts.
                  RepaintBoundary(
                    key: _cardKey,
                    child: Container(
                      padding: EdgeInsets.all(style.cardPadding),
                      decoration: BoxDecoration(
                        color: exportCardBg,
                        borderRadius: BorderRadius.circular(style.outerRadius),
                        border: Border.all(
                          color: exportBorderColor,
                          width: style.borderWidth > 0 ? style.borderWidth : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  monthTitle.toUpperCase(),
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontWeight: style.headingWeight,
                                        letterSpacing: style.displayTracking,
                                        color: scheme.onSurface,
                                      ),
                                ),
                              ),
                              Text(
                                isRu
                                    ? '$totalShiftsCount смен'
                                    : '$totalShiftsCount shifts',
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(
                                      color: scheme.primary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (var day = 1; day <= daysInMonth; day++)
                                Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: workDays.contains(day)
                                        ? scheme.primary
                                        : exportCellBg,
                                    borderRadius: BorderRadius.circular(
                                      style.innerRadius(12),
                                    ),
                                  ),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    alignment: Alignment.center,
                                    children: [
                                      Text(
                                        '$day',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: workDays.contains(day)
                                              ? scheme.onPrimary
                                              : scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      if ((splitDays[day] ?? 1) > 1)
                                        Positioned(
                                          right: -4,
                                          top: -4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 3,
                                              vertical: 0.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.tertiary,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '×${splitDays[day]}',
                                              style: TextStyle(
                                                fontSize: 8,
                                                fontWeight: FontWeight.w800,
                                                color: scheme.onTertiary,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Aperture Grafik • ${schedule.start.format()}–${schedule.end.format()}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: style.sectionGap),
                  if (_busy)
                    const Center(child: CircularProgressIndicator())
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: CraftButton(
                                label: '.ICS',
                                icon: Icons.event_available_outlined,
                                secondary: true,
                                expand: true,
                                onPressed: () =>
                                    _shareIcs(state, activeWorkplaceId, isRu),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: CraftButton(
                                label: 'PNG',
                                icon: Icons.image_outlined,
                                expand: true,
                                onPressed: () => _sharePng(isRu),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        CraftButton(
                          label: isRu ? 'Копировать текстом' : 'Copy as text',
                          icon: Icons.copy_all_rounded,
                          secondary: true,
                          expand: true,
                          onPressed: () =>
                              _copyText(state, activeWorkplaceId, isRu),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
