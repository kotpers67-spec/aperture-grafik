import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/tactile_physics.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/formula_engine.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

/// Opens the interactive salary formula & revenue tiers builder sheet.
///
/// Returns an updated [PaymentSettings] when saved, or `null` when cancelled.
Future<PaymentSettings?> showFormulaBuilderSheet(
  BuildContext context, {
  required PaymentSettings initialPayment,
  required Currency currency,
  required bool isRussian,
  required bool privacyHidden,
}) {
  return showModalBottomSheet<PaymentSettings>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _FormulaBuilderSheet(
      initialPayment: initialPayment,
      currency: currency,
      isRussian: isRussian,
      privacyHidden: privacyHidden,
    ),
  );
}

class _TierDraft {
  _TierDraft({required String minRevenueText, required String percentText})
    : minRevCtrl = TextEditingController(text: minRevenueText),
      percentCtrl = TextEditingController(text: percentText);

  final TextEditingController minRevCtrl;
  final TextEditingController percentCtrl;

  void dispose() {
    minRevCtrl.dispose();
    percentCtrl.dispose();
  }
}

class _FormulaFunctionSnippet {
  const _FormulaFunctionSnippet({
    required this.label,
    required this.insertText,
    required this.cursorOffset,
  });

  final String label;
  final String insertText;
  final int cursorOffset;
}

class _FormulaBuilderSheet extends StatefulWidget {
  const _FormulaBuilderSheet({
    required this.initialPayment,
    required this.currency,
    required this.isRussian,
    required this.privacyHidden,
  });

  final PaymentSettings initialPayment;
  final Currency currency;
  final bool isRussian;
  final bool privacyHidden;

  @override
  State<_FormulaBuilderSheet> createState() => _FormulaBuilderSheetState();
}

class _FormulaBuilderSheetState extends State<_FormulaBuilderSheet> {
  static const FormulaEngine _engine = FormulaEngine();
  static const FinanceService _finance = FinanceService();

  static const List<String> _orderedVariables = [
    'daily',
    'hourly',
    'hours',
    'rev',
    'revPercent',
    'tips',
    'bonus',
    'penalty',
    'mult',
    'tax',
    'isHoliday',
    'isNight',
    'shifts',
  ];

  static const List<_FormulaFunctionSnippet> _functionSnippets = [
    _FormulaFunctionSnippet(
      label: 'if( , , )',
      insertText: 'if(, , )',
      cursorOffset: 3,
    ),
    _FormulaFunctionSnippet(
      label: 'min( , )',
      insertText: 'min(, )',
      cursorOffset: 4,
    ),
    _FormulaFunctionSnippet(
      label: 'max( , )',
      insertText: 'max(, )',
      cursorOffset: 4,
    ),
    _FormulaFunctionSnippet(
      label: 'clamp( , , )',
      insertText: 'clamp(, , )',
      cursorOffset: 6,
    ),
    _FormulaFunctionSnippet(
      label: 'round( )',
      insertText: 'round()',
      cursorOffset: 6,
    ),
  ];

  int _tabIndex = 0;
  late SalaryCalculationMode _salaryMode;
  late bool _trackRevenue;
  late final TextEditingController _dailyCtrl;
  late final TextEditingController _hourlyCtrl;
  late final TextEditingController _revPercentCtrl;
  late final TextEditingController _formulaCtrl;
  late final TextEditingController _sampleRevCtrl;
  late final TextEditingController _sampleHoursCtrl;
  final List<_TierDraft> _tierDrafts = <_TierDraft>[];
  String? _saveWarning;

  @override
  void initState() {
    super.initState();
    final p = widget.initialPayment;
    _salaryMode = p.salaryMode;
    _trackRevenue = p.trackRevenue;
    _dailyCtrl = TextEditingController(text: _formatMinorInput(p.dailyRateMinor));
    _hourlyCtrl = TextEditingController(
      text: _formatMinorInput(p.hourlyRateMinor),
    );
    _revPercentCtrl = TextEditingController(
      text: _formatDoubleInput(p.revenuePercent),
    );
    _formulaCtrl = TextEditingController(text: p.customFormula ?? '');
    _sampleRevCtrl = TextEditingController(
      text: p.trackRevenue ? '25000' : '0',
    );
    _sampleHoursCtrl = TextEditingController(text: '10');

    for (final tier in RevenueTier.sortTiers(p.revenueTiers)) {
      _tierDrafts.add(
        _TierDraft(
          minRevenueText: _formatMinorInput(tier.minRevenueMinor),
          percentText: _formatDoubleInput(tier.percent),
        ),
      );
    }
  }

