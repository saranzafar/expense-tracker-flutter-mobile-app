package com.example.xpense_traker

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Shows the string Dart last wrote under "balance_text". Dart decides whether
 * that is the amount or a mask (setting off, or "Hide amounts" on), so this
 * class never formats or sees money. Before Dart has written anything it shows
 * the mask.
 */
class BalanceWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val text = widgetData.getString("balance_text", null)
            ?: context.getString(R.string.widget_balance_placeholder)
        val caption = widgetData.getString("balance_caption", null)
            ?: context.getString(R.string.widget_balance_caption)
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_balance)
            views.setTextViewText(R.id.widget_balance_value, text)
            views.setTextViewText(R.id.widget_balance_caption, caption)
            views.setOnClickPendingIntent(
                R.id.widget_balance_root,
                HomeWidgetLaunchIntent.getActivity(
                    context, MainActivity::class.java, Uri.parse("xpense://home"),
                ),
            )
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
