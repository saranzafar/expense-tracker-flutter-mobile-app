package com.example.xpense_traker

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * Two buttons that open the add drawer with the type preselected. The deep
 * link is read on the Dart side (HomeWidget.widgetClicked / initiallyLaunched).
 * No data is stored in this widget, so nothing private can show on it.
 */
class QuickAddWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_quick_add)
            views.setOnClickPendingIntent(
                R.id.widget_add_expense,
                HomeWidgetLaunchIntent.getActivity(
                    context, MainActivity::class.java, Uri.parse("xpense://add/expense"),
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_add_income,
                HomeWidgetLaunchIntent.getActivity(
                    context, MainActivity::class.java, Uri.parse("xpense://add/income"),
                ),
            )
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
