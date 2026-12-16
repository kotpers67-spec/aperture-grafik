import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/app_controller.dart';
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
