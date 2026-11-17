package com.myuse.myuse.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.action.actionStartActivity
import androidx.glance.action.clickable
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.myuse.myuse.MainActivity
import com.myuse.myuse.R
import es.antonborri.home_widget.HomeWidgetPlugin
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.min
import kotlin.math.roundToInt

// ---- Storage (home_widget's SharedPreferences) ----

const val SNAPSHOT_KEY = "widget_snapshot"

fun configKey(appWidgetId: Int) = "widget_config_$appWidgetId"

/** Called from the receivers' onDeleted: drops each removed widget's config. */
fun removeWidgetConfigs(context: Context, appWidgetIds: IntArray) {
    val editor = HomeWidgetPlugin.getData(context).edit()
    for (id in appWidgetIds) {
        editor.remove(configKey(id))
        // home_widget's type marker for the same key (written by saveWidgetData).
        editor.remove("home_widget.double.${configKey(id)}")
    }
    editor.apply()
}

// ---- Pure helpers (unit tested) ----

private val HH_MM = DateTimeFormatter.ofPattern("HH:mm")

/** "Today · 14:05" / "Yesterday · 14:05"; the time is dropped when [generatedAtMillis] is null. */
fun headerText(
    day: String?,
    generatedAtMillis: Long?,
    today: LocalDate,
    zone: ZoneId = ZoneId.systemDefault(),
): String {
    val label = headerLabel(day, today)
    val time = generatedAtMillis?.let { HH_MM.format(Instant.ofEpochMilli(it).atZone(zone)) }
    return if (time == null) label else "$label · $time"
}

fun platformEmoji(platform: String?): String = when (platform) {
    "android" -> "📱"
    "windows" -> "💻"
    else -> "•"
}

/** The empty-state copy for this snapshot, or null when there is usage to show. */
fun emptyStateMessage(s: Snapshot?): String? = when {
    s == null -> "Open MyUse once to set up"
    s.signedOut -> "Open MyUse to sign in"
    s.devices.all { it.todaySeconds <= 0 } -> "No usage yet today"
    else -> null
}

private const val MAX_GRAPH_W = 800
private const val MAX_GRAPH_H = 400

/** Scales (w, h) down uniformly to fit 800×400 px, which keeps RemoteViews bitmaps small. */
fun cappedBitmapSize(w: Int, h: Int): Pair<Int, Int> {
    val cw = w.coerceAtLeast(1)
    val ch = h.coerceAtLeast(1)
    val scale = min(1.0, min(MAX_GRAPH_W.toDouble() / cw, MAX_GRAPH_H.toDouble() / ch))
    return (cw * scale).roundToInt().coerceAtLeast(1) to (ch * scale).roundToInt().coerceAtLeast(1)
}

/** Sum for the selection: the selected device's own seconds, otherwise every device's. */
fun selectionTotal(s: Snapshot, rows: DeviceRows, selected: String): Int =
    if (selected != "all" && !rows.deviceNotFound) rows.rows.sumOf { it.todaySeconds }
    else s.devices.sumOf { it.todaySeconds }

// ---- Colours ----

/**
 * Resolved colours for one widget. [fill] is tinted onto an opaque shape at [fillAlpha];
 * [text] is used for all text. The ARGB ints are what the graph bitmap is drawn against.
 */
class WidgetColors(
    val fill: ColorProvider,
    val fillAlpha: Float,
    val text: ColorProvider,
    val textArgb: Int,
    val bgArgb: Int,
)

private fun parseHex(hex: String): Int =
    try {
        (0xFF000000.toInt()) or hex.removePrefix("#").toInt(16)
    } catch (_: Exception) {
        0xFF1E1E2E.toInt()
    }

@Composable
fun resolveColors(config: WidgetConfig): WidgetColors {
    val context = LocalContext.current
    if (config.bg == "system") {
        // System colours follow the launcher's light/dark theme; opacity is for custom colours only.
        val fill = GlanceTheme.colors.widgetBackground
        val bgArgb = fill.getColor(context).toArgb()
        val text = when (config.text) {
            "auto" -> GlanceTheme.colors.onSurface
            else -> ColorProvider(Color(resolveTextColor(bgArgb, config.text)))
        }
        return WidgetColors(fill, 1f, text, text.getColor(context).toArgb(), bgArgb)
    }
    val bgArgb = parseHex(config.bg)
    val textArgb = resolveTextColor(bgArgb, config.text)
    return WidgetColors(
        fill = ColorProvider(Color(bgArgb)),
        fillAlpha = config.opacity,
        text = ColorProvider(Color(textArgb)),
        textArgb = textArgb,
        bgArgb = bgArgb,
    )
}

// ---- Shared composables ----

fun textStyle(colors: WidgetColors, size: TextUnit = 13.sp, bold: Boolean = false) = TextStyle(
    color = colors.text,
    fontSize = size,
    fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
)

/**
 * Rounded background in the chosen colour/opacity with a 1dp frosted border (text colour at 12%).
 * Both layers are white shape drawables tinted at runtime, so the corners work on every API level
 * (radius: system widget radius on 31+, 16dp before). Tapping anywhere opens the app, except the
 * ⚙ in the top-right corner, which is drawn over the content (see [GearButton]).
 */
