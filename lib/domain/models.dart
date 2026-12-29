import 'dart:convert';

enum AppLanguage { russian, english }

enum Currency {
  rub('₽', 'RUB', 'Российский рубль', 'Russian Ruble'),
  kzt('₸', 'KZT', 'Казахстанский тенге', 'Kazakhstani Tenge'),
  byn('Br', 'BYN', 'Белорусский рубль', 'Belarusian Ruble'),
  uah('₴', 'UAH', 'Украинская гривна', 'Ukrainian Hryvnia'),
  usd('\$', 'USD', 'Доллар США', 'US Dollar'),
  eur('€', 'EUR', 'Евро', 'Euro');

  const Currency(this.symbol, this.code, this.labelRu, this.labelEn);

  final String symbol;
  final String code;
  final String labelRu;
  final String labelEn;
}

enum WidgetPrivacyMode { respectPrivacy, alwaysShow, scheduleOnly }

enum ExpenseCategory { transport, food, uniform, commission, other }

enum AppThemeMode {
  standard,
  laboratory,
  aperture,
  chamber,
  ocean,
  forest,
  sakura,
  sunset,
  slate,
}

/// Full material design language overrides (layered on top of AppThemeMode).
enum AppDesignStyle {
  swiss,
  liquidGlass,
  skeuomorphism,
  neumorphism,
  neobrutalism,
  claymorphism,
}

AppDesignStyle parseAppDesignStyle(String? raw) {
  switch (raw) {
    case 'swiss':
    case 'none':
    case 'minimal':
    case 'editorial':
      return AppDesignStyle.swiss;
    case 'liquidGlass':
    case 'glass':
    case 'aurora':
      return AppDesignStyle.liquidGlass;
    case 'skeuomorphism':
      return AppDesignStyle.skeuomorphism;
    case 'neumorphism':
    case 'neomorphic':
      return AppDesignStyle.neumorphism;
    case 'neobrutalism':
    case 'neon':
      return AppDesignStyle.neobrutalism;
    case 'claymorphism':
      return AppDesignStyle.claymorphism;
    default:
      return AppDesignStyle.swiss;
  }
}

enum ScheduleType {
  threeThree,
  twoTwo,
  fiveTwo,
  weekdays,
  oneTwo,
  oneThree,
  twoTwoThree,
  fourTwo,
  customCycle,
  manual,
}

enum ShiftKind {
  scheduled,
  extra,
  sickLeave,
  vacation,
  dayOff,
  swap,
  missed;

  bool get isWorking => this == ShiftKind.scheduled || this == ShiftKind.extra;
}

enum TaxMode { none, ndfl13, selfEmployed4, selfEmployed6, custom }

enum PayoutKind { advance, salary }

enum PayoutCycle { twiceMonthly, daily, weekly, biweekly, monthly }

enum AdvanceCalculationMode { percent, shiftsWorked, fixedAmount, hourly }

enum SalaryCalculationMode { daily, hourly, combined, customFormula }

enum LauncherIconStyle {
  swiss,
  swissPaper,
  liquidGlass,
  braun,
  neobrutal,
  clay,
}

enum WidgetStyleSync {
  followApp,
  swiss,
  liquidGlass,
  skeuomorphism,
  neumorphism,
  neobrutalism,
  claymorphism,
}

enum RecurringExpenseFrequency { perShift, monthly }

enum DataOrigin { offline, online }

enum DataVisibilityMode { combined, offlineOnly, onlineOnly }

double _clampFinite(double value, double min, double max, [double? fallback]) {
  if (!value.isFinite) return fallback ?? min;
  return value.clamp(min, max).toDouble();
}

double _nonNegativeFinite(double value, [double fallback = 0.0]) {
  if (!value.isFinite) return fallback;
  return value < 0 ? 0.0 : value;
}

DateTime _parseDateTimeSafe(Object? raw, [DateTime? fallback]) {
  if (raw is String && raw.isNotEmpty) {
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed;
  }
  return fallback ?? DateTime.now();
}