  @override
  void dispose() {
    _dailyCtrl.dispose();
    _hourlyCtrl.dispose();
    _revPercentCtrl.dispose();
    _formulaCtrl.dispose();
    _sampleRevCtrl.dispose();
    _sampleHoursCtrl.dispose();
    for (final tier in _tierDrafts) {
      tier.dispose();
    }
    super.dispose();
  }

  String _formatMinorInput(int minor) {
    if (minor <= 0) return '0';
    if (minor % 100 == 0) return '${minor ~/ 100}';
    return (minor / 100.0).toStringAsFixed(2);
  }

  String _formatDoubleInput(double value) {
    if (!value.isFinite) return '0';
    if (value == value.roundToDouble()) return '${value.round()}';
    return value.toStringAsFixed(1);
  }

  double _parseDouble(String raw) {
    final normalized = raw.trim().replaceAll(',', '.').replaceAll(' ', '');
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite || parsed < 0) return 0.0;
    return parsed;
  }

  int _parseMinor(String raw) => (_parseDouble(raw) * 100.0).round();

  List<RevenueTier> _collectTiers() {
    final collected = <RevenueTier>[];
    for (final draft in _tierDrafts) {
      final minRev = _parseMinor(draft.minRevCtrl.text);
      final pct = _parseDouble(draft.percentCtrl.text).clamp(0.0, 100.0);
      if (minRev > 0 || pct > 0) {
        collected.add(
          RevenueTier(minRevenueMinor: minRev, percent: pct.toDouble()),
        );
      }
    }
    return RevenueTier.sortTiers(collected);
  }

  PaymentSettings _buildDraftPayment() {
    final trimmedFormula = _formulaCtrl.text.trim();
    return widget.initialPayment.copyWith(
      dailyRateMinor: _parseMinor(_dailyCtrl.text),
      hourlyRateMinor: _parseMinor(_hourlyCtrl.text),
      revenuePercent: _parseDouble(_revPercentCtrl.text).clamp(0.0, 100.0),
      trackRevenue: _trackRevenue,
      salaryMode: _salaryMode,
      customFormula: trimmedFormula.isEmpty ? null : trimmedFormula,
      clearCustomFormula: trimmedFormula.isEmpty,
      revenueTiers: _collectTiers(),
    );
  }

  void _addTierRow() {
    final sorted = _collectTiers();
    final nextMin = sorted.isEmpty
        ? 20000
        : (sorted.last.minRevenueMinor ~/ 100) + 10000;
    final nextPct = sorted.isEmpty
        ? math.min(100.0, _parseDouble(_revPercentCtrl.text) + 2.0)
        : math.min(100.0, sorted.last.percent + 2.0);
    setState(() {
      _tierDrafts.add(
        _TierDraft(
          minRevenueText: '$nextMin',
          percentText: _formatDoubleInput(nextPct),
        ),
      );
    });
  }

  void _removeTierRow(int index) {
    late final _TierDraft removed;
    setState(() {
      removed = _tierDrafts.removeAt(index);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.dispose();
    });
  }

  void _applyPreset(FormulaPreset preset) {
    setState(() {
      _salaryMode = SalaryCalculationMode.customFormula;
      _formulaCtrl.value = TextEditingValue(
        text: preset.formula,
        selection: TextSelection.collapsed(offset: preset.formula.length),
      );
      _saveWarning = null;
    });
  }

  void _insertIntoFormula(String snippet, {int? cursorOffsetInsideSnippet}) {
    final current = _formulaCtrl.value;
    final text = current.text;
    final sel = current.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;

    final before = text.substring(0, start);
    final needsLeadingSpace =
        before.isNotEmpty &&
        !before.endsWith(' ') &&
        !before.endsWith('(') &&
        !before.endsWith(',');
    final prefix = needsLeadingSpace ? ' ' : '';
    final inserted = '$prefix$snippet';
    final nextText = text.replaceRange(start, end, inserted);

    if (nextText.length > FormulaEngine.maxLength) {
      setState(() {
        _saveWarning = widget.isRussian
            ? 'Достигнут лимит длины формулы (${FormulaEngine.maxLength} символов)'
            : 'Formula length limit reached (${FormulaEngine.maxLength} characters)';
      });
      return;
    }

    final targetCursor = cursorOffsetInsideSnippet != null
        ? start + prefix.length + cursorOffsetInsideSnippet
        : start + inserted.length;

    setState(() {
      _formulaCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: targetCursor),
      );
      if (nextText.trim().isNotEmpty) {
        _salaryMode = SalaryCalculationMode.customFormula;
      }
      _saveWarning = null;
    });
  }

  void _handleSave() {
    final trimmed = _formulaCtrl.text.trim();
    if (_salaryMode == SalaryCalculationMode.customFormula) {
      final validation = _engine.validate(trimmed);
      if (!validation.isValid) {
        final msg = widget.isRussian
            ? (validation.errorRu ?? 'Проверьте формулу перед сохранением')
            : (validation.errorEn ?? 'Fix the formula before saving');
        setState(() {
          _tabIndex = 1;
          _saveWarning = msg;
        });
        return;
      }
    }
    Navigator.of(context).pop(_buildDraftPayment());
  }

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isRu = widget.isRussian;
    final strings = Strings(isRu ? AppLanguage.russian : AppLanguage.english);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final topRadius = Radius.circular(spec.outerRadius);
    final sheetRadius = BorderRadius.vertical(top: topRadius);
    final borderW = spec.borderWidth > 0 ? spec.borderWidth : 1.0;

    final draftPayment = _buildDraftPayment();
    final validation = _engine.validate(_formulaCtrl.text);
    final hasVisibleBorder = spec.borderWidth > 0 && spec.borderColor.a > 0;
    final safeBorderColor = hasVisibleBorder
        ? spec.borderColor
        : scheme.outlineVariant.withValues(alpha: 0.45);

    Widget sheet = Container(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.92),
      decoration: BoxDecoration(
        color: spec.surfaceOverlay,
        borderRadius: sheetRadius,
        border: hasVisibleBorder
            ? Border(
                top: BorderSide(color: spec.borderColor, width: borderW),
                left: BorderSide(color: spec.borderColor, width: borderW),
                right: BorderSide(color: spec.borderColor, width: borderW),
              )
            : null,
        boxShadow: spec.floatingShadows,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(spec.pillRadius),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                spec.cardPadding,
                10,
                spec.cardPadding - 8,
                spec.elementGap * 0.75,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(
                        spec.innerRadius(10).clamp(4.0, 14.0),
                      ),
                    ),
                    child: Icon(
                      Icons.functions_rounded,
                      color: scheme.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          strings.formulaBuilderTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: spec.headingWeight,
                                fontFeatures: spec.numericFeatures,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          strings.salaryModeName(_salaryMode),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      tooltip: strings.cancel,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(null),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                spec.cardPadding,
                0,
                spec.cardPadding,
                spec.elementGap,
              ),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment<int>(
                    value: 0,
                    icon: const Icon(Icons.view_module_rounded, size: 18),
                    label: Text(
                      isRu ? 'Блоки и пороги' : 'Blocks & tiers',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    icon: const Icon(Icons.code_rounded, size: 18),
                    label: Text(
                      isRu ? 'Своя формула' : 'Custom editor',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {_tabIndex},
                onSelectionChanged: (sel) {
                  setState(() {
                    _tabIndex = sel.first;
                    _saveWarning = null;
                  });
                },
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  spec.cardPadding,
                  0,
                  spec.cardPadding,
                  spec.cardPadding,
                ),
                child: _tabIndex == 0
                    ? _buildVisualBlocksTab(context, strings, isRu, spec, scheme)
                    : _buildExpressionEditorTab(
                        context,
                        strings,
                        isRu,
                        spec,
                        scheme,
                        draftPayment,
                        validation,
                      ),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                spec.cardPadding,
                spec.elementGap * 0.75,
                spec.cardPadding,
                spec.cardPadding,
              ),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: safeBorderColor.withValues(alpha: 0.7),
                    width: borderW,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: CraftButton(
                      label: strings.cancel,
                      secondary: true,
                      expand: true,
                      onPressed: () => Navigator.of(context).pop(null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: CraftButton(
                      label: strings.save,
                      icon: Icons.check_rounded,
                      expand: true,
                      onPressed: _handleSave,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (spec.blurSigma > 0) {
      sheet = ClipRRect(
        borderRadius: sheetRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: spec.blurSigma,
            sigmaY: spec.blurSigma,
          ),
          child: sheet,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: sheet,
    );
  }

  Widget _buildVisualBlocksTab(
    BuildContext context,
    Strings strings,
    bool isRu,
    StyleSpec spec,
    ColorScheme scheme,
  ) {
    final currency = widget.currency;
    final sortedTiers = _collectTiers();

    final modeItems = <CraftOptionItem<SalaryCalculationMode>>[
      CraftOptionItem(
        value: SalaryCalculationMode.daily,
        title: strings.salaryModeDaily,
        subtitle: isRu
            ? 'Фиксированная ставка за выход'
            : 'Fixed rate per shift',
        icon: Icons.today_rounded,
      ),
      CraftOptionItem(
        value: SalaryCalculationMode.hourly,
        title: strings.salaryModeHourlyFor(currency),
        subtitle: isRu ? 'Оплата по часам смены' : 'Paid by shift hours',
        icon: Icons.schedule_rounded,
      ),
      CraftOptionItem(
        value: SalaryCalculationMode.combined,
        title: strings.salaryModeCombined,
        subtitle: isRu ? 'Оклад + почасовая часть' : 'Daily base + hourly',
        icon: Icons.layers_rounded,
      ),
      CraftOptionItem(
        value: SalaryCalculationMode.customFormula,
        title: strings.salaryModeCustomFormula,
        subtitle: isRu
            ? 'Условия, пороги и математика'
            : 'Conditions & custom math',
        icon: Icons.functions_rounded,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.salaryModeLabel,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        SizedBox(height: spec.elementGap * 0.75),
        CraftInlineSelectorGrid<SalaryCalculationMode>(
          items: modeItems,
          selectedValue: _salaryMode,
          columns: 2,
          compact: true,
          onChanged: (mode) {
            setState(() {
              _salaryMode = mode;
              _saveWarning = null;
            });
          },
        ),
        SizedBox(height: spec.sectionGap * 0.8),
        CraftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isRu ? 'Базовые ставки' : 'Base rates',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  CraftPill(
                    label: currency.code,
                    color: spec.surfaceElevated,
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              SizedBox(height: spec.elementGap),
              _ResponsivePair(
                first: _NumericField(
                  controller: _dailyCtrl,
                  label: isRu
                      ? 'Оклад за смену (${currency.symbol})'
                      : 'Daily rate (${currency.symbol})',
                  suffixText: currency.symbol,
                  onChanged: (_) => setState(() {}),
                ),
                second: _NumericField(
                  controller: _hourlyCtrl,
                  label: isRu
                      ? 'Ставка в час (${currency.symbol}/ч)'
                      : 'Hourly rate (${currency.symbol}/h)',
                  suffixText: '${currency.symbol}${strings.perHour}',
                  onChanged: (_) => setState(() {}),
                ),
              ),
              SizedBox(height: spec.elementGap),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _trackRevenue,
                  onChanged: (v) => setState(() => _trackRevenue = v),
                  title: Text(
                    strings.trackRevenueLabel,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    strings.trackRevenueSubtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              if (_trackRevenue) ...[
                SizedBox(height: spec.elementGap * 0.5),
                _NumericField(
                  controller: _revPercentCtrl,
                  label: isRu
                      ? 'Базовый процент от выручки (%)'
                      : 'Base revenue percentage (%)',
                  suffixText: '%',
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: spec.sectionGap * 0.8),
        CraftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.revenueTiersTitle,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isRu
                              ? 'При достижении порога кассы действует повышенный % вместо базового.'
                              : 'Once shift revenue hits a threshold, its % replaces the base rate.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  CraftPill(
                    label: '${_tierDrafts.length}',
                    color: _tierDrafts.isNotEmpty
                        ? scheme.primaryContainer
                        : spec.surfaceElevated,
                    foregroundColor: _tierDrafts.isNotEmpty
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ],
              ),
              if (_tierDrafts.isNotEmpty) ...[
                SizedBox(height: spec.elementGap),
                for (var i = 0; i < _tierDrafts.length; i++) ...[
                  if (i > 0) SizedBox(height: spec.elementGap * 0.65),
                  _TierRowEditor(
                    index: i,
                    draft: _tierDrafts[i],
                    currency: currency,
                    isRu: isRu,
                    onChanged: () => setState(() {}),
                    onRemove: () => _removeTierRow(i),
                  ),
                ],
              ],
              SizedBox(height: spec.elementGap),
              CraftButton(
                label: strings.addRevenueTier,
                icon: Icons.add_rounded,
                secondary: true,
                expand: true,
                onPressed: _addTierRow,
              ),
              if (sortedTiers.isNotEmpty) ...[
                SizedBox(height: spec.elementGap),
                Text(
                  isRu ? 'Сортировка по порогу:' : 'Sorted thresholds preview:',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tier in sortedTiers)
                      CraftPill(
                        icon: Icons.trending_up_rounded,
                        label: widget.privacyHidden
                            ? '•••• ${currency.symbol} → ${_formatDoubleInput(tier.percent)}%'
                            : '≥ ${formatMoneyMinor(tier.minRevenueMinor, currency: currency, isRussian: isRu)} → ${_formatDoubleInput(tier.percent)}%',
                        color: scheme.primaryContainer.withValues(alpha: 0.65),
                        foregroundColor: scheme.onPrimaryContainer,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: spec.sectionGap * 0.8),
        Text(
          strings.formulaPresetsLabel,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          isRu
              ? 'Одно нажатие переключает режим на «Своя формула» и заполняет выражение.'
              : 'One tap switches to Custom formula and loads the expression.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        SizedBox(height: spec.elementGap * 0.75),
        for (var i = 0; i < FormulaEngine.presets.length; i++) ...[
          if (i > 0) SizedBox(height: spec.elementGap * 0.65),
          _PresetCard(
            preset: FormulaEngine.presets[i],
            isRu: isRu,
            isApplied:
                _salaryMode == SalaryCalculationMode.customFormula &&
                _formulaCtrl.text.trim() == FormulaEngine.presets[i].formula,
            onTap: () => _applyPreset(FormulaEngine.presets[i]),
          ),
        ],
      ],
    );
  }

  Widget _buildExpressionEditorTab(
    BuildContext context,
    Strings strings,
    bool isRu,
    StyleSpec spec,
    ColorScheme scheme,
    PaymentSettings draftPayment,
    FormulaValidationResult validation,
  ) {
    final currency = widget.currency;
    final sampleRevMinor = _trackRevenue ? _parseMinor(_sampleRevCtrl.text) : 0;
    final sampleHours = _parseDouble(_sampleHoursCtrl.text);
    final sandboxPayment = draftPayment.copyWith(
      salaryMode: SalaryCalculationMode.customFormula,
      customFormula: _formulaCtrl.text.trim(),
    );
    final previewMinor = _finance.earnings(
      revenueMinor: sampleRevMinor,
      payment: sandboxPayment,
      workedHours: sampleHours,
    );
    final effectivePct = _trackRevenue
        ? _finance.effectiveRevenuePercent(sampleRevMinor, sandboxPayment)
        : 0.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final okFg = isDark ? Colors.green.shade300 : Colors.green.shade800;
    final okBg = (isDark ? Colors.green.shade400 : Colors.green).withValues(
      alpha: isDark ? 0.18 : 0.12,
    );
    final okBorder = (isDark ? Colors.green.shade400 : Colors.green).withValues(
      alpha: 0.55,
    );
    final hasVisibleBorder = spec.borderWidth > 0 && spec.borderColor.a > 0;
    final safeBorderColor = hasVisibleBorder
        ? spec.borderColor
        : scheme.outlineVariant.withValues(alpha: 0.45);

    final errorMessage = validation.isValid
        ? null
        : (isRu ? validation.errorRu : validation.errorEn);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_salaryMode != SalaryCalculationMode.customFormula) ...[
          CraftCard(
            backgroundColorOverride: scheme.secondaryContainer.withValues(
              alpha: 0.45,
            ),
            borderColorOverride: scheme.secondary.withValues(alpha: 0.45),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, color: scheme.secondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isRu
                        ? 'Сейчас выбран режим «${strings.salaryModeName(_salaryMode)}». Включите «Своя формула», чтобы расчёт смен шёл по этому выражению.'
                        : 'Current mode is "${strings.salaryModeName(_salaryMode)}". Activate Custom formula to apply this expression to shifts.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _salaryMode = SalaryCalculationMode.customFormula;
                    });
                  },
                  child: Text(isRu ? 'Включить' : 'Enable'),
                ),
              ],
            ),
          ),
          SizedBox(height: spec.elementGap),
        ],
        if (_saveWarning != null) ...[
          CraftCard(
            backgroundColorOverride: scheme.errorContainer.withValues(
              alpha: 0.7,
            ),
            borderColorOverride: scheme.error,
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: scheme.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _saveWarning!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: spec.elementGap),
        ],
        CraftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _formulaCtrl,
                maxLength: FormulaEngine.maxLength,
                minLines: 2,
                maxLines: 4,
                onChanged: (value) => setState(() {
                  if (value.trim().isNotEmpty) {
                    _salaryMode = SalaryCalculationMode.customFormula;
                  }
                  _saveWarning = null;
                }),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFeatures: spec.numericFeatures,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: strings.formulaExpressionLabel,
                  hintText: strings.formulaExpressionHint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(spec.controlRadius),
                  ),
                  suffixIcon: _formulaCtrl.text.isNotEmpty
                      ? IconButton(
                          tooltip: isRu ? 'Очистить' : 'Clear',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            setState(() {
                              _formulaCtrl.clear();
                              _saveWarning = null;
                            });
                          },
                        )
                      : null,
                ),
              ),
              SizedBox(height: spec.elementGap * 0.6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: validation.isValid
                      ? okBg
                      : scheme.errorContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(
                    spec.innerRadius(8).clamp(4.0, 12.0),
                  ),
                  border: Border.all(
                    color: validation.isValid
                        ? okBorder
                        : scheme.error.withValues(alpha: 0.65),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      validation.isValid
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      size: 18,
                      color: validation.isValid ? okFg : scheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        validation.isValid
                            ? '${strings.formulaValidStatus} (${validation.usedVariables.length})'
                            : '${strings.formulaErrorPrefix}: ${errorMessage ?? ''}${validation.errorOffset != null ? ' (${isRu ? 'позиция' : 'offset'}: ${validation.errorOffset! + 1})' : ''}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: validation.isValid
                              ? okFg
                              : scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                          fontFeatures: spec.numericFeatures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: spec.elementGap),
        CraftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.formulaFunctionsLabel,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              SizedBox(height: spec.elementGap * 0.6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final fn in _functionSnippets)
                    _TokenInsertChip(
                      title: fn.label,
                      icon: Icons.functions_rounded,
                      active: false,
                      onTap: () => _insertIntoFormula(
                        fn.insertText,
                        cursorOffsetInsideSnippet: fn.cursorOffset,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: spec.elementGap),
        CraftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.formulaVariablesLabel,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    isRu ? 'Нажмите для вставки' : 'Tap to insert',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              SizedBox(height: spec.elementGap * 0.6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final variable in _orderedVariables)
                    Tooltip(
                      message: strings.formulaVariableDescription(variable),
                      child: _TokenInsertChip(
                        title: variable,
                        subtitle: strings.formulaVariableDescription(variable),
                        active: validation.usedVariables.contains(variable),
                        onTap: () => _insertIntoFormula(variable),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: spec.elementGap),
        CraftCard(
          elevated: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.calculate_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.formulaLivePreviewLabel,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (sandboxPayment.revenueTiers.isNotEmpty)
                    CraftPill(
                      label: 'revPercent: ${_formatDoubleInput(effectivePct)}%',
                      color: spec.surfaceCard,
                      foregroundColor: scheme.onSurfaceVariant,
                    ),
                ],
              ),
              SizedBox(height: spec.elementGap),
              if (_trackRevenue)
                _ResponsivePair(
                  first: _NumericField(
                    controller: _sampleRevCtrl,
                    label: isRu
                        ? 'Тестовая выручка (${currency.symbol})'
                        : 'Sample revenue (${currency.symbol})',
                    suffixText: currency.symbol,
                    onChanged: (_) => setState(() {}),
                  ),
                  second: _NumericField(
                    controller: _sampleHoursCtrl,
                    label: isRu ? 'Тестовые часы' : 'Sample hours',
                    suffixText: isRu ? 'ч' : 'h',
                    onChanged: (_) => setState(() {}),
                  ),
                )
              else
                _NumericField(
                  controller: _sampleHoursCtrl,
                  label: isRu ? 'Тестовые часы' : 'Sample hours',
                  suffixText: isRu ? 'ч' : 'h',
                  onChanged: (_) => setState(() {}),
                ),
              SizedBox(height: spec.elementGap),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: spec.surfaceCard,
                  borderRadius: BorderRadius.circular(
                    spec.innerRadius(10).clamp(6.0, 16.0),
                  ),
                  border: Border.all(color: safeBorderColor),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        isRu ? 'Расчёт за смену' : 'Calculated shift pay',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: CraftMoneyText(
                          formatMoneyMinor(
                            previewMinor,
                            currency: currency,
                            isRussian: isRu,
                          ),
                          hidden: widget.privacyHidden,
                          mask: '•••• ${currency.symbol}',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: spec.headingWeight,
                                color: scheme.primary,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResponsivePair extends StatelessWidget {
  const _ResponsivePair({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 340 || textScale > 1.45) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 10), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

class _NumericField extends StatelessWidget {
  const _NumericField({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.suffixText,
  });

  final TextEditingController controller;
  final String label;
  final String? suffixText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
      ],
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontFeatures: spec.numericFeatures,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffixText,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(spec.controlRadius),
        ),
      ),
    );
  }
}

