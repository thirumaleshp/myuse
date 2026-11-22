package com.myuse.myuse_usage

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * The `myuse/usage` channel. A plugin (not MainActivity code) so it is
 * registered on every engine, including workmanager's background one.
 */
class MyuseUsagePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private lateinit var reader: UsageReader
    private var activity: Activity? = null

    /** Runs the slow queries off the main thread, one at a time. */
    private var executor: ExecutorService? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        reader = UsageReader(context)
        executor = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "myuse/usage")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor?.shutdown()
        executor = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasPermission" -> result.success(reader.hasPermission())
            "openSettings" -> openFirst(result, listOf(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)))
            "usageByWindow" -> {
                val windows = parseWindows(call.argument<List<Any?>>("windows"))
                inBackground(result) {
                    reader.usageByWindow(windows).map { apps ->
                        apps.map { mapOf("pkg" to it.pkg, "label" to it.label, "seconds" to it.seconds) }
                    }
                }
            }
            "ignoresBatteryOptimizations" -> {
                val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                result.success(pm.isIgnoringBatteryOptimizations(context.packageName))
            }
            "openBatteryOptimizationSettings" -> {
                val pkg = Uri.parse("package:${context.packageName}")
                // Asks directly where allowed; otherwise the list to find MyUse in, then the
                // app's own settings page.
                openFirst(
                    result,
                    listOf(
                        Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg),
                        Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg),
                    ),
                )
            }
            else -> result.notImplemented()
        }
    }

    /** `[[startMs, endMs], ...]` from Dart; malformed entries are skipped. */
    private fun parseWindows(raw: List<Any?>?): List<Pair<Long, Long>> =
        raw.orEmpty().mapNotNull { w ->
            val pair = w as? List<*> ?: return@mapNotNull null
            val start = (pair.getOrNull(0) as? Number)?.toLong() ?: return@mapNotNull null
            val end = (pair.getOrNull(1) as? Number)?.toLong() ?: return@mapNotNull null
            start to end
        }

    /**
     * Runs [work] on [executor] and replies on the main thread, where
     * MethodChannel results must be delivered. Any Throwable is caught, not
     * just Exception: an Error (OutOfMemoryError, LinkageError) would
     * otherwise end the task without a reply and leave the Dart call (and
     * every later sync waiting on it) hanging.
     */
    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        val ex = executor
        if (ex == null) {
            result.error("detached", "The usage plugin is detached", null)
            return
        }
        try {
            ex.execute {
                var value: Any? = null
                var failure: Throwable? = null
                try {
                    value = work()
                } catch (e: Throwable) {
                    failure = e
                }
                mainHandler.post {
                    val f = failure
                    if (f == null) {
                        result.success(value)
                    } else {
                        result.error("usage_query_failed", f.message, null)
                    }
                }
            }
        } catch (e: RejectedExecutionException) {
            result.error("detached", e.message, null)
        }
    }

    /** Starts the first of [intents] that opens, then replies. */
    private fun openFirst(result: MethodChannel.Result, intents: List<Intent>) {
        var failure: Exception? = null
        for (intent in intents) {
            try {
                val a = activity
                if (a != null) {
                    a.startActivity(intent)
                } else {
                    // No activity (e.g. a background engine): start a new task.
                    context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
                result.success(null)
                return
            } catch (e: Exception) {
                failure = e
            }
        }
        result.error("open_settings_failed", failure?.message, null)
    }
}
