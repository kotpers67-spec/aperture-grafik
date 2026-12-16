package app.aperturegrafik.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import androidx.annotation.Keep
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

@Keep
class ApertureCalendarWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, appWidgetId)
        }
        MidnightWidgetRefreshReceiver.scheduleNextMidnight(context)
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        MidnightWidgetRefreshReceiver.scheduleNextMidnight(context)
    }

    companion object {
        private val DAY_BG_IDS = intArrayOf(
            R.id.day_0_bg, R.id.day_1_bg, R.id.day_2_bg, R.id.day_3_bg,
            R.id.day_4_bg, R.id.day_5_bg, R.id.day_6_bg,
        )
        private val DAY_WD_IDS = intArrayOf(
            R.id.day_0_wd, R.id.day_1_wd, R.id.day_2_wd, R.id.day_3_wd,
            R.id.day_4_wd, R.id.day_5_wd, R.id.day_6_wd,
        )
        private val DAY_NUM_IDS = intArrayOf(
            R.id.day_0_num, R.id.day_1_num, R.id.day_2_num, R.id.day_3_num,
            R.id.day_4_num, R.id.day_5_num, R.id.day_6_num,
        )
        private val DAY_DOT_IDS = intArrayOf(
            R.id.day_0_dot, R.id.day_1_dot, R.id.day_2_dot, R.id.day_3_dot,
            R.id.day_4_dot, R.id.day_5_dot, R.id.day_6_dot,
        )

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, ApertureCalendarWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) {
                updateSingleWidget(context, manager, id)
            }
        }

        private fun updateSingleWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val snap = WidgetStateStore.load(context)
            val palette = WidgetStyleCanvasRenderer.paletteFor(
                style = snap.style,
                isDark = snap.isDark,
                accentColor = snap.accentColor,
            )
            val bg = WidgetStyleCanvasRenderer.renderBackground(
                widthDp = 320,
                heightDp = 228,
                style = snap.style,
                isDark = snap.isDark,
                accentColor = snap.accentColor,
            )

            val views = RemoteViews(context.packageName, R.layout.widget_calendar)
            views.setImageViewBitmap(R.id.widget_bg_image, bg)
            views.setTextViewText(R.id.widget_title, snap.title.uppercase())
            views.setTextColor(R.id.widget_title, palette.accent)
            views.setTextColor(R.id.widget_shift_line, palette.primaryText)
            views.setTextColor(R.id.widget_goal_text, palette.mutedText)

            if (!snap.enabled) {
                views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.GONE)
                views.setViewVisibility(R.id.widget_week_strip, View.GONE)
                views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                views.setViewVisibility(R.id.widget_goal_text, View.GONE)
                views.setTextViewText(
                    R.id.widget_shift_line,
                    if (snap.isRussian) "Виджет отключён в настройках" else "Widget disabled in settings",
                )
                views.setTextColor(R.id.widget_shift_line, palette.mutedText)
            } else {
                views.setViewVisibility(R.id.widget_week_strip, View.VISIBLE)
                if (snap.workplaceName.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.VISIBLE)
                    views.setTextViewText(R.id.widget_workplace_badge, snap.workplaceName)
                    views.setTextColor(R.id.widget_workplace_badge, palette.badgeText)
                    views.setImageViewBitmap(
                        R.id.widget_workplace_badge_bg,
                        WidgetStyleCanvasRenderer.renderRoundedBox(
                            widthPx = 112,
                            heightPx = 32,
                            fillColor = palette.badgeBg,
                            borderColor = palette.accent,
                            borderWidthPx = 1.5f,
                            radiusPx = WidgetStyleCanvasRenderer.boxRadiusFor(snap.style),
                        ),
                    )
                } else {
                    views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.GONE)
                }

                val days = if (snap.calendarDays.size >= 7) {
                    snap.calendarDays.take(7)
                } else {
                    fallbackSevenDays(snap.isRussian)
                }
                val sharp = snap.style == WidgetDesignStyle.SWISS || snap.style == WidgetDesignStyle.NEOBRUTALISM
                val cellRadius = WidgetStyleCanvasRenderer.boxRadiusFor(snap.style)
                for (i in 0 until 7) {
                    val day = days[i]
                    views.setTextViewText(DAY_WD_IDS[i], day.weekday)
                    views.setTextViewText(DAY_NUM_IDS[i], day.dayNumber)
                    views.setTextColor(
                        DAY_WD_IDS[i],
                        if (day.isToday) palette.accent else palette.mutedText,
                    )
                    views.setTextColor(
                        DAY_NUM_IDS[i],
                        if (day.isToday) palette.primaryText else palette.secondaryText,
                    )
                    views.setImageViewBitmap(
                        DAY_BG_IDS[i],
                        WidgetStyleCanvasRenderer.renderRoundedBox(
                            widthPx = 64,
                            heightPx = 88,
                            fillColor = if (day.isToday) palette.todayCellBg else palette.dayCellBg,
                            borderColor = if (day.isToday) palette.accent else Color.TRANSPARENT,
                            borderWidthPx = if (day.isToday) 2f else 0f,
                            radiusPx = cellRadius,
                        ),
                    )
                    val dotColor = when {
                        day.kind == "extra" -> 0xFFF59E0B.toInt()
                        day.kind == "vacation" -> 0xFF38BDF8.toInt()
                        day.kind == "sick" -> 0xFFFB7185.toInt()
                        day.isWork || day.kind == "work" -> palette.accent
                        else -> Color.TRANSPARENT
                    }
                    if (dotColor == Color.TRANSPARENT) {
                        views.setViewVisibility(DAY_DOT_IDS[i], View.INVISIBLE)
                    } else {
                        views.setViewVisibility(DAY_DOT_IDS[i], View.VISIBLE)
                        views.setImageViewBitmap(
                            DAY_DOT_IDS[i],
                            WidgetStyleCanvasRenderer.renderPillDot(24, 8, dotColor, sharp),
                        )
                    }
                }

                val shiftDisplay = if (!snap.hasSyncedData) {
                    if (snap.isRussian) "Откройте приложение для синхронизации" else "Open app to sync schedule"
                } else {
                    snap.shiftLine.ifBlank {
                        val status = snap.resolvedShiftStatus()
                        if (snap.shiftTime.isNotBlank()) "$status • ${snap.shiftTime}" else status
                    }
                }
                views.setTextViewText(R.id.widget_shift_line, shiftDisplay)

                val isScheduleOnly = snap.privacyMode == "scheduleOnly"
                if (isScheduleOnly) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_text,
                        if (snap.isRussian) "Только расписание" else "Schedule only",
                    )
                } else {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.VISIBLE)
                    val bar = WidgetStyleCanvasRenderer.renderProgressBar(
                        widthPx = 280,
                        heightPx = 12,
                        progress = snap.goalProgress,
                        style = snap.style,
                        isDark = snap.isDark,
                        accentColor = snap.accentColor,
                    )
                    views.setImageViewBitmap(R.id.widget_goal_progress_bar, bar)

                    val goalDisplay = if (!snap.hasSyncedData) {
                        if (snap.isRussian) "Цель дохода синхронизируется при входе" else "Goal pace syncs after opening app"
                    } else {
                        snap.goalText.ifBlank {
                            snap.paceText.ifBlank {
                                snap.moneyLine.ifBlank {
                                    if (snap.isRussian) "Цель дохода не задана" else "No active income goal"
                                }
                            }
                        }
                    }
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(R.id.widget_goal_text, goalDisplay)
                }
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                WidgetStateStore.createLaunchPendingIntent(context, 1003),
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun fallbackSevenDays(isRu: Boolean): List<WidgetCalendarDay> {
            val locale = if (isRu) Locale.forLanguageTag("ru") else Locale.US
            val isoFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val wdFmt = SimpleDateFormat("EE", locale)
            val cal = Calendar.getInstance()
            val todayIso = isoFmt.format(cal.time)
            cal.firstDayOfWeek = Calendar.MONDAY
            cal.set(Calendar.DAY_OF_WEEK, Calendar.MONDAY)

            val list = ArrayList<WidgetCalendarDay>(7)
            for (i in 0 until 7) {
                val iso = isoFmt.format(cal.time)
                val wd = wdFmt.format(cal.time).replaceFirstChar { it.uppercase() }.take(2)
                val dayNum = cal.get(Calendar.DAY_OF_MONTH).toString()
                list.add(
                    WidgetCalendarDay(
                        dateIso = iso,
                        weekday = wd,
                        dayNumber = dayNum,
                        kind = "rest",
                        isWork = false,
                        isToday = iso == todayIso,
                    ),
                )
                cal.add(Calendar.DAY_OF_YEAR, 1)
            }
            return list
        }
    }
}