@Composable
fun WidgetFrame(colors: WidgetColors, appWidgetId: Int, content: @Composable () -> Unit) {
    var root = GlanceModifier
        .fillMaxSize()
        .appWidgetBackground()
        .background(
            imageProvider = ImageProvider(R.drawable.widget_fill),
            alpha = colors.fillAlpha,
            colorFilter = ColorFilter.tint(colors.fill),
        )
        .clickable(actionStartActivity<MainActivity>())
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        root = root.cornerRadius(android.R.dimen.system_app_widget_background_radius)
    }
    Box(modifier = root, contentAlignment = Alignment.TopEnd) {
        Box(
            modifier = GlanceModifier
                .fillMaxSize()
                .background(
                    imageProvider = ImageProvider(R.drawable.widget_border),
                    alpha = 0.12f,
                    colorFilter = ColorFilter.tint(colors.text),
                )
                .padding(FRAME_PADDING),
        ) {
            content()
        }
        GearButton(colors, appWidgetId)
    }
}

val FRAME_PADDING: Dp = 12.dp

/** Size of the ⚙ tap area in the frame's top-right corner (at least 40dp for touch). */
val GEAR_TOUCH_SIZE: Dp = 40.dp

/** Room a header row leaves on its right so its text doesn't run under the ⚙. */
val GEAR_SPACE: Dp = 22.dp

/**
 * The ⚙: opens WidgetConfigActivity for this widget. The glyph stays small but its tap area is
 * [GEAR_TOUCH_SIZE] square, overlaid on the frame's corner (partly over the padding) so it doesn't
 * make the header row taller. Its centre lines up with the first text row.
 */
@Composable
fun GearButton(colors: WidgetColors, appWidgetId: Int) {
    val context = LocalContext.current
    val intent = Intent(context, WidgetConfigActivity::class.java)
        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
    Box(
        modifier = GlanceModifier
            .size(GEAR_TOUCH_SIZE)
            .clickable(actionStartActivity(intent))
            .semantics { contentDescription = "Widget settings" },
        contentAlignment = Alignment.Center,
    ) {
        Text(text = "⚙", style = textStyle(colors, 15.sp))
    }
}

/** Keeps a header row's text clear of the overlaid ⚙. */
@Composable
fun GearSpace() = Spacer(GlanceModifier.width(GEAR_SPACE))

/** One "📱 Name ..... 2h 42m" line. */
@Composable
fun LabelValueRow(colors: WidgetColors, label: String, value: String, size: TextUnit = 13.sp) {
    Row(
        modifier = GlanceModifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text = label, style = textStyle(colors, size), maxLines = 1, modifier = GlanceModifier.defaultWeight())
        Text(text = value, style = textStyle(colors, size), maxLines = 1, modifier = GlanceModifier.padding(start = 6.dp))
    }
}

@Composable
fun DeviceRowsList(colors: WidgetColors, rows: DeviceRows) {
    for (d in rows.rows) {
        LabelValueRow(colors, "${platformEmoji(d.platform)} ${d.name}", formatDuration(d.todaySeconds))
    }
    if (rows.moreCount > 0) {
        Text(text = "+${rows.moreCount} more", style = textStyle(colors, 12.sp), maxLines = 1)
    }
}

@Composable
fun AppsList(colors: WidgetColors, apps: List<AppTime>) {
    for (a in apps) {
        val label = if (a.platform != null) "${platformEmoji(a.platform)} ${a.appName}" else a.appName
        LabelValueRow(colors, label, formatDuration(a.seconds))
    }
}

@Composable
fun DeviceNotFoundHint(colors: WidgetColors) {
    Text(text = "device not found", style = textStyle(colors, 11.sp), maxLines = 1)
}

/** Header row: label/time on the left, room for the frame's ⚙ on the right. */
@Composable
fun HeaderRow(colors: WidgetColors, text: String) {
    Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(text = text, style = textStyle(colors, 12.sp), maxLines = 1, modifier = GlanceModifier.defaultWeight())
        GearSpace()
    }
}

/** Centered empty-state message under a header row (the frame keeps the ⚙ reachable). */
@Composable
fun EmptyState(colors: WidgetColors, header: String, message: String) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
        HeaderRow(colors, header)
        Box(
            modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            contentAlignment = Alignment.Center,
        ) {
            Text(text = message, style = textStyle(colors, 13.sp))
        }
    }
}

@Composable
fun VerticalGap(h: Dp) = Spacer(GlanceModifier.height(h))

/** A string from home_widget's prefs; null when missing or stored with another type. */
fun SharedPreferences.stringOrNull(key: String): String? =
    try {
        getString(key, null)
    } catch (_: ClassCastException) {
        null
    }

/** Approximate height of one 13sp text line, used to decide how many rows fit. */
val LINE_HEIGHT: Dp = 18.dp

/**
 * How many device rows to show when [lines] text lines fit, [deviceCount] devices exist and at
 * most [cap] rows are allowed. Leaves a line for "+N more" when devices overflow. At least 1.
 */
fun rowCap(lines: Int, deviceCount: Int, cap: Int): Int {
    val fit = min(cap, lines)
    val rows = if (deviceCount > fit && fit >= lines) fit - 1 else fit
    return rows.coerceAtLeast(1)
}

/** Text lines of [LINE_HEIGHT] that fit in [available]. */
fun linesIn(available: Dp): Int = (available.value / LINE_HEIGHT.value).toInt().coerceAtLeast(0)
