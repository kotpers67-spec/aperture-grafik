import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../../core/motion/tactile_physics.dart';
import '../../core/theme/style_spec.dart';
import 'craft_surface.dart';

bool _resolveIsRussian(BuildContext context, bool? override) =>
    override ?? (Localizations.maybeLocaleOf(context)?.languageCode == 'ru');

List<CraftOptionItem<T>> _filterCraftOptions<T>(
  List<CraftOptionItem<T>> items,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return items;
  return items.where((item) {
    return item.title.toLowerCase().contains(q) ||
        (item.subtitle?.toLowerCase().contains(q) ?? false) ||
        (item.badge?.toLowerCase().contains(q) ?? false);
  }).toList();
}

Color _contrastOn(Color background) =>
    ThemeData.estimateBrightnessForColor(background) == Brightness.dark
    ? Colors.white
    : Colors.black;

/// Option descriptor for tactile single/multi selector sheets and inline grids.
@immutable
class CraftOptionItem<T> {
  const CraftOptionItem({
    required this.value,
    required this.title,
    this.subtitle,
    this.icon,
    this.accentColor,
    this.leading,
    this.badge,
    this.enabled = true,
  });

  final T value;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? accentColor;
  final Widget? leading;
  final String? badge;
  final bool enabled;
}

/// Opens a tactile single-select modal bottom sheet styled by [StyleSpec].
///
/// Returns the selected `T` value, or `null` when dismissed.
Future<T?> showCraftSelectorSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<CraftOptionItem<T>> items,
  T? selectedValue,
  bool searchable = false,
  String? searchHint,
  bool? isRussian,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CraftSingleSelectorSheet<T>(
      title: title,
      subtitle: subtitle,
      items: items,
      selectedValue: selectedValue,
      searchable: searchable,
      searchHint: searchHint,
      isRussian: isRussian,
    ),
  );
}

/// Opens a tactile multi-select modal bottom sheet styled by [StyleSpec].
///
/// Returns a new `Set<T>` when applied, or `null` when cancelled/dismissed.
Future<Set<T>?> showCraftMultiSelectorSheet<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<CraftOptionItem<T>> items,
  required Set<T> initialSelected,
  String? applyLabel,
  String? clearLabel,
  bool searchable = false,
  String? searchHint,
  String? selectAllLabel,
  bool? isRussian,
}) {
  return showModalBottomSheet<Set<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CraftMultiSelectorSheet<T>(
      title: title,
      subtitle: subtitle,
      items: items,
      initialSelected: initialSelected,
      applyLabel: applyLabel,
      clearLabel: clearLabel,
      searchable: searchable,
      searchHint: searchHint,
      selectAllLabel: selectAllLabel,
      isRussian: isRussian,
    ),
  );
}

class _CraftSingleSelectorSheet<T> extends StatefulWidget {
  const _CraftSingleSelectorSheet({
    required this.title,
    required this.items,
    this.subtitle,
    this.selectedValue,
    this.searchable = false,
    this.searchHint,
    this.isRussian,
  });

  final String title;
  final String? subtitle;
  final List<CraftOptionItem<T>> items;
  final T? selectedValue;
  final bool searchable;
  final String? searchHint;
  final bool? isRussian;

  @override
  State<_CraftSingleSelectorSheet<T>> createState() =>
      _CraftSingleSelectorSheetState<T>();
}

class _CraftSingleSelectorSheetState<T>
    extends State<_CraftSingleSelectorSheet<T>> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final isRu = _resolveIsRussian(context, widget.isRussian);
    final filtered = _filterCraftOptions(widget.items, _query);

    return _CraftSelectorSheetShell(
      title: widget.title,
      subtitle: widget.subtitle,
      isRussian: isRu,
      searchable: widget.searchable,
      searchController: _searchController,
      searchHint: widget.searchHint,
      onSearchChanged: (value) => setState(() => _query = value),
      onClearSearch: () {
        _searchController.clear();
        setState(() => _query = '');
      },
      body: filtered.isEmpty
          ? _CraftEmptyFilterState(
              isRussian: isRu,
              hasQuery: _query.trim().isNotEmpty,
              onResetSearch: () {
                _searchController.clear();
                setState(() => _query = '');
              },
            )
          : ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                spec.cardPadding,
                4,
                spec.cardPadding,
                spec.cardPadding,
              ),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => SizedBox(height: spec.elementGap * 0.75),
              itemBuilder: (context, index) {
                final item = filtered[index];
                final isSelected =
                    widget.selectedValue != null &&
                    item.value == widget.selectedValue;
                final row = _CraftOptionRow<T>(
                  item: item,
                  selected: isSelected,
                  multiSelect: false,
                  onTap: item.enabled
                      ? () => Navigator.of(context).pop(item.value)
                      : null,
                );
                if (index < 10) {
                  return StaggeredEntrance(index: index, child: row);
                }
                return row;
              },
            ),
    );
  }
}

