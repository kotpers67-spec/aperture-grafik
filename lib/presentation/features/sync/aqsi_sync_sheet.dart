import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../application/app_controller.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/sync/aqsi_sync_service.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/finance_service.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';
import '../../shared/app_ui_helpers.dart';
import 'learned_shift_sheet.dart';

const String _allWorkplacesSentinel = '__aqsi_default_workplace__';

Future<void> showAqsiSyncSheet(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AqsiSyncSheet(),
  );
}

class _AqsiSyncSheet extends ConsumerStatefulWidget {
  const _AqsiSyncSheet();

  @override
  ConsumerState<_AqsiSyncSheet> createState() => _AqsiSyncSheetState();
}

class _AqsiSyncSheetState extends ConsumerState<_AqsiSyncSheet> {
  final TextEditingController _inviteCtrl = TextEditingController();
  final TextEditingController _manualJsonCtrl = TextEditingController();

  bool _busy = false;
  bool _manualExpanded = false;
  bool _hasStoredSession = false;
  String? _selectedWorkplaceId;
  bool _workplaceInitialized = false;
  String? _inlineError;
  String? _inlineSuccess;

  @override
  void initState() {
    super.initState();
    _inviteCtrl.addListener(_onInviteTextChanged);
    _checkSession();
  }

  void _onInviteTextChanged() {
    if (!mounted) return;
    if (_inlineError != null || _inlineSuccess != null) {
      setState(() {
        _inlineError = null;
        _inlineSuccess = null;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _checkSession() async {
    final hasSession = await ref.read(aqsiSyncServiceProvider).hasSession();
    if (!mounted) return;
    setState(() => _hasStoredSession = hasSession);
  }

  @override
  void dispose() {
    _inviteCtrl.removeListener(_onInviteTextChanged);
    _inviteCtrl.dispose();
    _manualJsonCtrl.dispose();
    super.dispose();
  }

  String _formatLastSync(DateTime? dt, bool isRu) {
    if (dt == null) return isRu ? 'Ещё не синхронизировано' : 'Not synced yet';
    return DateFormat(
      isRu ? 'd MMM, HH:mm' : 'MMM d, HH:mm',
      isRu ? 'ru_RU' : 'en_US',
    ).format(dt);
  }

  String _friendlySyncError(Object error, Strings strings) {
    if (error is AqsiSessionExpiredException ||
        (error is AqsiSyncException &&
            error.code == AqsiSyncErrorCode.sessionExpired)) {
      return strings.aqsiSessionExpiredError;
    }
    if (error is AqsiSyncException) {
      switch (error.code) {
        case AqsiSyncErrorCode.invalidInviteUrl:
          return strings.isRu
              ? 'Введите HTTPS-адрес кабинета или действительное приглашение.'
              : 'Enter an HTTPS portal address or valid invite.';
        case AqsiSyncErrorCode.invalidInviteKey:
          return strings.isRu
              ? 'Ссылка недействительна или уже принята. Если сессия осталась в приложении, нажмите «Продолжить сохранённую сессию». Иначе потребуется новое приглашение или импорт JSON из вашего кабинета.'
              : 'Invite invalid or already accepted. Resume a saved session, or request a new invite / import JSON from your authorized portal.';
        case AqsiSyncErrorCode.invalidJson:
          return strings.isRu
              ? 'Некорректный формат JSON ответа /me'
              : 'Invalid /me JSON payload format';
        case AqsiSyncErrorCode.notConnected:
          return strings.isRu
              ? 'Для этого адреса нет сохранённой сессии. Подключите новое приглашение или импортируйте JSON из вашего кабинета.'
              : 'No saved session found for this origin. Connect with a new invite or import JSON from your authorized portal.';
        case AqsiSyncErrorCode.networkError:
          return strings.isRu
              ? 'Нет соединения с сервером AQSI'
              : 'Could not reach AQSI server';
        case AqsiSyncErrorCode.httpError:
        case AqsiSyncErrorCode.invalidResponse:
          return error.message;
        case AqsiSyncErrorCode.sessionExpired:
          return strings.aqsiSessionExpiredError;
      }
    }
    return strings.isRu
        ? 'Не удалось подключиться к AQSI.'
        : 'Unable to connect to AQSI.';
  }

  Future<void> _pasteInviteUrl(Strings strings) async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Буфер обмена пуст'
            : 'Clipboard is empty';
      });
      return;
    }
    _inviteCtrl.text = text;
    _inviteCtrl.selection = TextSelection.collapsed(offset: text.length);
  }

