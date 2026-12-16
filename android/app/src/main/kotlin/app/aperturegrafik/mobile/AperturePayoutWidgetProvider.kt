package app.aperturegrafik.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import androidx.annotation.Keep

@Keep
class AperturePayoutWidgetProvider : AppWidgetProvider() {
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
            val component = ComponentName(context, AperturePayoutWidgetProvider::class.java)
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
                heightDp = 152,
                style = snap.style,
                isDark = snap.isDark,
                accentColor = snap.accentColor,
            )

            val views = RemoteViews(context.packageName, R.layout.widget_payout)
            views.setImageViewBitmap(R.id.widget_bg_image, bg)
            views.setTextViewText(R.id.widget_title, snap.title.uppercase())
            views.setTextColor(R.id.widget_title, palette.accent)
            views.setTextColor(R.id.widget_shift_line, palette.primaryText)
            views.setTextColor(R.id.widget_money_line, palette.secondaryText)
            views.setTextColor(R.id.widget_payout_line, palette.mutedText)

            if (!snap.enabled) {
                views.setTextViewText(
                    R.id.widget_shift_line,
                    if (snap.isRussian) "Виджет отключён в настройках" else "Widget disabled in settings",
                )
                views.setTextColor(R.id.widget_shift_line, palette.mutedText)
                views.setViewVisibility(R.id.widget_workplace_badge, View.GONE)
                views.setViewVisibility(R.id.widget_money_line, View.GONE)
                views.setViewVisibility(R.id.widget_payout_line, View.GONE)
            } else {
                if (snap.workplaceName.isNotBlank()) {
                    views.setViewVisibility(R.id.widget_workplace_badge, View.VISIBLE)
                    views.setTextViewText(R.id.widget_workplace_badge, snap.workplaceName)
                    views.setTextColor(R.id.widget_workplace_badge, palette.badgeText)
                    views.setInt(R.id.widget_workplace_badge, "setBackgroundColor", palette.badgeBg)
                } else {
                    views.setViewVisibility(R.id.widget_workplace_badge, View.GONE)
                }

                val shiftDisplay = snap.shiftLine.ifBlank {
                    val status = snap.resolvedShiftStatus()
                    if (snap.shiftTime.isNotBlank()) "$status • ${snap.shiftTime}" else status
                }
                views.setTextViewText(R.id.widget_shift_line, shiftDisplay)

                val isScheduleOnly = snap.privacyMode == "scheduleOnly"
                if (isScheduleOnly) {
                    views.setViewVisibility(R.id.widget_money_line, View.VISIBLE)
                    views.setTextViewText(
                        R.id.widget_money_line,
                        if (snap.isRussian) "Только расписание" else "Schedule only",
                    )
                    views.setTextColor(R.id.widget_money_line, palette.mutedText)
                    views.setViewVisibility(R.id.widget_payout_line, View.GONE)
                } else {
                    val moneyDisplay = snap.moneyLine.ifBlank {
                        if (snap.monthEarnings.isNotBlank()) {
                            if (snap.isRussian) "Месяц: ${snap.monthEarnings}" else "Month: ${snap.monthEarnings}"
                        } else {
                            ""
                        }
                    }
                    if (moneyDisplay.isNotBlank()) {
                        views.setViewVisibility(R.id.widget_money_line, View.VISIBLE)
                        views.setTextViewText(R.id.widget_money_line, moneyDisplay)
                    } else {
                        views.setViewVisibility(R.id.widget_money_line, View.GONE)
                    }

                    val payoutDisplay = snap.payoutLine.ifBlank {
                        if (snap.nextPayoutLabel.isNotBlank() && snap.nextPayoutAmount.isNotBlank()) {
                            val datePart = if (snap.nextPayoutDate.isNotBlank()) " (${snap.nextPayoutDate})" else ""
                            "${snap.nextPayoutLabel}: ${snap.nextPayoutAmount}$datePart"
                        } else {
                            ""
                        }
                    }
                    if (payoutDisplay.isNotBlank()) {
                        views.setViewVisibility(R.id.widget_payout_line, View.VISIBLE)
                        views.setTextViewText(R.id.widget_payout_line, payoutDisplay)
                    } else {
                        views.setViewVisibility(R.id.widget_payout_line, View.GONE)
                    }
                }
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                WidgetStateStore.createLaunchPendingIntent(context, 1002),
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
