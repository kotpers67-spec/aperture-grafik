import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../shared/app_ui_helpers.dart';

/// Bundled release history; shown offline and version-labelled explicitly.
class AboutVersionDialog extends StatelessWidget {
  const AboutVersionDialog({
    super.key,
    required this.info,
    required this.isRussian,
  });

  final PackageInfo? info;
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final unknown = isRussian
        ? '\u041d\u0435\u0434\u043e\u0441\u0442\u0443\u043f\u043d\u043e'
        : 'Unavailable';
    final version = info?.version;
    final buildNumber = info?.buildNumber;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(
        isRussian
            ? '\u041e \u0432\u0435\u0440\u0441\u0438\u0438'
            : 'About version',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Aperture Grafik', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            '${isRussian ? '\u0412\u0435\u0440\u0441\u0438\u044f' : 'Version'}: ${version == null || version.isEmpty ? unknown : version}',
          ),
          Text(
            '${isRussian ? '\u041d\u043e\u043c\u0435\u0440 \u0441\u0431\u043e\u0440\u043a\u0438' : 'Build number'}: ${buildNumber == null || buildNumber.isEmpty ? unknown : buildNumber}',
          ),
          const SizedBox(height: 16),
          const Divider(),
          Text(
            isRussian
                ? '\u0418\u0441\u0442\u043e\u0440\u0438\u044f \u0438\u0437\u043c\u0435\u043d\u0435\u043d\u0438\u0439'
                : 'Release history',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          _ReleaseNotes(
            version: '0.6.11 (36)',
            changes: isRussian
                ? const [
                    'Открытие кабинета в браузере и импорт JSON из файла с предпросмотром.',
                    'Частичный импорт сохраняет офлайн-смены и даты, которых нет в файле.',
                    'Экспорт видимого календаря через отдельное расширение Chrome: требуется действующая сессия; начисления и коллеги проверяются вручную.',
                  ]
                : const [
                    'Open the portal in a browser and import a JSON file with a review step.',
                    'Partial imports preserve offline shifts and dates not present in the file.',
                    'Optional Chrome extension exports the visible calendar; an authenticated session and manual verification of pay and colleagues are required.',
                  ],
          ),
          const SizedBox(height: 14),
          _ReleaseNotes(
            version: '0.6.10 (35)',
            changes: isRussian
                ? const [
                    'Продолжение сессии AQSI по обычному HTTPS-адресу без повторного /accept и импорт коллег onDuty без дублей.',
                    '«Режим обучения» для других HTTPS JSON-сервисов: подбор полей, предпросмотр, шаблоны по точкам и добровольное автообновление.',
                    'Общий счётчик смен по точкам, сброс двух фильтров и безопасный просмотр/экспорт автокопий.',
                  ]
                : const [
                    'Same-origin AQSI session resume without repeating /accept and normalized onDuty coworker import without duplicates.',
                    'Learned JSON import mode for other HTTPS services: field suggestions, preview, multi-template workplace binding, and opt-in auto-sync.',
                    'Global workplace shift counters, atomic filter reset, and safe preview/export of local backups.',
                  ],
          ),
          const SizedBox(height: 14),
          _ReleaseNotes(
            version: '0.6.9 (34)',
            changes: isRussian
                ? const [
                    'Онлайн-кабинет AQSI с разделением Офлайн/Онлайн во всех расчётах, отчётах и виджетах.',
                    'Открытие APK по нажатию на уведомление об обновлении и DST-безопасная лента виджета на 21 день.',
                    'Блокировка PIN только при реальном сворачивании (paused/hidden), без ложных срабатываний.',
                  ]
                : const [
                    'AQSI online sync with Offline/Online separation across finance, exports and widgets.',
                    'Tap update notification to install APK and DST-safe 21-day widget strip.',
                    'PIN locks strictly on pause/hide rather than transient system overlays.',
                  ],
          ),
          const SizedBox(height: 14),
          _ReleaseNotes(
            version: '0.6.8 (33)',
            changes: isRussian
                ? const [
                    'Подключение AQSI по приглашению, импорт данных и отдельный просмотр онлайн/офлайн.',
                    'Сохранены действия уведомлений о сменах и проверка обновлений.',
                    'Добровольная диагностика с недельным интервалом и удалением локального ID.',
                  ]
                : const [
                    'AQSI invite sync, import and online/offline views.',
                    'Preserves shift notification actions and reliable updates.',
                    'Opt-in diagnostics, weekly feature heartbeat and local ID removal.',
                  ],
          ),
          const SizedBox(height: 14),
          _ReleaseNotes(
            version: '6.6 (31)',
            changes: isRussian
                ? const [
                    '\u0418\u0441\u043f\u0440\u0430\u0432\u043b\u0435\u043d\u0430 \u043b\u043e\u0436\u043d\u0430\u044f \u043d\u0430\u0434\u043f\u0438\u0441\u044c \u043e\u0431 \u0430\u043a\u0442\u0443\u0430\u043b\u044c\u043d\u043e\u0439 \u0432\u0435\u0440\u0441\u0438\u0438 \u043f\u0440\u0438 \u0441\u0431\u043e\u0435 \u0441\u0435\u0442\u0438.',
                    '\u0414\u043e\u0431\u0430\u0432\u043b\u0435\u043d \u0440\u0435\u0437\u0435\u0440\u0432\u043d\u044b\u0439 \u0438\u0441\u0442\u043e\u0447\u043d\u0438\u043a \u0434\u0430\u043d\u043d\u044b\u0445 \u043e\u0431 \u043e\u0431\u043d\u043e\u0432\u043b\u0435\u043d\u0438\u044f\u0445.',
                    '\u0414\u043e\u0431\u0430\u0432\u043b\u0435\u043d \u0440\u0430\u0437\u0434\u0435\u043b \u0441 \u0432\u0435\u0440\u0441\u0438\u0435\u0439, \u043d\u043e\u043c\u0435\u0440\u043e\u043c \u0441\u0431\u043e\u0440\u043a\u0438 \u0438 \u0438\u0441\u0442\u043e\u0440\u0438\u0435\u0439 \u0438\u0437\u043c\u0435\u043d\u0435\u043d\u0438\u0439.',
                  ]
                : const [
                    'Fixed incorrect up-to-date messages when the network fails.',
                    'Added a fallback public update metadata source.',
                    'Added version, build number and release history.',
                  ],
          ),
          const SizedBox(height: 14),
          _ReleaseNotes(
            version: '6.5 (30)',
            changes: isRussian
                ? const [
                    '\u0414\u0435\u0439\u0441\u0442\u0432\u0438\u044f \u00ab\u0420\u0430\u0431\u043e\u0442\u0430\u043b\u00bb \u0438 \u00ab\u0421\u043c\u0435\u043d\u044b \u043d\u0435 \u0431\u044b\u043b\u043e\u00bb \u0432 \u0443\u0432\u0435\u0434\u043e\u043c\u043b\u0435\u043d\u0438\u0438 \u043e \u043a\u043e\u043d\u0446\u0435 \u0441\u043c\u0435\u043d\u044b.',
                    '\u0423\u0447\u0438\u0442\u044b\u0432\u0430\u044e\u0442\u0441\u044f \u043d\u043e\u0447\u043d\u044b\u0435 \u0441\u043c\u0435\u043d\u044b \u0438 \u0440\u0430\u0437\u043d\u044b\u0435 \u043c\u0435\u0441\u0442\u0430 \u0440\u0430\u0431\u043e\u0442\u044b.',
                    '\u0414\u043e\u0431\u0430\u0432\u043b\u0435\u043d \u0434\u043e\u0431\u0440\u043e\u0432\u043e\u043b\u044c\u043d\u044b\u0439 \u043e\u0442\u0434\u0435\u043b\u044c\u043d\u044b\u0439 \u0441\u0447\u0451\u0442\u0447\u0438\u043a \u043e\u0442\u043a\u0430\u0437\u043e\u0432 \u043e\u0442 \u0434\u0438\u0430\u0433\u043d\u043e\u0441\u0442\u0438\u043a\u0438.',
                  ]
                : const [
                    'Worked and No shift actions in end-of-shift notifications.',
                    'Supports overnight shifts and multiple workplaces.',
                    'Added a separate optional diagnostic refusal counter.',
                  ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            isRussian ? '\u0417\u0430\u043a\u0440\u044b\u0442\u044c' : 'Close',
          ),
        ),
      ],
    );
  }
}

class _ReleaseNotes extends StatelessWidget {
  const _ReleaseNotes({required this.version, required this.changes});
  final String version;
  final List<String> changes;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(version, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final change in changes)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('• $change'),
        ),
    ],
  );
}

class AboutVersionTile extends StatelessWidget {
  const AboutVersionTile({
    super.key,
    required this.info,
    required this.isRussian,
  });
  final PackageInfo? info;
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final version = info?.version;
    final build = info?.buildNumber;
    final label = isRussian
        ? '\u0412\u0435\u0440\u0441\u0438\u044f \u0438 \u0441\u0431\u043e\u0440\u043a\u0430'
        : 'Version and build';
    final subtitle = version == null || version.isEmpty
        ? label
        : 'Aperture Grafik ${displayVersion(version)}${build == null || build.isEmpty ? '' : ' · ${isRussian ? '\u0441\u0431\u043e\u0440\u043a\u0430' : 'build'} $build'}';
    return SettingsTile(
      icon: Icons.info_outline_rounded,
      title: isRussian
          ? '\u041e \u0432\u0435\u0440\u0441\u0438\u0438'
          : 'About version',
      subtitle: subtitle,
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => AboutVersionDialog(info: info, isRussian: isRussian),
      ),
    );
  }
}
