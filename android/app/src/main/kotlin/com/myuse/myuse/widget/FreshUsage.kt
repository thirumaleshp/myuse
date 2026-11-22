package com.myuse.myuse.widget

import android.content.Context
import android.util.Log
import com.myuse.myuse_usage.UsageReader
import java.time.Instant
import java.time.ZoneId

/**
 * This phone's usage today, read on the phone itself with the same counter the app uses. Null
 * without usage access or on any failure; never throws. Blocking: call it off the main thread.
 */
fun readSelfToday(context: Context, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): SelfToday? =
    try {
        val reader = UsageReader(context)
        if (!reader.hasPermission()) {
            null
        } else {
            val today = now.atZone(zone).toLocalDate()
            val startMs = today.atStartOfDay(zone).toInstant().toEpochMilli()
            // From yesterday's midnight, like the app's collector, so an app open across midnight
            // is split the same way.
            val queryFromMs = today.minusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
            val nowMs = now.toEpochMilli()
            val apps = reader.usageByWindow(listOf(startMs to nowMs), queryFromMs).firstOrNull().orEmpty()
            SelfToday(today, nowMs, apps.map { AppTime(it.label, null, it.seconds) })
        }
    } catch (e: Exception) {
        Log.w("MyUseWidget", "Reading this phone's usage failed", e)
        null
    }