class _CraftMultiSelectorSheet<T> extends StatefulWidget {
  const _CraftMultiSelectorSheet({
    required this.title,
    required this.items,
    required this.initialSelected,
    this.applyLabel,
    this.clearLabel,
    this.subtitle,
    this.searchable = false,
    this.searchHint,
    this.selectAllLabel,
    this.isRussian,
  });

  final String title;
  final String? subtitle;
  final List<CraftOptionItem<T>> items;
  final Set<T> initialSelected;
  final String? applyLabel;
  final String? clearLabel;
  final bool searchable;
  final String? searchHint;
  final String? selectAllLabel;
  final bool? isRussian;

  @override
  State<_CraftMultiSelectorSheet<T>> createState() =>
      _CraftMultiSelectorSheetState<T>();
}

class _CraftMultiSelectorSheetState<T>
    extends State<_CraftMultiSelectorSheet<T>> {
  final TextEditingController _searchController = TextEditingController();
  late final Set<T> _selected;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selected = Set<T>.from(widget.initialSelected);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleItem(CraftOptionItem<T> item) {
    if (!item.enabled) return;
    setState(() {
      if (_selected.contains(item.value)) {
        _selected.remove(item.value);
      } else {
        _selected.add(item.value);
      }
    });
  }

  void _selectAllEnabled() {
    setState(() {
      for (final item in widget.items) {
        if (item.enabled) {
          _selected.add(item.value);
        }
      }
    });
  }

  void _clearAll() {
    setState(() {
      _selected.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isRu = _resolveIsRussian(context, widget.isRussian);
    final filtered = _filterCraftOptions(widget.items, _query);
    final enabledCount = widget.items.where((item) => item.enabled).length;
    final allEnabledSelected =
        enabledCount > 0 &&
        widget.items.every(
          (item) => !item.enabled || _selected.contains(item.value),
        );
    final selectAllText =
        widget.selectAllLabel ?? (isRu ? 'Выбрать все' : 'Select all');
    final applyText = widget.applyLabel ?? (isRu ? 'Применить' : 'Apply');
    final clearText = widget.clearLabel ?? (isRu ? 'Сбросить' : 'Reset');
    final dividerBorderColor =
        (spec.borderWidth > 0 ? spec.borderColor : scheme.outlineVariant)
            .withValues(alpha: 0.7);

    return _CraftSelectorSheetShell(
      title: widget.title,
      subtitle: widget.subtitle,
      isRussian: isRu,
      headerTrailing: CraftPill(
        label: '${_selected.length}/${widget.items.length}',
        color: _selected.isNotEmpty
            ? scheme.primaryContainer
            : spec.surfaceElevated,
        foregroundColor: _selected.isNotEmpty
            ? scheme.onPrimaryContainer
            : scheme.onSurfaceVariant,
      ),
      searchable: widget.searchable,
      searchController: _searchController,
      searchHint: widget.searchHint,
      onSearchChanged: (value) => setState(() => _query = value),
      onClearSearch: () {
        _searchController.clear();
        setState(() => _query = '');
      },
      topBar: Padding(
        padding: EdgeInsets.fromLTRB(
          spec.cardPadding,
          0,
          spec.cardPadding,
          spec.elementGap * 0.75,
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _ActionChipPill(
              label: selectAllText,
              icon: Icons.done_all_rounded,
              active: allEnabledSelected,
              enabled: enabledCount > 0,
              onTap: _selectAllEnabled,
            ),
            _ActionChipPill(
              label: clearText,
              icon: Icons.layers_clear_rounded,
              active: false,
              enabled: _selected.isNotEmpty,
              onTap: _clearAll,
            ),
          ],
        ),
      ),
      body: filtered.isEmpty
          ? _CraftEmptyFilterState(
              isRussian: isRu,
              hasQuery: _query.trim().isNotEmpty,
              onResetSearch: () {
                _searchController.clear();
                setState(() => _query = '');
              },
            )
          : ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                spec.cardPadding,
                4,
                spec.cardPadding,
                spec.cardPadding,
              ),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => SizedBox(height: spec.elementGap * 0.75),
              itemBuilder: (context, index) {
                final item = filtered[index];
                final isSelected = _selected.contains(item.value);
                final row = _CraftOptionRow<T>(
                  item: item,
                  selected: isSelected,
                  multiSelect: true,
                  onTap: item.enabled ? () => _toggleItem(item) : null,
                );
                if (index < 10) {
                  return StaggeredEntrance(index: index, child: row);
                }
                return row;
              },
            ),
      bottomBar: Container(
        padding: EdgeInsets.fromLTRB(
          spec.cardPadding,
          spec.elementGap * 0.75,
          spec.cardPadding,
          spec.cardPadding,
        ),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: dividerBorderColor,
              width: spec.borderWidth > 0 ? spec.borderWidth : 1,
            ),
          ),
        ),
        child: CraftButton(
          label: applyText,
          icon: Icons.check_rounded,
          expand: true,
          onPressed: () => Navigator.of(context).pop(Set<T>.from(_selected)),
        ),
      ),
    );
  }
}

