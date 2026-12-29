package app.aperturegrafik.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Bundle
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

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        MidnightWidgetRefreshReceiver.cancelIfNoWidgets(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateSingleWidget(context, appWidgetManager, appWidgetId)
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
            val (widthDp, heightDp) = WidgetStateStore.resolveWidgetSizeDp(
                context = context,
                appWidgetManager = appWidgetManager,
                appWidgetId = appWidgetId,
                defaultWidthDp = 320,
                defaultHeightDp = 228,
            )
            val bg = WidgetStyleCanvasRenderer.renderBackground(
                widthDp = widthDp,
                heightDp = heightDp,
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
                WidgetStateStore.bindWorkplaceBadge(views, snap, palette)

                val days = resolveSevenDays(snap)
                val sharp = snap.style == WidgetDesignStyle.SWISS || snap.style == WidgetDesignStyle.NEOBRUTALISM
                val cellRadius = WidgetStyleCanvasRenderer.boxRadiusFor(snap.style)

                // Reuse identical Bitmap instances so RemoteViews.BitmapCache serializes at most
                // 2 day-cell backgrounds and 1 dot per status color across the Binder Parcel.
                val todayCellBg = WidgetStyleCanvasRenderer.renderRoundedBox(
                    widthPx = 64,
                    heightPx = 88,
                    fillColor = palette.todayCellBg,
                    borderColor = palette.accent,
                    borderWidthPx = 2f,
                    radiusPx = cellRadius,
                )
                val normalCellBg = WidgetStyleCanvasRenderer.renderRoundedBox(
                    widthPx = 64,
                    heightPx = 88,
                    fillColor = palette.dayCellBg,
                    borderColor = Color.TRANSPARENT,
                    borderWidthPx = 0f,
                    radiusPx = cellRadius,
                )
                val dotBitmaps = HashMap<Int, Bitmap>(4)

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
                        if (day.isToday) todayCellBg else normalCellBg,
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
                        val dotBitmap = dotBitmaps.getOrPut(dotColor) {
                            WidgetStyleCanvasRenderer.renderPillDot(24, 8, dotColor, sharp)
                        }
                        views.setViewVisibility(DAY_DOT_IDS[i], View.VISIBLE)
                        views.setImageViewBitmap(DAY_DOT_IDS[i], dotBitmap)
                    }
                }

                views.setTextViewText(R.id.widget_shift_line, snap.resolvedShiftLine())

                val isScheduleOnly = snap.privacyMode == "scheduleOnly"
                if (!snap.hasSyncedData) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.VISIBLE)
                    views.setImageViewBitmap(
                        R.id.widget_goal_progress_bar,
                        WidgetStyleCanvasRenderer.renderProgressBar(
                            widthPx = 280,
                            heightPx = 12,
                            progress = 0f,
                            style = snap.style,
                            isDark = snap.isDark,
                            accentColor = snap.accentColor,
                        ),
                    )
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_text,
                        if (snap.isRussian) "Цель дохода синхронизируется при входе" else "Goal pace syncs after opening app",
                    )
                } else if (snap.isMonthStale()) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_text,
                        if (snap.isRussian) "Новый месяц — откройте приложение" else "New month — open app",
                    )
                } else if (isScheduleOnly) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_text,
                        if (snap.isRussian) "Только расписание" else "Schedule only",
                    )
                } else if (snap.hideMoney) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_text,
                        if (snap.hasGoal) {
                            if (snap.isRussian) "Цель: ••••" else "Goal: ••••"
                        } else {
                            if (snap.isRussian) "Суммы скрыты" else "Amounts hidden"
                        },
                    )
                } else if (!snap.hasGoal) {
                    // Never fall back to moneyLine when goals module is disabled or empty.
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_text, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_text,
                        if (snap.isRussian) "Цель дохода не задана" else "No active income goal",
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

                    val paceParts = listOf(snap.goalRemaining, snap.paceText).filter { it.isNotBlank() }
                    val goalDisplay = snap.goalText.ifBlank {
                        paceParts.joinToString(" • ").ifBlank {
                            if (snap.isRussian) "Цель дохода активна" else "Active income goal"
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

        private fun resolveSevenDays(snap: WidgetSnapshot): List<WidgetCalendarDay> {
            val cached = snap.calendarDays
            if (cached.size >= 7) {
                return cached.take(7)
            }
            val locale = if (snap.isRussian) Locale.forLanguageTag("ru") else Locale.US
            val isoFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val wdFmt = SimpleDateFormat("EE", locale)
            val todayCal = Calendar.getInstance()
            val todayIso = isoFmt.format(todayCal.time)

            val result = ArrayList<WidgetCalendarDay>(7)
            result.addAll(cached)

            // Pad remaining slots forward from today (or after the last cached day) so the strip
            // always shows 7 consecutive days even near the tail of the 21-day offline window.
            val cal = Calendar.getInstance()
            cal.add(Calendar.DAY_OF_YEAR, result.size)
            while (result.size < 7) {
                val iso = isoFmt.format(cal.time)
                val wd = wdFmt.format(cal.time).replaceFirstChar { it.uppercase() }.take(2)
                val dayNum = cal.get(Calendar.DAY_OF_MONTH).toString()
                result.add(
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
            return result
        }
    }
}
