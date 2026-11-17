package com.myuse.myuse.widget

import java.time.LocalDate
import java.time.ZoneOffset
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetUiTest {
    private val zone = ZoneOffset.ofHoursMinutes(5, 30)
    private val today = LocalDate.of(2026, 11, 17)
    private val at = ZonedDateTime.of(2026, 11, 17, 14, 5, 0, 0, zone).toInstant().toEpochMilli()

    @Test
    fun `header shows label and local time`() {
        assertEquals("Today · 14:05", headerText("2026-11-17", at, today, zone))
    }

    @Test
    fun `header omits time when generatedAt is missing`() {
        assertEquals("Today", headerText("2026-11-17", null, today, zone))
    }

    @Test
    fun `header says Yesterday for an old snapshot`() {
        assertEquals("Yesterday · 14:05", headerText("2026-11-16", at, today, zone))
    }

    @Test
    fun `platform emoji`() {
        assertEquals("📱", platformEmoji("android"))
        assertEquals("💻", platformEmoji("windows"))
        assertEquals("•", platformEmoji("linux"))
        assertEquals("•", platformEmoji(null))
    }

    @Test
    fun `empty state messages use the exact copy`() {
        assertEquals("Open MyUse once to set up", emptyStateMessage(null))
        val signedOut = Snapshot(true, null, null, emptyList(), emptyList(), emptyList(), emptyMap())
        assertEquals("Open MyUse to sign in", emptyStateMessage(signedOut))
        val zero = Snapshot(
            false, "2026-11-17", at,
            listOf(DeviceToday("a", "Phone", "android", 0)),
            emptyList(), emptyList(), emptyMap(),
        )
        assertEquals("No usage yet today", emptyStateMessage(zero))
        assertEquals("No usage yet today", emptyStateMessage(zero.copy(devices = emptyList())))
        val used = zero.copy(devices = listOf(DeviceToday("a", "Phone", "android", 60)))
        assertEquals(null, emptyStateMessage(used))
    }

    @Test
    fun `rowCap leaves a line for +N more only when needed`() {
        assertEquals(3, rowCap(lines = 4, deviceCount = 5, cap = 3)) // 3 rows + "+2 more"
        assertEquals(2, rowCap(lines = 3, deviceCount = 4, cap = 3)) // 2 rows + "+2 more"
        assertEquals(3, rowCap(lines = 3, deviceCount = 3, cap = 3))
        assertEquals(4, rowCap(lines = 8, deviceCount = 9, cap = 4))
        assertEquals(1, rowCap(lines = 0, deviceCount = 2, cap = 3))
    }

    @Test
    fun `graph bitmap is capped keeping aspect ratio`() {
        assertEquals(400 to 200, cappedBitmapSize(400, 200))
        assertEquals(800 to 200, cappedBitmapSize(1600, 400))
        assertEquals(400 to 400, cappedBitmapSize(1000, 1000))
        assertEquals(1 to 1, cappedBitmapSize(0, -5))
    }
}
