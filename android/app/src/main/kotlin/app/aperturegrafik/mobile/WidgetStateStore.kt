package app.aperturegrafik.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.view.View
import android.widget.RemoteViews
import androidx.annotation.Keep
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

@Keep
data class WidgetCalendarDay(
    val dateIso: String,
    val weekday: String,
    val dayNumber: String,
    val kind: String,
    val isWork: Boolean,
    val isToday: Boolean,
)

@Keep
data class WidgetSnapshot(
    val hasSyncedData: Boolean,
    val enabled: Boolean,
    val privacyMode: String,
    val hideMoney: Boolean,
    val language: String,
    val style: WidgetDesignStyle,
    val isDark: Boolean,
    val accentColor: Int,
    val title: String,
    val monthIso: String,
    val shiftStatus: String,
    val shiftDateIso: String,
    val shiftTime: String,
    val workplaceName: String,
    val shiftLine: String,
    val monthEarnings: String,
    val nextPayoutLabel: String,
    val nextPayoutAmount: String,
    val nextPayoutDate: String,
    val moneyLine: String,
    val payoutLine: String,
    val workedHours: String,
    val shiftsCount: String,
    val hasGoal: Boolean,
    val goalProgress: Float,
    val goalText: String,
    val goalRemaining: String,
    val paceText: String,
    val calendarDays: List<WidgetCalendarDay>,
) {
    val isRussian: Boolean get() = language.lowercase().startsWith("ru")

    fun isShiftExpired(todayIso: String = todayIsoString()): Boolean {
        return shiftDateIso.isNotBlank() && shiftDateIso < todayIso
    }

    fun isMonthStale(currentMonthIso: String = currentMonthIsoString()): Boolean {
        return monthIso.isNotBlank() && monthIso != currentMonthIso
    }

    fun resolvedShiftStatus(
        todayIso: String = todayIsoString(),
        tomorrowIso: String = tomorrowIsoString(),
    ): String {
        if (shiftDateIso.isNotBlank()) {
            if (shiftDateIso < todayIso) {
                return if (isRussian) "Синхронизация" else "Sync needed"
            }
            if (shiftDateIso == todayIso) {
                return if (isRussian) "Сегодня" else "Today"
            }
            if (shiftDateIso == tomorrowIso) {
                return if (isRussian) "Завтра" else "Tomorrow"
            }
            return formatShortDate(shiftDateIso, isRussian)
        }
        return shiftStatus.ifBlank {
            if (isRussian) "Смена" else "Shift"
        }
    }

    fun resolvedShiftLine(
        todayIso: String = todayIsoString(),
        tomorrowIso: String = tomorrowIsoString(),
    ): String {
        if (!hasSyncedData) {
            return if (isRussian) "Откройте приложение для синхронизации" else "Open app to sync schedule"
        }
        if (isShiftExpired(todayIso)) {
            return if (isRussian) "Откройте приложение для синхронизации" else "Open app to sync"
        }
        if (shiftDateIso.isNotBlank()) {
            val status = resolvedShiftStatus(todayIso, tomorrowIso)
            return if (shiftTime.isNotBlank()) "$status • $shiftTime" else status
        }
        if (isMonthStale()) {
            return if (isRussian) "Новый месяц — откройте приложение" else "New month — open app"
        }
        return shiftLine.ifBlank {
            if (isRussian) "Нет ближайших смен" else "No upcoming shifts"
        }
    }

    companion object {
        fun todayIsoString(): String {
            return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Calendar.getInstance().time)
        }

        fun tomorrowIsoString(): String {
            val cal = Calendar.getInstance()
            cal.add(Calendar.DAY_OF_YEAR, 1)
            return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(cal.time)
        }

        fun currentMonthIsoString(): String {
            return SimpleDateFormat("yyyy-MM", Locale.US).format(Calendar.getInstance().time)
        }

        private fun formatShortDate(iso: String, isRu: Boolean): String {
            val parts = iso.split("-")
            if (parts.size != 3) return iso
            return if (isRu) "${parts[2]}.${parts[1]}" else "${parts[1]}/${parts[2]}"
        }
    }
}

