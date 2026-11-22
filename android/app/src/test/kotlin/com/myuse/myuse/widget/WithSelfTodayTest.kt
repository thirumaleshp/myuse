package com.myuse.myuse.widget

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class WithSelfTodayTest {
    private val today = LocalDate.of(2026, 11, 17)

    private fun week(endDay: LocalDate) = (6 downTo 0).map { i ->
        val day = endDay.minusDays(i.toLong())
        day.toString() to mapOf("ph" to 100 + i, "pc" to 200 + i)
    }

    private fun snap(
        day: LocalDate = today,
        generatedAt: Long = 1_000L,
        selfId: String? = "ph",
        signedOut: Boolean = false,
    ) = Snapshot(
        signedOut = signedOut,
        day = day.toString(),
        generatedAtMillis = generatedAt,
        devices = listOf(
            DeviceToday("ph", "Phone", "android", 600),
            DeviceToday("pc", "PC", "windows", 3600),
        ),
        week = week(day),
        topAppsAll = listOf(AppTime("Code", "windows", 3600), AppTime("YouTube", "android", 600)),
        topAppsByDevice = mapOf(
            "ph" to listOf(AppTime("YouTube", null, 600)),
            "pc" to listOf(AppTime("Code", null, 3600)),
        ),
        selfId = selfId,
    )

    private val fresh = SelfToday(
        day = today,
        readAtMillis = 5_000L,
        apps = listOf(AppTime("Maps", null, 900), AppTime("YouTube", null, 700)),
    )

    @Test
    fun `same day, this phone's row, bar and apps come from the fresh reading`() {
        val out = withSelfToday(snap(), fresh)

        assertEquals("2026-11-17", out.day)
        assertEquals(5_000L, out.generatedAtMillis)
        assertEquals(listOf(1600, 3600), out.devices.map { it.todaySeconds })
        assertEquals(mapOf("ph" to 1600, "pc" to 200), out.week.last().second)
        assertEquals(week(today).dropLast(1), out.week.dropLast(1))
        assertEquals(listOf(AppTime("Maps", null, 900), AppTime("YouTube", null, 700)), out.topAppsByDevice["ph"])
        assertEquals(listOf(AppTime("Code", null, 3600)), out.topAppsByDevice["pc"])
        assertEquals(
            listOf(
                AppTime("Code", "windows", 3600),
                AppTime("Maps", "android", 900),
                AppTime("YouTube", "android", 700),
            ),
            out.topAppsAll,
        )
    }

    @Test
    fun `a same-day snapshot generated after the reading is kept as is`() {
        val newer = snap(generatedAt = 9_000L)
        assertSame(newer, withSelfToday(newer, fresh))
    }

    @Test
    fun `a snapshot from yesterday moves on to today`() {
        val yesterday = today.minusDays(1)
        val out = withSelfToday(snap(day = yesterday), fresh)

        assertEquals("2026-11-17", out.day)
        assertEquals("Today", headerLabel(out.day, today))
        // Other devices' numbers for today are not known yet.
        assertEquals(listOf(1600, 0), out.devices.map { it.todaySeconds })
        assertEquals((6 downTo 0).map { today.minusDays(it.toLong()).toString() }, out.week.map { it.first })
        // The six days it shares with the old week keep their numbers.
        assertEquals(week(yesterday).drop(1), out.week.dropLast(1))
        assertEquals(mapOf("ph" to 1600, "pc" to 0), out.week.last().second)
        assertEquals(emptyList<AppTime>(), out.topAppsByDevice["pc"])
        assertEquals(
            listOf(AppTime("Maps", "android", 900), AppTime("YouTube", "android", 700)),
            out.topAppsAll,
        )
    }

    @Test
    fun `a new day with no usage yet shows the empty state`() {
        val out = withSelfToday(snap(day = today.minusDays(1)), fresh.copy(apps = emptyList()))
        assertEquals("No usage yet today", emptyStateMessage(out))
    }

    @Test
    fun `top apps keep the five highest across devices`() {
        val many = fresh.copy(apps = (1..7).map { AppTime("App$it", null, 1000 - it) })
        val out = withSelfToday(snap(), many)
        assertEquals(5, out.topAppsByDevice["ph"]!!.size)
        assertEquals(listOf("Code", "App1", "App2", "App3", "App4"), out.topAppsAll.map { it.appName })
    }

    @Test
    fun `nothing to apply leaves the snapshot unchanged`() {
        val s = snap()
        assertSame(s, withSelfToday(s, null))
        val signedOut = snap(signedOut = true)
        assertSame(signedOut, withSelfToday(signedOut, fresh))
        val noSelf = snap(selfId = null)
        assertSame(noSelf, withSelfToday(noSelf, fresh))
        val unknownSelf = snap(selfId = "tablet")
        assertSame(unknownSelf, withSelfToday(unknownSelf, fresh))
        val later = snap(day = today.plusDays(1))
        assertSame(later, withSelfToday(later, fresh))
        val badDay = snap().copy(day = "17/11/2026")
        assertSame(badDay, withSelfToday(badDay, fresh))
    }

    @Test
    fun `the snapshot's selfId is parsed`() {
        val json = """{"v":1,"day":"2026-11-17","devices":[],"week":[],"topAppsAll":[],"topAppsByDevice":{}"""
        assertEquals("ph", parseSnapshot("""$json,"selfId":"ph"}""")!!.selfId)
        assertNull(parseSnapshot("$json}")!!.selfId)
    }
}
