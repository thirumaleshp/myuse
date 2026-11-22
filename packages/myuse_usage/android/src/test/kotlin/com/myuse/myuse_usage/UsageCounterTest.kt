package com.myuse.myuse_usage

import com.myuse.myuse_usage.UsageCounter.ACTIVITY_PAUSED
import com.myuse.myuse_usage.UsageCounter.ACTIVITY_RESUMED
import com.myuse.myuse_usage.UsageCounter.DEVICE_SHUTDOWN
import com.myuse.myuse_usage.UsageCounter.DEVICE_STARTUP
import com.myuse.myuse_usage.UsageCounter.KEYGUARD_SHOWN
import com.myuse.myuse_usage.UsageCounter.SCREEN_NON_INTERACTIVE
import org.junit.Assert.assertEquals
import org.junit.Test

class UsageCounterTest {
    private fun e(pkg: String, type: Int, ts: Long, cls: String = "Main") =
        UsageEvent(pkg = pkg, cls = cls, type = type, ts = ts)

    private fun count(events: List<UsageEvent>, startMs: Long = 0, endMs: Long = 100_000) =
        UsageCounter.foregroundSeconds(events, startMs, endMs)

    @Test
    fun `simple resume and pause`() {
        val r = count(listOf(e("A", ACTIVITY_RESUMED, 0), e("A", ACTIVITY_PAUSED, 60_000)), endMs = 120_000)
        assertEquals(mapOf("A" to 60), r)
    }

