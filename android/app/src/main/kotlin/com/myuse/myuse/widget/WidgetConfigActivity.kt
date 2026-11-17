package com.myuse.myuse.widget

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import android.util.Log
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.lifecycle.lifecycleScope
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.launch

/**
 * Hosts the Flutter widget settings screen, both on placement (APPWIDGET_CONFIGURE) and from the
 * widget's ⚙. It is exported, so it only shows anything for a widget id that belongs to one of
 * this app's two providers.
 */
class WidgetConfigActivity : FlutterActivity() {
    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID
    private var size: String? = null
    private var finishing = false

    override fun onCreate(savedInstanceState: Bundle?) {
        appWidgetId = intent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        size = if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            null
        } else {
            val provider = AppWidgetManager.getInstance(this).getAppWidgetInfo(appWidgetId)?.provider
            widgetSizeFor(provider?.packageName, provider?.className, packageName)
        }
        // Back, a crash or process death before Save must not place the widget.
        setResult(RESULT_CANCELED)
        super.onCreate(savedInstanceState)
        // finish() from onCreate skips onStart, so the Dart entrypoint never runs.
        if (size == null) finish()
    }

    override fun getInitialRoute(): String =
        size?.let { "/widget-config?id=$appWidgetId&size=$it" } ?: "/"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "finish") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(null)
            if (call.argument<Boolean>("saved") == true) finishSaved() else finishCancelled()
        }
    }

    private fun finishCancelled() {
        if (finishing) return
        finishing = true
        setResult(RESULT_CANCELED)
        finish()
    }

    private fun finishSaved() {
        if (finishing) return
        finishing = true
        val wide = size == SIZE_WIDE
        lifecycleScope.launch {
            try {
                val glanceId = GlanceAppWidgetManager(this@WidgetConfigActivity).getGlanceIdBy(appWidgetId)
                if (wide) {
                    DevicesPanelWidget().update(this@WidgetConfigActivity, glanceId)
                } else {
                    DevicesWidget().update(this@WidgetConfigActivity, glanceId)
                }
            } catch (e: Exception) {
                // The config is saved and Dart already asked every widget to redraw.
                Log.w(TAG, "Glance update for $appWidgetId failed", e)
            }
            setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
            finish()
        }
    }

    private companion object {
        const val CHANNEL = "myuse/widget_config"
        const val TAG = "WidgetConfigActivity"
    }
}

const val SIZE_SMALL = "small"
const val SIZE_WIDE = "wide"

/**
 * `small` for DevicesWidgetReceiver, `wide` for DevicesPanelWidgetReceiver, or null when the
 * provider is missing or is not one of this app's receivers (the activity is exported).
 */
fun widgetSizeFor(providerPackage: String?, providerClass: String?, ownPackage: String): String? {
    if (providerPackage == null || providerPackage != ownPackage) return null
    return when (providerClass) {
        DevicesWidgetReceiver::class.java.name -> SIZE_SMALL
        DevicesPanelWidgetReceiver::class.java.name -> SIZE_WIDE
        else -> null
    }
}
