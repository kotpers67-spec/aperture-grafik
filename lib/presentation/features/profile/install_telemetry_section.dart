import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/telemetry/install_telemetry.dart';
import '../../shared/app_ui_helpers.dart';

/// Uses the profile's native SettingsSwitch, independently of optional modules.
/// Detailed disclosure is full-width instead of cramming it between icon and toggle.
class InstallTelemetrySection extends StatelessWidget {
  const InstallTelemetrySection({super.key, required this.isRussian});
  final bool isRussian;

  Future<void> _rate(BuildContext context) async {
    var rating = 0;
    var sending = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(isRussian ? 'Оценить приложение' : 'Rate the app'),
          content: Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  tooltip: i.toString(),
                  icon: Icon(
                    i <= rating
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                  ),
                  onPressed: sending ? null : () => setState(() => rating = i),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child: Text(isRussian ? 'Отмена' : 'Cancel'),
            ),
            FilledButton(
              onPressed: sending || rating == 0
                  ? null
                  : () async {
                      setState(() => sending = true);
                      final ok = await InstallTelemetry.instance.submitReview(
                        rating,
                      );
                      if (!ctx.mounted) return;
                      if (ok) {
                        Navigator.pop(ctx);
                      } else {
                        setState(() => sending = false);
                        ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
                          SnackBar(
                            content: Text(
                              isRussian
                                  ? 'Не удалось отправить оценку'
                                  : 'Could not send rating',
                            ),
                          ),
                        );
                      }
                    },
              child: Text(isRussian ? 'Отправить' : 'Submit'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final telemetry = InstallTelemetry.instance;
    final scheme = Theme.of(context).colorScheme;
    telemetry.trackFeature(
      Theme.of(context).brightness == Brightness.dark
          ? 'theme_dark'
          : 'theme_light',
    );
    return ListenableBuilder(
      listenable: telemetry,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsSwitch(
            value: telemetry.enabled,
            onChanged:
                !telemetry.busy && (telemetry.available || telemetry.enabled)
                ? (value) => unawaited(telemetry.setAllowed(value))
                : null,
            icon: Icons.analytics_outlined,
            title: isRussian
                ? 'Добровольная диагностика'
                : 'Optional diagnostics',
            subtitle: isRussian
                ? 'Версия, платформа, ID, коды ошибок'
                : 'Version, platform, install ID, error codes',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
            child: Text(
              '${isRussian ? 'Только запуск, версия, платформа, случайный ID и фиксированные коды ошибок. Без финансовых данных, графика, аккаунтов или идентификаторов устройства. Выбор оформления отправляется не чаще раза в 7 дней после нового согласия. IP — отдельно для защиты сервера. Выключено до согласия; при отключении отправка прекращается, локальный ID удаляется.' : 'Only launch, version, platform, random install ID and fixed error codes. No finances, schedule, accounts or device identifiers. Design usage is sent at most once in 7 days after updated consent. IP is separate for server protection. Off until consent; disable to stop sending and remove the local ID.'}\n'
              '${telemetry.host == null ? (isRussian ? 'Сервер сбора не настроен: данные не отправляются.' : 'Collection server is not configured; no data is sent.') : (isRussian ? 'Сервер: ${telemetry.host}' : 'Destination: ${telemetry.host}')}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.star_outline),
                label: Text(isRussian ? 'Оценить' : 'Rate'),
                onPressed: telemetry.available
                    ? () => unawaited(_rate(context))
                    : null,
              ),
              ActionChip(
                avatar: const Icon(Icons.chat_bubble_outline),
                label: Text(
                  isRussian ? 'Предложить улучшение' : 'Suggest improvement',
                ),
                onPressed: () => unawaited(
                  launchUrl(
                    telemetry.feedbackUri,
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
