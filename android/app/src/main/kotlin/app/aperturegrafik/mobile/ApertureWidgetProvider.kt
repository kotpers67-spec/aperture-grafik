package app.aperturegrafik.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews

class ApertureWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        private const val PREFS_NAME = "aperture_widget_prefs"

        fun saveState(
            context: Context,
            enabled: Boolean,
            title: String,
            shiftLine: String,
            moneyLine: String,
            payoutLine: String,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putBoolean("enabled", enabled)
                .putString("title", title)
                .putString("shiftLine", shiftLine)
                .putString("moneyLine", moneyLine)
                .putString("payoutLine", payoutLine)
                .apply()
            updateAll(context)
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, ApertureWidgetProvider::class.java)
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
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val title = prefs.getString("title", "Aperture Grafik") ?: "Aperture Grafik"
            val shiftLine = prefs.getString("shiftLine", "Откройте приложение для синхронизации") ?: ""
            val moneyLine = prefs.getString("moneyLine", "") ?: ""
            val payoutLine = prefs.getString("payoutLine", "") ?: ""

            val views = RemoteViews(context.packageName, R.layout.aperture_widget)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_shift_line, shiftLine)

            if (moneyLine.isNotEmpty()) {
                views.setViewVisibility(R.id.widget_money_line, View.VISIBLE)
                views.setTextViewText(R.id.widget_money_line, moneyLine)
            } else {
                views.setViewVisibility(R.id.widget_money_line, View.GONE)
            }

            if (payoutLine.isNotEmpty()) {
                views.setViewVisibility(R.id.widget_payout_line, View.VISIBLE)
                views.setTextViewText(R.id.widget_payout_line, payoutLine)
            } else {
                views.setViewVisibility(R.id.widget_payout_line, View.GONE)
            }

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