class _CraftSelectorSheetShell extends StatelessWidget {
  const _CraftSelectorSheetShell({
    required this.title,
    required this.isRussian,
    required this.body,
    this.subtitle,
    this.headerTrailing,
    this.searchable = false,
    this.searchController,
    this.searchHint,
    this.onSearchChanged,
    this.onClearSearch,
    this.topBar,
    this.bottomBar,
  });

  final String title;
  final String? subtitle;
  final Widget? headerTrailing;
  final bool isRussian;
  final bool searchable;
  final TextEditingController? searchController;
  final String? searchHint;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onClearSearch;
  final Widget? topBar;
  final Widget body;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final topRadius = Radius.circular(spec.outerRadius);
    final sheetRadius = BorderRadius.vertical(top: topRadius);
    final closeLabel = isRussian ? 'Закрыть' : 'Close';
    final shellBorderColor = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;

    Widget sheet = Container(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.86),
      decoration: BoxDecoration(
        color: spec.surfaceOverlay,
        borderRadius: sheetRadius,
        border: Border(
          top: BorderSide(
            color: shellBorderColor,
            width: spec.borderWidth > 0 ? spec.borderWidth : 1,
          ),
          left: BorderSide(
            color: shellBorderColor,
            width: spec.borderWidth > 0 ? spec.borderWidth : 1,
          ),
          right: BorderSide(
            color: shellBorderColor,
            width: spec.borderWidth > 0 ? spec.borderWidth : 1,
          ),
        ),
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
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: spec.headingWeight,
                                letterSpacing: spec.displayTracking * 0.4,
                                fontFeatures: spec.numericFeatures,
                              ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (headerTrailing != null) ...[
                    const SizedBox(width: 8),
                    headerTrailing!,
                  ],
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      tooltip: closeLabel,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
            ),
            if (searchable && searchController != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  spec.cardPadding,
                  0,
                  spec.cardPadding,
                  spec.elementGap * 0.75,
                ),
                child: _CraftSearchField(
                  controller: searchController!,
                  hint: searchHint ?? (isRussian ? 'Поиск…' : 'Search…'),
                  clearTooltip: isRussian ? 'Очистить' : 'Clear',
                  onChanged: onSearchChanged,
                  onClear: onClearSearch,
                ),
              ),
            ?topBar,
            Flexible(child: body),
            ?bottomBar,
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
}