class _TierRowEditor extends StatelessWidget {
  const _TierRowEditor({
    required this.index,
    required this.draft,
    required this.currency,
    required this.isRu,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final _TierDraft draft;
  final Currency currency;
  final bool isRu;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final hasVisibleBorder = spec.borderWidth > 0 && spec.borderColor.a > 0;
    final safeBorderColor = hasVisibleBorder
        ? spec.borderColor
        : scheme.outlineVariant.withValues(alpha: 0.45);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: spec.surfaceElevated,
        borderRadius: BorderRadius.circular(
          spec.innerRadius(10).clamp(6.0, 16.0),
        ),
        border: Border.all(color: safeBorderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: _NumericField(
              controller: draft.minRevCtrl,
              label: isRu
                  ? 'Порог #${index + 1} (${currency.symbol})'
                  : 'Tier #${index + 1} (${currency.symbol})',
              suffixText: currency.symbol,
              onChanged: (_) => onChanged(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            flex: 2,
            child: _NumericField(
              controller: draft.percentCtrl,
              label: '%',
              suffixText: '%',
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              tooltip: isRu ? 'Удалить порог' : 'Remove tier',
              icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
              onPressed: onRemove,
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.preset,
    required this.isRu,
    required this.isApplied,
    required this.onTap,
  });

  final FormulaPreset preset;
  final bool isRu;
  final bool isApplied;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    return CraftCard(
      onTap: onTap,
      borderColorOverride: isApplied ? scheme.primary : null,
      backgroundColorOverride: isApplied
          ? Color.alphaBlend(
              scheme.primary.withValues(alpha: 0.08),
              spec.surfaceElevated,
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isRu ? preset.nameRu : preset.nameEn,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              CraftPill(
                icon: isApplied ? Icons.check_rounded : Icons.bolt_rounded,
                label: isApplied
                    ? (isRu ? 'Активно' : 'Applied')
                    : (isRu ? 'Применить' : 'Apply'),
                color: isApplied ? scheme.primary : scheme.primaryContainer,
                foregroundColor: isApplied
                    ? scheme.onPrimary
                    : scheme.onPrimaryContainer,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isRu ? preset.descriptionRu : preset.descriptionEn,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: spec.surfaceElevated,
              borderRadius: BorderRadius.circular(
                spec.innerRadius(10).clamp(4.0, 12.0),
              ),
              border: Border.all(
                color: (spec.borderWidth > 0 && spec.borderColor.a > 0
                        ? spec.borderColor
                        : scheme.outlineVariant)
                    .withValues(alpha: 0.7),
              ),
            ),
            child: Text(
              preset.formula,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFeatures: spec.numericFeatures,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TokenInsertChip extends StatelessWidget {
  const _TokenInsertChip({
    required this.title,
    required this.active,
    required this.onTap,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(spec.controlRadius);
    final bg = active
        ? scheme.primary.withValues(alpha: 0.14)
        : spec.surfaceElevated;
    final hasVisibleBorder = spec.borderWidth > 0 && spec.borderColor.a > 0;
    final borderColor = active
        ? scheme.primary
        : (hasVisibleBorder
              ? spec.borderColor
              : scheme.outlineVariant.withValues(alpha: 0.45));
    final fg = active ? scheme.primary : scheme.onSurface;

    return TactilePressable(
      onTap: onTap,
      enableHaptics: true,
      borderRadius: radius,
      child: Container(
        constraints: const BoxConstraints(minHeight: 42),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontFeatures: spec.numericFeatures,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
