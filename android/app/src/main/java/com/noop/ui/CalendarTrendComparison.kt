package com.noop.ui

import java.time.LocalDate
import java.time.temporal.ChronoUnit

internal data class CalendarTrendChange(val delta: Double, val earlierCount: Int, val recentCount: Int)

/** Equal calendar halves, matching HostedTrendData.calendarComparison on Apple. */
internal fun calendarTrendComparison(
    points: List<Pair<String, Double>>,
    todayKey: String,
    days: Int?,
): CalendarTrendChange? {
    val end = runCatching { LocalDate.parse(todayKey) }.getOrNull() ?: return null
    if (end.toString() != todayKey || (days != null && days < 4)) return null
    val fixedStart = days?.let { end.minusDays(it.toLong() - 1L) }
    val observations = mutableMapOf<LocalDate, Double>()
    for ((key, value) in points) {
        if (!value.isFinite()) continue
        val day = runCatching { LocalDate.parse(key) }.getOrNull() ?: continue
        if (day > end || (fixedStart != null && day < fixedStart)) continue
        val previous = observations[day]
        if (previous != null && previous != value) return null
        observations[day] = value
    }
    val start = fixedStart ?: observations.keys.minOrNull() ?: return null
    val half = (ChronoUnit.DAYS.between(start, end) + 1L) / 2L
    if (half < 2L) return null
    val earlyEnd = start.plusDays(half)
    val recentStart = end.minusDays(half - 1L)
    val earlier = observations.filterKeys { it < earlyEnd }.toSortedMap().values
    val recent = observations.filterKeys { it >= recentStart }.toSortedMap().values
    if (earlier.size < 2 || recent.size < 2) return null
    val delta = recent.average() - earlier.average()
    return if (delta.isFinite()) CalendarTrendChange(delta, earlier.size, recent.size) else null
}
