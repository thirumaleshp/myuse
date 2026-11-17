package com.myuse.myuse.widget

import android.content.Context
import android.util.Log
import es.antonborri.home_widget.HomeWidgetScheduler
import java.time.Instant
import java.time.ZoneId

/** Seconds after local midnight at which the widgets redraw, so the clock has surely rolled over. */
private const val MIDNIGHT_DELAY_SECONDS = 5L

/**
 * Epoch millis of the start of the next local day after [now] in [zone], plus 5 seconds. Computed
 * on the calendar, so DST days of 23 or 25 hours still land on local midnight; when DST skips
 * midnight it is the day's first valid time.
 */
fun nextMidnightUpdateMillis(now: Instant, zone: ZoneId): Long {
    val tomorrow = now.atZone(zone).toLocalDate().plusDays(1)
    return tomorrow.atStartOfDay(zone).plusSeconds(MIDNIGHT_DELAY_SECONDS).toInstant().toEpochMilli()
}

/**
 * Arms one update of [providerClassName]'s widgets at the next local midnight, so the header turns
 * "Yesterday" even when nothing publishes. Called from each receiver's onUpdate, which runs after
 * every publish, config save and scheduled update, so the schedule keeps renewing itself while a
 * widget exists. Uses home_widget's scheduler: an inexact alarm (no exact-alarm permission).
 */
fun scheduleMidnightUpdate(context: Context, providerClassName: String) {
    try {
        val at = nextMidnightUpdateMillis(Instant.now(), ZoneId.systemDefault())
        HomeWidgetScheduler.schedule(context, providerClassName, listOf(at))
    } catch (e: Exception) {
        Log.w("MyUseWidget", "Scheduling the midnight update failed", e)
    }
}