class _CraftSearchField extends StatelessWidget {
  const _CraftSearchField({
    required this.controller,
    required this.hint,
    required this.clearTooltip,
    this.onChanged,
    this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final String clearTooltip;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(spec.controlRadius);

    final borderColor = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;

    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: spec.surfaceElevated,
        borderRadius: radius,
        border: Border.all(
          color: borderColor,
          width: spec.borderWidth > 0 ? spec.borderWidth : 1,
        ),
      ),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          return TextField(
            controller: controller,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontFeatures: spec.numericFeatures,
            ),
            decoration: InputDecoration(
              filled: false,
              hintText: hint,
              hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              suffixIcon: value.text.isNotEmpty
                  ? IconButton(
                      tooltip: clearTooltip,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: onClear,
                    )
                  : null,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 13,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CraftEmptyFilterState extends StatelessWidget {
  const _CraftEmptyFilterState({
    required this.isRussian,
    required this.hasQuery,
    required this.onResetSearch,
  });

  final bool isRussian;
  final bool hasQuery;
  final VoidCallback onResetSearch;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final label = hasQuery
        ? (isRussian ? 'Ничего не найдено' : 'No matching options')
        : (isRussian ? 'Список пуст' : 'No options available');

    return Padding(
      padding: EdgeInsets.all(spec.cardPadding * 1.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            hasQuery ? Icons.search_off_rounded : Icons.inbox_outlined,
            size: 36,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (hasQuery) ...[
            const SizedBox(height: 12),
            CraftButton(
              label: isRussian ? 'Сбросить поиск' : 'Reset search',
              secondary: true,
              icon: Icons.refresh_rounded,
              onPressed: onResetSearch,
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionChipPill extends StatelessWidget {
  const _ActionChipPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(spec.pillRadius);
    final bg = active
        ? scheme.primary.withValues(alpha: 0.14)
        : spec.surfaceElevated;
    final baseBorder = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;
    final fg = active ? scheme.primary : scheme.onSurface;
    final borderColor = active ? scheme.primary : baseBorder;

    return Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: label,
      child: TactilePressable(
        enabled: enabled,
        enableHaptics: true,
        borderRadius: radius,
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: Border.all(
                color: borderColor,
                width: spec.borderWidth > 0 ? spec.borderWidth : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontFeatures: spec.numericFeatures,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CraftOptionRow<T> extends StatelessWidget {
  const _CraftOptionRow({
    required this.item,
    required this.selected,
    required this.multiSelect,
    required this.onTap,
  });

  final CraftOptionItem<T> item;
  final bool selected;
  final bool multiSelect;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = item.accentColor ?? scheme.primary;
    final bg = selected
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.10),
            spec.surfaceElevated,
          )
        : spec.surfaceCard;
    final baseBorder = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;
    final borderColor = selected ? accent : baseBorder;

    return Semantics(
      button: true,
      enabled: item.enabled,
      selected: selected,
      checked: multiSelect ? selected : null,
      label: item.subtitle != null
          ? '${item.title}, ${item.subtitle}'
          : item.title,
      child: Opacity(
        opacity: item.enabled ? 1.0 : 0.45,
        child: CraftCard(
          onTap: item.enabled ? onTap : null,
          padding: EdgeInsets.symmetric(
            horizontal: spec.cardPadding * 0.85,
            vertical: 12,
          ),
          borderColorOverride: borderColor,
          backgroundColorOverride: bg,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Row(
              children: [
                _CraftOptionLeading(
                  item: item,
                  selected: selected,
                  accent: accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: scheme.onSurface,
                                    fontFeatures: spec.numericFeatures,
                                  ),
                            ),
                          ),
                          if (item.badge != null && item.badge!.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            CraftPill(
                              label: item.badge!,
                              color: selected
                                  ? accent.withValues(alpha: 0.16)
                                  : spec.surfaceElevated,
                              foregroundColor: selected
                                  ? accent
                                  : scheme.onSurfaceVariant,
                            ),
                          ],
                        ],
                      ),
                      if (item.subtitle != null &&
                          item.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFeatures: spec.numericFeatures,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _SelectionIndicator(
                  selected: selected,
                  multiSelect: multiSelect,
                  accent: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CraftOptionLeading<T> extends StatelessWidget {
  const _CraftOptionLeading({
    required this.item,
    required this.selected,
    required this.accent,
    this.size = 38,
  });

  final CraftOptionItem<T> item;
  final bool selected;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final innerR = BorderRadius.circular(
      math.max(4.0, spec.innerRadius(10).clamp(4.0, 14.0)),
    );

    final baseBorder = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;

    if (item.leading != null) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: size,
          minHeight: size,
          maxWidth: size + 8,
          maxHeight: size + 8,
        ),
        child: Center(child: item.leading),
      );
    }

    if (item.icon != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: selected ? 0.22 : 0.12),
          borderRadius: innerR,
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.65)
                : baseBorder.withValues(alpha: 0.6),
            width: 1,
          ),
        ),
        child: Icon(item.icon, size: size * 0.52, color: accent),
      );
    }

    if (item.accentColor != null) {
      final isSharp =
          spec.physics == MaterialPhysics.swiss ||
          spec.physics == MaterialPhysics.neobrutalism;
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: spec.surfaceElevated,
          borderRadius: innerR,
          border: Border.all(color: baseBorder, width: 1),
        ),
        child: Container(
          width: size * 0.56,
          height: size * 0.56,
          decoration: BoxDecoration(
            color: item.accentColor,
            borderRadius: BorderRadius.circular(isSharp ? 4 : 99),
            border: Border.all(
              color: scheme.onSurface.withValues(alpha: 0.18),
              width: 1,
            ),
          ),
        ),
      );
    }

    // Monogram fallback ensures zero plain-text rows even when no icon/swatch is given.
    final trimmed = item.title.trim();
    final glyph = trimmed.isNotEmpty
        ? String.fromCharCode(trimmed.runes.first).toUpperCase()
        : null;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected
            ? accent.withValues(alpha: 0.18)
            : spec.surfaceElevated,
        borderRadius: innerR,
        border: Border.all(
          color: selected ? accent : baseBorder,
          width: 1,
        ),
      ),
      child: glyph != null
          ? Text(
              glyph,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: spec.headingWeight,
                color: selected ? accent : scheme.onSurface,
              ),
            )
          : Icon(
              Icons.tune_rounded,
              size: size * 0.5,
              color: selected ? accent : scheme.onSurfaceVariant,
            ),
    );
  }
}

