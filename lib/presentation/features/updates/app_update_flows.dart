import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../domain/models.dart';
import '../../../domain/update_backup_service.dart';
import '../../../domain/update_service.dart';
import '../../shared/app_ui_helpers.dart';

const String _fallbackAppVersion = '0.6.6';

Future<void> silentCheckUpdates(
  BuildContext context, {
  required bool Function() isMounted,
  required AppState? Function() readState,
}) async {
  try {
    PackageInfo? packageInfo;
    try {
      packageInfo = await PackageInfo.fromPlatform();
    } catch (_) {}
    final currentVersion = packageInfo?.version ?? _fallbackAppVersion;

    const updateService = UpdateService();
    final release = await updateService.checkForUpdates(
      currentVersion: currentVersion,
    );

    if (!isMounted() ||
        release == null ||
        !release.isNewer ||
        !context.mounted) {
      return;
    }
    final data = readState();
    if (data == null) return;
    final strings = Strings(data.settings.language);
    await promptUpdate(
      context,
      release,
      currentVersion,
      strings,
      exportBackup: () => readState()?.toBackupJson() ?? data.toBackupJson(),
    );
  } catch (_) {}
}

Future<void> handleCheckUpdates(
  BuildContext context,
  Strings strings,
  AppController controller,
) async {
  PackageInfo? packageInfo;
  try {
    packageInfo = await PackageInfo.fromPlatform();
  } catch (_) {}
  final currentVersion = packageInfo?.version ?? _fallbackAppVersion;

  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(strings.checkingUpdates)),
        ],
      ),
      duration: const Duration(seconds: 4),
    ),
  );

  const updateService = UpdateService();
  AppReleaseInfo? release;
  try {
    release = await updateService.checkForUpdates(
      currentVersion: currentVersion,
    );
  } catch (_) {}

  if (!context.mounted) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();

  if (release == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          strings.isRu
              ? '\u041d\u0435 \u0443\u0434\u0430\u043b\u043e\u0441\u044c \u043f\u0440\u043e\u0432\u0435\u0440\u0438\u0442\u044c \u043e\u0431\u043d\u043e\u0432\u043b\u0435\u043d\u0438\u044f. \u041f\u0440\u043e\u0432\u0435\u0440\u044c\u0442\u0435 \u0441\u0435\u0442\u044c.'
              : 'Could not check for updates. Check your connection.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }
  if (!release.isNewer) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${strings.appUpToDate} (v${displayVersion(currentVersion)})',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }

  await promptUpdate(
    context,
    release,
    currentVersion,
    strings,
    exportBackup: controller.exportBackup,
  );
}

