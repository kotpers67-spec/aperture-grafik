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
            val (widthDp, heightDp) = WidgetStateStore.resolveWidgetSizeDp(
                context = context,
                appWidgetManager = appWidgetManager,
                appWidgetId = appWidgetId,
                defaultWidthDp = 180,
                defaultHeightDp = 84,
            )
            val bg = WidgetStyleCanvasRenderer.renderBackground(
                widthDp = widthDp,
                heightDp = heightDp,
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
                WidgetStateStore.bindWorkplaceBadge(views, snap, palette, overrideText = "Aperture")
            } else if (snap.isShiftExpired()) {
                views.setTextViewText(
                    R.id.widget_shift_status,
                    if (snap.isRussian) "СИНХРОНИЗАЦИЯ" else "SYNC NEEDED",
                )
                views.setTextViewText(
                    R.id.widget_shift_time,
                    if (snap.isRussian) "Откройте приложение" else "Open app to sync",
                )
                views.setTextColor(R.id.widget_shift_time, palette.mutedText)
                WidgetStateStore.bindWorkplaceBadge(views, snap, palette)
            } else {
                val statusText = snap.resolvedShiftStatus().uppercase()
                val timeText = snap.shiftTime.ifBlank {
                    snap.shiftLine.ifBlank {
                        if (snap.isRussian) "Нет смен" else "No shifts"
                    }
                }
                views.setTextViewText(R.id.widget_shift_status, statusText)
                views.setTextViewText(R.id.widget_shift_time, timeText)
                WidgetStateStore.bindWorkplaceBadge(views, snap, palette)
            }

            views.setOnClickPendingIntent(
                R.id.widget_root,
                WidgetStateStore.createLaunchPendingIntent(context, 1001),
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
