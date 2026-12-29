import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../shared/app_ui_helpers.dart';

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
  int _customWorkDays = 2;
  int _customRestDays = 2;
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
    if (!mounted || picked == null) return;
    setState(
      () => start
          ? _start = WorkTime(picked.hour, picked.minute)
          : _end = WorkTime(picked.hour, picked.minute),
    );
  }

  double? _parseNonNegativeNumber(String raw) {
    final normalized = raw.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.');
    if (normalized.isEmpty) return 0.0;
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite || parsed < 0) return null;
    return parsed;
  }

  void _commitPendingColleague() {
    final pending = _colleagues.text.trim();
    if (pending.isNotEmpty && !_names.contains(pending)) {
      _names.add(pending);
    }
    _colleagues.clear();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  bool _validateCurrentStep(bool isRu) {
    if (_step == 1 && _type == ScheduleType.weekdays && _weekdays.isEmpty) {
      _showError(
        isRu
            ? 'Выберите хотя бы один рабочий день недели'
            : 'Select at least one working weekday',
      );
      return false;
    }
    if (_step == 2) {
      final rateMajor = _parseNonNegativeNumber(_rate.text);
      final percentVal = _parseNonNegativeNumber(_percent.text);
      if (rateMajor == null || percentVal == null || percentVal > 100) {
        _showError(
          isRu
              ? 'Укажите корректные неотрицательные ставку и процент (0–100%)'
              : 'Enter valid non-negative rate and revenue % (0–100%)',
        );
        return false;
      }
    }
    return true;
  }

  Future<void> _finish() async {
    final isRu = _language == AppLanguage.russian;
    final rateMajor = _parseNonNegativeNumber(_rate.text);
    final percentVal = _parseNonNegativeNumber(_percent.text);
    if (rateMajor == null || percentVal == null || percentVal > 100) {
      _showError(
        isRu
            ? 'Укажите корректные неотрицательные ставку и процент (0–100%)'
            : 'Enter valid non-negative rate and revenue % (0–100%)',
      );
      return;
    }
    if (_type == ScheduleType.weekdays && _weekdays.isEmpty) {
      _showError(
        isRu
            ? 'Выберите хотя бы один рабочий день недели'
            : 'Select at least one working weekday',
      );
      return;
    }
    setState(_commitPendingColleague);

    final now = DateTime.now();
    final rate = (rateMajor * 100).round();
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
            customWorkDays: _customWorkDays,
            customRestDays: _customRestDays,
          ),
          payment: PaymentSettings(
            dailyRateMinor: rate,
            revenuePercent: percentVal,
            advanceDay: 30,
            salaryDay: 15,
            advancePercent: 30,
          ),
          colleagueNames: List<String>.from(_names),
        );
    if (!mounted) return;
  }

  @override
  Widget build(BuildContext context) {
    final isRu = _language == AppLanguage.russian;
    final strings = Strings(_language);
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
      body: SafeArea(
        top: false,
        child: Padding(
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
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: _page(isRu, strings),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _step == 4
                    ? _finish
                    : () {
                        if (!_validateCurrentStep(isRu)) return;
                        setState(() {
                          if (_step == 3) {
                            _commitPendingColleague();
                          }
                          _step += 1;
                        });
                      },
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
      ),
    );
  }

  Widget _page(bool isRu, Strings strings) => switch (_step) {
    0 => ListView(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      children: [
        Center(
          child: Container(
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
        ),
        const SizedBox(height: 28),
        Text(
          'APERTURE GRAFIK',
          textAlign: TextAlign.center,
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
              title: Text(scheduleName(type, isRu)),
              subtitle: Text(scheduleDescription(type, isRu)),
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
        if (_type == ScheduleType.customCycle)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(
                  child: _OnboardingDayStepper(
                    label: strings.customWorkDaysLabel,
                    value: _customWorkDays,
                    onDecrement: _customWorkDays > 1
                        ? () => setState(() => _customWorkDays--)
                        : null,
                    onIncrement: _customWorkDays < 365
                        ? () => setState(() => _customWorkDays++)
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _OnboardingDayStepper(
                    label: strings.customRestDaysLabel,
                    value: _customRestDays,
                    onDecrement: _customRestDays > 1
                        ? () => setState(() => _customRestDays--)
                        : null,
                    onIncrement: _customRestDays < 365
                        ? () => setState(() => _customRestDays++)
                        : null,
                  ),
                ),
              ],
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
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
          ],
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
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
          ],
          decoration: InputDecoration(
            labelText: isRu ? 'Процент от выручки' : 'Revenue percentage',
            suffixText: '%',
          ),
        ),
        const SizedBox(height: 20),
        InfoCard(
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
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => setState(_commitPendingColleague),
                decoration: InputDecoration(
                  hintText: isRu ? 'Имя коллеги' : 'Colleague name',
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: () => setState(_commitPendingColleague),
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
        TimeTile(
          label: isRu ? 'Начало' : 'Start',
          value: _start.format(),
          onTap: () => _pickTime(true),
        ),
        const SizedBox(height: 16),
        TimeTile(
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

class _OnboardingDayStepper extends StatelessWidget {
  const _OnboardingDayStepper({
    required this.label,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_rounded, size: 18),
                  onPressed: onDecrement,
                ),
                Text(
                  '$value',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  onPressed: onIncrement,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
