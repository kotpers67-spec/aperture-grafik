import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/telemetry/install_telemetry.dart';
import '../../../core/theme/style_spec.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';

/// Native StyleSpec-aware card, with equal tactile actions and no modal barrier.
class InstallTelemetryFirstRunNotice extends StatelessWidget {
  const InstallTelemetryFirstRunNotice({super.key, required this.isRussian});
  final bool isRussian;

  @override
  Widget build(BuildContext context) {
    final telemetry = InstallTelemetry.instance;
    return ListenableBuilder(
      listenable: telemetry,
      builder: (context, _) {
        if (!telemetry.needsChoice) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final spec = StyleSpec.of(context);
        Widget choice(String label, bool allow, {bool reportDecline = false}) =>
            Semantics(
              button: true,
              enabled: !telemetry.busy,
              child: CraftButton(
                label: label,
                secondary: true,
                expand: true,
                maxLines: 2,
                onPressed: telemetry.busy
                    ? null
                    : () => unawaited(
                        telemetry.setAllowed(
                          allow,
                          reportDecline: reportDecline,
                        ),
                      ),
              ),
            );
        return SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.45,
              ),
              child: CraftCard(
                padding: EdgeInsets.zero,
                elevated: true,
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(spec.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SectionTitle(
                        isRussian ? 'Конфиденциальность' : 'Privacy',
                      ),
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(
                                spec.controlRadius,
                              ),
                            ),
                            child: Icon(
                              Icons.analytics_outlined,
                              size: 22,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isRussian
                                  ? 'Разрешить добровольную диагностику?'
                                  : 'Allow optional diagnostics?',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isRussian
                            ? 'Только версия, платформа, случайный ID установки, запуск, фиксированные коды ошибок и выбранные стили оформления не чаще раза в 7 дней. Без финансовых данных, графика и личного содержимого. IP — отдельно для защиты сервера. Выбор можно изменить в профиле.'
                            : 'App version, platform, random install ID, launch, fixed error codes, and selected design styles at most weekly. No financial or personal content. IP is separate for server protection. Change your choice anytime in Profile.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isRussian
                            ? 'Сервер: ${telemetry.host}'
                            : 'Destination: ${telemetry.host}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isRussian
                            ? 'Можно отдельно сообщить только факт отказа для общего счётчика. ID, версия и данные устройства не отправляются. IP используется лишь для защиты сервера.'
                            : 'Optionally send only a decline vote for an aggregate count. No ID, version or device data. IP is used only for server protection.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final allow = choice(
                            isRussian ? 'Разрешить' : 'Allow',
                            true,
                          );
                          final decline = choice(
                            isRussian ? 'Нет' : 'No',
                            false,
                          );
                          final stack =
                              constraints.maxWidth < 300 ||
                              MediaQuery.textScalerOf(context).scale(14) > 18;
                          return stack
                              ? Column(
                                  children: [
                                    allow,
                                    const SizedBox(height: 8),
                                    decline,
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(child: allow),
                                    const SizedBox(width: 8),
                                    Expanded(child: decline),
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 8),
                      choice(
                        isRussian ? 'Учесть отказ' : 'Count refusal',
                        false,
                        reportDecline: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
