package com.myuse.myuse.widget

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetLogicTest {
    private fun dev(id: String, name: String, secs: Int, platform: String = "android") =
        DeviceToday(id, name, platform, secs)

    private fun snap(
        devices: List<DeviceToday> = emptyList(),
        all: List<AppTime> = emptyList(),
        byDevice: Map<String, List<AppTime>> = emptyMap(),
    ) = Snapshot(false, "2026-11-17", 0L, devices, emptyList(), all, byDevice)

    @Test
    fun `formatDuration matches app`() {
        assertEquals("6h 02m", formatDuration(21720))
        assertEquals("48m", formatDuration(2880))
        assertEquals("<1m", formatDuration(30))
        assertEquals("1h 00m", formatDuration(3600))
    }

    @Test
    fun `header says Yesterday for old snapshot`() {
        val today = LocalDate.of(2026, 11, 17)
        assertEquals("Today", headerLabel("2026-11-17", today))
        assertEquals("Yesterday", headerLabel("2026-11-16", today))
        assertEquals("Today", headerLabel(null, today))
        assertEquals("Today", headerLabel("2026-11-18", today))
    }

    @Test
    fun `devices sorted desc and capped with more count`() {
        val s = snap(
            devices = listOf(
                dev("a", "Alpha", 100), dev("b", "Beta", 500), dev("c", "Gamma", 300),
                dev("d", "Delta", 300), dev("e", "Eps", 50),
            ),
        )
        val r = deviceRows(s, "all", 3)
        assertEquals(listOf("b", "d", "c"), r.rows.map { it.id })
        assertEquals(2, r.moreCount)
        assertFalse(r.deviceNotFound)
    }

    @Test
    fun `missing selected device falls back to all`() {
        val s = snap(devices = listOf(dev("a", "A", 10), dev("b", "B", 20)))
        val r = deviceRows(s, "gone", 4)
        assertTrue(r.deviceNotFound)
        assertEquals(listOf("b", "a"), r.rows.map { it.id })
        val one = deviceRows(s, "a", 4)
        assertEquals(listOf("a"), one.rows.map { it.id })
        assertFalse(one.deviceNotFound)
        assertEquals(0, one.moreCount)
    }

    @Test
    fun `single device top apps`() {
        val s = snap(
            devices = listOf(dev("a", "A", 10)),
            all = listOf(AppTime("X", "android", 9), AppTime("Y", "windows", 8), AppTime("Z", "android", 7)),
            byDevice = mapOf("a" to listOf(AppTime("P", null, 5), AppTime("Q", null, 4), AppTime("R", null, 3))),
        )
        assertEquals(listOf("X", "Y"), topApps(s, "all", 2).map { it.appName })
        assertEquals("android", topApps(s, "all", 2)[0].platform)
        val one = topApps(s, "a", 2)
        assertEquals(listOf("P", "Q"), one.map { it.appName })
        assertNull(one[0].platform)
        assertEquals(listOf("X", "Y", "Z"), topApps(s, "missing", 3).map { it.appName })
    }

    @Test
    fun `parseSnapshot handles signedOut and garbage`() {
        assertNull(parseSnapshot(null))
        assertNull(parseSnapshot(""))
        assertNull(parseSnapshot("   "))
        assertNull(parseSnapshot("not json"))
        assertNull(parseSnapshot("""{"v":2}"""))
        val out = parseSnapshot("""{"v":1,"signedOut":true}""")
        assertNotNull(out)
        assertTrue(out!!.signedOut)
        assertTrue(out.devices.isEmpty())

        val json = """{"v":1,"generatedAt":"2026-11-17T10:30:00.000Z","day":"2026-11-17",
          "devices":[{"id":"a","name":"Phone","platform":"android","todaySeconds":120,"lastSeenAt":null},
                     {"bad":1}],
          "week":[{"day":"2026-11-17","byDevice":{"a":120}}],
          "topAppsAll":[{"deviceId":"a","platform":"android","appName":"Chrome","seconds":100},{"x":1}],
          "topAppsByDevice":{"a":[{"appName":"Chrome","seconds":100}]}}"""
        val s = parseSnapshot(json)!!
        assertFalse(s.signedOut)
        assertEquals("2026-11-17", s.day)
        assertEquals(java.time.Instant.parse("2026-11-17T10:30:00Z").toEpochMilli(), s.generatedAtMillis)
        assertEquals(1, s.devices.size)
        assertEquals(120, s.devices[0].todaySeconds)
        assertEquals(listOf("2026-11-17" to mapOf("a" to 120)), s.week)
        assertEquals(1, s.topAppsAll.size)
        assertEquals("android", s.topAppsAll[0].platform)
        assertEquals("Chrome", s.topAppsByDevice["a"]!![0].appName)
        assertNull(s.topAppsByDevice["a"]!![0].platform)
    }

    @Test
    fun `parseConfig defaults`() {
        val d = WidgetConfig("all", "graph", "#1E1E2E", "auto", 0.65f)
        assertEquals(d, parseConfig(null))
        assertEquals(d, parseConfig("garbage"))
        assertEquals(d, parseConfig("{}"))
        assertEquals(d, parseConfig("""{"devices":5,"panel":"x","bg":"red","text":"y","opacity":"a"}"""))
        val c = parseConfig("""{"devices":"d1","panel":"apps","bg":"system","text":"dark","opacity":0.3}""")
        assertEquals(WidgetConfig("d1", "apps", "system", "dark", 0.3f), c)
        assertEquals(1f, parseConfig("""{"opacity":7}""").opacity)
    }

    @Test
    fun `auto text dark on light bg`() {
        val white = 0xFFFFFFFF.toInt()
        val dark = 0xFF000000.toInt()
        assertEquals(dark, resolveTextColor(0xFFF5F5F5.toInt(), "auto"))
        assertEquals(dark, resolveTextColor(0xFFFFF1D6.toInt(), "auto"))
        assertEquals(white, resolveTextColor(0xFF1E1E2E.toInt(), "auto"))
        assertEquals(white, resolveTextColor(0xFFF5F5F5.toInt(), "light"))
        assertEquals(dark, resolveTextColor(0xFF1E1E2E.toInt(), "dark"))
    }

    @Test
    fun `auto text contrast at least 4_5 over presets`() {
        val presets = listOf(0x1E1E2E, 0x0F172A, 0x1B4332, 0x4A1D3D, 0x1D4ED8, 0xB91C1C, 0xF5F5F5, 0xFFF1D6)
        for (p in presets) {
            val bg = (0xFF000000L or p.toLong()).toInt()
            val t = resolveTextColor(bg, "auto")
            assertTrue("preset ${Integer.toHexString(p)}", contrast(t, bg) >= 4.5)
        }
    }

    @Test
    fun `auto text contrast at least 4_5 on every grey and random colours`() {
        val backgrounds = (0..255).map { v -> (0xFF000000L or (v.toLong() shl 16) or (v.toLong() shl 8) or v.toLong()).toInt() }
            .toMutableList()
        val random = java.util.Random(20261117L)
        repeat(500) { backgrounds.add(0xFF000000.toInt() or random.nextInt(0x1000000)) }
        for (bg in backgrounds) {
            val t = resolveTextColor(bg, "auto")
            assertTrue("bg ${Integer.toHexString(bg)}", contrast(t, bg) >= 4.5)
        }
    }
}