int _intFromJson(Object? raw, [int fallback = 0]) {
  if (raw is num && raw.isFinite) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

class RevenueTier {
  const RevenueTier({required this.minRevenueMinor, required this.percent});

  final int minRevenueMinor;
  final double percent;

  RevenueTier copyWith({int? minRevenueMinor, double? percent}) => RevenueTier(
    minRevenueMinor: (minRevenueMinor ?? this.minRevenueMinor).clamp(
      0,
      1 << 60,
    ),
    percent: _clampFinite(percent ?? this.percent, 0.0, 100.0),
  );

  Map<String, dynamic> toJson() => {
    'minRevenueMinor': minRevenueMinor,
    'percent': percent,
  };

  factory RevenueTier.fromJson(Map<String, dynamic> json) => RevenueTier(
    minRevenueMinor: _intFromJson(json['minRevenueMinor']).clamp(
      0,
      1 << 60,
    ),
    percent: _clampFinite((json['percent'] as num?)?.toDouble() ?? 0, 0.0, 100.0),
  );

  static List<RevenueTier> sortTiers(Iterable<RevenueTier> tiers) {
    final sorted = tiers.toList()
      ..sort((a, b) => a.minRevenueMinor.compareTo(b.minRevenueMinor));
    return sorted;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RevenueTier &&
          minRevenueMinor == other.minRevenueMinor &&
          percent == other.percent;

  @override
  int get hashCode => Object.hash(minRevenueMinor, percent);
}

class ActiveShiftTimer {
  const ActiveShiftTimer({
    required this.id,
    required this.startedAt,
    this.pausedAt,
    this.accumulatedPauseSeconds = 0,
    this.workplaceId,
    this.isPaused = false,
  });

  final String id;
  final DateTime startedAt;
  final DateTime? pausedAt;
  final int accumulatedPauseSeconds;
  final String? workplaceId;
  final bool isPaused;

  int workedSecondsAt(DateTime now) {
    final currentPauseSeconds =
        isPaused && pausedAt != null && now.isAfter(pausedAt!)
        ? now.difference(pausedAt!).inSeconds
        : 0;
    final totalPaused =
        (accumulatedPauseSeconds < 0 ? 0 : accumulatedPauseSeconds) +
        currentPauseSeconds;
    final elapsed = now.difference(startedAt).inSeconds - totalPaused;
    return elapsed < 0 ? 0 : elapsed;
  }

  ActiveShiftTimer copyWith({
    String? id,
    DateTime? startedAt,
    DateTime? pausedAt,
    bool clearPausedAt = false,
    int? accumulatedPauseSeconds,
    String? workplaceId,
    bool clearWorkplaceId = false,
    bool? isPaused,
  }) => ActiveShiftTimer(
    id: id ?? this.id,
    startedAt: startedAt ?? this.startedAt,
    pausedAt: clearPausedAt ? null : pausedAt ?? this.pausedAt,
    accumulatedPauseSeconds:
        (accumulatedPauseSeconds ?? this.accumulatedPauseSeconds).clamp(
          0,
          1 << 30,
        ),
    workplaceId: clearWorkplaceId ? null : workplaceId ?? this.workplaceId,
    isPaused: isPaused ?? this.isPaused,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'startedAt': startedAt.toIso8601String(),
    if (pausedAt != null) 'pausedAt': pausedAt!.toIso8601String(),
    'accumulatedPauseSeconds': accumulatedPauseSeconds,
    if (workplaceId != null) 'workplaceId': workplaceId,
    'isPaused': isPaused,
  };

  factory ActiveShiftTimer.fromJson(Map<String, dynamic> json) =>
      ActiveShiftTimer(
        id: json['id'] as String? ?? '',
        startedAt:
            DateTime.tryParse(json['startedAt'] as String? ?? '') ??
            DateTime.now(),
        pausedAt: json['pausedAt'] != null
            ? DateTime.tryParse(json['pausedAt'] as String)
            : null,
        accumulatedPauseSeconds:
            ((json['accumulatedPauseSeconds'] as num?)?.toInt() ?? 0).clamp(
              0,
              1 << 30,
            ),
        workplaceId: json['workplaceId'] as String?,
        isPaused: json['isPaused'] as bool? ?? false,
      );
}

class RecurringExpenseRule {
  const RecurringExpenseRule({
    required this.id,
    required this.title,
    required this.category,
    required this.amountMinor,
    required this.frequency,
    this.dayOfMonth = 1,
    this.workplaceId,
    this.enabled = true,
  });

  final String id;
  final String title;
  final ExpenseCategory category;
  final int amountMinor;
  final RecurringExpenseFrequency frequency;
  final int dayOfMonth;
  final String? workplaceId;
  final bool enabled;

  RecurringExpenseRule copyWith({
    String? title,
    ExpenseCategory? category,
    int? amountMinor,
    RecurringExpenseFrequency? frequency,
    int? dayOfMonth,
    String? workplaceId,
    bool clearWorkplaceId = false,
    bool? enabled,
  }) => RecurringExpenseRule(
    id: id,
    title: title ?? this.title,
    category: category ?? this.category,
    amountMinor: (amountMinor ?? this.amountMinor).clamp(0, 1 << 60),
    frequency: frequency ?? this.frequency,
    dayOfMonth: (dayOfMonth ?? this.dayOfMonth).clamp(1, 31),
    workplaceId: clearWorkplaceId ? null : workplaceId ?? this.workplaceId,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category.name,
    'amountMinor': amountMinor,
    'frequency': frequency.name,
    'dayOfMonth': dayOfMonth,
    if (workplaceId != null) 'workplaceId': workplaceId,
    'enabled': enabled,
  };

  factory RecurringExpenseRule.fromJson(Map<String, dynamic> json) =>
      RecurringExpenseRule(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        category: ExpenseCategory.values.byNameOr(
          json['category'] as String?,
          ExpenseCategory.other,
        ),
        amountMinor: ((json['amountMinor'] as num?)?.toInt() ?? 0).clamp(
          0,
          1 << 60,
        ),
        frequency: RecurringExpenseFrequency.values.byNameOr(
          json['frequency'] as String?,
          RecurringExpenseFrequency.perShift,
        ),
        dayOfMonth: ((json['dayOfMonth'] as num?)?.toInt() ?? 1).clamp(1, 31),
        workplaceId: json['workplaceId'] as String?,
        enabled: json['enabled'] as bool? ?? true,
      );
}

class FeatureModules {
  const FeatureModules({
    this.reportsAndTaxEnabled = true,
    this.goalsEnabled = true,
    this.multiWorkplaceEnabled = true,
    this.absencesAndOvertimeEnabled = true,
    this.securityAndPrivacyEnabled = true,
    this.expensesEnabled = true,
    this.scheduleShareEnabled = true,
    this.homeWidgetEnabled = true,
    this.advancedAnalyticsEnabled = true,
    this.simulatorEnabled = true,
    this.timerEnabled = true,
    this.recurringExpensesEnabled = true,
  });

  final bool reportsAndTaxEnabled;
  final bool goalsEnabled;
  final bool multiWorkplaceEnabled;
  final bool absencesAndOvertimeEnabled;
  final bool securityAndPrivacyEnabled;
  final bool expensesEnabled;
  final bool scheduleShareEnabled;
  final bool homeWidgetEnabled;
  final bool advancedAnalyticsEnabled;
  final bool simulatorEnabled;
  final bool timerEnabled;
  final bool recurringExpensesEnabled;

  FeatureModules copyWith({
    bool? reportsAndTaxEnabled,
    bool? goalsEnabled,
    bool? multiWorkplaceEnabled,
    bool? absencesAndOvertimeEnabled,
    bool? securityAndPrivacyEnabled,
    bool? expensesEnabled,
    bool? scheduleShareEnabled,
    bool? homeWidgetEnabled,
    bool? advancedAnalyticsEnabled,
    bool? simulatorEnabled,
    bool? timerEnabled,
    bool? recurringExpensesEnabled,
  }) => FeatureModules(
    reportsAndTaxEnabled: reportsAndTaxEnabled ?? this.reportsAndTaxEnabled,
    goalsEnabled: goalsEnabled ?? this.goalsEnabled,
    multiWorkplaceEnabled:
        multiWorkplaceEnabled ?? this.multiWorkplaceEnabled,
    absencesAndOvertimeEnabled:
        absencesAndOvertimeEnabled ?? this.absencesAndOvertimeEnabled,
    securityAndPrivacyEnabled:
        securityAndPrivacyEnabled ?? this.securityAndPrivacyEnabled,
    expensesEnabled: expensesEnabled ?? this.expensesEnabled,
    scheduleShareEnabled: scheduleShareEnabled ?? this.scheduleShareEnabled,
    homeWidgetEnabled: homeWidgetEnabled ?? this.homeWidgetEnabled,
    advancedAnalyticsEnabled:
        advancedAnalyticsEnabled ?? this.advancedAnalyticsEnabled,
    simulatorEnabled: simulatorEnabled ?? this.simulatorEnabled,
    timerEnabled: timerEnabled ?? this.timerEnabled,
    recurringExpensesEnabled:
        recurringExpensesEnabled ?? this.recurringExpensesEnabled,
  );

  Map<String, dynamic> toJson() => {
    'reportsAndTaxEnabled': reportsAndTaxEnabled,
    'goalsEnabled': goalsEnabled,
    'multiWorkplaceEnabled': multiWorkplaceEnabled,
    'absencesAndOvertimeEnabled': absencesAndOvertimeEnabled,
    'securityAndPrivacyEnabled': securityAndPrivacyEnabled,
    'expensesEnabled': expensesEnabled,
    'scheduleShareEnabled': scheduleShareEnabled,
    'homeWidgetEnabled': homeWidgetEnabled,
    'advancedAnalyticsEnabled': advancedAnalyticsEnabled,
    'simulatorEnabled': simulatorEnabled,
    'timerEnabled': timerEnabled,
    'recurringExpensesEnabled': recurringExpensesEnabled,
  };

  factory FeatureModules.fromJson(Map<String, dynamic> json) => FeatureModules(
    reportsAndTaxEnabled: json['reportsAndTaxEnabled'] as bool? ?? true,
    goalsEnabled: json['goalsEnabled'] as bool? ?? true,
    multiWorkplaceEnabled: json['multiWorkplaceEnabled'] as bool? ?? true,
    absencesAndOvertimeEnabled:
        json['absencesAndOvertimeEnabled'] as bool? ?? true,
    securityAndPrivacyEnabled:
        json['securityAndPrivacyEnabled'] as bool? ?? true,
    expensesEnabled: json['expensesEnabled'] as bool? ?? true,
    scheduleShareEnabled: json['scheduleShareEnabled'] as bool? ?? true,
    homeWidgetEnabled: json['homeWidgetEnabled'] as bool? ?? true,
    advancedAnalyticsEnabled:
        json['advancedAnalyticsEnabled'] as bool? ?? true,
    simulatorEnabled: json['simulatorEnabled'] as bool? ?? true,
    timerEnabled: json['timerEnabled'] as bool? ?? true,
    recurringExpensesEnabled: json['recurringExpensesEnabled'] as bool? ?? true,
  );
}

extension SafeEnumByName<T extends Enum> on Iterable<T> {
  T byNameOr(String? name, T fallback) {
    if (name == null) return fallback;
    for (final value in this) {
      if (value.name == name) return value;
    }
    return fallback;
  }
}

class WorkTime {
  const WorkTime(this.hour, this.minute);

  final int hour;
  final int minute;

  int get minutesSinceMidnight => hour * 60 + minute;

  String format() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {'hour': hour, 'minute': minute};

  factory WorkTime.fromJson(Map<String, dynamic> json) => WorkTime(
    (json['hour'] as num?)?.toInt() ?? 9,
    (json['minute'] as num?)?.toInt() ?? 0,
  );
}

class AppSettings {
  const AppSettings({
    required this.language,
    required this.currency,
    required this.themeMode,
    required this.onboardingComplete,
    required this.notificationsEnabled,
    this.payoutNotificationsEnabled = true,
    this.hasRatedProject = false,
    this.adaptiveSalaryEnabled = true,
    this.designStyle = AppDesignStyle.swiss,
    this.shiftAnimationsEnabled = true,
    this.privacyHidden = false,
    this.appLockEnabled = false,
    this.biometricsEnabled = true,
    this.featureModules = const FeatureModules(),
    this.activeWorkplaceId,
    this.widgetPrivacyMode = WidgetPrivacyMode.respectPrivacy,
    this.launcherIcon = LauncherIconStyle.swiss,
    this.widgetStyleSync = WidgetStyleSync.followApp,
    this.widgetDarkModeFollowApp = true,
    this.activeShiftTimer,
    this.onlineSyncEnabled = false,
    this.aqsiOriginUrl,
    this.aqsiStaffName,
    this.aqsiStaffRole,
    this.aqsiWorkplaceId,
    this.aqsiLastSyncAt,
    this.aqsiLastSyncStale = false,
    this.aqsiDemoMode = false,
    this.dataVisibilityMode = DataVisibilityMode.combined,
  });

  final AppLanguage language;
  final Currency currency;
  final AppThemeMode themeMode;
  final bool onboardingComplete;
  final bool notificationsEnabled;
  final bool payoutNotificationsEnabled;
  final bool hasRatedProject;
  final bool adaptiveSalaryEnabled;
  final AppDesignStyle designStyle;
  final bool shiftAnimationsEnabled;
  final bool privacyHidden;
  final bool appLockEnabled;
  final bool biometricsEnabled;
  final FeatureModules featureModules;
  final String? activeWorkplaceId;
  final WidgetPrivacyMode widgetPrivacyMode;
  final LauncherIconStyle launcherIcon;
  final WidgetStyleSync widgetStyleSync;
  final bool widgetDarkModeFollowApp;
  final ActiveShiftTimer? activeShiftTimer;
  final bool onlineSyncEnabled;
  final String? aqsiOriginUrl;
  final String? aqsiStaffName;
  final String? aqsiStaffRole;
  final String? aqsiWorkplaceId;
  final DateTime? aqsiLastSyncAt;
  final bool aqsiLastSyncStale;
  final bool aqsiDemoMode;
  final DataVisibilityMode dataVisibilityMode;

  AppSettings copyWith({
    AppLanguage? language,
    Currency? currency,
    AppThemeMode? themeMode,
    bool? onboardingComplete,
    bool? notificationsEnabled,
    bool? payoutNotificationsEnabled,
    bool? hasRatedProject,
    bool? adaptiveSalaryEnabled,
    AppDesignStyle? designStyle,
    bool? shiftAnimationsEnabled,
    bool? privacyHidden,
    bool? appLockEnabled,
    bool? biometricsEnabled,
    FeatureModules? featureModules,
    String? activeWorkplaceId,
    bool clearActiveWorkplaceId = false,
    WidgetPrivacyMode? widgetPrivacyMode,
    LauncherIconStyle? launcherIcon,
    WidgetStyleSync? widgetStyleSync,
    bool? widgetDarkModeFollowApp,
    ActiveShiftTimer? activeShiftTimer,
    bool clearActiveShiftTimer = false,
    bool? onlineSyncEnabled,
    String? aqsiOriginUrl,
    bool clearAqsiOriginUrl = false,
    String? aqsiStaffName,
    bool clearAqsiStaffName = false,
    String? aqsiStaffRole,
    bool clearAqsiStaffRole = false,
    String? aqsiWorkplaceId,
    bool clearAqsiWorkplaceId = false,
    DateTime? aqsiLastSyncAt,
    bool clearAqsiLastSyncAt = false,
    bool? aqsiLastSyncStale,
    bool? aqsiDemoMode,
    DataVisibilityMode? dataVisibilityMode,
  }) => AppSettings(
    language: language ?? this.language,
    currency: currency ?? this.currency,
    themeMode: themeMode ?? this.themeMode,
    onboardingComplete: onboardingComplete ?? this.onboardingComplete,
    notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    payoutNotificationsEnabled:
        payoutNotificationsEnabled ?? this.payoutNotificationsEnabled,
    hasRatedProject: hasRatedProject ?? this.hasRatedProject,
    adaptiveSalaryEnabled: adaptiveSalaryEnabled ?? this.adaptiveSalaryEnabled,
    designStyle: designStyle ?? this.designStyle,
    shiftAnimationsEnabled:
        shiftAnimationsEnabled ?? this.shiftAnimationsEnabled,
    privacyHidden: privacyHidden ?? this.privacyHidden,
    appLockEnabled: appLockEnabled ?? this.appLockEnabled,
    biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
    featureModules: featureModules ?? this.featureModules,
    activeWorkplaceId: clearActiveWorkplaceId
        ? null
        : activeWorkplaceId ?? this.activeWorkplaceId,
    widgetPrivacyMode: widgetPrivacyMode ?? this.widgetPrivacyMode,
    launcherIcon: launcherIcon ?? this.launcherIcon,
    widgetStyleSync: widgetStyleSync ?? this.widgetStyleSync,
    widgetDarkModeFollowApp:
        widgetDarkModeFollowApp ?? this.widgetDarkModeFollowApp,
    activeShiftTimer: clearActiveShiftTimer
        ? null
        : activeShiftTimer ?? this.activeShiftTimer,
    onlineSyncEnabled: onlineSyncEnabled ?? this.onlineSyncEnabled,
    aqsiOriginUrl: clearAqsiOriginUrl
        ? null
        : aqsiOriginUrl ?? this.aqsiOriginUrl,
    aqsiStaffName: clearAqsiStaffName
        ? null
        : aqsiStaffName ?? this.aqsiStaffName,
    aqsiStaffRole: clearAqsiStaffRole
        ? null
        : aqsiStaffRole ?? this.aqsiStaffRole,
    aqsiWorkplaceId: clearAqsiWorkplaceId
        ? null
        : aqsiWorkplaceId ?? this.aqsiWorkplaceId,
    aqsiLastSyncAt: clearAqsiLastSyncAt
        ? null
        : aqsiLastSyncAt ?? this.aqsiLastSyncAt,
    aqsiLastSyncStale: aqsiLastSyncStale ?? this.aqsiLastSyncStale,
    aqsiDemoMode: aqsiDemoMode ?? this.aqsiDemoMode,
    dataVisibilityMode: dataVisibilityMode ?? this.dataVisibilityMode,
  );

  Map<String, dynamic> toJson() => {
    'language': language.name,
    'currency': currency.name,
    'themeMode': themeMode.name,
    'onboardingComplete': onboardingComplete,
    'notificationsEnabled': notificationsEnabled,
    'payoutNotificationsEnabled': payoutNotificationsEnabled,
    'hasRatedProject': hasRatedProject,
    'adaptiveSalaryEnabled': adaptiveSalaryEnabled,
    'designStyle': designStyle.name,
    'shiftAnimationsEnabled': shiftAnimationsEnabled,
    'privacyHidden': privacyHidden,
    'appLockEnabled': appLockEnabled,
    'biometricsEnabled': biometricsEnabled,
    'featureModules': featureModules.toJson(),
    if (activeWorkplaceId != null) 'activeWorkplaceId': activeWorkplaceId,
    'widgetPrivacyMode': widgetPrivacyMode.name,
    'launcherIcon': launcherIcon.name,
    'widgetStyleSync': widgetStyleSync.name,
    'widgetDarkModeFollowApp': widgetDarkModeFollowApp,
    if (activeShiftTimer != null)
      'activeShiftTimer': activeShiftTimer!.toJson(),
    'onlineSyncEnabled': onlineSyncEnabled,
    if (aqsiOriginUrl != null) 'aqsiOriginUrl': aqsiOriginUrl,
    if (aqsiStaffName != null) 'aqsiStaffName': aqsiStaffName,
    if (aqsiStaffRole != null) 'aqsiStaffRole': aqsiStaffRole,
    if (aqsiWorkplaceId != null) 'aqsiWorkplaceId': aqsiWorkplaceId,
    if (aqsiLastSyncAt != null)
      'aqsiLastSyncAt': aqsiLastSyncAt!.toIso8601String(),
    'aqsiLastSyncStale': aqsiLastSyncStale,
    'aqsiDemoMode': aqsiDemoMode,
    'dataVisibilityMode': dataVisibilityMode.name,
  };

  static String? _sanitizeOriginUrl(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri.origin;
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final rawLastSync = json['aqsiLastSyncAt'];
    final parsedLastSync = rawLastSync is String && rawLastSync.isNotEmpty
        ? DateTime.tryParse(rawLastSync)
        : null;
    final rawStaffName = json['aqsiStaffName']?.toString().trim();
    final rawStaffRole = json['aqsiStaffRole']?.toString().trim();
    final rawAqsiWp = json['aqsiWorkplaceId']?.toString().trim();
    return AppSettings(
      language: AppLanguage.values.byNameOr(
        json['language'] as String?,
        AppLanguage.russian,
      ),
      currency: Currency.values.byNameOr(
        json['currency'] as String?,
        Currency.rub,
      ),
      themeMode: AppThemeMode.values.byNameOr(
        json['themeMode'] as String?,
        AppThemeMode.standard,
      ),
      onboardingComplete: json['onboardingComplete'] as bool? ?? false,
      notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      payoutNotificationsEnabled:
          json['payoutNotificationsEnabled'] as bool? ?? true,
      hasRatedProject: json['hasRatedProject'] as bool? ?? false,
      adaptiveSalaryEnabled: json['adaptiveSalaryEnabled'] as bool? ?? true,
      designStyle: parseAppDesignStyle(json['designStyle'] as String?),
      shiftAnimationsEnabled: json['shiftAnimationsEnabled'] as bool? ?? true,
      privacyHidden: json['privacyHidden'] as bool? ?? false,
      appLockEnabled: json['appLockEnabled'] as bool? ?? false,
      biometricsEnabled: json['biometricsEnabled'] as bool? ?? true,
      featureModules: json['featureModules'] is Map
          ? FeatureModules.fromJson(
              Map<String, dynamic>.from(json['featureModules'] as Map),
            )
          : const FeatureModules(),
      activeWorkplaceId: json['activeWorkplaceId'] as String?,
      widgetPrivacyMode: WidgetPrivacyMode.values.byNameOr(
        json['widgetPrivacyMode'] as String?,
        WidgetPrivacyMode.respectPrivacy,
      ),
      launcherIcon: LauncherIconStyle.values.byNameOr(
        json['launcherIcon'] as String?,
        LauncherIconStyle.swiss,
      ),
      widgetStyleSync: WidgetStyleSync.values.byNameOr(
        json['widgetStyleSync'] as String?,
        WidgetStyleSync.followApp,
      ),
      widgetDarkModeFollowApp:
          json['widgetDarkModeFollowApp'] as bool? ?? true,
      activeShiftTimer: json['activeShiftTimer'] is Map
          ? ActiveShiftTimer.fromJson(
              Map<String, dynamic>.from(json['activeShiftTimer'] as Map),
            )
          : null,
      onlineSyncEnabled: json['onlineSyncEnabled'] as bool? ?? false,
      aqsiOriginUrl: _sanitizeOriginUrl(json['aqsiOriginUrl']),
      aqsiStaffName:
          (rawStaffName != null && rawStaffName.isNotEmpty) ? rawStaffName : null,
      aqsiStaffRole:
          (rawStaffRole != null && rawStaffRole.isNotEmpty) ? rawStaffRole : null,
      aqsiWorkplaceId:
          (rawAqsiWp != null && rawAqsiWp.isNotEmpty) ? rawAqsiWp : null,
      aqsiLastSyncAt: parsedLastSync,
      aqsiLastSyncStale: json['aqsiLastSyncStale'] as bool? ?? false,
      aqsiDemoMode: json['aqsiDemoMode'] as bool? ?? false,
      dataVisibilityMode: DataVisibilityMode.values.byNameOr(
        json['dataVisibilityMode'] as String?,
        DataVisibilityMode.combined,
      ),
    );
  }
}

class Schedule {
  const Schedule({
    required this.type,
    required this.anchorDate,
    required this.weekdays,
    required this.start,
    required this.end,
    this.customWorkDays = 2,
    this.customRestDays = 2,
  });

  final ScheduleType type;
  final DateTime anchorDate;
  final Set<int> weekdays;
  final WorkTime start;
  final WorkTime end;
  final int customWorkDays;
  final int customRestDays;

  Schedule copyWith({
    ScheduleType? type,
    DateTime? anchorDate,
    Set<int>? weekdays,
    WorkTime? start,
    WorkTime? end,
    int? customWorkDays,
    int? customRestDays,
  }) => Schedule(
    type: type ?? this.type,
    anchorDate: anchorDate ?? this.anchorDate,
    weekdays: weekdays != null ? Set<int>.unmodifiable(weekdays) : this.weekdays,
    start: start ?? this.start,
    end: end ?? this.end,
    customWorkDays: (customWorkDays ?? this.customWorkDays).clamp(1, 365),
    customRestDays: (customRestDays ?? this.customRestDays).clamp(1, 365),
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'anchorDate': anchorDate.toIso8601String(),
    'weekdays': weekdays.toList(),
    'start': start.toJson(),
    'end': end.toJson(),
    'customWorkDays': customWorkDays,
    'customRestDays': customRestDays,
  };

  factory Schedule.fromJson(Map<String, dynamic> json) => Schedule(
    type: ScheduleType.values.byNameOr(
      json['type'] as String?,
      ScheduleType.twoTwo,
    ),
    anchorDate: _parseDateTimeSafe(json['anchorDate']),
    weekdays: Set<int>.unmodifiable(
      ((json['weekdays'] as List<dynamic>?) ?? const <dynamic>[])
          .map((value) => _intFromJson(value, -1))
          .where((day) => day >= DateTime.monday && day <= DateTime.sunday),
    ),
    start: WorkTime.fromJson(
      Map<String, dynamic>.from(json['start'] as Map? ?? const {}),
    ),
    end: WorkTime.fromJson(
      Map<String, dynamic>.from(json['end'] as Map? ?? const {}),
    ),
    customWorkDays:
        ((json['customWorkDays'] as num?)?.toInt() ?? 2).clamp(1, 365),
    customRestDays:
        ((json['customRestDays'] as num?)?.toInt() ?? 2).clamp(1, 365),
  );
}

double? _clampOvertimeThreshold(double? raw) {
  if (raw == null || !raw.isFinite) return null;
  return raw.clamp(0.25, 24.0).toDouble();
}

class PaymentSettings {
  const PaymentSettings({
    required this.dailyRateMinor,
    required this.revenuePercent,
    required this.advanceDay,
    required this.salaryDay,
    this.advancePercent = 30,
    this.trackRevenue = true,
    this.advanceMode = AdvanceCalculationMode.percent,
    this.fixedAdvanceMinor = 0,
    this.hourlyRateMinor = 0,
    this.salaryMode = SalaryCalculationMode.daily,
    this.taxMode = TaxMode.none,
    this.taxPercent = 0,
    this.pricesAreNet = true,
    this.overtimeThresholdHours,
    this.overtimeMultiplier = 1.5,
    this.holidayMultiplier = 2.0,
    this.nightBonusPercent = 0,
    this.customFormula,
    this.revenueTiers = const [],
    this.payoutCycle = PayoutCycle.twiceMonthly,
    this.shiftWeekendPayout = false,
  });

  final int dailyRateMinor;
  final double revenuePercent;
  final int advanceDay;
  final int salaryDay;
  final int advancePercent;
  final bool trackRevenue;
  final AdvanceCalculationMode advanceMode;
  final int fixedAdvanceMinor;
  final int hourlyRateMinor;
  final SalaryCalculationMode salaryMode;
  final TaxMode taxMode;
  final double taxPercent;
  final bool pricesAreNet;
  final double? overtimeThresholdHours;
  final double overtimeMultiplier;
  final double holidayMultiplier;
  final double nightBonusPercent;
  final String? customFormula;
  final List<RevenueTier> revenueTiers;
  final PayoutCycle payoutCycle;
  final bool shiftWeekendPayout;

  int get salaryPercent => (100 - advancePercent.clamp(0, 100)).clamp(0, 100);

  double get effectiveTaxPercent {
    switch (taxMode) {
      case TaxMode.none:
        return 0;
      case TaxMode.ndfl13:
        return 13;
      case TaxMode.selfEmployed4:
        return 4;
      case TaxMode.selfEmployed6:
        return 6;
      case TaxMode.custom:
        return _clampFinite(taxPercent, 0, 60);
    }
  }

  PaymentSettings copyWith({
    int? dailyRateMinor,
    double? revenuePercent,
    int? advanceDay,
    int? salaryDay,
    int? advancePercent,
    bool? trackRevenue,
    AdvanceCalculationMode? advanceMode,
    int? fixedAdvanceMinor,
    int? hourlyRateMinor,
    SalaryCalculationMode? salaryMode,
    TaxMode? taxMode,
    double? taxPercent,
    bool? pricesAreNet,
    double? overtimeThresholdHours,
    bool clearOvertimeThresholdHours = false,
    double? overtimeMultiplier,
    double? holidayMultiplier,
    double? nightBonusPercent,
    String? customFormula,
    bool clearCustomFormula = false,
    List<RevenueTier>? revenueTiers,
    PayoutCycle? payoutCycle,
    bool? shiftWeekendPayout,
  }) => PaymentSettings(
    dailyRateMinor: dailyRateMinor ?? this.dailyRateMinor,
    revenuePercent: _nonNegativeFinite(revenuePercent ?? this.revenuePercent),
    advanceDay: (advanceDay ?? this.advanceDay).clamp(1, 31),
    salaryDay: (salaryDay ?? this.salaryDay).clamp(1, 31),
    advancePercent: (advancePercent ?? this.advancePercent).clamp(0, 100),
    trackRevenue: trackRevenue ?? this.trackRevenue,
    advanceMode: advanceMode ?? this.advanceMode,
    fixedAdvanceMinor: fixedAdvanceMinor ?? this.fixedAdvanceMinor,
    hourlyRateMinor: hourlyRateMinor ?? this.hourlyRateMinor,
    salaryMode: salaryMode ?? this.salaryMode,
    taxMode: taxMode ?? this.taxMode,
    taxPercent: _clampFinite(taxPercent ?? this.taxPercent, 0, 60),
    pricesAreNet: pricesAreNet ?? this.pricesAreNet,
    overtimeThresholdHours: clearOvertimeThresholdHours
        ? null
        : _clampOvertimeThreshold(
            overtimeThresholdHours ?? this.overtimeThresholdHours,
          ),
    overtimeMultiplier: _clampFinite(
      overtimeMultiplier ?? this.overtimeMultiplier,
      1.0,
      5.0,
      1.5,
    ),
    holidayMultiplier: _clampFinite(
      holidayMultiplier ?? this.holidayMultiplier,
      1.0,
      5.0,
      2.0,
    ),
    nightBonusPercent: _clampFinite(
      nightBonusPercent ?? this.nightBonusPercent,
      0.0,
      200.0,
    ),
    customFormula: clearCustomFormula
        ? null
        : customFormula ?? this.customFormula,
    revenueTiers: revenueTiers != null
        ? List<RevenueTier>.unmodifiable(RevenueTier.sortTiers(revenueTiers))
        : this.revenueTiers,
    payoutCycle: payoutCycle ?? this.payoutCycle,
    shiftWeekendPayout: shiftWeekendPayout ?? this.shiftWeekendPayout,
  );

  Map<String, dynamic> toJson() => {
    'dailyRateMinor': dailyRateMinor,
    'revenuePercent': revenuePercent,
    'advanceDay': advanceDay,
    'salaryDay': salaryDay,
    'advancePercent': advancePercent,
    'trackRevenue': trackRevenue,
    'advanceMode': advanceMode.name,
    'fixedAdvanceMinor': fixedAdvanceMinor,
    'hourlyRateMinor': hourlyRateMinor,
    'salaryMode': salaryMode.name,
    'taxMode': taxMode.name,
    'taxPercent': taxPercent,
    'pricesAreNet': pricesAreNet,
    if (overtimeThresholdHours != null)
      'overtimeThresholdHours': overtimeThresholdHours,
    'overtimeMultiplier': overtimeMultiplier,
    'holidayMultiplier': holidayMultiplier,
    'nightBonusPercent': nightBonusPercent,
    if (customFormula != null) 'customFormula': customFormula,
    if (revenueTiers.isNotEmpty)
      'revenueTiers': revenueTiers.map((t) => t.toJson()).toList(),
    'payoutCycle': payoutCycle.name,
    'shiftWeekendPayout': shiftWeekendPayout,
  };

  factory PaymentSettings.fromJson(Map<String, dynamic> json) =>
      PaymentSettings(
        dailyRateMinor: _intFromJson(json['dailyRateMinor'], 300000),
        revenuePercent: _nonNegativeFinite(
          (json['revenuePercent'] as num?)?.toDouble() ?? 5,
          5,
        ),
        advanceDay: _intFromJson(json['advanceDay'], 30).clamp(1, 31),
        salaryDay: _intFromJson(json['salaryDay'], 15).clamp(1, 31),
        advancePercent: _intFromJson(json['advancePercent'], 30).clamp(0, 100),
        trackRevenue: json['trackRevenue'] as bool? ?? true,
        advanceMode: AdvanceCalculationMode.values.byNameOr(
          json['advanceMode'] as String?,
          AdvanceCalculationMode.percent,
        ),
        fixedAdvanceMinor: _intFromJson(json['fixedAdvanceMinor']),
        hourlyRateMinor: _intFromJson(json['hourlyRateMinor']),
        salaryMode: json['salaryMode'] != null
            ? SalaryCalculationMode.values.byNameOr(
                json['salaryMode'] as String?,
                SalaryCalculationMode.daily,
              )
            : (_intFromJson(json['hourlyRateMinor']) > 0 &&
                      _intFromJson(json['dailyRateMinor'], 300000) == 0
                  ? SalaryCalculationMode.hourly
                  : SalaryCalculationMode.daily),
        taxMode: TaxMode.values.byNameOr(
          json['taxMode'] as String?,
          TaxMode.none,
        ),
        taxPercent: _clampFinite(
          (json['taxPercent'] as num?)?.toDouble() ?? 0,
          0,
          60,
        ),
        pricesAreNet: json['pricesAreNet'] as bool? ?? true,
        overtimeThresholdHours: _clampOvertimeThreshold(
          (json['overtimeThresholdHours'] as num?)?.toDouble(),
        ),
        overtimeMultiplier: _clampFinite(
          (json['overtimeMultiplier'] as num?)?.toDouble() ?? 1.5,
          1.0,
          5.0,
          1.5,
        ),
        holidayMultiplier: _clampFinite(
          (json['holidayMultiplier'] as num?)?.toDouble() ?? 2.0,
          1.0,
          5.0,
          2.0,
        ),
        nightBonusPercent: _clampFinite(
          (json['nightBonusPercent'] as num?)?.toDouble() ?? 0,
          0.0,
          200.0,
        ),
        customFormula: json['customFormula'] as String?,
        revenueTiers: RevenueTier.sortTiers(
          (json['revenueTiers'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map(
                (item) =>
                    RevenueTier.fromJson(Map<String, dynamic>.from(item)),
              ),
        ),
        payoutCycle: PayoutCycle.values.byNameOr(
          json['payoutCycle'] as String?,
          PayoutCycle.twiceMonthly,
        ),
        shiftWeekendPayout: json['shiftWeekendPayout'] as bool? ?? false,
      );
}

class Colleague {
  const Colleague({
    required this.id,
    required this.name,
    required this.colorValue,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final int colorValue;
  final DateTime createdAt;
  final DateTime updatedAt;

  Colleague copyWith({String? name, int? colorValue, DateTime? updatedAt}) =>
      Colleague(
        id: id,
        name: name ?? this.name,
        colorValue: colorValue ?? this.colorValue,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'colorValue': colorValue,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory Colleague.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return Colleague(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      colorValue: _intFromJson(json['colorValue'], 0xFF2F80ED),
      createdAt: _parseDateTimeSafe(json['createdAt'], now),
      updatedAt: _parseDateTimeSafe(json['updatedAt'], now),
    );
  }
}

class Shift {
  const Shift({
    required this.id,
    required this.date,
    required this.kind,
    required this.actualStart,
    required this.actualEnd,
    required this.colleagueIds,
    required this.revenueMinor,
    required this.earningsMinor,
    required this.comment,
    required this.createdAt,
    required this.updatedAt,
    this.customRevenuePercent,
    this.customDailyRateMinor,
    this.customHourlyRateMinor,
    this.manualEarningsMinor,
    this.adaptiveEarningsOriginalMinor,
    this.workplaceId,
    this.breakMinutes = 0,
    this.tipsMinor = 0,
    this.bonusMinor = 0,
    this.penaltyMinor = 0,
    this.rateMultiplier,
    this.isNightShift = false,
    this.isHoliday = false,
    this.origin = DataOrigin.offline,
    this.externalId,
    this.externalPlanned = false,
    this.externalTrips,
    this.externalPartial = false,
  });

  final String id;
  final DateTime date;
  final ShiftKind kind;
  final DateTime actualStart;
  final DateTime actualEnd;
  final List<String> colleagueIds;
  final int revenueMinor;
  final int earningsMinor;
  final String comment;
  final DateTime createdAt;
  final DateTime updatedAt;
  final double? customRevenuePercent;
  final int? customDailyRateMinor;
  final int? customHourlyRateMinor;
  final int? manualEarningsMinor;

  /// Original earnings captured before an adaptive payout recalculation.
  final int? adaptiveEarningsOriginalMinor;
  final String? workplaceId;
  final int breakMinutes;
  final int tipsMinor;
  final int bonusMinor;
  final int penaltyMinor;
  final double? rateMultiplier;
  final bool isNightShift;
  final bool isHoliday;
  final DataOrigin origin;
  final String? externalId;
  final bool externalPlanned;
  final int? externalTrips;
  final bool externalPartial;

  double get durationHours {
    var rawMinutes = actualEnd.difference(actualStart).inMinutes;
    if (rawMinutes < 0) {
      rawMinutes += Duration.minutesPerDay;
    }
    final netMinutes = rawMinutes - (breakMinutes > 0 ? breakMinutes : 0);
    return netMinutes < 0 ? 0.0 : netMinutes / 60.0;
  }

  Shift copyWith({
    DateTime? date,
    ShiftKind? kind,
    DateTime? actualStart,
    DateTime? actualEnd,
    List<String>? colleagueIds,
    int? revenueMinor,
    int? earningsMinor,
    String? comment,
    DateTime? updatedAt,
    double? customRevenuePercent,
    bool clearCustomRevenuePercent = false,
    int? customDailyRateMinor,
    bool clearCustomDailyRateMinor = false,
    int? customHourlyRateMinor,
    bool clearCustomHourlyRateMinor = false,
    int? manualEarningsMinor,
    bool clearManualEarningsMinor = false,
    bool clearAdaptiveEarningsOriginal = false,
    int? adaptiveEarningsOriginalMinor,
    String? workplaceId,
    bool clearWorkplaceId = false,
    int? breakMinutes,
    int? tipsMinor,
    int? bonusMinor,
    int? penaltyMinor,
    double? rateMultiplier,
    bool clearRateMultiplier = false,
    bool? isNightShift,
    bool? isHoliday,
    DataOrigin? origin,
    String? externalId,
    bool clearExternalId = false,
    bool? externalPlanned,
    int? externalTrips,
    bool clearExternalTrips = false,
    bool? externalPartial,
  }) => Shift(
    id: id,
    date: date ?? this.date,
    kind: kind ?? this.kind,
    actualStart: actualStart ?? this.actualStart,
    actualEnd: actualEnd ?? this.actualEnd,
    colleagueIds: colleagueIds != null
        ? List<String>.unmodifiable(colleagueIds)
        : this.colleagueIds,
    revenueMinor: revenueMinor ?? this.revenueMinor,
    earningsMinor: earningsMinor ?? this.earningsMinor,
    comment: comment ?? this.comment,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    customRevenuePercent: clearCustomRevenuePercent
        ? null
        : customRevenuePercent ?? this.customRevenuePercent,
    customDailyRateMinor: clearCustomDailyRateMinor
        ? null
        : customDailyRateMinor ?? this.customDailyRateMinor,
    customHourlyRateMinor: clearCustomHourlyRateMinor
        ? null
        : customHourlyRateMinor ?? this.customHourlyRateMinor,
    manualEarningsMinor: clearManualEarningsMinor
        ? null
        : manualEarningsMinor ?? this.manualEarningsMinor,
    adaptiveEarningsOriginalMinor: clearAdaptiveEarningsOriginal
        ? null
        : adaptiveEarningsOriginalMinor ?? this.adaptiveEarningsOriginalMinor,
    workplaceId: clearWorkplaceId ? null : workplaceId ?? this.workplaceId,
    breakMinutes: (breakMinutes ?? this.breakMinutes).clamp(0, 720),
    tipsMinor: tipsMinor ?? this.tipsMinor,
    bonusMinor: bonusMinor ?? this.bonusMinor,
    penaltyMinor: penaltyMinor ?? this.penaltyMinor,
    rateMultiplier: clearRateMultiplier
        ? null
        : rateMultiplier ?? this.rateMultiplier,
    isNightShift: isNightShift ?? this.isNightShift,
    isHoliday: isHoliday ?? this.isHoliday,
    origin: origin ?? this.origin,
    externalId: clearExternalId ? null : externalId ?? this.externalId,
    externalPlanned: externalPlanned ?? this.externalPlanned,
    externalTrips: clearExternalTrips
        ? null
        : (externalTrips != null
              ? (externalTrips < 0 ? 0 : externalTrips)
              : this.externalTrips),
    externalPartial: externalPartial ?? this.externalPartial,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'kind': kind.name,
    'actualStart': actualStart.toIso8601String(),
    'actualEnd': actualEnd.toIso8601String(),
    'colleagueIds': colleagueIds,
    'revenueMinor': revenueMinor,
    'earningsMinor': earningsMinor,
    'comment': comment,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (customRevenuePercent != null)
      'customRevenuePercent': customRevenuePercent,
    if (customDailyRateMinor != null)
      'customDailyRateMinor': customDailyRateMinor,
    if (customHourlyRateMinor != null)
      'customHourlyRateMinor': customHourlyRateMinor,
    if (manualEarningsMinor != null) 'manualEarningsMinor': manualEarningsMinor,
    if (adaptiveEarningsOriginalMinor != null)
      'adaptiveEarningsOriginalMinor': adaptiveEarningsOriginalMinor,
    if (workplaceId != null) 'workplaceId': workplaceId,
    if (breakMinutes != 0) 'breakMinutes': breakMinutes,
    if (tipsMinor != 0) 'tipsMinor': tipsMinor,
    if (bonusMinor != 0) 'bonusMinor': bonusMinor,
    if (penaltyMinor != 0) 'penaltyMinor': penaltyMinor,
    if (rateMultiplier != null) 'rateMultiplier': rateMultiplier,
    if (isNightShift) 'isNightShift': isNightShift,
    if (isHoliday) 'isHoliday': isHoliday,
    if (origin != DataOrigin.offline) 'origin': origin.name,
    if (externalId != null) 'externalId': externalId,
    if (externalPlanned) 'externalPlanned': externalPlanned,
    if (externalTrips != null) 'externalTrips': externalTrips,
    if (externalPartial) 'externalPartial': externalPartial,
  };

  factory Shift.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final date = _parseDateTimeSafe(json['date'], now);
    final rawCustomRev = (json['customRevenuePercent'] as num?)?.toDouble();
    final rawMult = (json['rateMultiplier'] as num?)?.toDouble();
    final rawExternalId = json['externalId']?.toString().trim();
    final rawTrips = json['externalTrips'];
    final parsedTrips = rawTrips == null ? null : _intFromJson(rawTrips, -1);
    return Shift(
      id: json['id']?.toString() ?? '',
      date: date,
      kind: ShiftKind.values.byNameOr(
        json['kind'] as String?,
        ShiftKind.scheduled,
      ),
      actualStart: _parseDateTimeSafe(json['actualStart'], date),
      actualEnd: _parseDateTimeSafe(json['actualEnd'], date),
      colleagueIds: List<String>.unmodifiable(
        (json['colleagueIds'] as List<dynamic>? ?? const [])
            .where((item) => item != null)
            .map((item) => item.toString()),
      ),
      revenueMinor: _intFromJson(json['revenueMinor']),
      earningsMinor: _intFromJson(json['earningsMinor']),
      comment: json['comment']?.toString() ?? '',
      createdAt: _parseDateTimeSafe(json['createdAt'], now),
      updatedAt: _parseDateTimeSafe(json['updatedAt'], now),
      customRevenuePercent:
          rawCustomRev != null && rawCustomRev.isFinite && rawCustomRev >= 0
          ? rawCustomRev
          : null,
      customDailyRateMinor: (json['customDailyRateMinor'] as num?)?.toInt(),
      customHourlyRateMinor: (json['customHourlyRateMinor'] as num?)?.toInt(),
      manualEarningsMinor: (json['manualEarningsMinor'] as num?)?.toInt(),
      adaptiveEarningsOriginalMinor:
          (json['adaptiveEarningsOriginalMinor'] as num?)?.toInt(),
      workplaceId: json['workplaceId'] as String?,
      breakMinutes: _intFromJson(json['breakMinutes']).clamp(0, 720),
      tipsMinor: _intFromJson(json['tipsMinor']),
      bonusMinor: _intFromJson(json['bonusMinor']),
      penaltyMinor: _intFromJson(json['penaltyMinor']),
      rateMultiplier: rawMult != null && rawMult.isFinite && rawMult > 0
          ? rawMult
          : null,
      isNightShift: json['isNightShift'] as bool? ?? false,
      isHoliday: json['isHoliday'] as bool? ?? false,
      origin: DataOrigin.values.byNameOr(
        json['origin'] as String?,
        DataOrigin.offline,
      ),
      externalId: (rawExternalId != null && rawExternalId.isNotEmpty)
          ? rawExternalId
          : null,
      externalPlanned: json['externalPlanned'] as bool? ?? false,
      externalTrips: parsedTrips != null && parsedTrips >= 0
          ? parsedTrips
          : null,
      externalPartial: json['externalPartial'] as bool? ?? false,
    );
  }
}

class Payout {
  const Payout({
    required this.id,
    required this.date,
    required this.kind,
    required this.amountMinor,
    required this.comment,
    required this.createdAt,
    required this.updatedAt,
    this.workplaceId,
    this.periodMonthIso,
    this.isNet,
    this.attachmentNote,
  });

  final String id;
  final DateTime date;
  final PayoutKind kind;
  final int amountMinor;
  final String comment;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? workplaceId;
  final String? periodMonthIso;
  final bool? isNet;
  final String? attachmentNote;

  Payout copyWith({
    DateTime? date,
    PayoutKind? kind,
    int? amountMinor,
    String? comment,
    DateTime? updatedAt,
    String? workplaceId,
    bool clearWorkplaceId = false,
    String? periodMonthIso,
    bool clearPeriodMonthIso = false,
    bool? isNet,
    bool clearIsNet = false,
    String? attachmentNote,
    bool clearAttachmentNote = false,
  }) => Payout(
    id: id,
    date: date ?? this.date,
    kind: kind ?? this.kind,
    amountMinor: amountMinor ?? this.amountMinor,
    comment: comment ?? this.comment,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    workplaceId: clearWorkplaceId ? null : workplaceId ?? this.workplaceId,
    periodMonthIso: clearPeriodMonthIso
        ? null
        : periodMonthIso ?? this.periodMonthIso,
    isNet: clearIsNet ? null : isNet ?? this.isNet,
    attachmentNote: clearAttachmentNote
        ? null
        : attachmentNote ?? this.attachmentNote,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'kind': kind.name,
    'amountMinor': amountMinor,
    'comment': comment,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (workplaceId != null) 'workplaceId': workplaceId,
    if (periodMonthIso != null) 'periodMonthIso': periodMonthIso,
    if (isNet != null) 'isNet': isNet,
    if (attachmentNote != null) 'attachmentNote': attachmentNote,
  };

  factory Payout.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return Payout(
      id: json['id']?.toString() ?? '',
      date: _parseDateTimeSafe(json['date'], now),
      kind: PayoutKind.values.byNameOr(
        json['kind'] as String?,
        PayoutKind.advance,
      ),
      amountMinor: _intFromJson(json['amountMinor']),
      comment: json['comment']?.toString() ?? '',
      createdAt: _parseDateTimeSafe(json['createdAt'], now),
      updatedAt: _parseDateTimeSafe(json['updatedAt'], now),
      workplaceId: json['workplaceId'] as String?,
      periodMonthIso: json['periodMonthIso'] as String?,
      isNet: json['isNet'] as bool?,
      attachmentNote: json['attachmentNote'] as String?,
    );
  }
}

class Workplace {
  const Workplace({
    required this.id,
    required this.name,
    required this.colorValue,
    required this.schedule,
    required this.payment,
    this.archived = false,
  });

  final String id;
  final String name;
  final int colorValue;
  final Schedule schedule;
  final PaymentSettings payment;
  final bool archived;

  Workplace copyWith({
    String? name,
    int? colorValue,
    Schedule? schedule,
    PaymentSettings? payment,
    bool? archived,
  }) => Workplace(
    id: id,
    name: name ?? this.name,
    colorValue: colorValue ?? this.colorValue,
    schedule: schedule ?? this.schedule,
    payment: payment ?? this.payment,
    archived: archived ?? this.archived,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'colorValue': colorValue,
    'schedule': schedule.toJson(),
    'payment': payment.toJson(),
    'archived': archived,
  };

  factory Workplace.fromJson(Map<String, dynamic> json) => Workplace(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    colorValue: _intFromJson(json['colorValue'], 0xFF2F80ED),
    schedule: Schedule.fromJson(
      Map<String, dynamic>.from(json['schedule'] as Map? ?? const {}),
    ),
    payment: PaymentSettings.fromJson(
      Map<String, dynamic>.from(json['payment'] as Map? ?? const {}),
    ),
    archived: json['archived'] as bool? ?? false,
  );
}

class FinancialGoal {
  const FinancialGoal({
    required this.id,
    required this.title,
    required this.targetMinor,
    required this.deadline,
    required this.createdAt,
    this.workplaceId,
  });

  final String id;
  final String title;
  final int targetMinor;
  final DateTime deadline;
  final String? workplaceId;
  final DateTime createdAt;

  FinancialGoal copyWith({
    String? title,
    int? targetMinor,
    DateTime? deadline,
    String? workplaceId,
    bool clearWorkplaceId = false,
  }) => FinancialGoal(
    id: id,
    title: title ?? this.title,
    targetMinor: targetMinor ?? this.targetMinor,
    deadline: deadline ?? this.deadline,
    workplaceId: clearWorkplaceId ? null : workplaceId ?? this.workplaceId,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'targetMinor': targetMinor,
    'deadline': deadline.toIso8601String(),
    if (workplaceId != null) 'workplaceId': workplaceId,
    'createdAt': createdAt.toIso8601String(),
  };

  factory FinancialGoal.fromJson(Map<String, dynamic> json) => FinancialGoal(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    targetMinor: _intFromJson(json['targetMinor']),
    deadline: _parseDateTimeSafe(json['deadline']),
    workplaceId: json['workplaceId'] as String?,
    createdAt: _parseDateTimeSafe(json['createdAt']),
  );
}

class Expense {
  const Expense({
    required this.id,
    required this.date,
    required this.category,
    required this.amountMinor,
    required this.comment,
    required this.createdAt,
    required this.updatedAt,
    this.workplaceId,
  });

  final String id;
  final DateTime date;
  final ExpenseCategory category;
  final int amountMinor;
  final String comment;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? workplaceId;

  Expense copyWith({
    DateTime? date,
    ExpenseCategory? category,
    int? amountMinor,
    String? comment,
    DateTime? updatedAt,
    String? workplaceId,
    bool clearWorkplaceId = false,
  }) => Expense(
    id: id,
    date: date ?? this.date,
    category: category ?? this.category,
    amountMinor: amountMinor ?? this.amountMinor,
    comment: comment ?? this.comment,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    workplaceId: clearWorkplaceId ? null : workplaceId ?? this.workplaceId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'category': category.name,
    'amountMinor': amountMinor,
    'comment': comment,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (workplaceId != null) 'workplaceId': workplaceId,
  };

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
    id: json['id']?.toString() ?? '',
    date: _parseDateTimeSafe(json['date']),
    category: ExpenseCategory.values.byNameOr(
      json['category'] as String?,
      ExpenseCategory.other,
    ),
    amountMinor: _intFromJson(json['amountMinor']),
    comment: json['comment']?.toString() ?? '',
    createdAt: _parseDateTimeSafe(json['createdAt']),
    updatedAt: _parseDateTimeSafe(json['updatedAt']),
    workplaceId: json['workplaceId'] as String?,
  );
}

class AppState {
  const AppState({
    required this.settings,
    required this.schedule,
    required this.payment,
    required this.colleagues,
    required this.shifts,
    this.payouts = const [],
    this.workplaces = const [],
    this.goals = const [],
    this.expenses = const [],
    this.recurringExpenses = const [],
  });

  final AppSettings settings;
  final Schedule schedule;
  final PaymentSettings payment;
  final List<Colleague> colleagues;
  final List<Shift> shifts;
  final List<Payout> payouts;
  final List<Workplace> workplaces;
  final List<FinancialGoal> goals;
  final List<Expense> expenses;
  final List<RecurringExpenseRule> recurringExpenses;

  factory AppState.initial() {
    final now = DateTime.now();
    return AppState(
      settings: AppSettings(
        language: AppLanguage.russian,
        currency: Currency.rub,
        themeMode: AppThemeMode.standard,
        onboardingComplete: false,
        notificationsEnabled: true,
      ),
      schedule: Schedule(
        type: ScheduleType.twoTwo,
        anchorDate: DateTime(now.year, now.month, now.day),
        weekdays: const {
          DateTime.monday,
          DateTime.tuesday,
          DateTime.wednesday,
          DateTime.thursday,
          DateTime.friday,
        },
        start: const WorkTime(9, 0),
        end: const WorkTime(21, 0),
      ),
      payment: const PaymentSettings(
        dailyRateMinor: 300000,
        revenuePercent: 5,
        advanceDay: 30,
        salaryDay: 15,
        advancePercent: 30,
      ),
      colleagues: const [],
      shifts: const [],
      payouts: const [],
      workplaces: const [],
      goals: const [],
      expenses: const [],
      recurringExpenses: const [],
    );
  }

  AppState copyWith({
    AppSettings? settings,
    Schedule? schedule,
    PaymentSettings? payment,
    List<Colleague>? colleagues,
    List<Shift>? shifts,
    List<Payout>? payouts,
    List<Workplace>? workplaces,
    List<FinancialGoal>? goals,
    List<Expense>? expenses,
    List<RecurringExpenseRule>? recurringExpenses,
  }) => AppState(
    settings: settings ?? this.settings,
    schedule: schedule ?? this.schedule,
    payment: payment ?? this.payment,
    colleagues: colleagues ?? this.colleagues,
    shifts: shifts ?? this.shifts,
    payouts: payouts ?? this.payouts,
    workplaces: workplaces ?? this.workplaces,
    goals: goals ?? this.goals,
    expenses: expenses ?? this.expenses,
    recurringExpenses: recurringExpenses ?? this.recurringExpenses,
  );

  Map<String, dynamic> toJson() => {
    'schemaVersion': 4,
    'settings': settings.toJson(),
    'schedule': schedule.toJson(),
    'payment': payment.toJson(),
    'colleagues': colleagues.map((item) => item.toJson()).toList(),
    'shifts': shifts.map((item) => item.toJson()).toList(),
    'payouts': payouts.map((item) => item.toJson()).toList(),
    'workplaces': workplaces.map((item) => item.toJson()).toList(),
    'goals': goals.map((item) => item.toJson()).toList(),
    'expenses': expenses.map((item) => item.toJson()).toList(),
    'recurringExpenses':
        recurringExpenses.map((item) => item.toJson()).toList(),
  };

  String toBackupJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory AppState.fromJson(Map<String, dynamic> json) {
    final version = json['schemaVersion'];
    if (version != 1 && version != 2 && version != 3 && version != 4) {
      throw const FormatException('Unsupported backup version.');
    }
    final settingsRaw = json['settings'];
    final scheduleRaw = json['schedule'];
    final paymentRaw = json['payment'];
    if (settingsRaw is! Map || scheduleRaw is! Map || paymentRaw is! Map) {
      throw const FormatException('Invalid top-level backup sections.');
    }
    return AppState(
      settings: AppSettings.fromJson(Map<String, dynamic>.from(settingsRaw)),
      schedule: Schedule.fromJson(Map<String, dynamic>.from(scheduleRaw)),
      payment: PaymentSettings.fromJson(Map<String, dynamic>.from(paymentRaw)),
      colleagues: List<Colleague>.unmodifiable(
        (json['colleagues'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Colleague.fromJson(Map<String, dynamic>.from(item))),
      ),
      shifts: List<Shift>.unmodifiable(
        (json['shifts'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Shift.fromJson(Map<String, dynamic>.from(item))),
      ),
      payouts: List<Payout>.unmodifiable(
        (json['payouts'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Payout.fromJson(Map<String, dynamic>.from(item))),
      ),
      workplaces: List<Workplace>.unmodifiable(
        (json['workplaces'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Workplace.fromJson(Map<String, dynamic>.from(item))),
      ),
      goals: List<FinancialGoal>.unmodifiable(
        (json['goals'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(
              (item) => FinancialGoal.fromJson(Map<String, dynamic>.from(item)),
            ),
      ),
      expenses: List<Expense>.unmodifiable(
        (json['expenses'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Expense.fromJson(Map<String, dynamic>.from(item))),
      ),
      recurringExpenses: List<RecurringExpenseRule>.unmodifiable(
        (json['recurringExpenses'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(
              (item) => RecurringExpenseRule.fromJson(
                Map<String, dynamic>.from(item),
              ),
            ),
      ),
    );
  }
}
