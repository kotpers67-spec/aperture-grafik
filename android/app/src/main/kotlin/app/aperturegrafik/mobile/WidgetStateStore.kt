package app.aperturegrafik.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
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
    val goalProgress: Float,
    val goalText: String,
    val goalRemaining: String,
    val paceText: String,
    val calendarDays: List<WidgetCalendarDay>,
) {
    val isRussian: Boolean get() = language.lowercase().startsWith("ru")

    fun resolvedShiftStatus(): String {
        if (shiftDateIso.isNotBlank()) {
            val todayIso = todayIsoString()
            val tomorrowIso = tomorrowIsoString()
            if (shiftDateIso == todayIso) {
                return if (isRussian) "Сегодня" else "Today"
            }
            if (shiftDateIso == tomorrowIso) {
                return if (isRussian) "Завтра" else "Tomorrow"
            }
            // If stored date is in the past after midnight rollover and app hasn't reopened yet
            if (shiftDateIso < todayIso) {
                return formatShortDate(shiftDateIso, isRussian)
            }
        }
        return shiftStatus.ifBlank {
            if (isRussian) "Смена" else "Shift"
        }
    }

    companion object {
        private fun todayIsoString(): String {
            val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            return sdf.format(Calendar.getInstance().time)
        }

        private fun tomorrowIsoString(): String {
            val cal = Calendar.getInstance()
            cal.add(Calendar.DAY_OF_YEAR, 1)
            val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            return sdf.format(cal.time)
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
            .putFloat("goalProgress", goalProgress)
            .putString("goalText", goalText)
            .putString("goalRemaining", goalRemaining)
            .putString("paceText", paceText)

        @Suppress("UNCHECKED_CAST")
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

        val todayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Calendar.getInstance().time)
        val daysJson = prefs.getString("calendarDaysJson", null)
        val days = parseCalendarDays(daysJson, todayIso)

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
            goalProgress = prefs.getFloat("goalProgress", 0f).coerceIn(0f, 1f),
            goalText = prefs.getString("goalText", "") ?: "",
            goalRemaining = prefs.getString("goalRemaining", "") ?: "",
            paceText = prefs.getString("paceText", "") ?: "",
            calendarDays = days,
        )
    }

    private fun parseCalendarDays(rawJson: String?, todayIso: String): List<WidgetCalendarDay> {
        if (rawJson.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONArray(rawJson)
            val result = ArrayList<WidgetCalendarDay>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val dateIso = obj.optString("dateIso", "")
                val isToday = if (dateIso.isNotBlank()) dateIso == todayIso else obj.optBoolean("isToday", false)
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

    fun updateAllWidgets(context: Context) {
        ApertureShiftWidgetProvider.updateAll(context)
        AperturePayoutWidgetProvider.updateAll(context)
        ApertureCalendarWidgetProvider.updateAll(context)
        ApertureStatsWidgetProvider.updateAll(context)
    }

    fun createLaunchPendingIntent(context: Context, requestCode: Int): PendingIntent {
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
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