@Keep
object WidgetStateStore {
    private const val PREFS_NAME = "aperture_widget_prefs"

    fun saveFromMap(context: Context, args: Map<String, Any?>) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val existing = load(context)

        val enabled = (args["enabled"] as? Boolean) ?: existing.enabled
        val privacyMode = (args["privacyMode"] as? String) ?: existing.privacyMode
        val hideMoney = (args["hideMoney"] as? Boolean)
            ?: (privacyMode == "scheduleOnly" || (args["privacyMode"] == null && existing.hideMoney))
        val language = (args["language"] as? String) ?: existing.language
        val styleRaw = (args["style"] as? String)
        val style = if (styleRaw != null) WidgetDesignStyle.parse(styleRaw) else existing.style
        val isDark = (args["isDark"] as? Boolean) ?: existing.isDark
        val accentRaw = args["accentColor"]
        val accentColor = when (accentRaw) {
            is Int -> accentRaw
            is Long -> accentRaw.toInt()
            else -> existing.accentColor
        }

        val title = (args["title"] as? String) ?: existing.title
        val monthIso = (args["monthIso"] as? String)?.takeIf { it.isNotBlank() }
            ?: existing.monthIso.ifBlank { WidgetSnapshot.currentMonthIsoString() }
        val shiftStatus = (args["shiftStatus"] as? String) ?: existing.shiftStatus
        val shiftDateIso = (args["shiftDateIso"] as? String) ?: existing.shiftDateIso
        val shiftTime = (args["shiftTime"] as? String) ?: existing.shiftTime
        val workplaceName = (args["workplaceName"] as? String) ?: existing.workplaceName
        val shiftLine = (args["shiftLine"] as? String) ?: existing.shiftLine

        val monthEarnings = (args["monthEarnings"] as? String) ?: existing.monthEarnings
        val nextPayoutLabel = (args["nextPayoutLabel"] as? String) ?: existing.nextPayoutLabel
        val nextPayoutAmount = (args["nextPayoutAmount"] as? String) ?: existing.nextPayoutAmount
        val nextPayoutDate = (args["nextPayoutDate"] as? String) ?: existing.nextPayoutDate
        val moneyLine = (args["moneyLine"] as? String) ?: existing.moneyLine
        val payoutLine = (args["payoutLine"] as? String) ?: existing.payoutLine

        val workedHours = (args["workedHours"] as? String) ?: existing.workedHours
        val shiftsCount = (args["shiftsCount"] as? String) ?: existing.shiftsCount
        val goalProgress = when (val gp = args["goalProgress"]) {
            is Double -> gp.toFloat().coerceIn(0f, 1f)
            is Float -> gp.coerceIn(0f, 1f)
            is Int -> gp.toFloat().coerceIn(0f, 1f)
            else -> existing.goalProgress
        }
        val goalText = (args["goalText"] as? String) ?: existing.goalText
        val goalRemaining = (args["goalRemaining"] as? String) ?: existing.goalRemaining
        val paceText = (args["paceText"] as? String) ?: existing.paceText
        val hasGoal = (args["hasGoal"] as? Boolean)
            ?: (goalText.isNotBlank() || goalRemaining.isNotBlank() || paceText.isNotBlank() || goalProgress > 0f)

        val editor = prefs.edit()
            .putBoolean("hasSyncedData", true)
            .putBoolean("enabled", enabled)
            .putString("privacyMode", privacyMode)
            .putBoolean("hideMoney", hideMoney)
            .putString("language", language)
            .putString("style", style.name)
            .putBoolean("isDark", isDark)
            .putInt("accentColor", accentColor)
            .putString("title", title)
            .putString("monthIso", monthIso)
            .putString("shiftStatus", shiftStatus)
            .putString("shiftDateIso", shiftDateIso)
            .putString("shiftTime", shiftTime)
            .putString("workplaceName", workplaceName)
            .putString("shiftLine", shiftLine)
            .putString("monthEarnings", monthEarnings)
            .putString("nextPayoutLabel", nextPayoutLabel)
            .putString("nextPayoutAmount", nextPayoutAmount)
            .putString("nextPayoutDate", nextPayoutDate)
            .putString("moneyLine", moneyLine)
            .putString("payoutLine", payoutLine)
            .putString("workedHours", workedHours)
            .putString("shiftsCount", shiftsCount)
            .putBoolean("hasGoal", hasGoal)
            .putFloat("goalProgress", goalProgress)
            .putString("goalText", goalText)
            .putString("goalRemaining", goalRemaining)
            .putString("paceText", paceText)

