package app.aperturegrafik.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.os.Bundle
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
            val (widthDp, heightDp) = WidgetStateStore.resolveWidgetSizeDp(
                context = context,
                appWidgetManager = appWidgetManager,
                appWidgetId = appWidgetId,
                defaultWidthDp = 180,
                defaultHeightDp = 180,
            )
            val bg = WidgetStyleCanvasRenderer.renderBackground(
                widthDp = widthDp,
                heightDp = heightDp,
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

            val formattedShifts = WidgetStateStore.formatShiftsCount(snap.shiftsCount, snap.isRussian)

            if (!snap.enabled) {
                views.setTextViewText(
                    R.id.widget_month_earnings,
                    if (snap.isRussian) "Откл." else "Off",
                )
                views.setTextColor(R.id.widget_month_earnings, palette.mutedText)
                views.setViewVisibility(R.id.widget_worked_hours, View.GONE)
                views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_goal_pace,
                    if (snap.isRussian) "Виджет отключён" else "Widget disabled",
                )
            } else if (!snap.hasSyncedData) {
                views.setTextViewText(R.id.widget_month_earnings, "0")
                views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_worked_hours,
                    if (snap.isRussian) "Откройте приложение" else "Open app to sync",
                )
                views.setViewVisibility(R.id.widget_goal_progress_bar, View.VISIBLE)
                views.setImageViewBitmap(
                    R.id.widget_goal_progress_bar,
                    WidgetStyleCanvasRenderer.renderProgressBar(
                        widthPx = 220,
                        heightPx = 10,
                        progress = 0f,
                        style = snap.style,
                        isDark = snap.isDark,
                        accentColor = snap.accentColor,
                    ),
                )
                views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_goal_pace,
                    if (snap.isRussian) "Цель обновится при входе" else "Goal syncs on open",
                )
            } else if (snap.isMonthStale()) {
                if (snap.privacyMode == "scheduleOnly") {
                    views.setTextViewText(
                        R.id.widget_month_earnings,
                        if (snap.isRussian) "Новый месяц" else "New month",
                    )
                    views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_worked_hours,
                        if (snap.isRussian) "Откройте приложение" else "Open app",
                    )
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_goal_pace,
                        if (snap.isRussian) "Только расписание" else "Schedule only",
                    )
                } else {
                    views.setTextViewText(R.id.widget_month_earnings, "—")
                    views.setTextColor(R.id.widget_month_earnings, palette.mutedText)
                    views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_worked_hours,
                        if (snap.isRussian) "Новый месяц — откройте приложение" else "New month — open app",
                    )
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_pace, View.GONE)
                }
            } else if (snap.privacyMode == "scheduleOnly") {
                views.setTextViewText(
                    R.id.widget_month_earnings,
                    snap.workedHours.ifBlank {
                        formattedShifts.ifBlank { if (snap.isRussian) "График" else "Schedule" }
                    },
                )
                if (formattedShifts.isNotBlank() && snap.workedHours.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                    views.setTextViewText(R.id.widget_worked_hours, formattedShifts)
                } else {
                    views.setViewVisibility(R.id.widget_worked_hours, View.GONE)
                }
                views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_goal_pace,
                    if (snap.isRussian) "Только расписание" else "Schedule only",
                )
            } else {
                val earningsText = snap.monthEarnings.ifBlank { "—" }
                views.setTextViewText(R.id.widget_month_earnings, earningsText)

                val hoursDisplay = listOf(snap.workedHours, formattedShifts)
                    .filter { it.isNotBlank() }
                    .joinToString(" • ")
                if (hoursDisplay.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_worked_hours, View.VISIBLE)
                    views.setTextViewText(R.id.widget_worked_hours, hoursDisplay)
                } else {
                    views.setViewVisibility(R.id.widget_worked_hours, View.GONE)
                }

                if (!snap.hasGoal) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    views.setViewVisibility(R.id.widget_goal_pace, View.GONE)
                } else if (snap.hideMoney) {
                    views.setViewVisibility(R.id.widget_goal_progress_bar, View.GONE)
                    val paceParts = listOf(snap.goalRemaining, snap.paceText).filter { it.isNotBlank() }
                    val paceDisplay = paceParts.joinToString(" • ").ifBlank { "••••" }
                    views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                    views.setTextViewText(R.id.widget_goal_pace, paceDisplay)
                } else {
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

                    val paceParts = listOf(snap.goalRemaining, snap.paceText).filter { it.isNotBlank() }
                    val paceDisplay = if (paceParts.isNotEmpty()) {
                        paceParts.joinToString(" • ")
                    } else {
                        snap.goalText
                    }
                    if (paceDisplay.isNotBlank()) {
                        views.setViewVisibility(R.id.widget_goal_pace, View.VISIBLE)
                        views.setTextViewText(R.id.widget_goal_pace, paceDisplay)
                    } else {
                        views.setViewVisibility(R.id.widget_goal_pace, View.GONE)
                    }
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
