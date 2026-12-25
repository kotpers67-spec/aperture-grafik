import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/telemetry/install_telemetry.dart';
import '../../shared/app_ui_helpers.dart';

/// Uses the profile's native SettingsSwitch, independently of optional modules.
/// Detailed disclosure is full-width instead of cramming it between icon and toggle.
class InstallTelemetrySection extends StatelessWidget {
  const InstallTelemetrySection({super.key, required this.isRussian});
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final telemetry = InstallTelemetry.instance;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: telemetry,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsSwitch(
            value: telemetry.enabled,
            onChanged: !telemetry.busy && (telemetry.available || telemetry.enabled)
                ? (value) => unawaited(telemetry.setAllowed(value))
                : null,
            icon: Icons.analytics_outlined,
            title: isRussian ? 'Добровольная диагностика' : 'Optional diagnostics',
            subtitle: isRussian
                ? 'Версия, платформа, ID, коды ошибок'
                : 'Version, platform, install ID, error codes',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
            child: Text(
              '${isRussian
                  ? 'Только запуск, версия, платформа, случайный ID и фиксированные коды ошибок. Без финансовых данных, графика, аккаунтов или идентификаторов устройства. IP — отдельно для защиты сервера. Выключено до согласия; при отключении отправка прекращается, локальный ID удаляется.'
                  : 'Only launch, version, platform, random install ID and fixed error codes. No finances, schedule, accounts or device identifiers. IP is separate for server protection. Off until consent; disable to stop sending and remove the local ID.'}\n'
              '${telemetry.host == null
                  ? (isRussian ? 'Сервер сбора не настроен: данные не отправляются.' : 'Collection server is not configured; no data is sent.')
                  : (isRussian ? 'Сервер: ${telemetry.host}' : 'Destination: ${telemetry.host}')}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
