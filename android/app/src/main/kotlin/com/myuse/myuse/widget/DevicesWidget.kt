package com.myuse.myuse.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.LocalSize
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.padding
import androidx.glance.text.Text
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** 2×2: header, total, then up to 3 devices (all) or the selected device's top 2 apps. */
class DevicesWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Exact

    // home_widget's state wraps its SharedPreferences. Reading it through currentState() means
    // each update() (from HomeWidget.updateWidget) recomposes with fresh data, even while a
    // Glance session is still running and provideGlance is not called again.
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
                WidgetFrame(colors, appWidgetId) { DevicesContent(snapshot, config, colors) }
            }
        }
    }
}

class DevicesWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = DevicesWidget()

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        super.onUpdate(context, appWidgetManager, appWidgetIds)
        scheduleMidnightUpdate(context, javaClass.name)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        removeWidgetConfigs(context, appWidgetIds)
    }
}

@Composable
private fun DevicesContent(s: Snapshot?, config: WidgetConfig, colors: WidgetColors) {
    val empty = emptyStateMessage(s)
    if (s == null || empty != null) {
        val header = if (s == null || s.signedOut) "MyUse" else headerText(s.day, s.generatedAtMillis, LocalDate.now())
        EmptyState(colors, header, empty ?: "")
        return
    }
    val header = headerText(s.day, s.generatedAtMillis, LocalDate.now())
    val probe = deviceRows(s, config.devices, 3)
    val single = config.devices != "all" && !probe.deviceNotFound
    val total = selectionTotal(s, probe, config.devices)

    Column(modifier = GlanceModifier.fillMaxSize()) {
        HeaderRow(colors, header)
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(text = formatDuration(total), style = textStyle(colors, 22.sp, bold = true), maxLines = 1)
            if (single) {
                val d = probe.rows.first()
                Text(
                    text = "${platformEmoji(d.platform)} ${d.name}",
                    style = textStyle(colors, 12.sp),
                    maxLines = 1,
                    modifier = GlanceModifier.defaultWeight().padding(start = 8.dp),
                )
            }
        }
        if (probe.deviceNotFound) DeviceNotFoundHint(colors)
        VerticalGap(4.dp)
        if (single) {
            AppsList(colors, topApps(s, config.devices, 2))
        } else {
            // header ≈ 20dp, total ≈ 30dp, hint ≈ 14dp, gap 4dp.
            val used = 54.dp + (if (probe.deviceNotFound) 14.dp else 0.dp)
            val lines = linesIn(LocalSize.current.height - FRAME_PADDING * 2 - used)
            DeviceRowsList(colors, deviceRows(s, config.devices, rowCap(lines, s.devices.size, 3)))
        }
    }
}
