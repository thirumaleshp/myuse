package com.myuse.myuse.widget

import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject

data class DeviceToday(
    val id: String,
    val name: String,
    val platform: String,
    val todaySeconds: Int,
)

data class AppTime(val appName: String, val platform: String?, val seconds: Int)

data class Snapshot(
    val signedOut: Boolean,
    val day: String?,
    val generatedAtMillis: Long?,
    val devices: List<DeviceToday>,
    val week: List<Pair<String, Map<String, Int>>>,
    val topAppsAll: List<AppTime>,
    val topAppsByDevice: Map<String, List<AppTime>>,
    /** This phone's device id, so the widget can refresh its row on its own. */
    val selfId: String? = null,
)

data class WidgetConfig(
    val devices: String,
    val panel: String,
    val bg: String,
    val text: String,
    val opacity: Float,
)

private fun JSONObject.strOrNull(key: String): String? = opt(key) as? String

private fun JSONObject.intOrNull(key: String): Int? =
    (opt(key) as? Number)?.let { if (it.toDouble().isFinite()) it.toInt() else null }

private fun parseApps(arr: JSONArray?, withPlatform: Boolean): List<AppTime> {
    if (arr == null) return emptyList()
    val out = ArrayList<AppTime>()
    for (i in 0 until arr.length()) {
        try {
            val o = arr.optJSONObject(i) ?: continue
            val name = o.strOrNull("appName") ?: continue
            val secs = o.intOrNull("seconds") ?: continue
            val platform = if (withPlatform) o.strOrNull("platform") else null
            out.add(AppTime(name, platform, secs))
        } catch (_: Exception) {
        }
    }
    return out
}

/** Returns null for null/blank/invalid JSON or an unsupported schema version. */
fun parseSnapshot(json: String?): Snapshot? {
    if (json.isNullOrBlank()) return null
    return try {
        val root = JSONObject(json)
        if (root.optInt("v", -1) != 1) return null
        if (root.optBoolean("signedOut", false)) {
            return Snapshot(true, null, null, emptyList(), emptyList(), emptyList(), emptyMap())
        }

        val devices = ArrayList<DeviceToday>()
        root.optJSONArray("devices")?.let { arr ->
            for (i in 0 until arr.length()) {
                try {
                    val o = arr.optJSONObject(i) ?: continue
                    val id = o.strOrNull("id") ?: continue
                    val name = o.strOrNull("name") ?: continue
                    val platform = o.strOrNull("platform") ?: continue
                    val secs = o.intOrNull("todaySeconds") ?: continue
                    devices.add(DeviceToday(id, name, platform, secs))
                } catch (_: Exception) {
                }
            }
        }

        val week = ArrayList<Pair<String, Map<String, Int>>>()
        root.optJSONArray("week")?.let { arr ->
            for (i in 0 until arr.length()) {
                try {
                    val o = arr.optJSONObject(i) ?: continue
                    val day = o.strOrNull("day") ?: continue
                    val by = o.optJSONObject("byDevice") ?: continue
                    val m = LinkedHashMap<String, Int>()
                    for (k in by.keys()) {
                        (by.opt(k) as? Number)?.let { m[k] = it.toInt() }
                    }
                    week.add(day to m)
                } catch (_: Exception) {
                }
            }
        }

        val byDevice = LinkedHashMap<String, List<AppTime>>()
        root.optJSONObject("topAppsByDevice")?.let { o ->
            for (k in o.keys()) {
                byDevice[k] = parseApps(o.optJSONArray(k), false)
            }
        }

        val generatedAt = root.strOrNull("generatedAt")?.let {
            try {
                Instant.parse(it).toEpochMilli()
            } catch (_: Exception) {
                null
            }
        }

        Snapshot(
            signedOut = false,
            day = root.strOrNull("day"),
            generatedAtMillis = generatedAt,
            devices = devices,
            week = week,
            topAppsAll = parseApps(root.optJSONArray("topAppsAll"), true),
            topAppsByDevice = byDevice,
            selfId = root.strOrNull("selfId"),
        )
    } catch (_: Exception) {
        null
    }
}

private val HEX_BG = Regex("^#[0-9a-fA-F]{6}$")

/** Never throws; each field falls back to its default. */
fun parseConfig(json: String?): WidgetConfig {
    val defaults = WidgetConfig("all", "graph", "#1E1E2E", "auto", 0.65f)
    if (json.isNullOrBlank()) return defaults
    return try {
        val o = JSONObject(json)
        val devices = o.strOrNull("devices")?.takeIf { it.isNotEmpty() } ?: defaults.devices
        val panel = o.strOrNull("panel")?.takeIf { it == "graph" || it == "apps" } ?: defaults.panel
        val bg = o.strOrNull("bg")?.takeIf { it == "system" || HEX_BG.matches(it) } ?: defaults.bg
        val text = o.strOrNull("text")?.takeIf { it == "auto" || it == "light" || it == "dark" }
            ?: defaults.text
        val opacity = (o.opt("opacity") as? Number)?.toDouble()
            ?.takeIf { it.isFinite() }
            ?.coerceIn(0.0, 1.0)?.toFloat() ?: defaults.opacity
        WidgetConfig(devices, panel, bg, text, opacity)
    } catch (_: Exception) {
        defaults
    }
}