class _SelectionIndicator extends StatelessWidget {
  const _SelectionIndicator({
    required this.selected,
    required this.multiSelect,
    required this.accent,
  });

  final bool selected;
  final bool multiSelect;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final baseBorder = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);

    if (multiSelect) {
      final boxRadius = BorderRadius.circular(
        math.max(4.0, spec.controlRadius * 0.6),
      );
      return AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: selected ? accent : spec.surfaceElevated,
          borderRadius: boxRadius,
          border: Border.all(
            color: selected ? accent : baseBorder,
            width: selected ? 1.5 : (spec.borderWidth > 0 ? spec.borderWidth : 1),
          ),
        ),
        child: selected
            ? Icon(
                Icons.check_rounded,
                size: 16,
                color: _contrastOn(accent),
              )
            : null,
      );
    }

    final checkBg = BorderRadius.circular(
      spec.physics == MaterialPhysics.swiss ||
              spec.physics == MaterialPhysics.neobrutalism
          ? math.max(4.0, spec.pillRadius)
          : 99,
    );

    return AnimatedOpacity(
      duration: duration,
      opacity: selected ? 1.0 : 0.0,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: selected ? accent : Colors.transparent,
          borderRadius: checkBg,
        ),
        child: selected
            ? Icon(
                Icons.check_rounded,
                size: 16,
                color: _contrastOn(accent),
              )
            : null,
      ),
    );
  }
}

/// Compact responsive tactile card selector for forms (single or multi-select).
class CraftInlineSelectorGrid<T> extends StatelessWidget {
  const CraftInlineSelectorGrid({
    super.key,
    required this.items,
    this.selectedValue,
    this.selectedValues,
    this.onChanged,
    this.onMultiChanged,
    this.multiSelect = false,
    this.columns = 2,
    this.useWrap = false,
    this.compact = false,
    this.spacing,
  });

  final List<CraftOptionItem<T>> items;
  final T? selectedValue;
  final Set<T>? selectedValues;
  final ValueChanged<T>? onChanged;
  final ValueChanged<Set<T>>? onMultiChanged;
  final bool multiSelect;
  final int columns;
  final bool useWrap;
  final bool compact;
  final double? spacing;

  bool get _isMulti =>
      multiSelect || selectedValues != null || onMultiChanged != null;

  bool _isItemSelected(CraftOptionItem<T> item) {
    if (_isMulti) {
      return selectedValues?.contains(item.value) ?? false;
    }
    return selectedValue != null && item.value == selectedValue;
  }