Future<void> promptUpdate(
  BuildContext context,
  AppReleaseInfo release,
  String currentVersion,
  Strings strings, {
  required String Function() exportBackup,
}) async {
  const updateService = UpdateService();
  final proceed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.system_update_rounded,
            color: Theme.of(dialogContext).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text('${strings.updateAvailable} ${release.tag}')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${strings.currentVersion}: v${displayVersion(currentVersion)}\n${strings.newVersion}: v${displayVersion(release.version)}${release.displaySize.isNotEmpty ? ' (${release.displaySize})' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (release.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 6),
              Text(
                release.notes,
                style: Theme.of(dialogContext).textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(strings.cancel),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(dialogContext, true),
          icon: const Icon(Icons.download_rounded, size: 18),
          label: Text(strings.downloadAndInstall),
        ),
      ],
    ),
  );

  if (proceed != true || !context.mounted) return;

  final progressNotifier = ValueNotifier<DownloadProgress>(
    const DownloadProgress(fraction: 0.0, receivedBytes: 0, totalBytes: 0),
  );
  final progressTitle = ValueNotifier<String>(strings.downloadingUpdate);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (progressContext) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: ValueListenableBuilder<String>(
          valueListenable: progressTitle,
          builder: (context, title, _) => Text(title),
        ),
        content: ValueListenableBuilder<DownloadProgress>(
          valueListenable: progressNotifier,
          builder: (context, progress, _) {
            final percent = progress.fraction >= 0
                ? (progress.fraction * 100).toInt().clamp(0, 100)
                : null;
            final eta = progress.etaString(strings.isRu);
            final statusText = percent != null
                ? (eta.isNotEmpty
                      ? '$percent% · ${strings.timeRemaining(eta)}'
                      : '$percent%')
                : strings.downloadingUpdate;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: progress.fraction >= 0 ? progress.fraction : null,
                ),
                const SizedBox(height: 12),
                Text(
                  statusText,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  var progressDialogOpen = true;
  try {
    final targetPath = await updateService.getLocalApkPath();
    var lastNotifPercent = -5;

    Object? lastDownloadError;
    var downloaded = false;
    final downloadUrls = [
      release.downloadUrl,
      ...release.alternateDownloadUrls,
    ];
    for (final downloadUrl in downloadUrls) {
      try {
        await for (final progress in updateService.downloadApk(
          downloadUrl: downloadUrl,
          targetPath: targetPath,
        )) {
          progressNotifier.value = progress;
          final percent = progress.fraction >= 0
              ? (progress.fraction * 100).toInt().clamp(0, 100)
              : 0;

          if (percent - lastNotifPercent >= 5 || percent == 100) {
            lastNotifPercent = percent;
            final eta = progress.etaString(strings.isRu);
            await NotificationService.instance.showDownloadProgress(
              percent: percent,
              etaText: eta.isNotEmpty
                  ? eta
                  : (strings.isRu ? 'рассчитывается...' : 'calculating...'),
              isRussian: strings.isRu,
            );
          }
        }
        downloaded = true;
        break;
      } catch (error) {
        lastDownloadError = error;
      }
    }
    if (!downloaded) {
      throw HttpException(
        strings.isRu
            ? 'Не удалось скачать APK ни с GitHub, ни с GitLab: $lastDownloadError'
            : 'Could not download the APK from GitHub or GitLab: $lastDownloadError',
      );
    }

    progressTitle.value = strings.isRu
        ? 'Сохраняю данные перед обновлением…'
        : 'Saving data before update…';
    try {
      final documentsDirectory = await getApplicationDocumentsDirectory();
      await const UpdateBackupService().createBackup(
        documentsDirectory: documentsDirectory,
        contents: exportBackup(),
      );
    } catch (error) {
      throw PreUpdateBackupException(error);
    }

    await NotificationService.instance.showDownloadCompleted(
      isRussian: strings.isRu,
    );

    if (context.mounted) {
      Navigator.pop(context);
      progressDialogOpen = false;
      final result = await updateService.installApk(targetPath);
      if (result.type != ResultType.done && context.mounted) {
        final isPermDenied = result.type == ResultType.permissionDenied;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.isRu
                  ? 'Не удалось открыть установщик: ${result.message}. Разрешите установку неизвестных приложений для Aperture Grafik в настройках.'
                  : 'Could not open the installer: ${result.message}. Please enable installing unknown apps in settings.',
            ),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(
              label: isPermDenied
                  ? (strings.isRu ? 'Настройки' : 'Settings')
                  : (strings.isRu ? 'Повторить' : 'Retry'),
              onPressed: () async {
                if (isPermDenied) {
                  await updateService.openUnknownAppSourcesSettings();
                } else {
                  await updateService.installApk(targetPath);
                }
              },
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  } catch (e) {
    await NotificationService.instance.cancelDownloadNotification();
    if (context.mounted) {
      if (progressDialogOpen) Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is PreUpdateBackupException
                ? (strings.isRu
                      ? 'Не удалось сохранить резервную копию. Установка отменена: ${e.cause}'
                      : 'Could not save the backup. Installation was cancelled: ${e.cause}')
                : '${strings.updateFailed}: $e',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  } finally {
    progressNotifier.dispose();
    progressTitle.dispose();
  }
}

class PreUpdateBackupException implements Exception {
  const PreUpdateBackupException(this.cause);

  final Object cause;
}
