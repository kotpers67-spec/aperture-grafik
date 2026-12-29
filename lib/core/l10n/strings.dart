import '../../domain/models.dart';

class Strings {
  const Strings(this.language);
  final AppLanguage language;

  bool get isRu => language == AppLanguage.russian;
  String get appName => 'Aperture Grafik';
  String get home => isRu ? 'Главная' : 'Home';
  String get calendar => isRu ? 'Календарь' : 'Calendar';
  String get statistics => isRu ? 'Статистика' : 'Statistics';
  String get profile => isRu ? 'Профиль' : 'Profile';
  String get completeDay => isRu ? 'Завершить смену' : 'Complete shift';
  String get revenue => isRu ? 'Выручка' : 'Revenue';
  String get earnings => isRu ? 'Заработок' : 'Earnings';
  String get save => isRu ? 'Сохранить' : 'Save';
  String get cancel => isRu ? 'Отмена' : 'Cancel';
  String get add => isRu ? 'Добавить' : 'Add';
  String get advance => isRu ? 'Аванс' : 'Advance';
  String get salary => isRu ? 'Зарплата' : 'Salary';
  String get payouts => isRu ? 'Выплаты' : 'Payouts';
  String get addPayout => isRu ? 'Внести выплату' : 'Add payout';
  String get payoutHistory => isRu ? 'История выплат' : 'Payout history';
  String get earnedSinceLastPayout => isRu ? 'Заработано с последней выплаты' : 'Earned since last payout';
  String get expectedNextPayout => isRu ? 'К следующей выплате' : 'Next payout expected';
  String get todayIsPayoutDay => isRu ? 'Сегодня день выплаты!' : 'Today is payout day!';
  String get todayIsAdvanceDay =>
      isRu ? 'Сегодня день аванса!' : 'Today is advance day!';
  String get todayIsSalaryDay =>
      isRu ? 'Сегодня день зарплаты!' : 'Today is salary day!';
  String get perHour => isRu ? '/ч' : '/h';
  String get languageDialogTitle => isRu ? 'Язык' : 'Language';
  String get scheduleTitle => isRu ? 'График' : 'Schedule';
  String get colleaguesTitle => isRu ? 'Коллеги' : 'Colleagues';
  String get colleagueNameHint => isRu ? 'Имя коллеги' : 'Colleague name';
  String get startLabel => isRu ? 'Начало' : 'Start';
  String get endLabel => isRu ? 'Конец' : 'End';
  String get plannedDate => isRu ? 'Плановая дата' : 'Target date';
  String get estimatedAmount => isRu ? 'Расчётная сумма' : 'Estimated amount';
  String timeRemaining(String eta) =>
      isRu ? 'Осталось ~$eta' : '~$eta remaining';
  String unrecordedPayoutTooltip(PayoutKind kind) => kind == PayoutKind.advance
      ? (isRu
            ? 'Аванс не внесён — нажмите для деталей'
            : 'Advance not recorded — tap for details')
      : (isRu
            ? 'Зарплата не внесена — нажмите для деталей'
            : 'Salary not recorded — tap for details');
  String unrecordedPayoutTitle(PayoutKind kind, String monthName) =>
      kind == PayoutKind.advance
      ? (isRu
            ? 'Вы не внесли аванс за $monthName'
            : 'Advance not recorded for $monthName')
      : (isRu
            ? 'Вы не внесли зарплату за $monthName'
            : 'Salary not recorded for $monthName');
  String unrecordedPayoutExplanation(PayoutKind kind) =>
      kind == PayoutKind.advance
      ? (isRu
            ? 'Пока аванс не внесён, он показан отдельно рядом с зарплатой. После внесения записи «+ аванс» исчезнет, и останется только сумма зарплаты.'
            : 'Until the advance is recorded, it is shown separately next to salary. Once recorded, "+ advance" will disappear and only the salary will remain.')
      : (isRu
            ? 'Пока зарплата за прошлый месяц не внесена, она показана отдельно рядом с авансом. После внесения записи «+ зарплата» исчезнет.'
            : 'Until the previous month salary is recorded, it is shown separately next to the advance. Once recorded, "+ salary" will disappear.');
  String recordPayoutAction(PayoutKind kind) => kind == PayoutKind.advance
      ? (isRu ? 'Внести аванс' : 'Record advance')
      : (isRu ? 'Внести зарплату' : 'Record salary');
  String get payoutDate => isRu ? 'Дата выплаты' : 'Payout date';
  String get payoutAmount => isRu ? 'Сумма выплаты' : 'Payout amount';
  String get payoutKind => isRu ? 'Тип выплаты' : 'Payout type';
  String get noPayoutsYet => isRu ? 'Выплат пока не внесено' : 'No payouts recorded yet';
  String get advanceDayLabel => isRu ? 'День аванса' : 'Advance day';
  String get salaryDayLabel => isRu ? 'День зарплаты' : 'Salary day';
  String get additional => isRu ? 'Дополнительно' : 'Additional';
  String get customPercentLabel => isRu ? 'Коэффициент дня (%)' : 'Day coefficient (%)';
  String get customDailyRateLabel => isRu ? 'Ставка за этот день' : 'Day rate';
  String customDailyRateLabelFor(Currency currency) =>
      isRu ? 'Ставка за этот день (${currency.symbol})' : 'Day rate (${currency.symbol})';
  String get manualEarningsLabel =>
      isRu ? 'Любая сумма за этот день' : 'Any amount for this day';
  String manualEarningsLabelFor(Currency currency) => isRu
      ? 'Любая сумма за этот день (${currency.symbol})'
      : 'Any amount for this day (${currency.symbol})';
  String amountWithCurrency(String label, Currency currency) =>
      '$label (${currency.symbol})';
  String get revenueRequiredForPercentNotice => isRu
      ? 'Для коэффициента обязательно укажите выручку'
      : 'Revenue is required for the coefficient';
  String get shiftTotalEarnings => isRu ? 'Итого за этот день' : 'Total for this day';
  String get checkUpdates => isRu ? 'Проверить обновления' : 'Check for updates';
  String get checkingUpdates => isRu ? 'Проверка обновлений...' : 'Checking for updates...';
  String get updateAvailable => isRu ? 'Доступно обновление' : 'Update available';
  String get appUpToDate => isRu ? 'У вас установлена последняя версия' : 'App is up to date';
  String get downloadAndInstall => isRu ? 'Скачать и обновить' : 'Download & update';
  String get downloadingUpdate => isRu ? 'Загрузка обновления...' : 'Downloading update...';
  String get updateFailed => isRu ? 'Не удалось загрузить обновление' : 'Failed to download update';
  String get newVersion => isRu ? 'Новая версия' : 'New version';
  String get currentVersion => isRu ? 'Текущая версия' : 'Current version';
  String get payoutNotifications => isRu ? 'Напоминания о выплатах' : 'Payout reminders';
  String get payoutNotificationsSubtitle => isRu
      ? 'В день аванса и ЗП в 10:00 и накануне в 18:00'
      : 'On advance & salary day at 10:00 and the day before at 18:00';
  String get rateApp => isRu ? 'Оценить проект' : 'Rate the project';
  String get rateAppSubtitle => isRu
      ? 'Поставить звезду на GitHub или GitLab ⭐'
      : 'Star on GitHub or GitLab ⭐';
  String get rateDialogTitle => isRu ? 'Оцените Aperture Grafik' : 'Rate Aperture Grafik';
  String get rateDialogSubtitle => isRu
      ? 'Ваша оценка и звёзды в репозиториях помогают развивать проект!'
      : 'Your rating and stars in repositories help improve the project!';
  String get starOnGitHub => isRu ? 'Поставить ⭐ на GitHub' : 'Star ⭐ on GitHub';
  String get starOnGitLab => isRu ? 'Поставить ⭐ на GitLab' : 'Star ⭐ on GitLab';
  String get feedbackOnGitHub => isRu ? 'Предложить идею / багрепорт' : 'Suggest feature / bug report';
  String get ratingHighNotice => isRu
      ? 'Спасибо за высокую оценку! Поддержите проект звёздочкой в репозитории:'
      : 'Thank you for the high rating! Support the project with a star:';
  String get ratingLowNotice => isRu
      ? 'Спасибо за честность! Расскажите, чего не хватает или напишите нам:'
      : 'Thank you for your honesty! Let us know what to improve:';
  String get workedHours => isRu ? 'Отработано часов' : 'Hours worked';
  String hoursLabel(double h) {
    final rounded = h.toStringAsFixed(1);
    return isRu ? '$rounded ч' : '${rounded}h';
  }

