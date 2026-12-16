package app.aperturegrafik.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import androidx.annotation.Keep

@Keep
class ApertureStatsWidgetProvider : AppWidgetProvider() {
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
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, ApertureStatsWidgetProvider::class.java)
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
                widthDp = 180,
                heightDp = 180,
                style = snap.style,
                isDark = snap.isDark,
                accentColor = snap.accentColor,
            )

            val views = RemoteViews(context.packageName, R.layout.widget_stats)
            views.setImageViewBitmap(R.id.widget_bg_image, bg)
            views.setTextViewText(R.id.widget_title, snap.title.uppercase())
            views.setTextColor(R.id.widget_title, palette.accent)
            views.setTextColor(R.id.widget_month_earnings, palette.primaryText)
            views.setTextColor(R.id.widget_worked_hours, palette.secondaryText)
            views.setTextColor(R.id.widget_goal_pace, palette.mutedText)

            if (!snap.enabled) {
                views.setTextViewText(
                    R.id.widget_month_earnings,
                    if (snap.isRussian) "Откл." else "Off",
                )
                views.setTextColor(R.id.widget_month_earnings, palette.mutedText)
                views.setViewVisibility(R.id.widget_worked_hours, View.GONE)
                views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                views.setTextViewText(
                    R.id.widget_goal_pace,
                    if (snap.isRussian) "Виджет отключён" else "Widget disabled",
                )
            } else if (snap.privacyMode == "scheduleOnly") {
                views.setTextViewText(
                    R.id.widget_month_earnings,
                    snap.workedHours.ifBlank {
                        snap.shiftsCount.ifBlank { if (snap.isRussian) "График" else "Schedule" }
                    },
                )
                if (snap.shiftsCount.isNotBlank() && snap.workedHours.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                    views.setTextViewText(R.id.widget_worked_hours, snap.shiftsCount)
                } else {
                    views.setViewVisibility(R.id.widget_worked_hours, View.GONE)
                }
                views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                views.setTextViewText(
                    R.id.widget_goal_pace,
                    if (snap.isRussian) "Только расписание" else "Schedule only",
                )
            } else {
                val earningsText = if (!snap.hasSyncedData) {
                    "0"
                } else {
                    snap.monthEarnings.ifBlank { snap.moneyLine.ifBlank { "—" } }
                }
                views.setTextViewText(R.id.widget_month_earnings, earningsText)

                val hoursDisplay = if (!snap.hasSyncedData) {
                    if (snap.isRussian) "Откройте приложение" else "Open app to sync"
                } else {
                    listOf(snap.workedHours, snap.shiftsCount)
                        .filter { it.isNotBlank() }
                        .joinToString(" • ")
                }
                if (hoursDisplay.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                    views.setTextViewText(R.id.widget_worked_hours, hoursDisplay)
                } else {
                    views.setViewVisibility(R.id.widget_worked_hours, View.GONE)
                }

                views.setViewVisibility(R.id.widget_goal_progress_bar, View.VISIBLE)
                val bar = WidgetStyleCanvasRenderer.renderProgressBar(
                    widthPx = 220,
                    heightPx = 10,
                    progress = snap.goalProgress,
                    style = snap.style,
                    isDark = snap.isDark,
                    accentColor = snap.accentColor,
                )
                views.setImageViewBitmap(R.id.widget_goal_progress_bar, bar)

                val paceDisplay = if (!snap.hasSyncedData) {
                    if (snap.isRussian) "Цель обновится при входе" else "Goal syncs on open"
                } else {
                    listOf(snap.goalRemaining, snap.paceText)
                        .firstOrNull { it.isNotBlank() }
                        ?: snap.goalText
                }
                if (paceDisplay.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                    views.setTextViewText(R.id.widget_goal_pace, paceDisplay)
                } else {
                    views.setViewVisibility(R.id.widget_goal_pace, View.GONE)
                }
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                WidgetStateStore.createLaunchPendingIntent(context, 1004),
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
