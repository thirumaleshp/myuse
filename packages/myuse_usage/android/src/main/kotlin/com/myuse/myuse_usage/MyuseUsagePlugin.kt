package com.myuse.myuse_usage

import android.Manifest
import android.app.Activity
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The `myuse/usage` channel. A plugin (not MainActivity code) so it is
 * registered on every engine, including workmanager's background one.
 */
class MyuseUsagePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    companion object {
        /**
         * The UsageEvents.Event types Dart's foregroundSeconds uses:
         * ACTIVITY_RESUMED (1), ACTIVITY_PAUSED (2), SCREEN_NON_INTERACTIVE
         * (16), KEYGUARD_SHOWN (17), DEVICE_SHUTDOWN (26), DEVICE_STARTUP (27).
         * Literals, since some constants are newer than minSdk.
         */
        private val FORWARDED_EVENT_TYPES = setOf(1, 2, 16, 17, 26, 27)
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "myuse/usage")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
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
            "hasPermission" -> result.success(hasUsagePermission())
            "openSettings" -> openSettings(result)
            "queryEvents" -> {
                val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                val endMs = (call.argument<Number>("endMs") ?: 0).toLong()
                result.success(queryEvents(startMs, endMs))
            }
            "appLabels" -> {
                val pkgs = call.argument<List<String>>("packages") ?: emptyList()
                result.success(appLabels(pkgs))
            }
            "excludedPackages" -> result.success(excludedPackages())
            else -> result.notImplemented()
        }
    }

    private fun openSettings(result: MethodChannel.Result) {
        val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
        try {
            val a = activity
            if (a != null) {
                a.startActivity(intent)
            } else {
                // No activity (e.g. a background engine): start a new task.
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("open_settings_failed", e.message, null)
        }
    }

    private fun hasUsagePermission(): Boolean {
        val ops = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName
            )
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName
            )
        }
        return if (mode == AppOpsManager.MODE_DEFAULT) {
            context.checkCallingOrSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            mode == AppOpsManager.MODE_ALLOWED
        }
    }

    private fun queryEvents(startMs: Long, endMs: Long): List<Map<String, Any>> {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = usm.queryEvents(startMs, endMs)
        val out = ArrayList<Map<String, Any>>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val type = e.eventType
            if (type in FORWARDED_EVENT_TYPES) {
                out.add(
                    mapOf(
                        "pkg" to (e.packageName ?: ""),
                        "type" to type,
                        "ts" to e.timeStamp
                    )
                )
            }
        }
        return out
    }

    private fun appLabels(packages: List<String>): Map<String, String> {
        val pm = context.packageManager
        val out = HashMap<String, String>()
        for (p in packages) {
            try {
                out[p] = pm.getApplicationLabel(pm.getApplicationInfo(p, 0)).toString()
            } catch (_: PackageManager.NameNotFoundException) {
            }
        }
        return out
    }

    private fun excludedPackages(): List<String> {
        val out = LinkedHashSet<String>()
        out.add("com.android.systemui")
        out.add(context.packageName)
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        for (ri in context.packageManager.queryIntentActivities(home, PackageManager.MATCH_DEFAULT_ONLY)) {
            out.add(ri.activityInfo.packageName)
        }
        return out.toList()
    }
}