  String get trackRevenueLabel =>
      isRu ? 'Учитывать выручку и %' : 'Track revenue & %';
  String get trackRevenueSubtitle => isRu
      ? 'Включает ввод выручки со смен и процент от кассы'
      : 'Enables shift revenue and percent bonus';
  String get advanceModeLabel =>
      isRu ? 'Режим расчета аванса' : 'Advance formula mode';
  String get modePercent => isRu ? 'Процент от месяца' : 'Month percentage';
  String get modeShiftsWorked => isRu
      ? 'По сменам (до дня аванса)'
      : 'By shifts worked (up to advance day)';
  String get modeFixedAmount =>
      isRu ? 'Фиксированная сумма' : 'Fixed amount';
  String get modeHourly => isRu ? 'Почасовая ставка' : 'Hourly rate';
  String get fixedAdvanceLabel =>
      isRu ? 'Фиксированный аванс' : 'Fixed advance';
  String get hourlyRateLabel => isRu ? 'Ставка в час' : 'Hourly rate';
  String get salaryModeLabel =>
      isRu ? 'Модель оплаты смены' : 'Shift pay model';
  String get salaryModeDaily =>
      isRu ? 'Оклад за смену' : 'Shift flat rate';
  String get salaryModeHourly =>
      isRu ? 'Почасовая оплата (часы × ставка)' : 'Hourly rate (hours × rate)';
  String salaryModeHourlyFor(Currency currency) => isRu
      ? 'Почасовая оплата (часы × ${currency.symbol}/ч)'
      : 'Hourly rate (hours × ${currency.symbol}/h)';
  String get salaryModeCombined =>
      isRu ? 'Оклад + почасовая' : 'Base rate + hourly';
  String get salaryModeCustomFormula =>
      isRu ? 'Своя формула' : 'Custom formula';
  String salaryModeName(SalaryCalculationMode mode) => switch (mode) {
    SalaryCalculationMode.daily => salaryModeDaily,
    SalaryCalculationMode.hourly => salaryModeHourly,
    SalaryCalculationMode.combined => salaryModeCombined,
    SalaryCalculationMode.customFormula => salaryModeCustomFormula,
  };
  String get customHourlyRateLabel =>
      isRu ? 'Своя ставка в час' : 'Shift hourly rate';
  String customHourlyRateLabelFor(Currency currency) => isRu
      ? 'Своя ставка в час (${currency.symbol}/ч)'
      : 'Shift hourly rate (${currency.symbol}/h)';
  String get mySchedule => isRu ? 'Мой график' : 'My schedule';
  String get workShiftsKeptSimple =>
      isRu ? 'Смены и график — спокойно и по делу' : 'Work shifts, kept simple';
  String get scheduleSummarySub => isRu
      ? 'График, смены, расчет зарплаты и аванса под рукой.'
      : 'Your schedule, shifts, salary, and earnings in one place.';
  String get shiftTimeAndTeam =>
      isRu ? 'Время и состав смены' : 'Shift time and team';
  String get shiftTimeTeamRevenue =>
      isRu ? 'Время, команда и выручка за день' : 'Time, team, and today’s revenue';

