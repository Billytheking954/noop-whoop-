package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate

class CalendarTrendComparisonTest {
    private fun point(day: Int, value: Double) = LocalDate.of(1970, 1, day).toString() to value

    @Test fun sparseCalendarComparisonMatchesSwiftFixture() {
        val points = listOf(point(1, 40.0), point(2, 40.0), point(3, 40.0),
            point(4, 80.0), point(13, 80.0), point(14, 80.0))
        fun compare(values: List<Pair<String, Double>>) = calendarTrendComparison(values, "1970-01-14", 14)
        val result = compare(points)
        // Swift CalendarTrendComparisonTests oracle: +30, 4 earlier days, 2 recent days.
        assertEquals(CalendarTrendChange(30.0, 4, 2), result)
        assertEquals(result, compare(points + point(1, 40.0)))
        assertNull(compare(points + point(1, 90.0)))
        assertEquals(result, compare(points + listOf(point(15, 1000.0), point(12, Double.NaN))))
        assertNull(compare(listOf(point(1, 40.0), point(13, 80.0), point(14, 80.0))))
    }

    @Test fun oddWindowDropsMiddleDayLikeSwift() {
        assertEquals(CalendarTrendChange(40.0, 2, 2), calendarTrendComparison(
            listOf(point(1, 40.0), point(2, 40.0), point(4, 999.0), point(6, 80.0), point(7, 80.0)),
            "1970-01-07", 7))
    }

    @Test fun calendarDaysStayEqualAcrossLeapDayAndDst() {
        val points = listOf("2024-02-28" to 20.0, "2024-02-29" to 20.0,
            "2024-03-02" to 60.0, "2024-03-03" to 60.0)
        assertEquals(CalendarTrendChange(40.0, 2, 2), calendarTrendComparison(points, "2024-03-03", 5))
        val dst = listOf("2024-03-08" to 20.0, "2024-03-09" to 20.0,
            "2024-03-11" to 60.0, "2024-03-12" to 60.0)
        assertEquals(CalendarTrendChange(40.0, 2, 2), calendarTrendComparison(dst, "2024-03-12", 5))
        assertEquals(CalendarTrendChange(40.0, 2, 2), calendarTrendComparison(dst, "2024-03-12", null))
        assertNull(calendarTrendComparison(dst, "2024-02-30", 5))
    }
}
