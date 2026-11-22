package com.myuse.myuse.widget

import java.time.LocalDate
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

private const val WHITE = 0xFFFFFFFF.toInt()
private const val DARK = 0xFF000000.toInt()

/** Mirrors the app's formatDuration: "6h 02m" / "48m" / "<1m". */
fun formatDuration(seconds: Int): String {
    val h = seconds / 3600
    val m = (seconds % 3600) / 60
    if (h >= 1) return "${h}h ${m.toString().padStart(2, '0')}m"
    if (m >= 1) return "${m}m"
    return "<1m"
}

/** "Yesterday" only when the snapshot day is before [today]; null or future is "Today". */
fun headerLabel(snapshotDay: String?, today: LocalDate): String {
    val day = try {
        snapshotDay?.let { LocalDate.parse(it) }
    } catch (_: Exception) {
        null
    } ?: return "Today"
    return if (day.isBefore(today)) "Yesterday" else "Today"
}

data class DeviceRows(val rows: List<DeviceToday>, val moreCount: Int, val deviceNotFound: Boolean)

fun deviceRows(s: Snapshot, selected: String, max: Int): DeviceRows {
    if (selected != "all") {
        val d = s.devices.firstOrNull { it.id == selected }
        if (d != null) return DeviceRows(listOf(d), 0, false)
    }
    val sorted = s.devices.sortedWith(
        compareByDescending<DeviceToday> { it.todaySeconds }.thenBy { it.name },
    )
    val cap = max.coerceAtLeast(0)
    return DeviceRows(
        rows = sorted.take(cap),
        moreCount = (sorted.size - cap).coerceAtLeast(0),
        deviceNotFound = selected != "all",
    )
}

fun topApps(s: Snapshot, selected: String, n: Int): List<AppTime> {
    if (selected != "all") {
        val list = s.topAppsByDevice[selected]
        if (list != null) return list.take(n)
    }
    return s.topAppsAll.take(n)
}

private fun luminance(argb: Int): Double {
    fun lin(c: Double) = if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
    val r = ((argb shr 16) and 0xFF) / 255.0
    val g = ((argb shr 8) and 0xFF) / 255.0
    val b = (argb and 0xFF) / 255.0
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
}

/** WCAG contrast ratio (1..21), symmetric. */
fun contrast(a: Int, b: Int): Double {
    val la = luminance(a)
    val lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

/**
 * "light" is white, "dark" is black, otherwise whichever contrasts more (tie: white). Black (not
 * near-black) keeps auto at least 4.5:1 on every background (the two cross over at about 4.58:1).
 */
fun resolveTextColor(bgArgb: Int, mode: String): Int = when (mode) {
    "light" -> WHITE
    "dark" -> DARK
    else -> if (contrast(WHITE, bgArgb) >= contrast(DARK, bgArgb)) WHITE else DARK
}

// ---- This phone's own numbers ----

private const val TOP_N = 5
private const val WEEK_DAYS = 7

/** This phone's usage today, read on the phone when a widget redraws. [apps] is sorted by seconds, highest first. */
data class SelfToday(val day: LocalDate, val readAtMillis: Long, val apps: List<AppTime>)

/**
 * [s] with this phone's numbers replaced by [fresh], so its row stays current when no publish has
 * run: the background sync can be delayed for hours, or skipped while offline or by battery
 * saving. Mirrors the app's offline fallback (WidgetSnapshot.withLocalTotals): on a new day every
 * other device starts at 0 and the week moves on to end today, since their numbers for today are
 * not known yet. The header time becomes the moment [fresh] was read.
 *
 * Unchanged when there is nothing to apply: no [fresh], a signed-out snapshot, no selfId or no
 * such device, no readable day, a snapshot from a later day than [fresh] (the clock moved back),
 * or a same-day snapshot generated after [fresh] was read (it is newer).
 */
fun withSelfToday(s: Snapshot, fresh: SelfToday?): Snapshot {
    if (fresh == null || s.signedOut) return s
    val selfId = s.selfId ?: return s
    if (s.devices.none { it.id == selfId }) return s
    val snapDay = try {
        s.day?.let { LocalDate.parse(it) }
    } catch (_: Exception) {
        null
    } ?: return s
    if (snapDay.isAfter(fresh.day)) return s
    val newDay = snapDay.isBefore(fresh.day)
    if (!newDay && (s.generatedAtMillis ?: 0L) > fresh.readAtMillis) return s

    val total = fresh.apps.sumOf { it.seconds }
    val todayKey = fresh.day.toString()

    val devices = s.devices.map { d ->
        when {
            d.id == selfId -> d.copy(todaySeconds = total)
            newDay -> d.copy(todaySeconds = 0)
            else -> d
        }
    }

    val week = if (newDay) {
        val oldWeek = s.week.toMap()
        (WEEK_DAYS - 1 downTo 0).map { i ->
            val key = fresh.day.minusDays(i.toLong()).toString()
            key to (oldWeek[key] ?: s.devices.associate { it.id to 0 })
        }
    } else {
        s.week
    }.map { (day, byDevice) -> if (day == todayKey) day to (byDevice + (selfId to total)) else day to byDevice }

    val byDevice = LinkedHashMap<String, List<AppTime>>()
    for ((id, apps) in s.topAppsByDevice) byDevice[id] = if (newDay) emptyList() else apps
    byDevice[selfId] = fresh.apps.take(TOP_N).map { AppTime(it.appName, null, it.seconds) }

    // Each device's top N holds every app of the overall top N, so merging them is exact.
    val platformById = devices.associate { it.id to it.platform }
    val all = byDevice.flatMap { (id, apps) -> apps.map { id to it } }
        .sortedWith(
            compareByDescending<Pair<String, AppTime>> { it.second.seconds }
                .thenBy { it.second.appName }
                .thenBy { it.first },
        )
        .take(TOP_N)
        .map { (id, a) -> AppTime(a.appName, platformById[id], a.seconds) }

    return s.copy(
        day = todayKey,
        generatedAtMillis = fresh.readAtMillis,
        devices = devices,
        week = week,
        topAppsAll = all,
        topAppsByDevice = byDevice,
    )
}
