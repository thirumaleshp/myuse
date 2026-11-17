package com.myuse.myuse.widget

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class MidnightUpdateTest {
    private fun next(zone: String, local: LocalDateTime): ZonedDateTime {
        val z = ZoneId.of(zone)
        val millis = nextMidnightUpdateMillis(local.atZone(z).toInstant(), z)
        return Instant.ofEpochMilli(millis).atZone(z)
    }

    @Test
    fun `next local midnight plus 5 seconds`() {
        val r = next("Asia/Kolkata", LocalDateTime.of(2026, 11, 17, 14, 5))
        assertEquals(LocalDateTime.of(2026, 11, 18, 0, 0, 5), r.toLocalDateTime())
    }

    @Test
    fun `rolls over month and year`() {
        assertEquals(
            LocalDateTime.of(2027, 1, 1, 0, 0, 5),
            next("Asia/Kolkata", LocalDateTime.of(2026, 12, 31, 23, 59, 59)).toLocalDateTime(),
        )
        assertEquals(
            LocalDateTime.of(2028, 2, 29, 0, 0, 5),
            next("Asia/Kolkata", LocalDateTime.of(2028, 2, 28, 0, 0)).toLocalDateTime(),
        )
    }

    @Test
    fun `just after midnight schedules the following midnight`() {
        assertEquals(
            LocalDateTime.of(2026, 11, 18, 0, 0, 5),
            next("Asia/Kolkata", LocalDateTime.of(2026, 11, 17, 0, 0, 5)).toLocalDateTime(),
        )
    }

    @Test
    fun `day before spring forward is still local midnight`() {
        // New York springs forward at 02:00 on 2026-03-08: that day has 23 hours.
        val r = next("America/New_York", LocalDateTime.of(2026, 3, 8, 12, 0))
        assertEquals(LocalDateTime.of(2026, 3, 9, 0, 0, 5), r.toLocalDateTime())
        val before = next("America/New_York", LocalDateTime.of(2026, 3, 7, 22, 0))
        assertEquals(LocalDateTime.of(2026, 3, 8, 0, 0, 5), before.toLocalDateTime())
        // 23 hours between the two, not a fixed 24.
        assertEquals(23L * 3600, r.toEpochSecond() - before.toEpochSecond())
    }

    @Test
    fun `day of fall back is still local midnight`() {
        // New York falls back at 02:00 on 2026-11-01: that day has 25 hours.
        val r = next("America/New_York", LocalDateTime.of(2026, 11, 1, 12, 0))
        assertEquals(LocalDateTime.of(2026, 11, 2, 0, 0, 5), r.toLocalDateTime())
        val before = next("America/New_York", LocalDateTime.of(2026, 10, 31, 12, 0))
        assertEquals(25L * 3600, r.toEpochSecond() - before.toEpochSecond())
    }

    @Test
    fun `midnight skipped by DST uses the first time of the day`() {
        // Chile springs forward at 24:00 on Saturday 2026-09-05, so 2026-09-06 starts at 01:00.
        val r = next("America/Santiago", LocalDateTime.of(2026, 9, 5, 20, 0))
        assertEquals(LocalDateTime.of(2026, 9, 6, 1, 0, 5), r.toLocalDateTime())
    }
}