  // --- 6 Design Styles ---
  String designStyleName(AppDesignStyle style) => switch (style) {
    AppDesignStyle.swiss => isRu ? 'Швейцарский' : 'Swiss',
    AppDesignStyle.liquidGlass => isRu ? 'Жидкое стекло' : 'Liquid Glass',
    AppDesignStyle.skeuomorphism => isRu ? 'Скевоморфизм' : 'Skeuomorphism',
    AppDesignStyle.neumorphism => isRu ? 'Неоморфизм' : 'Neumorphism',
    AppDesignStyle.neobrutalism => isRu ? 'Необрутализм' : 'Neobrutalism',
    AppDesignStyle.claymorphism => isRu ? 'Клейморфизм' : 'Claymorphism',
  };

  String designStyleDescription(AppDesignStyle style) => switch (style) {
    AppDesignStyle.swiss => isRu
        ? 'Сетка, чёткие линии и табличные цифры'
        : 'Crisp grid, hairlines, and tabular precision',
    AppDesignStyle.liquidGlass => isRu
        ? 'Матовое преломление и мягкие блики'
        : 'Frosted refraction and specular depth',
    AppDesignStyle.skeuomorphism => isRu
        ? 'Тактильные фаски и глубина поверхностей'
        : 'Beveled rims and tactile depth',
    AppDesignStyle.neumorphism => isRu
        ? 'Мягкий рельеф с двойным светом'
        : 'Soft extruded relief with dual lighting',
    AppDesignStyle.neobrutalism => isRu
        ? 'Жирный контур и жёсткая смещённая тень'
        : 'Bold ink borders and hard offset shadows',
    AppDesignStyle.claymorphism => isRu
        ? 'Объёмная матовая пластика и упругий отклик'
        : 'Plush matte volume and bouncy physics',
  };

  // --- App Modules (Feature Flags) ---
  String get appModulesTitle => isRu ? 'Модули приложения' : 'App modules';
  String get appModulesSubtitle => isRu
      ? 'Включайте только нужные инструменты'
      : 'Enable only the tools you need';
  String get moduleReportsAndTax =>
      isRu ? 'Отчёты PDF/CSV и налоги' : 'PDF/CSV reports & taxes';
  String get moduleGoals => isRu ? 'Финансовые цели' : 'Financial goals';
  String get moduleMultiWorkplace =>
      isRu ? 'Несколько работ / точек' : 'Multiple workplaces';
  String get moduleAbsencesAndOvertime => isRu
      ? 'Отсутствия, чаевые и коэффициенты'
      : 'Absences, tips & multipliers';
  String get moduleSecurityAndPrivacy =>
      isRu ? 'PIN-код, биометрия и скрытие сумм' : 'PIN lock, biometrics & privacy';

  // --- Reports (PDF / CSV) ---
  String get exportReport => isRu ? 'Экспорт отчёта' : 'Export report';
  String get exportPdfPayslip =>
      isRu ? 'Расчётный листок (PDF)' : 'Payslip (PDF)';
  String get exportCsvTable =>
      isRu ? 'Таблица смен (CSV / Excel)' : 'Shifts table (CSV / Excel)';
  String get reportPeriod => isRu ? 'Период отчёта' : 'Report period';
  String get reportReady => isRu ? 'Отчёт сформирован' : 'Report generated';

  // --- Taxes ---
  String get taxSettingsTitle => isRu ? 'Налоговый режим' : 'Tax mode';
  String taxModeName(TaxMode mode) => switch (mode) {
    TaxMode.none => isRu ? 'Без налога' : 'No tax',
    TaxMode.ndfl13 => isRu ? 'НДФЛ 13%' : 'Income tax 13%',
    TaxMode.selfEmployed4 => isRu ? 'Самозанятый 4%' : 'Self-employed 4%',
    TaxMode.selfEmployed6 => isRu ? 'Самозанятый 6%' : 'Self-employed 6%',
    TaxMode.custom => isRu ? 'Своя ставка' : 'Custom rate',
  };
  String get customTaxPercentLabel =>
      isRu ? 'Ставка налога (%)' : 'Tax rate (%)';
  String get pricesAreNetLabel =>
      isRu ? 'Ставка указана на руки (Net)' : 'Rates are net (take-home)';
  String get grossAmount => isRu ? 'Начислено (Gross)' : 'Gross';
  String get taxAmount => isRu ? 'Налог' : 'Tax';
  String get netAmount => isRu ? 'На руки (Net)' : 'Net';

  // --- Financial Goals ---
  String get goalsTitle => isRu ? 'Финансовые цели' : 'Financial goals';
  String get addGoal => isRu ? 'Новая цель' : 'New goal';
  String get goalTitleLabel => isRu ? 'Название цели' : 'Goal title';
  String get goalTargetLabel => isRu ? 'Целевая сумма' : 'Target amount';
  String get goalDeadlineLabel => isRu ? 'Срок (дедлайн)' : 'Deadline';
  String get goalCompleted => isRu ? 'Цель достигнута!' : 'Goal reached!';
  String goalRemainingShifts(int count) =>
      isRu ? 'Осталось смен: $count' : 'Shifts left: $count';
  String goalNeededPerShift(String amount) =>
      isRu ? 'Нужно за смену: $amount' : 'Needed per shift: $amount';

