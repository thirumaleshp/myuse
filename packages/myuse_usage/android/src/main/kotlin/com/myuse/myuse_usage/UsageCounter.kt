package com.myuse.myuse_usage

/** One `UsageEvents.Event`, reduced to what [UsageCounter] reads. */
data class UsageEvent(
    val pkg: String,
    /** The activity (screen) class; empty for events that have none. */
    val cls: String,
    val type: Int,
    val ts: Long,
)

/**
 * Turns usage events into foreground time per app. The one place this is computed: the app's
 * collector and the home-screen widgets both use it, so they always agree.
 */
object UsageCounter {
    // UsageEvents.Event types, as literals since some constants are newer than minSdk.
    const val ACTIVITY_RESUMED = 1
    const val ACTIVITY_PAUSED = 2
    const val SCREEN_NON_INTERACTIVE = 16
    const val KEYGUARD_SHOWN = 17
    const val DEVICE_SHUTDOWN = 26
    const val DEVICE_STARTUP = 27

    /** The event types [foregroundSeconds] reads; every other type is ignored. */
    val COUNTED_TYPES = setOf(
        ACTIVITY_RESUMED,
        ACTIVITY_PAUSED,
        SCREEN_NON_INTERACTIVE,
        KEYGUARD_SHOWN,
        DEVICE_SHUTDOWN,
        DEVICE_STARTUP,
    )

    /**
     * Whole foreground seconds per package within `[startMs, endMs)`; packages with none are left
     * out.
     *
     * One app is in the foreground at a time: another app's RESUMED ends the current one, and a
     * late PAUSED from the app it replaced is ignored. Within the current app each open screen
     * is counted, and the app stays in the foreground until its last open screen pauses. Android
     * can log a new screen's RESUMED before the old screen's PAUSED; ending the app at that
     * PAUSED would lose all the time on the new screen. Android's own UsageStats counts the same
     * way, per screen. Screens are told apart by class only (instance ids are hidden API), so
     * each class keeps a count of open screens: two open screens of one class need two PAUSEDs.
     *
     * Screen off, keyguard and shutdown end the app. A startup without a recorded shutdown
     * (crash, battery pull) drops the open app, since its end is unknown.
     *
     * [events] may run past [endMs] (one multi-day query serves every day); those later events
     * are ignored, as if the query had ended at [endMs]. Events before [startMs] only set up the
     * state at [startMs]. A PAUSED that comes first, with no RESUMED before it, is credited from
     * [startMs]: that app was already open when the query began.
     */
    fun foregroundSeconds(events: List<UsageEvent>, startMs: Long, endMs: Long): Map<String, Int> {
        // A stable sort keeps the OS order of events that share a timestamp.
        val sorted = events.sortedBy { it.ts }
        val totalsMs = HashMap<String, Long>()
        var current: String? = null
        // Open screens of [current]: class -> how many are resumed.
        val openScreens = HashMap<String, Int>()
        var openedAt = 0L
        var anyOpened = false

        fun credit(pkg: String, from: Long, to: Long) {
            val f = maxOf(from, startMs)
            val t = minOf(to, endMs)
            if (t > f) totalsMs[pkg] = (totalsMs[pkg] ?: 0L) + (t - f)
        }

        fun close(at: Long) {
            current?.let { credit(it, openedAt, at) }
            current = null
            openScreens.clear()
        }

        for (ev in sorted) {
            // Otherwise a later day's PAUSED with no RESUMED before it would credit this whole
            // window, and a later startup would drop an app still open at endMs.
            if (ev.ts >= endMs) break
            when (ev.type) {
                ACTIVITY_RESUMED -> {
                    if (current != ev.pkg) {
                        close(ev.ts)
                        current = ev.pkg
                        openedAt = ev.ts
                    }
                    openScreens[ev.cls] = (openScreens[ev.cls] ?: 0) + 1
                    anyOpened = true
                }
                ACTIVITY_PAUSED -> {
                    if (current == ev.pkg) {
                        val open = openScreens[ev.cls] ?: 0
                        if (open > 1) openScreens[ev.cls] = open - 1 else openScreens.remove(ev.cls)
                        if (openScreens.isEmpty()) close(ev.ts)
                    } else if (current == null && !anyOpened) {
                        credit(ev.pkg, startMs, ev.ts)
                    }
                    anyOpened = true
                }
                SCREEN_NON_INTERACTIVE, KEYGUARD_SHOWN, DEVICE_SHUTDOWN -> close(ev.ts)
                DEVICE_STARTUP -> {
                    // Nothing survives a reboot. After a recorded shutdown this is a no-op;
                    // without one the end of the open app is unknown, and closing here would
                    // credit the time the phone was off, so it is dropped instead.
                    current = null
                    openScreens.clear()
                }
            }
        }
        close(endMs)

        val out = HashMap<String, Int>()
        for ((pkg, ms) in totalsMs) {
            val seconds = (ms / 1000).toInt()
            if (seconds > 0) out[pkg] = seconds
        }
        return out
    }
}