  Future<void> _pasteManualJson(Strings strings) async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Буфер обмена пуст'
            : 'Clipboard is empty';
      });
      return;
    }
    _manualJsonCtrl.text = text;
    _manualJsonCtrl.selection = TextSelection.collapsed(offset: text.length);
  }

  Future<void> _openPortal(AppState data, Strings strings) async {
    final origin =
        AqsiSyncService.tryParsePortalOrigin(_inviteCtrl.text.trim()) ??
        AqsiSyncService.tryParsePortalOrigin(data.settings.aqsiOriginUrl ?? '');
    if (origin == null) return;
    try {
      if (await launchUrl(
        Uri.parse(origin),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(
      () => _inlineError = strings.isRu
          ? 'Не удалось открыть браузер'
          : 'Could not open browser',
    );
  }

  Future<void> _chooseJsonFile(AppState data, Strings strings) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withReadStream: true,
      );
      if (!mounted || picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      if (file.size > 1024 * 1024 || file.readStream == null) {
        throw const FormatException('Invalid file size');
      }
      final bytes = <int>[];
      await for (final chunk in file.readStream!) {
        if (bytes.length + chunk.length > 1024 * 1024) {
          throw const FormatException('Invalid file size');
        }
        bytes.addAll(chunk);
      }
      if (!mounted) return;
      _manualJsonCtrl.text = utf8.decode(bytes);
      await _importManualJson(data, strings);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _inlineError = strings.isRu
            ? 'Не удалось прочитать JSON (максимум 1 МБ)'
            : 'Could not read JSON (1 MiB maximum)',
      );
    }
  }

  Future<void> _connectAndSync(AppState data, Strings strings) async {
    final raw = _inviteCtrl.text.trim();
    final parsedOrigin = AqsiSyncService.tryParseConnectionOrigin(raw);
    if (parsedOrigin == null) {
      setState(() {
        _inlineError = strings.aqsiInvalidInviteError;
        _inlineSuccess = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });

    try {
      final controller = ref.read(appControllerProvider.notifier);
      final targetWorkplace = _effectiveTargetWorkplace(data);
      final result = await controller.connectAqsiInvite(
        raw,
        workplaceId: targetWorkplace,
      );
      if (!mounted) return;
      await _checkSession();
      if (!mounted) return;
      _inviteCtrl.clear();
      setState(() {
        _busy = false;
        _inlineSuccess = strings.isRu
            ? 'Подключено! Загружено онлайн-смен: ${result.totalOnlineCount}'
            : 'Connected! Synced ${result.totalOnlineCount} online shifts';
      });
    } catch (error) {
      if (!mounted) return;
      await _checkSession();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlySyncError(error, strings);
      });
      if (error is AqsiSyncException &&
          error.code == AqsiSyncErrorCode.invalidInviteKey) {
        final saved = await ref.read(aqsiSyncServiceProvider).loadSession();
        if (!mounted || saved == null || saved.origin != parsedOrigin) return;
        final resume = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              strings.isRu
                  ? 'Продолжить сохранённую сессию?'
                  : 'Resume saved session?',
            ),
            content: Text(
              strings.isRu
                  ? 'Приглашение не принято сервером. В приложении есть сессия с этого же адреса. Продолжить именно её, а не создавать новый аккаунт?'
                  : 'The server rejected the invite. A saved session exists at this origin. Resume that existing account instead?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(strings.isRu ? 'Отмена' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(strings.isRu ? 'Продолжить' : 'Resume'),
              ),
            ],
          ),
        );
        if (resume == true && mounted) {
          _inviteCtrl.clear();
          await _syncNow(data, strings);
        }
      }
    }
  }

  Future<void> _syncNow(AppState data, Strings strings) async {
    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    try {
      final controller = ref.read(appControllerProvider.notifier);
      final result = await controller.syncAqsiOnline();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineSuccess = strings.isRu
            ? 'Обновлено: +${result.addedCount} / изм. ${result.updatedCount}'
            : 'Synced: +${result.addedCount} / updated ${result.updatedCount}';
      });
    } catch (error) {
      if (!mounted) return;
      await _checkSession();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlySyncError(error, strings);
      });
    }
  }

  Future<void> _importManualJson(AppState data, Strings strings) async {
    final raw = _manualJsonCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Вставьте JSON-ответ /me'
            : 'Paste /me JSON payload first';
      });
      return;
    }
    AqsiMePayload preview;
    try {
      preview = AqsiSyncService.parseBrowserImportJson(raw);
    } catch (_) {
      setState(
        () => _inlineError = strings.isRu
            ? 'Некорректный JSON или неполные записи'
            : 'Invalid JSON or incomplete records',
      );
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.isRu ? 'Проверка импорта' : 'Review import'),
        content: SizedBox(
          width: double.maxFinite,
          height: MediaQuery.sizeOf(ctx).height * 0.48,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                strings.isRu
                    ? 'Записей: ${preview.days.length}. Офлайн-смены и отсутствующие в файле даты не удаляются. Проверьте даты, статус и начисления.'
                    : '${preview.days.length} records. Offline shifts and dates absent from the file are preserved. Review dates, statuses and pay.',
              ),
              const SizedBox(height: 8),
              for (final day in preview.days)
                ListTile(
                  dense: true,
                  title: Text(day.dateIso),
                  subtitle: Text(
                    '${day.status}${day.planned ? " · plan" : ""}',
                  ),
                  trailing: Text(
                    day.pay == null ? '—' : day.pay!.toStringAsFixed(2),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.isRu ? 'Импортировать' : 'Import'),
          ),
        ],
      ),
    );
    if (!mounted || approved != true) return;
    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    try {
      final controller = ref.read(appControllerProvider.notifier);
      final targetWorkplace = _effectiveTargetWorkplace(data);
      final result = await controller.connectAqsiInvite(
        raw,
        workplaceId: targetWorkplace,
      );
      if (!mounted) return;
      _manualJsonCtrl.clear();
      setState(() {
        _busy = false;
        _inlineSuccess = strings.isRu
            ? 'Импортировано онлайн-смен: ${result.totalOnlineCount}'
            : 'Imported ${result.totalOnlineCount} online shifts';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlySyncError(error, strings);
      });
    }
  }

  Future<void> _confirmDisconnect(AppState data, Strings strings) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(strings.aqsiDisconnectTitle),
        content: Text(strings.aqsiDisconnectDesc),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'cancel'),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'keep'),
            child: Text(strings.aqsiDisconnectKeepOnline),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, 'remove'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
              foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
            ),
            child: Text(strings.aqsiDisconnectRemoveOnline),
          ),
        ],
      ),
    );
    if (choice == null || choice == 'cancel' || !mounted) return;

    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    final removeOnline = choice == 'remove';
    final saved = await ref
        .read(appControllerProvider.notifier)
        .disconnectAqsi(removeOnlineShifts: removeOnline);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _hasStoredSession = false;
      if (saved) {
        _inlineSuccess = strings.isRu
            ? 'Онлайн-кабинет отключён'
            : 'AQSI disconnected';
      } else {
        _inlineError = strings.saveFailedError;
      }
    });
  }

  Future<void> _pickWorkplace(AppState data, Strings strings) async {
    final visible = data.workplaces.where((w) => !w.archived).toList();
    final items = <CraftOptionItem<String>>[
      CraftOptionItem<String>(
        value: _allWorkplacesSentinel,
        title: strings.isRu ? 'Основной профиль' : 'Main profile',
        subtitle: strings.isRu
            ? 'Общий график без привязки к точке'
            : 'General schedule without workplace',
        icon: Icons.person_outline_rounded,
      ),
      for (final wp in visible)
        CraftOptionItem<String>(
          value: wp.id,
          title: wp.name,
          accentColor: Color(wp.colorValue),
        ),
    ];
    final current = _effectiveTargetWorkplace(data) ?? _allWorkplacesSentinel;
    final chosen = await showCraftSelectorSheet<String>(
      context: context,
      title: strings.aqsiWorkplaceTargetLabel,
      items: items,
      selectedValue: current,
      isRussian: strings.isRu,
    );
    if (chosen == null || !mounted) return;
    final nextId = chosen == _allWorkplacesSentinel ? null : chosen;
    setState(() => _selectedWorkplaceId = nextId);
    if (data.settings.onlineSyncEnabled ||
        data.settings.aqsiOriginUrl != null) {
      await ref.read(appControllerProvider.notifier).setAqsiWorkplaceId(nextId);
    }
  }

  String? _effectiveTargetWorkplace(AppState data) {
    if (!data.settings.featureModules.multiWorkplaceEnabled) return null;
    if (_workplaceInitialized) return _selectedWorkplaceId;
    return data.settings.aqsiWorkplaceId ?? data.settings.activeWorkplaceId;
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(appControllerProvider);
    final data = asyncState.asData?.value;
    if (data == null) {
      return const SizedBox.shrink();
    }

    if (!_workplaceInitialized) {
      _workplaceInitialized = true;
      _selectedWorkplaceId =
          data.settings.aqsiWorkplaceId ?? data.settings.activeWorkplaceId;
    }

    final strings = Strings(data.settings.language);
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final modules = data.settings.featureModules;
    final activeWorkplaceId = modules.multiWorkplaceEnabled
        ? data.settings.activeWorkplaceId
        : null;
    const finance = FinanceService();
    final split = finance.splitByOrigin(data);
    final mask = '•••• ${data.settings.currency.symbol}';
    final hidden = data.settings.privacyHidden;

    final isConnected =
        data.settings.aqsiOriginUrl != null ||
        data.settings.aqsiStaffName != null ||
        _hasStoredSession;
    final inviteText = _inviteCtrl.text.trim();
    final parsedInvite = inviteText.isEmpty
        ? null
        : AqsiSyncService.tryParseConnectionOrigin(inviteText);

    final targetWpId = _effectiveTargetWorkplace(data);
    final targetWpName = targetWpId == null
        ? (strings.isRu ? 'Основной профиль' : 'Main profile')
        : (data.workplaces.where((w) => w.id == targetWpId).firstOrNull?.name ??
              (strings.isRu ? 'Основной профиль' : 'Main profile'));

    final viewInsets = MediaQuery.viewInsetsOf(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.90;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxH),
        decoration: BoxDecoration(
          color: spec.surfaceOverlay,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(spec.outerRadius),
          ),
          border: Border(
            top: BorderSide(
              color: spec.borderWidth > 0
                  ? spec.borderColor
                  : scheme.outlineVariant,
              width: spec.borderWidth > 0 ? spec.borderWidth : 1,
            ),
          ),
          boxShadow: spec.floatingShadows,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              spec.cardPadding,
              12,
              spec.cardPadding,
              spec.cardPadding + 8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(spec.controlRadius),
                      ),
                      child: Icon(
                        isConnected
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_sync_outlined,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.aqsiSyncTitle,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: spec.headingWeight),
                          ),
                          Text(
                            strings.aqsiSyncSubtitle,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: strings.cancel,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                if (_inlineError != null) ...[
                  const SizedBox(height: 12),
                  CraftCard(
                    backgroundColorOverride: scheme.errorContainer,
                    borderColorOverride: scheme.error.withValues(alpha: 0.5),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: scheme.onErrorContainer,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _inlineError!,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: scheme.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_inlineSuccess != null) ...[
                  const SizedBox(height: 12),
                  CraftCard(
                    backgroundColorOverride: scheme.tertiaryContainer,
                    borderColorOverride: scheme.tertiary.withValues(alpha: 0.5),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          color: scheme.onTertiaryContainer,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _inlineSuccess!,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: scheme.onTertiaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // --- Status Card (when connected) ---
                if (isConnected) ...[
                  CraftCard(
                    elevated: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    data.settings.aqsiStaffName?.isNotEmpty ==
                                            true
                                        ? data.settings.aqsiStaffName!
                                        : strings.aqsiConnectedStatus,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  if (data.settings.aqsiStaffRole?.isNotEmpty ==
                                      true) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      data.settings.aqsiStaffRole!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                CraftPill(
                                  label: strings.aqsiConnectedStatus,
                                  icon: Icons.verified_user_outlined,
                                  color: scheme.primaryContainer,
                                  foregroundColor: scheme.onPrimaryContainer,
                                ),
                                if (data.settings.aqsiLastSyncStale)
                                  CraftPill(
                                    label: strings.aqsiStaleBadge,
                                    color: scheme.errorContainer,
                                    foregroundColor: scheme.onErrorContainer,
                                  ),
                                if (data.settings.aqsiDemoMode)
                                  CraftPill(
                                    label: strings.aqsiDemoBadge,
                                    color: scheme.tertiaryContainer,
                                    foregroundColor: scheme.onTertiaryContainer,
                                  ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          strings.aqsiLastSyncLabel(
                            _formatLastSync(
                              data.settings.aqsiLastSyncAt,
                              strings.isRu,
                            ),
                          ),
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (data.settings.aqsiOriginUrl != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            data.settings.aqsiOriginUrl!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(strings.aqsiAutoSyncOnLaunch),
                            value: data.settings.onlineSyncEnabled,
                            onChanged: _busy
                                ? null
                                : (val) => ref
                                      .read(appControllerProvider.notifier)
                                      .toggleOnlineSyncEnabled(val),
                          ),
                        ),
                        const SizedBox(height: 8),
                        CraftButton(
                          label: _hasStoredSession
                              ? (strings.isRu
                                    ? 'Продолжить сохранённую сессию'
                                    : 'Resume saved session')
                              : strings.aqsiSyncNow,
                          icon: Icons.sync_rounded,
                          expand: true,
                          onPressed: (_busy || !_hasStoredSession)
                              ? null
                              : () => _syncNow(data, strings),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // --- Offline / Online Separation Control ---
                CraftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        strings.dataSeparationTitle,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<DataVisibilityMode>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: DataVisibilityMode.combined,
                            label: Text(
                              strings.dataVisibilityAllShort,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ButtonSegment(
                            value: DataVisibilityMode.offlineOnly,
                            label: Text(
                              strings.dataOriginOffline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ButtonSegment(
                            value: DataVisibilityMode.onlineOnly,
                            label: Text(
                              strings.dataOriginOnline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        selected: {data.settings.dataVisibilityMode},
                        onSelectionChanged: (sel) {
                          ref
                              .read(appControllerProvider.notifier)
                              .setDataVisibilityMode(sel.first);
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.isRu
                            ? 'Счётчики по всем рабочим местам'
                            : 'Counts across all workplaces',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (activeWorkplaceId != null ||
                          data.settings.dataVisibilityMode !=
                              DataVisibilityMode.combined)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            icon: const Icon(Icons.filter_alt_off_outlined),
                            label: Text(
                              strings.isRu
                                  ? 'Показать все смены'
                                  : 'Show all shifts',
                            ),
                            onPressed: _busy
                                ? null
                                : () => ref
                                      .read(appControllerProvider.notifier)
                                      .showAllShiftData(),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            Icons.smartphone_outlined,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              strings.offlineSummaryLine(
                                split.offlineCount,
                                hidden ? mask : money(data, split.offlineMinor),
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.cloud_done_outlined,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              strings.onlineSummaryLine(
                                split.onlineCount,
                                hidden ? mask : money(data, split.onlineMinor),
                              ),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // --- Invite URL Connection ---
                CraftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isConnected
                            ? (strings.isRu
                                  ? 'Переподключить по новой ссылке'
                                  : 'Reconnect with a new invite link')
                            : strings.aqsiInviteUrlLabel,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _inviteCtrl,
                        enabled: !_busy,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: strings.isRu
                              ? 'Адрес сервиса или приглашение'
                              : 'Portal address or invitation',
                          hintText: 'https://example.com/',
                          prefixIcon: const Icon(Icons.link_rounded),
                          suffixIcon: IconButton(
                            tooltip: strings.aqsiPasteFromClipboard,
                            icon: const Icon(Icons.content_paste_rounded),
                            onPressed: _busy
                                ? null
                                : () => _pasteInviteUrl(strings),
                          ),
                          errorText:
                              inviteText.isNotEmpty && parsedInvite == null
                              ? strings.aqsiInvalidInviteError
                              : null,
                        ),
                      ),
                      if (modules.multiWorkplaceEnabled &&
                          data.workplaces
                              .where((w) => !w.archived)
                              .isNotEmpty) ...[
                        const SizedBox(height: 10),
                        CraftCard(
                          onTap: _busy
                              ? null
                              : () => _pickWorkplace(data, strings),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.storefront_outlined,
                                size: 18,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      strings.aqsiWorkplaceTargetLabel,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelSmall,
                                    ),
                                    Text(
                                      targetWpName,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      CraftButton(
                        label: strings.aqsiConnectAndSync,
                        icon: Icons.cloud_download_outlined,
                        expand: true,
                        onPressed: (_busy || inviteText.isEmpty)
                            ? null
                            : () => _connectAndSync(data, strings),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // External browser uses the user's normal browser session, not copied credentials.
                if (AqsiSyncService.tryParsePortalOrigin(inviteText) != null ||
                    AqsiSyncService.tryParsePortalOrigin(
                          data.settings.aqsiOriginUrl ?? '',
                        ) !=
                        null) ...[
                  CraftButton(
                    label: strings.isRu
                        ? 'Открыть кабинет в браузере'
                        : 'Open portal in browser',
                    icon: Icons.open_in_browser_rounded,
                    secondary: true,
                    expand: true,
                    onPressed: _busy ? null : () => _openPortal(data, strings),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.isRu
                        ? 'Вход в браузере не переносится в приложение. Импортируйте JSON из своего кабинета.'
                        : 'Browser sign-in stays in the browser. Import JSON exported from your own account.',
                  ),
                  const SizedBox(height: 12),
                ],
                CraftButton(
                  label: strings.isRu
                      ? 'Импорт JSON из файла'
                      : 'Import JSON file',
                  icon: Icons.file_open_rounded,
                  expand: true,
                  secondary: true,
                  onPressed: _busy
                      ? null
                      : () => _chooseJsonFile(data, strings),
                ),
                const SizedBox(height: 12),

                // --- Manual Offline JSON Import ---
                CraftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: () =>
                            setState(() => _manualExpanded = !_manualExpanded),
                        borderRadius: BorderRadius.circular(spec.controlRadius),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Icon(
                                Icons.data_object_rounded,
                                size: 20,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  strings.aqsiManualJsonTitle,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                              Icon(
                                _manualExpanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_manualExpanded) ...[
                        const SizedBox(height: 6),
                        TextField(
                          controller: _manualJsonCtrl,
                          enabled: !_busy,
                          maxLines: 4,
                          minLines: 3,
                          decoration: InputDecoration(
                            hintText: strings.aqsiManualJsonHint,
                            suffixIcon: IconButton(
                              tooltip: strings.aqsiPasteFromClipboard,
                              icon: const Icon(Icons.content_paste_rounded),
                              onPressed: _busy
                                  ? null
                                  : () => _pasteManualJson(strings),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        CraftButton(
                          label: strings.aqsiManualImportAction,
                          icon: Icons.upload_file_rounded,
                          secondary: true,
                          expand: true,
                          onPressed: _busy
                              ? null
                              : () => _importManualJson(data, strings),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                CraftCard(
                  onTap: _busy
                      ? null
                      : () => showLearnedShiftSheet(context, ref),
                  child: Row(
                    children: [
                      Icon(Icons.schema_outlined, color: scheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.learnedSyncTitle,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              strings.learnedSyncSubtitle,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
                if (isConnected || split.onlineCount > 0) ...[
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _confirmDisconnect(data, strings),
                    icon: Icon(Icons.link_off_rounded, color: scheme.error),
                    label: Text(
                      strings.aqsiDisconnect,
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
