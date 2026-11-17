package com.myuse.myuse.widget

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class GraphRendererTest {
    private fun day(d: String, vararg pairs: Pair<String, Int>) = d to mapOf(*pairs)

    @Test
    fun `tallest day fills maxPx and segments follow device order`() {
        val week = listOf(
            day("2026-11-16", "a" to 3600, "b" to 3600),
            day("2026-11-17", "b" to 3600),
        )
        val h = barHeights(week, listOf("a", "b"), 100)
        assertEquals(listOf(listOf(50, 50), listOf(0, 50)), h)
    }

    @Test
    fun `all zero week gives zero heights`() {
        val week = listOf(day("2026-11-16"), day("2026-11-17", "a" to 0))
        assertEquals(listOf(listOf(0), listOf(0)), barHeights(week, listOf("a"), 80))
    }

    @Test
    fun `segments of a day sum to its rounded cumulative height`() {
        val week = listOf(
            day("2026-11-15", "a" to 1, "b" to 1, "c" to 1),
            day("2026-11-16", "a" to 2, "b" to 2, "c" to 3),
        )
        val h = barHeights(week, listOf("a", "b", "c"), 10)
        assertEquals(10, h[1].sum())
        assertEquals(4, h[0].sum()) // 3/7 of 10 = 4.28, rounded
        assertTrue(h.flatten().all { it >= 0 })
    }

    @Test
    fun `devices outside the order are ignored for scaling`() {
        val week = listOf(day("2026-11-17", "a" to 100, "gone" to 10_000))
        assertEquals(listOf(listOf(40)), barHeights(week, listOf("a"), 40))
    }

    @Test
    fun `zero or negative maxPx gives zero heights`() {
        val week = listOf(day("2026-11-17", "a" to 100))
        assertEquals(listOf(listOf(0)), barHeights(week, listOf("a"), 0))
    }

    @Test
    fun `weekday initial is narrow day name`() {
        assertEquals("M", weekdayInitial("2026-11-16", Locale.US))
        assertEquals("S", weekdayInitial("2026-11-15", Locale.US))
        assertEquals("", weekdayInitial("not-a-day", Locale.US))
    }

    @Test
    fun `graph palette has at least 3 to 1 contrast on any background`() {
        val bgs = listOf(
            0xFF1E1E2E, 0xFFFFFFFF, 0xFF000000, 0xFF777777, 0xFF808080,
            0xFFF5F5F5, 0xFF3366CC, 0xFFFFCC00, 0xFF00AA88, 0xFFCC3344,
        ).map { it.toInt() }
        for (bg in bgs) {
            val p = graphPalette(bg)
            assertEquals(4, p.size)
            for (c in p) {
                assertTrue(
                    "color ${Integer.toHexString(c)} on ${Integer.toHexString(bg)}",
                    contrast(c, bg) >= 3.0,
                )
            }
        }
    }
}
