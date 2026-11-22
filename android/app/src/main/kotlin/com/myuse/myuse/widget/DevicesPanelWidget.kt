package com.myuse.myuse.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.Text
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** 2×4: devices on the left; a 7-day graph or the top 3 apps on the right. */
class DevicesPanelWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Exact

    // See DevicesWidget: currentState() makes update() recompose with fresh prefs.
    override val stateDefinition = HomeWidgetGlanceStateDefinition()

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(id)
        // This phone's own numbers, read when the widget updates (every 30 minutes, at midnight,
        // after a publish), so its row is current even when the background sync has not run. A
        // session that is still running reuses this reading; withSelfToday then prefers a newer
        // snapshot.
        val fresh = withContext(Dispatchers.IO) { readSelfToday(context) }
        provideContent {
            val prefs = currentState<HomeWidgetGlanceState>().preferences
            val snapshot = parseSnapshot(prefs.stringOrNull(SNAPSHOT_KEY))?.let { withSelfToday(it, fresh) }
            val config = parseConfig(prefs.stringOrNull(configKey(appWidgetId)))
            GlanceTheme {
                val colors = resolveColors(config)
                WidgetFrame(colors, appWidgetId) { PanelContent(snapshot, config, colors) }
            }
        }
    }
}

class DevicesPanelWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = DevicesPanelWidget()

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        super.onUpdate(context, appWidgetManager, appWidgetIds)
        scheduleMidnightUpdate(context, javaClass.name)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        removeWidgetConfigs(context, appWidgetIds)
    }
}

private val COLUMN_GAP = 12.dp
private val GEAR_ROW = 20.dp

@Composable
private fun PanelContent(s: Snapshot?, config: WidgetConfig, colors: WidgetColors) {
    val empty = emptyStateMessage(s)
    if (s == null || empty != null) {
        val header = if (s == null || s.signedOut) "MyUse" else headerText(s.day, s.generatedAtMillis, LocalDate.now())
        EmptyState(colors, header, empty ?: "")
        return
    }
    val size = LocalSize.current
    val header = headerText(s.day, s.generatedAtMillis, LocalDate.now())
    val probe = deviceRows(s, config.devices, 4)
    val single = config.devices != "all" && !probe.deviceNotFound
    val total = selectionTotal(s, probe, config.devices)

    Row(modifier = GlanceModifier.fillMaxSize()) {
        Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
            Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = header,
                    style = textStyle(colors, 12.sp),
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight(),
                )
                Text(
                    text = formatDuration(total),
                    style = textStyle(colors, 16.sp, bold = true),
                    maxLines = 1,
                    modifier = GlanceModifier.padding(start = 6.dp),
                )
            }
            if (probe.deviceNotFound) DeviceNotFoundHint(colors)
            VerticalGap(4.dp)
            // header row ≈ 22dp, hint ≈ 14dp, gap 4dp.
            val used = 26.dp + (if (probe.deviceNotFound) 14.dp else 0.dp)
            val lines = linesIn(size.height - FRAME_PADDING * 2 - used)
            val cap = if (single) 1 else rowCap(lines, s.devices.size, 4)
            DeviceRowsList(colors, deviceRows(s, config.devices, cap))
        }
        Spacer(GlanceModifier.width(COLUMN_GAP))
        Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
            // Room for the frame's overlaid ⚙.
            Spacer(GlanceModifier.height(GEAR_ROW))
            if (config.panel == "apps") {
                AppsList(colors, topApps(s, config.devices, 3))
            } else {
                Box(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
                    WeekGraph(s, config, colors, single)
                }
            }
        }
    }
}

@Composable
private fun WeekGraph(s: Snapshot, config: WidgetConfig, colors: WidgetColors, single: Boolean) {
    val size = LocalSize.current
    val density = LocalContext.current.resources.displayMetrics.density
    val wDp = (size.width - FRAME_PADDING * 2 - COLUMN_GAP) / 2
    val hDp = size.height - FRAME_PADDING * 2 - GEAR_ROW
    val (wPx, hPx) = cappedBitmapSize(
        (wDp.value * density).roundToInt(),
        (hDp.value * density).roundToInt(),
    )

    // Colours follow the snapshot's device order, so a device keeps its colour when filtered.
    val palette = graphPalette(colors.bgArgb)
    val indexed = s.devices.withIndex().filter { !single || it.value.id == config.devices }
    val bitmap = renderGraph(
        week = s.week,
        deviceOrder = indexed.map { it.value.id },
        colors = indexed.map { palette[it.index % palette.size] },
        textColor = colors.textArgb,
        widthPx = wPx,
        heightPx = hPx,
    )
    Image(
        provider = ImageProvider(bitmap),
        contentDescription = "Screen time, last 7 days",
        contentScale = ContentScale.Fit,
        modifier = GlanceModifier.fillMaxSize(),
    )
}