        val rawDays = args["calendarDays"] as? List<*>
        if (rawDays != null) {
            val arr = JSONArray()
            for (item in rawDays) {
                val map = item as? Map<*, *> ?: continue
                val obj = JSONObject()
                obj.put("dateIso", map["dateIso"]?.toString() ?: "")
                obj.put("weekday", map["weekday"]?.toString() ?: "")
                obj.put("dayNumber", map["dayNumber"]?.toString() ?: "")
                obj.put("kind", map["kind"]?.toString() ?: "rest")
                obj.put("isWork", (map["isWork"] as? Boolean) ?: false)
                obj.put("isToday", (map["isToday"] as? Boolean) ?: false)
                arr.put(obj)
            }
            editor.putString("calendarDaysJson", arr.toString())
        }

        editor.apply()
        updateAllWidgets(context)
        MidnightWidgetRefreshReceiver.scheduleNextMidnight(context)
    }

    fun load(context: Context): WidgetSnapshot {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val language = prefs.getString("language", defaultLanguage()) ?: defaultLanguage()
        val isRu = language.lowercase().startsWith("ru")
        val defaultSyncHint = if (isRu) "Откройте приложение для синхронизации" else "Open app to sync"

        val todayIso = WidgetSnapshot.todayIsoString()
        val daysJson = prefs.getString("calendarDaysJson", null)
        val days = parseCalendarDays(daysJson, todayIso)

        val goalProgress = prefs.getFloat("goalProgress", 0f).coerceIn(0f, 1f)
        val goalText = prefs.getString("goalText", "") ?: ""
        val goalRemaining = prefs.getString("goalRemaining", "") ?: ""
        val paceText = prefs.getString("paceText", "") ?: ""
        val inferredHasGoal = goalText.isNotBlank() ||
            goalRemaining.isNotBlank() ||
            paceText.isNotBlank() ||
            goalProgress > 0f
        val hasGoal = if (prefs.contains("hasGoal")) {
            prefs.getBoolean("hasGoal", inferredHasGoal)
        } else {
            inferredHasGoal
        }

        return WidgetSnapshot(
            hasSyncedData = prefs.getBoolean("hasSyncedData", false),
            enabled = prefs.getBoolean("enabled", true),
            privacyMode = prefs.getString("privacyMode", "full") ?: "full",
            hideMoney = prefs.getBoolean("hideMoney", false),
            language = language,
            style = WidgetDesignStyle.parse(prefs.getString("style", "swiss")),
            isDark = prefs.getBoolean("isDark", true),
            accentColor = prefs.getInt("accentColor", 0xFFD92B2B.toInt()),
            title = prefs.getString("title", "Aperture Grafik") ?: "Aperture Grafik",
            monthIso = prefs.getString("monthIso", "") ?: "",
            shiftStatus = prefs.getString("shiftStatus", "") ?: "",
            shiftDateIso = prefs.getString("shiftDateIso", "") ?: "",
            shiftTime = prefs.getString("shiftTime", "") ?: "",
            workplaceName = prefs.getString("workplaceName", "") ?: "",
            shiftLine = prefs.getString("shiftLine", defaultSyncHint) ?: defaultSyncHint,
            monthEarnings = prefs.getString("monthEarnings", "") ?: "",
            nextPayoutLabel = prefs.getString("nextPayoutLabel", "") ?: "",
            nextPayoutAmount = prefs.getString("nextPayoutAmount", "") ?: "",
            nextPayoutDate = prefs.getString("nextPayoutDate", "") ?: "",
            moneyLine = prefs.getString("moneyLine", "") ?: "",
            payoutLine = prefs.getString("payoutLine", "") ?: "",
            workedHours = prefs.getString("workedHours", "") ?: "",
            shiftsCount = prefs.getString("shiftsCount", "") ?: "",
            hasGoal = hasGoal,
            goalProgress = goalProgress,
            goalText = goalText,
            goalRemaining = goalRemaining,
            paceText = paceText,
            calendarDays = days,
        )
    }

    private fun parseCalendarDays(rawJson: String?, todayIso: String): List<WidgetCalendarDay> {
        if (rawJson.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(rawJson)
            val result = ArrayList<WidgetCalendarDay>(7)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val dateIso = obj.optString("dateIso", "")
                // Drop expired days so a 21-day cache stays rolling forward across midnight offline.
                if (dateIso.isNotBlank() && dateIso < todayIso) {
                    continue
                }
                val isToday = if (dateIso.isNotBlank()) {
                    dateIso == todayIso
                } else {
                    obj.optBoolean("isToday", false)
                }
                result.add(
                    WidgetCalendarDay(
                        dateIso = dateIso,
                        weekday = obj.optString("weekday", ""),
                        dayNumber = obj.optString("dayNumber", ""),
                        kind = obj.optString("kind", "rest"),
                        isWork = obj.optBoolean("isWork", false),
                        isToday = isToday,
                    ),
                )
                if (result.size >= 7) break
            }
            result
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun defaultLanguage(): String {
        val code = Locale.getDefault().language.lowercase()
        return if (code == "ru" || code == "uk" || code == "be") "ru" else "en"
    }

    fun resolveWidgetSizeDp(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        defaultWidthDp: Int,
        defaultHeightDp: Int,
    ): Pair<Int, Int> {
        val options = try {
            appWidgetManager.getAppWidgetOptions(appWidgetId)
        } catch (_: Exception) {
            null
        } ?: return defaultWidthDp to defaultHeightDp

        val isLandscape = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        val rawW = if (isLandscape) {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0)
        } else {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        }
        val rawH = if (isLandscape) {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
        } else {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        }
        val w = if (rawW > 40) rawW.coerceIn(96, 520) else defaultWidthDp
        val h = if (rawH > 32) rawH.coerceIn(48, 460) else defaultHeightDp
        return w to h
    }

    fun bindWorkplaceBadge(
        views: RemoteViews,
        snap: WidgetSnapshot,
        palette: WidgetPalette,
        overrideText: String? = null,
    ) {
        val text = overrideText?.takeIf { it.isNotBlank() } ?: snap.workplaceName.trim()
        if (text.isBlank()) {
            views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.GONE)
            return
        }
        views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.VISIBLE)
        views.setTextViewText(R.id.widget_workplace_badge, text)
        views.setTextColor(R.id.widget_workplace_badge, palette.badgeText)
        views.setImageViewBitmap(
            R.id.widget_workplace_badge_bg,
            WidgetStyleCanvasRenderer.renderBadgeBackground(
                label = text,
                style = snap.style,
                palette = palette,
            ),
        )
    }

    fun formatShiftsCount(raw: String, isRussian: Boolean): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return ""
        val num = trimmed.toIntOrNull()
        return if (num != null) {
            if (isRussian) "$num см." else "$num sh."
        } else {
            trimmed
        }
    }

    fun updateAllWidgets(context: Context) {
        ApertureShiftWidgetProvider.updateAll(context)
        AperturePayoutWidgetProvider.updateAll(context)
        ApertureCalendarWidgetProvider.updateAll(context)
        ApertureStatsWidgetProvider.updateAll(context)
    }

    fun createLaunchPendingIntent(context: Context, requestCode: Int): PendingIntent {
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun hasAnyPinnedWidgets(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val providers = arrayOf(
            ApertureShiftWidgetProvider::class.java,
            AperturePayoutWidgetProvider::class.java,
            ApertureCalendarWidgetProvider::class.java,
            ApertureStatsWidgetProvider::class.java,
        )
        return providers.any { cls ->
            manager.getAppWidgetIds(ComponentName(context, cls)).isNotEmpty()
        }
    }
}