  void _handleTap(CraftOptionItem<T> item) {
    if (!item.enabled) return;
    if (_isMulti) {
      final next = Set<T>.from(selectedValues ?? const {});
      if (next.contains(item.value)) {
        next.remove(item.value);
      } else {
        next.add(item.value);
      }
      onMultiChanged?.call(next);
    } else {
      onChanged?.call(item.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final gap = spacing ?? math.max(8.0, spec.elementGap * 0.75);

    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    if (useWrap) {
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final item in items)
            _InlineGridTile<T>(
              item: item,
              selected: _isItemSelected(item),
              multiSelect: _isMulti,
              compact: compact,
              expand: false,
              onTap: () => _handleTap(item),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        int effectiveCols = math.max(1, columns);
        if (constraints.maxWidth < 250) {
          effectiveCols = 1;
        } else if (textScale > 1.55 && effectiveCols > 2) {
          effectiveCols = 2;
        } else if (textScale > 1.85 && effectiveCols > 1) {
          effectiveCols = 1;
        }

        final rowCount = (items.length / effectiveCols).ceil();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int row = 0; row < rowCount; row++) ...[
              if (row > 0) SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int col = 0; col < effectiveCols; col++) ...[
                      if (col > 0) SizedBox(width: gap),
                      Expanded(
                        child: _buildCell(row * effectiveCols + col),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCell(int index) {
    if (index >= items.length) {
      return const SizedBox.shrink();
    }
    final item = items[index];
    return _InlineGridTile<T>(
      item: item,
      selected: _isItemSelected(item),
      multiSelect: _isMulti,
      compact: compact,
      expand: true,
      onTap: () => _handleTap(item),
    );
  }
}

class _InlineGridTile<T> extends StatelessWidget {
  const _InlineGridTile({
    required this.item,
    required this.selected,
    required this.multiSelect,
    required this.compact,
    required this.expand,
    required this.onTap,
  });

  final CraftOptionItem<T> item;
  final bool selected;
  final bool multiSelect;
  final bool compact;
  final bool expand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = item.accentColor ?? scheme.primary;
    final bg = selected
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.12),
            spec.surfaceElevated,
          )
        : spec.surfaceCard;
    final baseBorder = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;
    final borderColor = selected ? accent : baseBorder;
    final pad = compact
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 10)
        : const EdgeInsets.symmetric(horizontal: 12, vertical: 12);

    return Semantics(
      button: true,
      enabled: item.enabled,
      selected: selected,
      checked: multiSelect ? selected : null,
      label: item.subtitle != null
          ? '${item.title}, ${item.subtitle}'
          : item.title,
      child: Opacity(
        opacity: item.enabled ? 1.0 : 0.45,
        child: CraftCard(
          onTap: item.enabled ? onTap : null,
          padding: pad,
          borderColorOverride: borderColor,
          backgroundColorOverride: bg,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _CraftOptionLeading<T>(
                  item: item,
                  selected: selected,
                  accent: accent,
                  size: compact ? 30 : 34,
                ),
                const SizedBox(width: 9),
                Flexible(
                  fit: expand ? FlexFit.tight : FlexFit.loose,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: scheme.onSurface,
                          fontFeatures: spec.numericFeatures,
                        ),
                      ),
                      if (item.subtitle != null &&
                          item.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          item.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFeatures: spec.numericFeatures,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (item.badge != null && item.badge!.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  CraftPill(
                    label: item.badge!,
                    color: selected
                        ? accent.withValues(alpha: 0.18)
                        : spec.surfaceElevated,
                    foregroundColor: selected
                        ? accent
                        : scheme.onSurfaceVariant,
                  ),
                ] else if (selected || multiSelect) ...[
                  const SizedBox(width: 6),
                  _SelectionIndicator(
                    selected: selected,
                    multiSelect: multiSelect,
                    accent: accent,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 7-column tactile Mon..Sun weekday selector (`1..7`) with quick preset pills.
class CraftDayMatrixSelector extends StatelessWidget {
  const CraftDayMatrixSelector({
    super.key,
    required this.selectedWeekdays,
    required this.onChanged,
    required this.isRussian,
    this.showPresets = true,
    this.enabled = true,
  });

  final Set<int> selectedWeekdays;
  final ValueChanged<Set<int>> onChanged;
  final bool isRussian;
  final bool showPresets;
  final bool enabled;

  static const Set<int> _workweekPreset = {1, 2, 3, 4, 5};
  static const Set<int> _weekendPreset = {6, 7};

  static const List<String> _shortRu = [
    'Пн',
    'Вт',
    'Ср',
    'Чт',
    'Пт',
    'Сб',
    'Вс',
  ];
  static const List<String> _shortEn = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];
  static const List<String> _fullRu = [
    'Понедельник',
    'Вторник',
    'Среда',
    'Четверг',
    'Пятница',
    'Суббота',
    'Воскресенье',
  ];
  static const List<String> _fullEn = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  void _toggleDay(int weekday) {
    if (!enabled) return;
    final next = Set<int>.from(selectedWeekdays);
    if (next.contains(weekday)) {
      next.remove(weekday);
    } else {
      next.add(weekday);
    }
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final shortLabels = isRussian ? _shortRu : _shortEn;
    final fullLabels = isRussian ? _fullRu : _fullEn;

    final isWorkweek = setEquals(selectedWeekdays, _workweekPreset);
    final isWeekend = setEquals(selectedWeekdays, _weekendPreset);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (int index = 0; index < 7; index++) ...[
              if (index > 0) const SizedBox(width: 5),
              Expanded(
                child: _DayCell(
                  weekday: index + 1,
                  shortLabel: shortLabels[index],
                  semanticLabel: fullLabels[index],
                  isWeekend: index >= 5,
                  selected: selectedWeekdays.contains(index + 1),
                  enabled: enabled,
                  onTap: () => _toggleDay(index + 1),
                ),
              ),
            ],
          ],
        ),
        if (showPresets) ...[
          SizedBox(height: spec.elementGap * 0.75),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ActionChipPill(
                label: '5/2',
                icon: Icons.work_outline_rounded,
                active: isWorkweek,
                enabled: enabled,
                onTap: () => onChanged(Set<int>.from(_workweekPreset)),
              ),
              _ActionChipPill(
                label: isRussian ? 'Выходные' : 'Weekend',
                icon: Icons.weekend_outlined,
                active: isWeekend,
                enabled: enabled,
                onTap: () => onChanged(Set<int>.from(_weekendPreset)),
              ),
              _ActionChipPill(
                label: isRussian ? 'Сбросить' : 'Clear',
                icon: Icons.backspace_outlined,
                active: false,
                enabled: enabled && selectedWeekdays.isNotEmpty,
                onTap: () => onChanged(<int>{}),
              ),
            ],
          ),
        ],
        if (selectedWeekdays.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            isRussian
                ? 'Выбрано дней: ${selectedWeekdays.length}'
                : 'Selected days: ${selectedWeekdays.length}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: spec.numericFeatures,
            ),
          ),
        ],
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.weekday,
    required this.shortLabel,
    required this.semanticLabel,
    required this.isWeekend,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final int weekday;
  final String shortLabel;
  final String semanticLabel;
  final bool isWeekend;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(spec.controlRadius);
    final accent = isWeekend ? scheme.tertiary : scheme.primary;
    final bg = selected
        ? accent
        : (isWeekend
              ? Color.alphaBlend(
                  scheme.tertiary.withValues(alpha: 0.06),
                  spec.surfaceCard,
                )
              : spec.surfaceCard);
    final fg = selected
        ? _contrastOn(accent)
        : (isWeekend ? scheme.tertiary : scheme.onSurface);
    final baseBorder = spec.borderWidth > 0
        ? spec.borderColor
        : scheme.outlineVariant;
    final borderColor = selected
        ? accent
        : (isWeekend
              ? scheme.tertiary.withValues(alpha: 0.35)
              : baseBorder);

    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: semanticLabel,
      child: TactilePressable(
        enabled: enabled,
        enableHaptics: true,
        borderRadius: radius,
        onTap: onTap,
        builder: (context, progress, child) {
          final pressed = progress > 0.35;
          return Opacity(
            opacity: enabled ? 1.0 : 0.45,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: Border.all(
                  color: borderColor,
                  width: selected
                      ? math.max(1.5, spec.borderWidth)
                      : (spec.borderWidth > 0 ? spec.borderWidth : 1),
                ),
                boxShadow: selected
                    ? (pressed ? spec.pressedShadows : spec.controlShadows)
                    : null,
              ),
              child: child,
            ),
          );
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                shortLabel,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  fontFeatures: spec.numericFeatures,
                ),
              ),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              width: selected ? 14 : 4,
              height: 3,
              decoration: BoxDecoration(
                color: selected
                    ? fg.withValues(alpha: 0.9)
                    : fg.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(spec.pillRadius),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
