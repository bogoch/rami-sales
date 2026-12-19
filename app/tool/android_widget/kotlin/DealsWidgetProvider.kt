package com.bogoch.rami_sales

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Home-screen widget: today's best deals in the current store. The app writes the data (lib/home_widget.dart). */
class DealsWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val rows = listOf(
            Triple(R.id.row0, R.id.pct0, Pair(R.id.desc0, R.id.price0)),
            Triple(R.id.row1, R.id.pct1, Pair(R.id.desc1, R.id.price1)),
            Triple(R.id.row2, R.id.pct2, Pair(R.id.desc2, R.id.price2)),
        )
        val count = widgetData.getInt("w_count", 0)
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.deals_widget).apply {
                setTextViewText(R.id.title, widgetData.getString("w_title", "מבצעי רמי"))
                setTextViewText(R.id.updated, widgetData.getString("w_updated", ""))
                rows.forEachIndexed { i, (row, pct, rest) ->
                    if (i < count) {
                        setViewVisibility(row, View.VISIBLE)
                        setTextViewText(pct, widgetData.getString("w_pct$i", ""))
                        setTextViewText(rest.first, widgetData.getString("w_desc$i", ""))
                        setTextViewText(rest.second, widgetData.getString("w_price$i", ""))
                    } else {
                        setViewVisibility(row, View.GONE)
                    }
                }
                setViewVisibility(R.id.empty, if (count == 0) View.VISIBLE else View.GONE)
                setOnClickPendingIntent(R.id.root, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java))
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