  // --- Multi-Workplace ---
  String get workplacesTitle =>
      isRu ? 'Работы и точки' : 'Workplaces & locations';
  String get addWorkplace => isRu ? 'Добавить точку' : 'Add workplace';
  String get workplaceNameLabel =>
      isRu ? 'Название точки' : 'Workplace name';
  String get allWorkplaces => isRu ? 'Все точки' : 'All workplaces';
  String get activeWorkplace => isRu ? 'Активная точка' : 'Active workplace';

  // --- Shift Kinds (Absences) ---
  String shiftKindName(ShiftKind kind) => switch (kind) {
    ShiftKind.scheduled => isRu ? 'По графику' : 'Scheduled',
    ShiftKind.extra => isRu ? 'Доп. смена' : 'Extra shift',
    ShiftKind.sickLeave => isRu ? 'Больничный' : 'Sick leave',
    ShiftKind.vacation => isRu ? 'Отпуск' : 'Vacation',
    ShiftKind.dayOff => isRu ? 'Отгул' : 'Day off',
    ShiftKind.swap => isRu ? 'Обмен сменой' : 'Shift swap',
    ShiftKind.missed => isRu ? 'Пропуск' : 'Missed',
  };

  // --- Overtime, Tips, Bonuses, Penalties, Breaks ---
  String get breakMinutesLabel =>
      isRu ? 'Перерыв (мин)' : 'Break (min)';
  String get tipsLabel => isRu ? 'Чаевые' : 'Tips';
  String get bonusLabel => isRu ? 'Премия / доплата' : 'Bonus';
  String get penaltyLabel => isRu ? 'Штраф / удержание' : 'Penalty / deduction';
  String get rateMultiplierLabel =>
      isRu ? 'Коэффициент ставки (×)' : 'Rate multiplier (×)';
  String get nightShiftLabel => isRu ? 'Ночная смена' : 'Night shift';
  String get holidayShiftLabel => isRu ? 'Праздничный день' : 'Holiday shift';
  String get overtimeThresholdLabel =>
      isRu ? 'Порог переработки (ч)' : 'Overtime threshold (h)';
  String get overtimeMultiplierLabel =>
      isRu ? 'Коэф. переработки (×)' : 'Overtime multiplier (×)';
  String get holidayMultiplierLabel =>
      isRu ? 'Коэф. праздника (×)' : 'Holiday multiplier (×)';
  String get nightBonusPercentLabel =>
      isRu ? 'Ночная надбавка (%)' : 'Night bonus (%)';

  // --- Security & Privacy ---
  String get securityTitle => isRu ? 'Безопасность и приватность' : 'Security & privacy';
  String get privacyHiddenLabel =>
      isRu ? 'Скрывать суммы на экранах' : 'Hide amounts on screens';
  String get appLockLabel => isRu ? 'Блокировка PIN-кодом' : 'PIN lock';
  String get biometricsLabel =>
      isRu ? 'Вход по биометрии' : 'Unlock with biometrics';
  String get enterPinTitle => isRu ? 'Введите PIN-код' : 'Enter PIN';
  String get setupPinTitle => isRu ? 'Установите PIN-код' : 'Set PIN';
  String get wrongPinError => isRu ? 'Неверный PIN-код' : 'Incorrect PIN';
  String get unlockWithBiometrics =>
      isRu ? 'Разблокировать биометрией' : 'Unlock with biometrics';

  // --- Schedule Types ---
  String scheduleTypeName(ScheduleType type) => switch (type) {
    ScheduleType.threeThree => '3/3',
    ScheduleType.twoTwo => '2/2',
    ScheduleType.fiveTwo => '5/2',
    ScheduleType.weekdays => isRu ? 'По дням недели' : 'Weekdays',
    ScheduleType.oneTwo => '1/2',
    ScheduleType.oneThree => isRu ? '1/3 (сутки)' : '1/3 (24h/72h)',
    ScheduleType.twoTwoThree => isRu ? '2/2/3 (Панама)' : '2/2/3 (Panama)',
    ScheduleType.fourTwo => '4/2',
    ScheduleType.customCycle => isRu ? 'Свой цикл N/M' : 'Custom cycle N/M',
    ScheduleType.manual => isRu ? 'Плавающий (вручную)' : 'Flexible (manual)',
  };

  String scheduleTypeDescription(ScheduleType type) => switch (type) {
    ScheduleType.threeThree => isRu
        ? '3 рабочих дня через 3 выходных'
        : '3 days on, 3 days off',
    ScheduleType.twoTwo => isRu
        ? '2 рабочих дня через 2 выходных'
        : '2 days on, 2 days off',
    ScheduleType.fiveTwo => isRu
        ? '5 рабочих дней через 2 выходных'
        : '5 days on, 2 days off',
    ScheduleType.weekdays => isRu
        ? 'Фиксированные дни недели'
        : 'Fixed days of the week',
    ScheduleType.oneTwo => isRu
        ? '1 рабочий день через 2 выходных'
        : '1 day on, 2 days off',
    ScheduleType.oneThree => isRu
        ? 'Суточный цикл: 1 через 3'
        : '1 day on, 3 days off',
    ScheduleType.twoTwoThree => isRu
        ? '14-дневный цикл: 2/2/3/2/2/3'
        : '14-day Panama rotation: 2/2/3/2/2/3',
    ScheduleType.fourTwo => isRu
        ? '4 рабочих дня через 2 выходных'
        : '4 days on, 2 days off',
    ScheduleType.customCycle => isRu
        ? 'Произвольное число рабочих и выходных дней'
        : 'Custom work and rest day count',
    ScheduleType.manual => isRu
        ? 'Без авто-графика — смены добавляются вручную'
        : 'No auto-schedule — shifts added manually',
  };

  String get customWorkDaysLabel => isRu ? 'Рабочих дней' : 'Work days';
  String get customRestDaysLabel => isRu ? 'Выходных дней' : 'Rest days';
  String customCyclePattern(int workDays, int restDays) =>
      '$workDays/$restDays';

