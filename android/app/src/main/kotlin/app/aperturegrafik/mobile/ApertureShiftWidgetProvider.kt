package app.aperturegrafik.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import androidx.annotation.Keep

@Keep
class ApertureShiftWidgetProvider : AppWidgetProvider() {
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
            val component = ComponentName(context, ApertureShiftWidgetProvider::class.java)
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
                heightDp = 84,
                style = snap.style,
                isDark = snap.isDark,
                accentColor = snap.accentColor,
            )

            val views = RemoteViews(context.packageName, R.layout.widget_shift)
            views.setImageViewBitmap(R.id.widget_bg_image, bg)
            views.setTextColor(R.id.widget_shift_status, palette.accent)
            views.setTextColor(R.id.widget_shift_time, palette.primaryText)

            if (!snap.enabled) {
                views.setTextViewText(R.id.widget_shift_status, snap.title.uppercase())
                views.setTextViewText(
                    R.id.widget_shift_time,
                    if (snap.isRussian) "Виджет отключён" else "Widget disabled",
                )
                views.setTextColor(R.id.widget_shift_time, palette.mutedText)
                views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.GONE)
            } else if (!snap.hasSyncedData) {
                views.setTextViewText(
                    R.id.widget_shift_status,
                    if (snap.isRussian) "СИНХРОНИЗАЦИЯ" else "READY TO SYNC",
                )
                views.setTextViewText(
                    R.id.widget_shift_time,
                    if (snap.isRussian) "Откройте приложение" else "Open app to sync",
                )
                views.setViewVisibility(R.id.widget_workplace_badge_wrap, View.VISIBLE)
                views.setTextViewText(R.id.widget_workplace_badge, "Aperture")
                views.setTextColor(R.id.widget_workplace_badge, palette.badgeText)
                views.setImageViewBitmap(
                    R.id.widget_workplace_badge_bg,
                    WidgetStyleCanvasRenderer.renderRoundedBox(
                        widthPx = 96,
                        heightPx = 32,
                        fillColor = palette.badgeBg,
                        borderColor = palette.accent,
                        borderWidthPx = 1.5f,
                        radiusPx = WidgetStyleCanvasRenderer.boxRadiusFor(snap.style),
                    ),
                )
            } else {
                val statusText = snap.resolvedShiftStatus().uppercase()
                val timeText = snap.shiftTime.ifBlank {
                    snap.shiftLine.ifBlank {
                        if (snap.isRussian) "Нет смен" else "No shifts"
                    }
                }
                views.setTextViewText(R.id.widget_shift_status, statusText)
                views.setTextViewText(R.id.widget_shift_time, timeText)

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
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                WidgetStateStore.createLaunchPendingIntent(context, 1001),
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
