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