  // --- Payout Cycles & Weekend Shift ---
  String get payoutCycleLabel =>
      isRu ? 'Периодичность выплат' : 'Payout cycle';
  String payoutCycleName(PayoutCycle cycle) => switch (cycle) {
    PayoutCycle.twiceMonthly => isRu ? '2 раза в месяц' : 'Twice a month',
    PayoutCycle.daily => isRu ? 'Ежедневно' : 'Daily',
    PayoutCycle.weekly => isRu ? 'Еженедельно' : 'Weekly',
    PayoutCycle.biweekly => isRu ? 'Раз в 2 недели' : 'Every 2 weeks',
    PayoutCycle.monthly => isRu ? '1 раз в месяц' : 'Monthly',
  };
  String payoutCycleDescription(PayoutCycle cycle) => switch (cycle) {
    PayoutCycle.twiceMonthly => isRu
        ? 'Аванс и зарплата по выбранным числам месяца'
        : 'Advance and salary on selected days of month',
    PayoutCycle.daily => isRu
        ? 'Расчёт по итогам каждой отработанной смены'
        : 'Settlement after each worked shift',
    PayoutCycle.weekly => isRu
        ? 'Выплата каждую неделю в выбранный день'
        : 'Payout every week on selected weekday',
    PayoutCycle.biweekly => isRu
        ? 'Выплата каждые 14 дней от даты отсчёта'
        : 'Payout every 14 days from anchor date',
    PayoutCycle.monthly => isRu
        ? 'Единая выплата раз в месяц без аванса'
        : 'Single monthly payout without advance',
  };
  String get shiftWeekendPayoutLabel => isRu
      ? 'Переносить с выходных на пятницу'
      : 'Shift weekend payouts to Friday';
  String get shiftWeekendPayoutSubtitle => isRu
      ? 'Если дата выплаты выпадает на субботу или воскресенье'
      : 'When a scheduled payout falls on Saturday or Sunday';
  String get payoutWeekdayLabel =>
      isRu ? 'День недели выплаты' : 'Payout weekday';

  // --- Formula Builder ---
  String get formulaBuilderTitle =>
      isRu ? 'Конструктор формулы' : 'Formula builder';
  String get formulaExpressionLabel =>
      isRu ? 'Формула расчёта смены' : 'Shift pay formula';
  String get formulaExpressionHint => isRu
      ? 'Напр.: daily + if(rev > 30000, rev * 0.08, rev * 0.05)'
      : 'E.g.: daily + if(rev > 30000, rev * 0.08, rev * 0.05)';
  String get formulaPresetsLabel =>
      isRu ? 'Готовые шаблоны' : 'Formula presets';
  String get formulaVariablesLabel => isRu ? 'Переменные' : 'Variables';
  String get formulaFunctionsLabel => isRu ? 'Функции' : 'Functions';
  String get formulaLivePreviewLabel =>
      isRu ? 'Предпросмотр расчёта' : 'Live preview';
  String get formulaValidStatus =>
      isRu ? 'Формула корректна' : 'Formula is valid';
  String get formulaErrorPrefix =>
      isRu ? 'Ошибка в формуле' : 'Formula error';
  String formulaVariableDescription(String variable) => switch (variable) {
    'daily' => isRu ? 'Ставка за смену' : 'Daily rate',
    'hourly' => isRu ? 'Ставка в час' : 'Hourly rate',
    'hours' => isRu ? 'Отработанные часы' : 'Hours worked',
    'rev' => isRu ? 'Выручка смены' : 'Shift revenue',
    'revPercent' => isRu ? 'Процент от выручки' : 'Revenue percent',
    'tips' => isRu ? 'Чаевые' : 'Tips',
    'bonus' => isRu ? 'Премия' : 'Bonus',
    'penalty' => isRu ? 'Штраф / удержание' : 'Penalty / deduction',
    'mult' => isRu ? 'Коэффициент ставки' : 'Rate multiplier',
    'tax' => isRu ? 'Ставка налога (%)' : 'Tax rate (%)',
    'isHoliday' => isRu ? 'Праздничный день (1/0)' : 'Holiday flag (1/0)',
    'isNight' => isRu ? 'Ночная смена (1/0)' : 'Night shift flag (1/0)',
    'shifts' => isRu ? 'Число смен' : 'Shift count',
    _ => variable,
  };

  // --- Launcher Icons & Widget Style Sync ---
  String get launcherIconTitle => isRu ? 'Иконка приложения' : 'App icon';
  String get launcherIconSubtitle => isRu
      ? 'Выберите стиль значка на рабочем столе'
      : 'Choose the home screen icon style';
  String launcherIconName(LauncherIconStyle icon) => switch (icon) {
    LauncherIconStyle.swiss => isRu ? 'Швейцарская' : 'Swiss',
    LauncherIconStyle.swissPaper => isRu ? 'Швейцарская бумага' : 'Swiss Paper',
    LauncherIconStyle.liquidGlass => isRu ? 'Жидкое стекло' : 'Liquid Glass',
    LauncherIconStyle.braun => 'Braun',
    LauncherIconStyle.neobrutal => isRu ? 'Необрутализм' : 'Neobrutal',
    LauncherIconStyle.clay => isRu ? 'Клейморфизм' : 'Clay',
  };
  String launcherIconDescription(LauncherIconStyle icon) => switch (icon) {
    LauncherIconStyle.swiss => isRu
        ? 'Тёмный фон, контрастная типографика'
        : 'Dark slate base with crisp typography',
    LauncherIconStyle.swissPaper => isRu
        ? 'Светлая бумага и строгая геометрия'
        : 'Light paper surface with geometric mark',
    LauncherIconStyle.liquidGlass => isRu
        ? 'Прозрачное стекло и мягкий блик'
        : 'Translucent glass and specular glow',
    LauncherIconStyle.braun => isRu
        ? 'Индустриальный минимализм с оранжевым акцентом'
        : 'Industrial minimalism with orange accent',
    LauncherIconStyle.neobrutal => isRu
        ? 'Смелый контур и кислотный акцент'
        : 'Bold ink border and vivid accent',
    LauncherIconStyle.clay => isRu
        ? 'Мягкий объём и пастельная глубина'
        : 'Soft matte volume and pastel depth',
  };

