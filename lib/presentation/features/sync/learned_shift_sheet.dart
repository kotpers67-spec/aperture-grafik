import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../application/app_controller.dart';
import '../../../core/formatting/currency_formatter.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/sync/aqsi_sync_service.dart';
import '../../../core/sync/learned_shift_import.dart';
import '../../../core/theme/style_spec.dart';
import '../../../domain/models.dart';
import '../../../shared/widgets/craft_selectors.dart';
import '../../../shared/widgets/craft_surface.dart';

const String _learnedMainWorkplaceSentinel = '__learned_main_workplace__';

Future<void> showLearnedShiftSheet(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const LearnedShiftSheet(),
  );
}

class LearnedShiftSheet extends ConsumerStatefulWidget {
  const LearnedShiftSheet({super.key});

  @override
  ConsumerState<LearnedShiftSheet> createState() => _LearnedShiftSheetState();
}

class _LearnedShiftSheetState extends ConsumerState<LearnedShiftSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _sampleCtrl = TextEditingController();
  final TextEditingController _rowsPathCtrl = TextEditingController();
  final TextEditingController _dateFieldCtrl = TextEditingController();
  final TextEditingController _statusFieldCtrl = TextEditingController();
  final TextEditingController _payFieldCtrl = TextEditingController();
  final TextEditingController _colleaguesFieldCtrl = TextEditingController();

  List<LearnedShiftTemplate> _templates = const [];
  List<String> _candidatePaths = const [];
  bool _loadingTemplates = true;
  bool _busy = false;
  bool _payInMinor = false;
  String? _editingTemplateId;
  bool _editingAutoSync = false;
  String? _selectedWorkplaceId;
  bool _workplaceInitialized = false;
  String? _inlineError;
  String? _inlineSuccess;
  AqsiMePayload? _previewPayload;

  @override
  void initState() {
    super.initState();
    _loadTemplates();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _endpointCtrl.dispose();
    _sampleCtrl.dispose();
    _rowsPathCtrl.dispose();
    _dateFieldCtrl.dispose();
    _statusFieldCtrl.dispose();
    _payFieldCtrl.dispose();
    _colleaguesFieldCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTemplates() async {
    try {
      final items = await ref.read(learnedTemplateStoreProvider).load();
      if (!mounted) return;
      setState(() {
        _templates = items;
        _loadingTemplates = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingTemplates = false;
        _inlineError = error.toString();
      });
    }
  }

  String _friendlyError(Object error, Strings strings) {
    final ru = strings.isRu;
    if (error is LearnedImportException) {
      return switch (error.code) {
        LearnedImportErrorCode.invalidEndpoint =>
          ru
              ? 'Укажите только HTTPS-адрес JSON без ?query, #fragment и логинов.'
              : 'Enter an HTTPS JSON endpoint without query, fragment, or credentials.',
        LearnedImportErrorCode.redirectBlocked =>
          ru
              ? 'Переадресации отключены ради безопасности (HTTP ${error.statusCode ?? "3xx"}).'
              : 'Redirects are blocked for security (HTTP ${error.statusCode ?? "3xx"}).',
        LearnedImportErrorCode.authRequired =>
          ru
              ? 'Сервис требует авторизацию (${error.statusCode}). HTML/закрытые кабинеты без открытого JSON API не поддерживаются — вставьте разрешённый JSON-экспорт вручную.'
              : 'Endpoint requires authorization (${error.statusCode}). Closed portals without JSON API are not supported — paste exported JSON manually.',
        LearnedImportErrorCode.httpError =>
          ru
              ? 'Сервер отклонил запрос (HTTP ${error.statusCode ?? "?"}).'
              : 'JSON endpoint refused the request (HTTP ${error.statusCode ?? "?"}).',
        LearnedImportErrorCode.invalidContentType =>
          ru
              ? 'Ответ сервера не является JSON (HTML-страницы не поддерживаются).'
              : 'Server response is not JSON (HTML pages are not supported).',
        LearnedImportErrorCode.payloadTooLarge =>
          ru
              ? 'JSON превышает ограничение 1 МиБ.'
              : 'JSON exceeds the 1 MiB size limit.',
        LearnedImportErrorCode.invalidJson =>
          ru ? 'Некорректный JSON-синтаксис.' : 'Invalid JSON syntax.',
        LearnedImportErrorCode.noRowsFound =>
          ru
              ? 'Не найден список смен (1–2000 записей) по указанному пути.'
              : 'No shift record array (1–2000 items) found at the specified path.',
        LearnedImportErrorCode.missingDateField =>
          ru ? 'Укажите имя поля даты.' : 'Specify the date field mapping.',
        LearnedImportErrorCode.invalidDateFormat =>
          ru
              ? 'Ожидается дата в формате YYYY-MM-DD или ДД.ММ.ГГГГ.'
              : 'Expected date strings in YYYY-MM-DD or DD.MM.YYYY format.',
        LearnedImportErrorCode.duplicateDay =>
          ru
              ? 'На одну дату найдено больше одной записи — объединение отменено для защиты от дублей.'
              : 'Multiple rows found for the same day — import aborted to prevent duplicates.',
        LearnedImportErrorCode.unknownStatus =>
          ru
              ? 'Неизвестный статус смены (допустимы work/call/off/leave/sick/missing или русские эквиваленты).'
              : 'Unknown shift status (use work/call/off/leave/sick/missing or equivalents).',
        LearnedImportErrorCode.invalidPay =>
          ru ? 'Некорректное числовое значение суммы.' : 'Invalid numeric pay value.',
        LearnedImportErrorCode.invalidColleagues =>
          ru
              ? 'Поле коллег должно быть списком или строкой через запятую.'
              : 'Colleagues field must be an array or comma-separated names.',
        LearnedImportErrorCode.duplicateTemplate =>
          ru
              ? 'Шаблон с таким именем или адресом уже существует для этого места работы.'
              : 'A template with this name or endpoint already exists for this workplace.',
        LearnedImportErrorCode.templateLimit =>
          ru
              ? 'Достигнут предел сохранённых шаблонов (20).'
              : 'Saved template limit reached (20).',
        LearnedImportErrorCode.invalidTemplate =>
          ru
              ? 'Проверьте название сервиса и пути полей.'
              : 'Check service name and mapped field paths.',
        LearnedImportErrorCode.networkTimeout =>
          ru
              ? 'Таймаут сети (более 5 с). Офлайн-данные не затронуты.'
              : 'Network timeout (over 5s). Offline data remains intact.',
        LearnedImportErrorCode.networkError =>
          ru
              ? 'Не удалось загрузить JSON по сети. Проверьте адрес и сертификат.'
              : 'Failed to reach JSON endpoint. Check URL and TLS certificate.',
      };
    }
    return ru
        ? 'Не удалось обработать данные шаблона.'
        : 'Could not process learned template.';
  }

  String? _effectiveWorkplace(AppState data) {
    if (!data.settings.featureModules.multiWorkplaceEnabled) return null;
    if (_workplaceInitialized) return _selectedWorkplaceId;
    return data.settings.activeWorkplaceId;
  }

  LearnedShiftTemplate _draftTemplate(AppState data) {
    return LearnedShiftTemplate(
      id: _editingTemplateId ?? const Uuid().v4(),
      name: _nameCtrl.text.trim(),
      endpoint: _endpointCtrl.text.trim(),
      rowsPath: _rowsPathCtrl.text.trim(),
      dateField: _dateFieldCtrl.text.trim(),
      statusField: _statusFieldCtrl.text.trim(),
      payField: _payFieldCtrl.text.trim(),
      colleaguesField: _colleaguesFieldCtrl.text.trim(),
      payInMinor: _payInMinor,
      workplaceId: _effectiveWorkplace(data),
      autoSync: _editingTemplateId != null ? _editingAutoSync : false,
    );
  }

  void _resetForm(AppState data) {
    setState(() {
      _editingTemplateId = null;
      _editingAutoSync = false;
      _nameCtrl.clear();
      _endpointCtrl.clear();
      _sampleCtrl.clear();
      _rowsPathCtrl.clear();
      _dateFieldCtrl.clear();
      _statusFieldCtrl.clear();
      _payFieldCtrl.clear();
      _colleaguesFieldCtrl.clear();
      _payInMinor = false;
      _candidatePaths = const [];
      _previewPayload = null;
      _selectedWorkplaceId = data.settings.featureModules.multiWorkplaceEnabled
          ? data.settings.activeWorkplaceId
          : null;
      _inlineError = null;
      _inlineSuccess = null;
    });
  }

  void _loadIntoEditor(LearnedShiftTemplate template) {
    setState(() {
      _editingTemplateId = template.id;
      _editingAutoSync = template.autoSync;
      _nameCtrl.text = template.name;
      _endpointCtrl.text = template.endpoint;
      _rowsPathCtrl.text = template.rowsPath;
      _dateFieldCtrl.text = template.dateField;
      _statusFieldCtrl.text = template.statusField;
      _payFieldCtrl.text = template.payField;
      _colleaguesFieldCtrl.text = template.colleaguesField;
      _payInMinor = template.payInMinor;
      _selectedWorkplaceId = template.workplaceId;
      _previewPayload = null;
      _inlineError = null;
      _inlineSuccess = null;
    });
  }

  Future<void> _pasteTo(
    TextEditingController ctrl,
    Strings strings,
  ) async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = clip?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Буфер обмена пуст'
            : 'Clipboard is empty';
        _inlineSuccess = null;
      });
      return;
    }
    ctrl.text = text;
    ctrl.selection = TextSelection.collapsed(offset: text.length);
  }

  Future<void> _fetchSampleFromEndpoint(AppState data, Strings strings) async {
    final endpoint = _endpointCtrl.text.trim();
    if (endpoint.isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Введите HTTPS JSON endpoint'
            : 'Enter an HTTPS JSON endpoint';
        _inlineSuccess = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
      _previewPayload = null;
    });
    try {
      LearnedShiftImporter.endpointUri(endpoint);
      final fetcher = ref.read(learnedJsonFetcherProvider);
      final raw = await fetcher(endpoint);
      if (!mounted) return;
      _sampleCtrl.text = raw;
      _analyzeSample(data, strings, silentBusyReset: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlyError(error, strings);
      });
    }
  }

  void _analyzeSample(
    AppState data,
    Strings strings, {
    bool silentBusyReset = false,
  }) {
    final raw = _sampleCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        if (silentBusyReset) _busy = false;
        _inlineError = strings.isRu
            ? 'Вставьте JSON-образец или загрузите его по HTTPS'
            : 'Paste a JSON sample or fetch it from HTTPS';
        _inlineSuccess = null;
      });
      return;
    }
    try {
      final inspection = LearnedShiftImporter.inspectSample(
        raw,
        name: _nameCtrl.text.trim().isEmpty
            ? (strings.isRu ? 'Мой сервис' : 'My service')
            : _nameCtrl.text.trim(),
        endpoint: _endpointCtrl.text.trim(),
        templateId: _editingTemplateId,
        workplaceId: _effectiveWorkplace(data),
        payInMinor: _payInMinor,
      );
      final t = inspection.template;
      AqsiMePayload? preview;
      if (t.dateField.isNotEmpty) {
        try {
          preview = LearnedShiftImporter.preview(raw, t);
        } catch (_) {}
      }
      setState(() {
        if (silentBusyReset) _busy = false;
        if (_nameCtrl.text.trim().isEmpty) _nameCtrl.text = t.name;
        _rowsPathCtrl.text = t.rowsPath;
        _dateFieldCtrl.text = t.dateField;
        _statusFieldCtrl.text = t.statusField;
        _payFieldCtrl.text = t.payField;
        _colleaguesFieldCtrl.text = t.colleaguesField;
        _candidatePaths = inspection.candidatePaths;
        _previewPayload = preview;
        _inlineError = null;
        _inlineSuccess = strings.isRu
            ? 'Найдено записей: ${inspection.rowCount}. Проверьте поля ниже.'
            : 'Found ${inspection.rowCount} records. Verify mapped fields below.';
      });
    } catch (error) {
      setState(() {
        if (silentBusyReset) _busy = false;
        _inlineError = _friendlyError(error, strings);
        _inlineSuccess = null;
      });
    }
  }

  void _checkPreview(AppState data, Strings strings) {
    final raw = _sampleCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Для предпросмотра нужен JSON-образец в памяти'
            : 'Paste or fetch a JSON sample for preview';
        _inlineSuccess = null;
      });
      return;
    }
    try {
      final draft = _draftTemplate(data);
      final parsed = LearnedShiftImporter.preview(raw, draft);
      setState(() {
        _previewPayload = parsed;
        _inlineError = null;
        _inlineSuccess = strings.isRu
            ? 'Предпросмотр готов: смен ${parsed.days.length}'
            : 'Preview valid: ${parsed.days.length} shifts';
      });
    } catch (error) {
      setState(() {
        _previewPayload = null;
        _inlineError = _friendlyError(error, strings);
        _inlineSuccess = null;
      });
    }
  }

  Future<void> _saveTemplate(
    AppState data,
    Strings strings, {
    required bool andImport,
  }) async {
    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    try {
      final draft = _draftTemplate(data);
      draft.validate();
      final sampleRaw = _sampleCtrl.text.trim();
      String? rawForImport = sampleRaw.isEmpty ? null : sampleRaw;
      if (andImport && rawForImport == null) {
        if (draft.endpoint.isEmpty) {
          throw const LearnedImportException(
            LearnedImportErrorCode.noRowsFound,
            'Sample JSON or endpoint is required',
          );
        }
        rawForImport = await ref.read(learnedJsonFetcherProvider)(
          draft.endpoint,
        );
      }
      if (andImport && rawForImport != null) {
        final verified = LearnedShiftImporter.preview(rawForImport, draft);
        if (!mounted) return;
        setState(() => _previewPayload = verified);
      }

      await ref.read(learnedTemplateStoreProvider).save(draft);
      AqsiSyncResult? syncRes;
      if (andImport && rawForImport != null) {
        syncRes = await ref
            .read(appControllerProvider.notifier)
            .syncLearnedTemplate(draft, manualRawJson: rawForImport);
      }
      await _loadTemplates();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _editingTemplateId = draft.id;
        _editingAutoSync = draft.autoSync;
        if (andImport) {
          // Do not retain raw sample text in memory after successful import.
          _sampleCtrl.clear();
          _previewPayload = null;
        }
        _inlineSuccess = andImport && syncRes != null
            ? (strings.isRu
                  ? 'Шаблон сохранён. Импортировано: +${syncRes.addedCount} / обн. ${syncRes.updatedCount}'
                  : 'Template saved. Synced: +${syncRes.addedCount} / updated ${syncRes.updatedCount}')
            : (strings.isRu
                  ? 'Шаблон сохранён локально (без образца и токенов)'
                  : 'Template saved locally (without sample or tokens)');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlyError(error, strings);
      });
    }
  }

  Future<void> _toggleAutoSync(
    LearnedShiftTemplate template,
    bool nextValue,
    Strings strings,
  ) async {
    if (template.endpoint.trim().isEmpty) {
      setState(() {
        _inlineError = strings.isRu
            ? 'Для автообновления укажите HTTPS JSON endpoint в шаблоне'
            : 'Auto-sync requires an HTTPS JSON endpoint in the template';
        _inlineSuccess = null;
      });
      return;
    }
    if (nextValue) {
      final allowed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(strings.learnedAutoSyncConsentTitle),
          content: Text(strings.learnedAutoSyncConsentDesc),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(strings.learnedAutoSyncConfirm),
            ),
          ],
        ),
      );
      if (allowed != true || !mounted) return;
    } else {
      ref.read(appControllerProvider.notifier).bumpLearnedEpoch(template.id);
    }

    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    try {
      await ref
          .read(learnedTemplateStoreProvider)
          .setAutoSync(template.id, nextValue);
      await _loadTemplates();
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (_editingTemplateId == template.id) _editingAutoSync = nextValue;
        _inlineSuccess = nextValue
            ? (strings.isRu
                  ? 'Автообновление включено для «${template.name}»'
                  : 'Auto-sync enabled for "${template.name}"')
            : (strings.isRu
                  ? 'Автообновление выключено для «${template.name}»'
                  : 'Auto-sync disabled for "${template.name}"');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlyError(error, strings);
      });
    }
  }

  Future<void> _syncSavedTemplate(
    LearnedShiftTemplate template,
    Strings strings,
  ) async {
    String? manualJson;
    if (template.endpoint.trim().isEmpty) {
      final pasteCtrl = TextEditingController();
      manualJson = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(template.name),
          content: TextField(
            controller: pasteCtrl,
            minLines: 3,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: strings.learnedSampleJsonLabel,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, pasteCtrl.text.trim()),
              child: Text(strings.aqsiManualImportAction),
            ),
          ],
        ),
      );
      pasteCtrl.dispose();
      if (manualJson == null || manualJson.isEmpty || !mounted) return;
    }

    setState(() {
      _busy = true;
      _inlineError = null;
      _inlineSuccess = null;
    });
    try {
      final res = await ref
          .read(appControllerProvider.notifier)
          .syncLearnedTemplate(template, manualRawJson: manualJson);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineSuccess = strings.isRu
            ? '«${template.name}»: +${res.addedCount} / обн. ${res.updatedCount}'
            : '"${template.name}": +${res.addedCount} / updated ${res.updatedCount}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _inlineError = _friendlyError(error, strings);
      });
    }
  }

  Future<void> _deleteSavedTemplate(
    LearnedShiftTemplate template,
    AppState data,
    Strings strings,
  ) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.learnedDeleteTitle),
        content: Text(strings.learnedDeleteDesc),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: Text(strings.learnedDeleteKeepShifts),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'purge'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: Text(strings.learnedDeleteWithShifts),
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
    final ok = await ref
        .read(appControllerProvider.notifier)
        .deleteLearnedTemplate(template.id, removeShifts: choice == 'purge');
    await _loadTemplates();
    if (!mounted) return;
    if (_editingTemplateId == template.id) {
      _resetForm(data);
    }
    setState(() {
      _busy = false;
      if (ok) {
        _inlineSuccess = strings.isRu
            ? 'Шаблон «${template.name}» удалён'
            : 'Template "${template.name}" deleted';
      } else {
        _inlineError = strings.saveFailedError;
      }
    });
  }

  Future<void> _pickWorkplace(AppState data, Strings strings) async {
    final visible = data.workplaces.where((w) => !w.archived).toList();
    final items = <CraftOptionItem<String>>[
      CraftOptionItem<String>(
        value: _learnedMainWorkplaceSentinel,
        title: strings.isRu ? 'Основной профиль' : 'Main profile',
        subtitle: strings.isRu
            ? 'Без привязки к отдельной точке'
            : 'General profile schedule',
        icon: Icons.person_outline_rounded,
      ),
      for (final wp in visible)
        CraftOptionItem<String>(
          value: wp.id,
          title: wp.name,
          accentColor: Color(wp.colorValue),
        ),
    ];
    final current = _effectiveWorkplace(data) ?? _learnedMainWorkplaceSentinel;
    final chosen = await showCraftSelectorSheet<String>(
      context: context,
      title: strings.aqsiWorkplaceTargetLabel,
      items: items,
      selectedValue: current,
      isRussian: strings.isRu,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _selectedWorkplaceId = chosen == _learnedMainWorkplaceSentinel
          ? null
          : chosen;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appControllerProvider).asData?.value;
    if (data == null) return const SizedBox.shrink();

    if (!_workplaceInitialized) {
      _workplaceInitialized = true;
      _selectedWorkplaceId = data.settings.featureModules.multiWorkplaceEnabled
          ? data.settings.activeWorkplaceId
          : null;
    }

    final strings = Strings(data.settings.language);
    final spec = StyleSpec.of(context);
    final scheme = Theme.of(context).colorScheme;
    final modules = data.settings.featureModules;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.92;
    final wpId = _effectiveWorkplace(data);
    String workplaceTitle(String? id) {
      if (id == null) {
        return strings.isRu ? 'Основной профиль' : 'Main profile';
      }
      return data.workplaces.where((w) => w.id == id).firstOrNull?.name ??
          (strings.isRu ? 'Основной профиль' : 'Main profile');
    }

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
                        Icons.schema_outlined,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.learnedSyncTitle,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: spec.headingWeight),
                          ),
                          Text(
                            strings.learnedSyncSubtitle,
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
                const SizedBox(height: 12),
                CraftCard(
                  backgroundColorOverride: scheme.surfaceContainerHighest
                      .withValues(alpha: 0.65),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          strings.learnedBannerNote,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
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

                // --- Saved Templates Section ---
                Text(
                  strings.learnedSavedTemplatesTitle,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                if (_loadingTemplates)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_templates.isEmpty)
                  CraftCard(
                    child: Text(
                      strings.learnedNoTemplatesHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final tpl in _templates) ...[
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
                                      tpl.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      tpl.endpoint.isEmpty
                                          ? (strings.isRu
                                                ? 'Только ручной JSON'
                                                : 'Manual JSON only')
                                          : tpl.endpoint,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              CraftPill(
                                label: workplaceTitle(tpl.workplaceId),
                                color: scheme.secondaryContainer,
                                foregroundColor: scheme.onSecondaryContainer,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Material(
                            type: MaterialType.transparency,
                            child: SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(strings.aqsiAutoSyncOnLaunch),
                              subtitle: tpl.endpoint.isEmpty
                                  ? Text(
                                      strings.isRu
                                          ? 'Нужен HTTPS endpoint'
                                          : 'Requires HTTPS endpoint',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelSmall,
                                    )
                                  : null,
                              value: tpl.autoSync,
                              onChanged: _busy
                                  ? null
                                  : (val) =>
                                        _toggleAutoSync(tpl, val, strings),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _syncSavedTemplate(tpl, strings),
                                icon: const Icon(Icons.sync_rounded, size: 18),
                                label: Text(
                                  tpl.endpoint.isEmpty
                                      ? strings.aqsiManualImportAction
                                      : strings.aqsiSyncNow,
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _loadIntoEditor(tpl),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: Text(
                                  strings.isRu ? 'Изменить' : 'Edit',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _deleteSavedTemplate(
                                        tpl,
                                        data,
                                        strings,
                                      ),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: scheme.error,
                                ),
                                label: Text(
                                  strings.isRu ? 'Удалить' : 'Delete',
                                  style: TextStyle(color: scheme.error),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                const SizedBox(height: 10),

                // --- Template Editor / Learner Card ---
                CraftCard(
                  elevated: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.learnedTemplateEditorTitle,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (_editingTemplateId != null)
                            TextButton(
                              onPressed: _busy ? null : () => _resetForm(data),
                              child: Text(
                                strings.isRu ? 'Новый шаблон' : 'New template',
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nameCtrl,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: strings.learnedServiceNameLabel,
                          hintText: strings.isRu
                              ? 'Например, Ведомость смен'
                              : 'e.g. Courier shifts',
                          prefixIcon: const Icon(Icons.badge_outlined),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _endpointCtrl,
                        enabled: !_busy,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: strings.learnedEndpointLabel,
                          hintText: 'https://api.example.com/shifts.json',
                          prefixIcon: const Icon(Icons.link_rounded),
                          suffixIcon: IconButton(
                            tooltip: strings.aqsiPasteFromClipboard,
                            icon: const Icon(Icons.content_paste_rounded),
                            onPressed: _busy
                                ? null
                                : () => _pasteTo(_endpointCtrl, strings),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      CraftButton(
                        label: strings.learnedFetchSampleBtn,
                        icon: Icons.cloud_download_outlined,
                        secondary: true,
                        expand: true,
                        onPressed: _busy
                            ? null
                            : () => _fetchSampleFromEndpoint(data, strings),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _sampleCtrl,
                        enabled: !_busy,
                        minLines: 3,
                        maxLines: 5,
                        decoration: InputDecoration(
                          labelText: strings.learnedSampleJsonLabel,
                          hintText: '{"days":[{"date":"2026-12-20","status":"work","pay":4500}]}',
                          suffixIcon: IconButton(
                            tooltip: strings.aqsiPasteFromClipboard,
                            icon: const Icon(Icons.content_paste_rounded),
                            onPressed: _busy
                                ? null
                                : () => _pasteTo(_sampleCtrl, strings),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      CraftButton(
                        label: strings.learnedAnalyzeSampleBtn,
                        icon: Icons.auto_fix_high_outlined,
                        secondary: true,
                        expand: true,
                        onPressed: _busy
                            ? null
                            : () => _analyzeSample(data, strings),
                      ),
                      if (_candidatePaths.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          strings.isRu
                              ? 'Найденные поля: ${_candidatePaths.take(10).join(', ')}'
                              : 'Detected keys: ${_candidatePaths.take(10).join(', ')}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _rowsPathCtrl,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: strings.learnedRowsPathLabel,
                          hintText: 'data.days',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _dateFieldCtrl,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: strings.learnedDateFieldLabel,
                          hintText: 'date',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _statusFieldCtrl,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: strings.learnedStatusFieldLabel,
                          hintText: 'status',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _payFieldCtrl,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: strings.learnedPayFieldLabel,
                          hintText: 'pay',
                        ),
                      ),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(strings.learnedPayInMinorLabel),
                          value: _payInMinor,
                          onChanged: _busy
                              ? null
                              : (val) => setState(() => _payInMinor = val),
                        ),
                      ),
                      TextField(
                        controller: _colleaguesFieldCtrl,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: strings.learnedColleaguesFieldLabel,
                          hintText: 'onDuty',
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
                                      workplaceTitle(wpId),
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
                        label: strings.learnedPreviewBtn,
                        icon: Icons.preview_outlined,
                        secondary: true,
                        expand: true,
                        onPressed: _busy
                            ? null
                            : () => _checkPreview(data, strings),
                      ),
                      if (_previewPayload != null) ...[
                        const SizedBox(height: 10),
                        CraftCard(
                          backgroundColorOverride: scheme.surfaceContainerLow,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.isRu
                                    ? 'Предпросмотр (${_previewPayload!.days.length} см.):'
                                    : 'Preview (${_previewPayload!.days.length} shifts):',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 6),
                              for (final d in _previewPayload!.days.take(3))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    [
                                      d.dateIso,
                                      d.status,
                                      if (d.pay != null)
                                        formatMoneyMinor(
                                          (d.pay! * 100).round(),
                                          currency: data.settings.currency,
                                          isRussian: strings.isRu,
                                        ),
                                      if (d.onDuty.isNotEmpty)
                                        d.onDuty.join(', '),
                                    ].join(' · '),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      CraftButton(
                        label: strings.learnedSaveTemplateBtn,
                        icon: Icons.bookmark_add_outlined,
                        secondary: true,
                        expand: true,
                        onPressed: _busy
                            ? null
                            : () => _saveTemplate(
                                  data,
                                  strings,
                                  andImport: false,
                                ),
                      ),
                      const SizedBox(height: 8),
                      CraftButton(
                        label: strings.learnedSaveAndImportBtn,
                        icon: Icons.download_done_rounded,
                        expand: true,
                        onPressed: _busy
                            ? null
                            : () => _saveTemplate(
                                  data,
                                  strings,
                                  andImport: true,
                                ),
                      ),
                    ],
                  ),
                ),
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