    @Test
    fun `another app's resume ends the current one`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0),
                e("B", ACTIVITY_RESUMED, 30_000),
                e("B", ACTIVITY_PAUSED, 90_000),
            ),
            endMs = 120_000,
        )
        assertEquals(mapOf("A" to 30, "B" to 60), r)
    }

    @Test
    fun `an app still open at the end counts up to endMs`() {
        assertEquals(mapOf("A" to 120), count(listOf(e("A", ACTIVITY_RESUMED, 0)), endMs = 120_000))
    }

    @Test
    fun `a first pause with no resume before it counts from startMs`() {
        assertEquals(mapOf("A" to 45), count(listOf(e("A", ACTIVITY_PAUSED, 45_000)), endMs = 120_000))
    }

    @Test
    fun `screen off ends the app`() {
        val r = count(listOf(e("A", ACTIVITY_RESUMED, 0), e("android", SCREEN_NON_INTERACTIVE, 10_000, cls = "")))
        assertEquals(mapOf("A" to 10), r)
    }

    @Test
    fun `keyguard shown ends the app`() {
        val r = count(listOf(e("A", ACTIVITY_RESUMED, 0), e("android", KEYGUARD_SHOWN, 15_000, cls = "")))
        assertEquals(mapOf("A" to 15), r)
    }

    @Test
    fun `shutdown ends the app and only time up to it counts`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0),
                e("android", DEVICE_SHUTDOWN, 10_000, cls = ""),
                e("android", DEVICE_STARTUP, 50_000, cls = ""),
                e("A", ACTIVITY_RESUMED, 60_000),
            ),
        )
        // 10 s before the shutdown + 40 s after the resume that follows the boot.
        assertEquals(mapOf("A" to 50), r)
    }

    @Test
    fun `a startup without a recorded shutdown credits no downtime`() {
        // A crash or battery pull leaves no shutdown event: the open app is dropped at startup
        // rather than credited for the time the phone was off.
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0),
                e("B", ACTIVITY_RESUMED, 20_000),
                e("android", DEVICE_STARTUP, 80_000, cls = ""),
                e("C", ACTIVITY_RESUMED, 90_000),
            ),
        )
        assertEquals(mapOf("A" to 20, "C" to 10), r)
    }

    @Test
    fun `each event type number acts as specified`() {
        // The UsageEvents.Event numbers, as literals. A opens at 0; the event under test comes
        // at 10 s.
        val cases = mapOf(
            1 to mapOf("A" to 10, "B" to 90), // ACTIVITY_RESUMED: B takes over
            2 to mapOf("A" to 10), // ACTIVITY_PAUSED (of A): A ends
            16 to mapOf("A" to 10), // SCREEN_NON_INTERACTIVE: A ends
            17 to mapOf("A" to 10), // KEYGUARD_SHOWN: A ends
            26 to mapOf("A" to 10), // DEVICE_SHUTDOWN: A ends
            27 to emptyMap(), // DEVICE_STARTUP with no shutdown: A's end is unknown, dropped
            23 to mapOf("A" to 100), // ACTIVITY_STOPPED: ignored
        )
        for ((type, expected) in cases) {
            val r = count(listOf(e("A", 1, 0), e(if (type == 2) "A" else "B", type, 10_000)))
            assertEquals("type $type", expected, r)
        }
        assertEquals(setOf(1, 2, 16, 17, 26, 27), UsageCounter.COUNTED_TYPES)
    }

    @Test
    fun `a session across midnight is split between the days`() {
        val day = 86_400_000L
        val d1 = 20_000 * day
        val events = listOf(e("A", ACTIVITY_RESUMED, d1 - 600_000), e("A", ACTIVITY_PAUSED, d1 + 600_000))
        assertEquals(mapOf("A" to 600), count(events, startMs = d1 - day, endMs = d1))
        assertEquals(mapOf("A" to 600), count(events, startMs = d1, endMs = d1 + day))
    }

    @Test
    fun `a pause on a later day leaves an earlier day empty`() {
        val d1 = 86_400_000L
        assertEquals(emptyMap<String, Int>(), count(listOf(e("A", ACTIVITY_PAUSED, d1 + 3_600_000)), endMs = d1))
    }

    @Test
    fun `a pause exactly at endMs is outside the window`() {
        val d1 = 86_400_000L
        assertEquals(emptyMap<String, Int>(), count(listOf(e("A", ACTIVITY_PAUSED, d1)), endMs = d1))
    }

    @Test
    fun `a later startup does not drop an app open at endMs`() {
        val d1 = 86_400_000L
        val events = listOf(e("A", ACTIVITY_RESUMED, d1 - 600_000), e("android", DEVICE_STARTUP, d1 + 3_600_000, cls = ""))
        assertEquals(mapOf("A" to 600), count(events, endMs = d1))
    }

    // ---- Several screens of one app ----

    @Test
    fun `a new screen resumed before the old one pauses keeps the app open`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0, cls = "Main"),
                e("A", ACTIVITY_RESUMED, 10_000, cls = "Detail"),
                e("A", ACTIVITY_PAUSED, 10_050, cls = "Main"),
                e("A", ACTIVITY_PAUSED, 60_000, cls = "Detail"),
            ),
        )
        assertEquals(mapOf("A" to 60), r)
    }

    @Test
    fun `a screen switch in the usual order counts the whole time`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0, cls = "Main"),
                e("A", ACTIVITY_PAUSED, 10_000, cls = "Main"),
                e("A", ACTIVITY_RESUMED, 10_000, cls = "Detail"),
                e("A", ACTIVITY_PAUSED, 60_000, cls = "Detail"),
            ),
        )
        assertEquals(mapOf("A" to 60), r)
    }

    @Test
    fun `two open screens of one class need two pauses`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0, cls = "Chat"),
                e("A", ACTIVITY_RESUMED, 10_000, cls = "Chat"),
                e("A", ACTIVITY_PAUSED, 10_050, cls = "Chat"),
                e("A", ACTIVITY_PAUSED, 60_000, cls = "Chat"),
            ),
        )
        assertEquals(mapOf("A" to 60), r)
    }

    @Test
    fun `a pause of a screen opened before the query does not end the app`() {
        // Main was open before startMs; Detail resumes inside the window, then Main pauses.
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 20_000, cls = "Detail"),
                e("A", ACTIVITY_PAUSED, 20_050, cls = "Main"),
                e("A", ACTIVITY_PAUSED, 50_000, cls = "Detail"),
            ),
        )
        assertEquals(mapOf("A" to 30), r)
    }

    @Test
    fun `another app takes over even with several screens open`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0, cls = "Main"),
                e("A", ACTIVITY_RESUMED, 5_000, cls = "Detail"),
                e("B", ACTIVITY_RESUMED, 20_000),
                e("A", ACTIVITY_PAUSED, 21_000, cls = "Main"),
                e("A", ACTIVITY_PAUSED, 22_000, cls = "Detail"),
                e("B", ACTIVITY_PAUSED, 50_000),
            ),
        )
        assertEquals(mapOf("A" to 20, "B" to 30), r)
    }

    @Test
    fun `screen off closes every open screen`() {
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0, cls = "Main"),
                e("A", ACTIVITY_RESUMED, 5_000, cls = "Detail"),
                e("android", SCREEN_NON_INTERACTIVE, 30_000, cls = ""),
                // Late pauses after the screen went off change nothing.
                e("A", ACTIVITY_PAUSED, 30_100, cls = "Main"),
                e("A", ACTIVITY_PAUSED, 30_200, cls = "Detail"),
                // After unlocking, Detail resumes alone and pauses once.
                e("A", ACTIVITY_RESUMED, 80_000, cls = "Detail"),
                e("A", ACTIVITY_PAUSED, 90_000, cls = "Detail"),
            ),
        )
        assertEquals(mapOf("A" to 40), r)
    }

    @Test
    fun `events sharing a timestamp keep their order`() {
        // Main pauses and Detail resumes in the same millisecond: still one open app.
        val r = count(
            listOf(
                e("A", ACTIVITY_RESUMED, 0, cls = "Main"),
                e("A", ACTIVITY_PAUSED, 10_000, cls = "Main"),
                e("A", ACTIVITY_RESUMED, 10_000, cls = "Detail"),
            ),
            endMs = 30_000,
        )
        assertEquals(mapOf("A" to 30), r)
    }
}