  String get widgetStyleTitle => isRu ? 'Стиль виджета' : 'Widget style';
  String get widgetDarkFollowAppLabel => isRu
      ? 'Тёмная тема виджета как в приложении'
      : 'Widget dark mode follows app';
  String widgetStyleSyncName(WidgetStyleSync style) => switch (style) {
    WidgetStyleSync.followApp => isRu ? 'Как в приложении' : 'Follow app style',
    WidgetStyleSync.swiss => isRu ? 'Швейцарский' : 'Swiss',
    WidgetStyleSync.liquidGlass => isRu ? 'Жидкое стекло' : 'Liquid Glass',
    WidgetStyleSync.skeuomorphism => isRu ? 'Скевоморфизм' : 'Skeuomorphism',
    WidgetStyleSync.neumorphism => isRu ? 'Неоморфизм' : 'Neumorphism',
    WidgetStyleSync.neobrutalism => isRu ? 'Необрутализм' : 'Neobrutalism',
    WidgetStyleSync.claymorphism => isRu ? 'Клейморфизм' : 'Claymorphism',
  };

  // --- What-If Simulator ---
  String get moduleSimulator =>
      isRu ? 'Симулятор смен' : 'What-If Simulator';
  String get simulatorTitle => isRu ? 'Симулятор смен' : 'What-If Simulator';
  String get simulatorSubtitle => isRu
      ? 'Выберите желаемые дни и сравните расчёт «Было / Станет»'
      : 'Pick desired days and compare Before / After payout impact';
  String get simulatorDesiredDays => isRu ? 'Желаемые дни' : 'Desired days';
  String get simulatorBeforeLabel => isRu ? 'Было' : 'Before';
  String get simulatorAfterLabel => isRu ? 'Станет' : 'After';
  String get simulatorDeltaLabel => isRu ? 'Разница' : 'Delta';
  String get simulatorApplyShifts =>
      isRu ? 'Применить в график' : 'Commit to schedule';
  String get simulatorClear => isRu ? 'Сбросить' : 'Reset';
  String get simulatorExpectedRevenue =>
      isRu ? 'Ожидаемая выручка за смену' : 'Expected shift revenue';
  String simulatorExpectedRevenueFor(Currency currency) => isRu
      ? 'Ожидаемая выручка за смену (${currency.symbol})'
      : 'Expected shift revenue (${currency.symbol})';

  // --- Live Shift Timer ---
  String get moduleTimer => isRu ? 'Таймер смены' : 'Live shift timer';
  String get startShift => isRu ? 'Начать смену' : 'Start shift';
  String get pauseShift => isRu ? 'Пауза' : 'Pause';
  String get resumeShift => isRu ? 'Продолжить' : 'Resume';
  String get finishShift => isRu ? 'Завершить смену' : 'Complete shift';
  String get timerRunningLabel => isRu ? 'Смена идёт' : 'Shift in progress';
  String get timerPausedLabel => isRu ? 'На паузе' : 'Paused';
  String get timerDiscardLabel => isRu ? 'Сбросить таймер' : 'Discard timer';

  // --- Recurring Expenses ---
  String get moduleRecurringExpenses =>
      isRu ? 'Регулярные расходы' : 'Recurring expenses';
  String get recurringExpensesTitle =>
      isRu ? 'Регулярные расходы' : 'Recurring expenses';
  String get addRecurringExpense => isRu ? 'Добавить правило' : 'Add rule';
  String get recurringFrequencyPerShift =>
      isRu ? 'За каждую смену' : 'Per shift';
  String get recurringFrequencyMonthly => isRu ? 'Раз в месяц' : 'Monthly';
  String recurringFrequencyName(RecurringExpenseFrequency frequency) =>
      switch (frequency) {
        RecurringExpenseFrequency.perShift => recurringFrequencyPerShift,
        RecurringExpenseFrequency.monthly => recurringFrequencyMonthly,
      };
  String get recurringDayOfMonthLabel => isRu ? 'День месяца' : 'Day of month';
  String get recurringRuleTitleLabel =>
      isRu ? 'Название расхода' : 'Expense title';
  String get recurringApplyNow =>
      isRu ? 'Начислить за месяц' : 'Apply for month';

  // --- Bulk Calendar Edit & Split Shifts ---
  String get bulkSelectMode => isRu ? 'Массовый выбор' : 'Multi-select';
  String bulkSelectedCount(int count) =>
      isRu ? 'Выбрано дней: $count' : 'Selected days: $count';
  String get bulkApplyAction => isRu ? 'Применить ко всем' : 'Apply to selected';
  String get bulkClearSelection => isRu ? 'Снять выделение' : 'Clear selection';
  String get splitShiftsDayTitle =>
      isRu ? 'Смены за день' : 'Shifts for this day';
  String get addAnotherShift =>
      isRu ? 'Добавить ещё смену' : 'Add another shift';
  String shiftsCountBadge(int count) =>
      isRu ? '$count см.' : '${count}x';

