package com.iflotech.iris

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONException
import org.json.JSONObject

/** The small usage widget (2x2): Main only. */
class UsageWidgetSmall : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) = UsageWidgetRenderer.update(
        context, appWidgetManager, appWidgetIds, widgetData, R.layout.usage_widget_small, slots = 1,
    )
}

/** The medium usage widget (4x2): Main and Secondary. */
class UsageWidgetMedium : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) = UsageWidgetRenderer.update(
        context, appWidgetManager, appWidgetIds, widgetData, R.layout.usage_widget_medium, slots = 2,
    )
}

/**
 * Lays out the snapshot the app writes (`lib/data/usage/widget_snapshot.dart`, key `iris.usage.snapshot`, version 1).
 * Every text arrives written; this only hides a run-out time that has passed and colours the "as of" stamp once the
 * snapshot is an hour old. The snapshot holds provider names, window labels, percentages and times only.
 */
internal object UsageWidgetRenderer {
    private const val TAG = "IrisUsageWidget"
    private const val KEY = "iris.usage.snapshot"
    private const val VERSION = 1
    private const val STALE_AFTER_MS = 3_600_000L

    /** From 85% used the bar turns the needs-you hue, as on the home strip. */
    private const val WARN_FRACTION = 0.85
    private const val BAR_MAX = 1000

    private class Entry(
        val name: String,
        val window: String,
        val fraction: Double,
        val usedText: String,
        val resetsText: String,
        val runsOutAt: Long?,
        val runsOutText: String?,
    )

    private class Snapshot(val asOf: Long, val asOfText: String, val entries: List<Entry>)

    private class Slot(
        val entry: Int,
        val name: Int,
        val window: Int,
        val bar: Int,
        val barWarning: Int,
        val used: Int,
        val resets: Int,
        val runsOut: Int,
    )

    private val slotIds = listOf(
        Slot(
            R.id.usage_entry_0, R.id.usage_name_0, R.id.usage_window_0, R.id.usage_bar_0,
            R.id.usage_bar_warning_0, R.id.usage_used_0, R.id.usage_resets_0, R.id.usage_runs_out_0,
        ),
        Slot(
            R.id.usage_entry_1, R.id.usage_name_1, R.id.usage_window_1, R.id.usage_bar_1,
            R.id.usage_bar_warning_1, R.id.usage_used_1, R.id.usage_resets_1, R.id.usage_runs_out_1,
        ),
    )

    fun update(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray,
        data: SharedPreferences,
        layout: Int,
        slots: Int,
    ) {
        val snapshot = parse(data.getString(KEY, null))
        val now = System.currentTimeMillis()
        for (id in ids) {
            val views = RemoteViews(context.packageName, layout)
            views.setOnClickPendingIntent(
                R.id.usage_widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            bind(views, snapshot, slots, now)
            manager.updateAppWidget(id, views)
        }
    }

    private fun bind(views: RemoteViews, snapshot: Snapshot?, slots: Int, now: Long) {
        if (snapshot == null) {
            views.setViewVisibility(R.id.usage_content, View.GONE)
            views.setViewVisibility(R.id.usage_as_of, View.GONE)
            views.setViewVisibility(R.id.usage_as_of_stale, View.GONE)
            views.setViewVisibility(R.id.usage_empty, View.VISIBLE)
            return
        }
        views.setViewVisibility(R.id.usage_empty, View.GONE)
        views.setViewVisibility(R.id.usage_content, View.VISIBLE)
        for (index in 0 until slots) {
            val slot = slotIds[index]
            val entry = snapshot.entries.getOrNull(index)
            if (entry == null) {
                // The medium widget with Main only: the space stays, empty.
                views.setViewVisibility(slot.entry, View.INVISIBLE)
                continue
            }
            views.setViewVisibility(slot.entry, View.VISIBLE)
            views.setTextViewText(slot.name, entry.name)
            views.setTextViewText(slot.window, entry.window)
            val warn = entry.fraction >= WARN_FRACTION
            val progress = (entry.fraction.coerceIn(0.0, 1.0) * BAR_MAX).toInt()
            views.setViewVisibility(slot.bar, if (warn) View.GONE else View.VISIBLE)
            views.setViewVisibility(slot.barWarning, if (warn) View.VISIBLE else View.GONE)
            views.setProgressBar(if (warn) slot.barWarning else slot.bar, BAR_MAX, progress, false)
            views.setTextViewText(slot.used, entry.usedText)
            views.setTextViewText(slot.resets, entry.resetsText)
            views.setViewVisibility(slot.resets, if (entry.resetsText.isEmpty()) View.GONE else View.VISIBLE)
            // A run-out time that has passed is no longer a forecast: never show "runs out ~2:50" at 4:00.
            val runsOut = entry.runsOutText?.takeIf { entry.runsOutAt != null && entry.runsOutAt > now }
            views.setTextViewText(slot.runsOut, runsOut ?: "")
            views.setViewVisibility(slot.runsOut, if (runsOut == null) View.GONE else View.VISIBLE)
        }
        val stale = now - snapshot.asOf > STALE_AFTER_MS
        views.setTextViewText(R.id.usage_as_of, snapshot.asOfText)
        views.setTextViewText(R.id.usage_as_of_stale, snapshot.asOfText)
        views.setViewVisibility(R.id.usage_as_of, if (stale) View.GONE else View.VISIBLE)
        views.setViewVisibility(R.id.usage_as_of_stale, if (stale) View.VISIBLE else View.GONE)
    }

    /** Null for no snapshot, another version, a damaged one, or one with nothing to show. */
    private fun parse(stored: String?): Snapshot? {
        if (stored.isNullOrEmpty()) return null
        return try {
            val json = JSONObject(stored)
            if (json.optInt("v", -1) != VERSION) return null
            val list = json.optJSONArray("entries") ?: return null
            val entries = (0 until list.length()).mapNotNull { i ->
                val e = list.optJSONObject(i) ?: return@mapNotNull null
                Entry(
                    name = e.optString("name"),
                    window = e.optString("window"),
                    fraction = e.optDouble("fraction", 0.0).takeUnless { it.isNaN() } ?: 0.0,
                    usedText = e.optString("used_text"),
                    resetsText = e.optString("resets_text"),
                    runsOutAt = if (e.isNull("runs_out_at")) null else e.optLong("runs_out_at"),
                    runsOutText = if (e.isNull("runs_out_text")) null else e.optString("runs_out_text"),
                )
            }
            if (entries.isEmpty()) return null
            Snapshot(json.optLong("as_of"), json.optString("as_of_text"), entries)
        } catch (error: JSONException) {
            Log.w(TAG, "unreadable usage snapshot: ${error.javaClass.simpleName}")
            null
        }
    }
}
