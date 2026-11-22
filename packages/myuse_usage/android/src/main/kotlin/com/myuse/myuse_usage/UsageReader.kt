package com.myuse.myuse_usage

import android.Manifest
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process

/** One app's foreground time in a window. */
data class AppSeconds(val pkg: String, val label: String, val seconds: Int)

/**
 * Reads this phone's usage through UsageStatsManager. The plugin uses it for the app, and the
 * home-screen widgets call it directly, so both count the same way. Blocking: call it off the
 * main thread.
 */
class UsageReader(context: Context) {
    private val context: Context = context.applicationContext

    fun hasPermission(): Boolean {
        val ops = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        }
        return if (mode == AppOpsManager.MODE_DEFAULT) {
            context.checkCallingOrSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            mode == AppOpsManager.MODE_ALLOWED
        }
    }

    /**
     * Per-app usage for each of [windows] (start, end in epoch millis), leaving out the
     * launcher, the system UI and MyUse itself. Each list is sorted by seconds, highest first.
     *
     * One queryEvents covers [queryFromMs, latest end); [queryFromMs] defaults to the earliest
     * start and can reach further back, so events before a window set up its state at the
     * window's start. The exclusions and the app labels are looked up once.
     */
    fun usageByWindow(windows: List<Pair<Long, Long>>, queryFromMs: Long? = null): List<List<AppSeconds>> {
        if (windows.isEmpty()) return emptyList()
        val earliest = windows.minOf { it.first }
        val from = if (queryFromMs != null) minOf(queryFromMs, earliest) else earliest
        val to = windows.maxOf { it.second }
        val events = if (to > from) readEvents(from, to) else emptyList()
        val excluded = excludedPackages()
        val perWindow = windows.map { (start, end) ->
            UsageCounter.foregroundSeconds(events, start, end).filterKeys { it !in excluded }
        }
        val packages = perWindow.flatMapTo(HashSet()) { it.keys }
        val labels = if (packages.isEmpty()) emptyMap() else labels(packages)
        return perWindow.map { seconds ->
            seconds.map { (pkg, s) -> AppSeconds(pkg, labels[pkg] ?: pkg, s) }
                .sortedWith(
                    compareByDescending<AppSeconds> { it.seconds }.thenBy { it.label }.thenBy { it.pkg },
                )
        }
    }

    private fun readEvents(startMs: Long, endMs: Long): List<UsageEvent> {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = usm.queryEvents(startMs, endMs) ?: return emptyList()
        val out = ArrayList<UsageEvent>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val type = e.eventType
            if (type in UsageCounter.COUNTED_TYPES) {
                out.add(UsageEvent(e.packageName ?: "", e.className ?: "", type, e.timeStamp))
            }
        }
        return out
    }

    private fun excludedPackages(): Set<String> {
        val out = HashSet<String>()
        out.add("com.android.systemui")
        out.add(context.packageName)
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        for (ri in context.packageManager.queryIntentActivities(home, PackageManager.MATCH_DEFAULT_ONLY)) {
            out.add(ri.activityInfo.packageName)
        }
        return out
    }

    private fun labels(packages: Set<String>): Map<String, String> {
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
}