  // --- Revenue Tiers ---
  String get revenueTiersTitle => isRu ? 'Пороги выручки' : 'Revenue tiers';
  String get addRevenueTier => isRu ? 'Добавить порог' : 'Add tier';
  String nextTierProgressText(double percent, String remaining) => isRu
      ? 'До ${percent.toStringAsFixed(1)}% осталось $remaining'
      : '$remaining left to ${percent.toStringAsFixed(1)}%';

  String ordinalDay(int day) {
    if (isRu) return '$day-го';
    final mod100 = day % 100;
    if (mod100 >= 11 && mod100 <= 13) return '${day}th';
    return switch (day % 10) {
      1 => '${day}st',
      2 => '${day}nd',
      3 => '${day}rd',
      _ => '${day}th',
    };
  }

  // --- AQSI Online Sync & Offline/Online Separation ---
  String get aqsiSyncTitle =>
      isRu ? 'Онлайн-кабинет AQSI' : 'AQSI Online Sync';
  String get aqsiSyncSubtitle => isRu
      ? 'Синхронизация смен и начислений по ссылке'
      : 'Sync shifts and earnings via invite link';
  String get aqsiInviteUrlLabel =>
      isRu ? 'Ссылка-приглашение AQSI' : 'AQSI invite URL';
  String get aqsiInviteUrlHint => 'https://example.com/#invite=...';
  String get aqsiPasteFromClipboard => isRu ? 'Вставить' : 'Paste';
  String get aqsiConnectAndSync =>
      isRu ? 'Подключить и синхронизировать' : 'Connect & sync';
  String get aqsiSyncNow => isRu ? 'Обновить сейчас' : 'Sync now';
  String get aqsiAutoSyncOnLaunch =>
      isRu ? 'Автообновление при запуске' : 'Auto-sync on launch';
  String get aqsiWorkplaceTargetLabel =>
      isRu ? 'Точка для онлайн-смен' : 'Workplace for online shifts';
  String get aqsiManualJsonTitle =>
      isRu ? 'Импорт JSON вручную' : 'Manual JSON import';
  String get aqsiManualJsonHint =>
      isRu ? 'Вставьте JSON-ответ /me' : 'Paste /me JSON response';
  String get aqsiManualImportAction =>
      isRu ? 'Импортировать JSON' : 'Import JSON';
  String get aqsiDisconnect => isRu ? 'Отключить AQSI' : 'Disconnect AQSI';
  String get aqsiDisconnectTitle =>
      isRu ? 'Отключить онлайн-кабинет AQSI?' : 'Disconnect AQSI Online Sync?';
  String get aqsiDisconnectDesc => isRu
      ? 'Ваши офлайн-смены всегда сохраняются. Что сделать с загруженными онлайн-сменами?'
      : 'Your offline shifts are always preserved. What should happen to synced online shifts?';
  String get aqsiDisconnectKeepOnline =>
      isRu ? 'Отключить, оставить смены' : 'Disconnect & keep shifts';
  String get aqsiDisconnectRemoveOnline =>
      isRu ? 'Отключить и удалить онлайн-смены' : 'Disconnect & remove online shifts';
  String get aqsiConnectedStatus => isRu ? 'Подключено' : 'Connected';
  String get aqsiNotConnectedStatus => isRu ? 'Не подключено' : 'Not connected';
  String get aqsiStaleBadge => isRu ? 'Устарело' : 'Stale';
  String get aqsiDemoBadge => isRu ? 'Демо' : 'Demo';
  String aqsiLastSyncLabel(String formatted) =>
      isRu ? 'Обновлено: $formatted' : 'Last sync: $formatted';
  String get aqsiInvalidInviteError => isRu
      ? 'Укажите корректную HTTPS-ссылку с параметром #invite='
      : 'Enter a valid HTTPS URL with #invite=';
  String get aqsiSessionExpiredError => isRu
      ? 'Сессия AQSI истекла — подключите новую ссылку-приглашение или импортируйте JSON из вашего кабинета'
      : 'AQSI session expired — reconnect using a new invite link or import JSON from your authorized portal';

  String get dataSeparationTitle => isRu
      ? 'Разделение данных (Офлайн / Онлайн)'
      : 'Data separation (Offline / Online)';
  String get dataVisibilityAll => isRu ? 'Все данные' : 'All data';
  String get dataVisibilityAllShort => isRu ? 'Все' : 'All';
  String get dataVisibilityOffline => isRu ? 'Только офлайн' : 'Offline only';
  String get dataVisibilityOnline =>
      isRu ? 'Только онлайн (AQSI)' : 'Online only (AQSI)';
  String get dataOriginOffline => isRu ? 'Офлайн' : 'Offline';
  String get dataOriginOnline => 'AQSI';
  String get dataOriginLearned => isRu ? 'Шаблон' : 'Learned';

