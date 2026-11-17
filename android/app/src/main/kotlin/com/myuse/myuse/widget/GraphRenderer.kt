package com.myuse.myuse.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private const val DAYS = 7
private const val MIN_GRAPH_CONTRAST = 3.0

/** Device colours for dark backgrounds (light tints). */
private val PALETTE_ON_DARK = listOf(0xFF8AB4F8, 0xFFF28B82, 0xFF81C995, 0xFFFDD663).map { it.toInt() }

/** Device colours for light backgrounds (deep tones). */
private val PALETTE_ON_LIGHT = listOf(0xFF1A73E8, 0xFFC5221F, 0xFF188038, 0xFFB06000).map { it.toInt() }

private fun mix(from: Int, to: Int, t: Double): Int {
    fun ch(c: Int, shift: Int) = (c shr shift) and 0xFF
    fun lerp(a: Int, b: Int) = (a + (b - a) * t).roundToInt().coerceIn(0, 255)
    return (0xFF shl 24) or
        (lerp(ch(from, 16), ch(to, 16)) shl 16) or
        (lerp(ch(from, 8), ch(to, 8)) shl 8) or
        lerp(ch(from, 0), ch(to, 0))
}

/**
 * Four device colours, each with at least 3:1 contrast against [bgArgb] (taken at full opacity).
 * Dark and light backgrounds use different base palettes; a colour that still falls short (on
 * mid-tone backgrounds) is mixed towards white or black, whichever contrasts more with the bg.
 */
fun graphPalette(bgArgb: Int): List<Int> {
    val white = 0xFFFFFFFF.toInt()
    val black = 0xFF000000.toInt()
    val onDark = contrast(white, bgArgb) >= contrast(black, bgArgb)
    val extreme = if (onDark) white else black
    return (if (onDark) PALETTE_ON_DARK else PALETTE_ON_LIGHT).map { base ->
        var c = base
        var step = 1
        while (contrast(c, bgArgb) < MIN_GRAPH_CONTRAST && step <= 10) {
            c = mix(base, extreme, step / 10.0)
            step++
        }
        c
    }
}

/**
 * Pixel heights of each day's stacked segments, one list per day with one entry per device in
 * [order]. The tallest day is [maxPx] tall. Rounding is done on cumulative sums so a day's
 * segments add up to its own rounded height. Devices not in [order] are ignored.
 */
fun barHeights(
    week: List<Pair<String, Map<String, Int>>>,
    order: List<String>,
    maxPx: Int,
): List<List<Int>> {
    val values = week.map { (_, by) -> order.map { (by[it] ?: 0).coerceAtLeast(0).toLong() } }
    val maxTotal = values.maxOfOrNull { it.sum() } ?: 0L
    if (maxTotal <= 0L || maxPx <= 0) return values.map { day -> day.map { 0 } }
    return values.map { day ->
        var cum = 0L
        var prevPx = 0
        day.map { v ->
            cum += v
            val px = (cum.toDouble() * maxPx / maxTotal).roundToInt()
            (px - prevPx).also { prevPx = px }
        }
    }
}

/** Narrow weekday name ("M", "T", ...) for an ISO date, or "" when it can't be parsed. */
fun weekdayInitial(day: String, locale: Locale = Locale.getDefault()): String = try {
    LocalDate.parse(day).dayOfWeek.getDisplayName(TextStyle.NARROW, locale)
} catch (_: Exception) {
    ""
}

/**
 * Draws the last 7 days as stacked bars (one colour per device, in [deviceOrder]; [colors] is
 * matched by index and repeats if shorter) with weekday initials underneath. Days with no usage,
 * including an all-zero week, are drawn as faint baseline bars.
 */
fun renderGraph(
    week: List<Pair<String, Map<String, Int>>>,
    deviceOrder: List<String>,
    colors: List<Int>,
    textColor: Int,
    widthPx: Int,
    heightPx: Int,
): Bitmap {
    val w = widthPx.coerceAtLeast(1)
    val h = heightPx.coerceAtLeast(1)
    val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)

    val days = week.takeLast(DAYS)
    val slot = w / DAYS.toFloat()
    val barW = slot * 0.56f
    val textSize = max(1f, min(h * 0.16f, slot * 0.6f))
    val labelH = textSize * 1.4f
    val barBottom = h - labelH
    val heights = barHeights(days, deviceOrder, barBottom.toInt())
    val baselineH = max(2f, h * 0.02f)
    val radius = min(barW / 4f, baselineH)

    val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = textColor
        this.textSize = textSize
        textAlign = Paint.Align.CENTER
    }
    val baselinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = (textColor and 0x00FFFFFF) or (0x40 shl 24)
    }
    val barPaint = Paint(Paint.ANTI_ALIAS_FLAG)

    // Right-align so today is always the last slot, even with fewer than 7 days.
    val offset = DAYS - days.size
    days.forEachIndexed { i, (day, _) ->
        val cx = slot * (offset + i + 0.5f)
        val left = cx - barW / 2f
        val right = cx + barW / 2f
        val segs = heights[i]
        if (segs.sum() <= 0) {
            canvas.drawRoundRect(
                RectF(left, barBottom - baselineH, right, barBottom),
                radius, radius, baselinePaint,
            )
        } else {
            var y = barBottom
            segs.forEachIndexed { j, seg ->
                if (seg > 0 && colors.isNotEmpty()) {
                    barPaint.color = colors[j % colors.size]
                    canvas.drawRect(left, y - seg, right, y, barPaint)
                    y -= seg
                }
            }
        }
        canvas.drawText(weekdayInitial(day), cx, h - textSize * 0.3f, textPaint)
    }
    return bitmap
}