  // --- Learned JSON Services ("Режим обучения") ---
  String get learnedSyncTitle => isRu
      ? 'Режим обучения (другие сервисы)'
      : 'Learned import (other services)';
  String get learnedSyncSubtitle => isRu
      ? 'Настройка HTTPS JSON-шаблонов без отправки ключей AQSI'
      : 'Custom HTTPS JSON templates without sharing AQSI credentials';
  String get learnedBannerNote => isRu
      ? 'Поддерживаются только открытые или авторизованные HTTPS JSON API (до 1 МБ, таймаут 5 с) либо JSON-образец. HTML-страницы и закрытые кабинеты без API не поддерживаются. Локально сохраняется только шаблон сопоставления — без образца, токенов и cookies AQSI.'
      : 'Only accessible HTTPS JSON APIs (max 1 MiB, 5s timeout) or pasted JSON samples are supported. HTML/closed portals without JSON API are not supported. Only the field mapping template is stored locally — never samples, tokens, or AQSI cookies.';
  String get learnedSavedTemplatesTitle =>
      isRu ? 'Сохранённые шаблоны' : 'Saved templates';
  String get learnedNoTemplatesHint => isRu
      ? 'Шаблонов пока нет. Загрузите JSON по HTTPS или вставьте образец ниже.'
      : 'No saved templates yet. Fetch HTTPS JSON or paste a sample below.';
  String get learnedTemplateEditorTitle =>
      isRu ? 'Настройка и предпросмотр шаблона' : 'Template setup and preview';
  String get learnedServiceNameLabel =>
      isRu ? 'Название сервиса' : 'Service name';
  String get learnedEndpointLabel => isRu
      ? 'HTTPS JSON endpoint (необязательно)'
      : 'HTTPS JSON endpoint (optional)';
  String get learnedSampleJsonLabel => isRu
      ? 'JSON-образец (только в памяти, не сохраняется)'
      : 'JSON sample (in memory only, not saved)';
  String get learnedFetchSampleBtn =>
      isRu ? 'Загрузить JSON' : 'Fetch JSON';
  String get learnedAnalyzeSampleBtn =>
      isRu ? 'Распознать поля' : 'Detect fields';
  String get learnedPreviewBtn =>
      isRu ? 'Проверить предпросмотр' : 'Check preview';
  String get learnedSaveTemplateBtn =>
      isRu ? 'Сохранить шаблон' : 'Save template';
  String get learnedSaveAndImportBtn =>
      isRu ? 'Сохранить и импортировать' : 'Save & import';
  String get learnedRowsPathLabel =>
      isRu ? 'Путь к массиву записей' : 'Array path (rowsPath)';
  String get learnedDateFieldLabel =>
      isRu ? 'Поле даты* (YYYY-MM-DD / ДД.ММ.ГГГГ)' : 'Date field* (YYYY-MM-DD / DD.MM.YYYY)';
  String get learnedStatusFieldLabel =>
      isRu ? 'Поле статуса (опц.)' : 'Status field (optional)';
  String get learnedPayFieldLabel =>
      isRu ? 'Поле суммы (опц.)' : 'Pay field (optional)';
  String get learnedColleaguesFieldLabel =>
      isRu ? 'Поле коллег (опц.)' : 'Colleagues field (optional)';
  String get learnedPayInMinorLabel =>
      isRu ? 'Сумма в копейках (÷100)' : 'Amount in kopecks (÷100)';
  String get learnedAutoSyncConsentTitle => isRu
      ? 'Включить автообновление при запуске?'
      : 'Enable auto-sync on launch?';
  String get learnedAutoSyncConsentDesc => isRu
      ? 'При запуске приложение будет выполнять GET-запрос только к этому HTTPS JSON-адресу (до 5 с, без cookies AQSI, без токенов и переадресаций). Включайте только для доверенного сервиса.'
      : 'On app launch this will perform a GET request only to this HTTPS JSON endpoint (5s timeout, no AQSI cookies, tokens, or redirects). Enable only for endpoints you trust.';
  String get learnedAutoSyncConfirm => isRu ? 'Разрешить' : 'Allow';
  String get learnedDeleteTitle =>
      isRu ? 'Удалить шаблон импорта?' : 'Delete learned template?';
  String get learnedDeleteDesc => isRu
      ? 'Смены AQSI и локальные офлайн-смены останутся нетронутыми. Что сделать со сменами этого шаблона?'
      : 'AQSI shifts and offline shifts are never touched. What should happen to shifts from this template?';
  String get learnedDeleteKeepShifts =>
      isRu ? 'Удалить только шаблон' : 'Delete template only';
  String get learnedDeleteWithShifts =>
      isRu ? 'Удалить шаблон и его смены' : 'Delete template & its shifts';
  String get plannedShiftBadge => isRu ? 'План' : 'Planned';
  String get partialShiftBadge => isRu ? 'Частично' : 'Partial';
  String offlineSummaryLine(int count, String formattedSum) => isRu
      ? 'Офлайн: $count см. • $formattedSum'
      : 'Offline: $count sh. • $formattedSum';
  String onlineSummaryLine(int count, String formattedSum) => isRu
      ? 'Онлайн (AQSI): $count см. • $formattedSum'
      : 'Online (AQSI): $count sh. • $formattedSum';

  // --- Errors, Security & Missing Rate Settings ---
  String get saveFailedError => isRu
      ? 'Не удалось сохранить изменения. Проверьте свободное место и повторите попытку.'
      : 'Could not save changes. Check available storage and try again.';
  String get updateCheckFailed => isRu
      ? 'Не удалось проверить обновления. Проверьте подключение к интернету.'
      : 'Could not check for updates. Check your internet connection.';
  String get launcherIconApplyFailed => isRu
      ? 'Не удалось применить ярлык на этом устройстве'
      : 'Could not apply launcher icon on this device';
  String pinLockoutCountdown(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    if (safe >= 60) {
      final mins = safe ~/ 60;
      final rem = safe % 60;
      return isRu
          ? 'Слишком много попыток. Повторите через $mins мин $rem с'
          : 'Too many attempts. Try again in ${mins}m ${rem}s';
    }
    return isRu
        ? 'Слишком много попыток. Повторите через $safe с'
        : 'Too many attempts. Try again in ${safe}s';
  }
  String get confirmPinToDisableLock => isRu
      ? 'Подтвердите PIN или биометрию, чтобы отключить защиту'
      : 'Verify PIN or biometrics to disable lock';
  String get anchorDateLabel =>
      isRu ? 'Дата начала цикла' : 'Cycle anchor date';
  String get pricesAreGrossLabel => isRu
      ? 'Налог вычитается из ставки (Gross)'
      : 'Tax deducted from rate (Gross)';
  String get biweeklyAnchorHint => isRu
      ? 'Выплата каждые 14 дней от даты начала цикла'
      : 'Payout every 14 days from cycle anchor date';
}
