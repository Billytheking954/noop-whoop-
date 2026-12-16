package com.noop.analytics

import com.noop.data.DailyMetric
import com.noop.data.SleepSession

/** Timed stages only. Mirrors Swift SleepEvidenceSummary and SleepRecordAccounting.nightStart.
 * Count duplicates once, leave conflicts and uncovered time unknown. Never fill a timeline gap. */
internal class SleepEvidenceSummary private constructor(
    val span: Long, val light: Long, val deep: Long, val rem: Long, val wake: Long, val bouts: Int,
) {
    val asleep = light + deep + rem
    val classified = asleep + wake
    val efficiency = if (span > 0 && classified == span) asleep.toDouble() / span else null

    companion object {
        /** Apply timed edits by stable detection ID but use the actual edited bounds for selection.
         * Return null for a totals-only edit so the importer can retain its untimed minute totals. */
        fun editedDaily(daily: DailyMetric, detected: List<DetectedSleep>, edits: List<SleepSession>,
                        offset: Long, habitual: Long?): DailyMetric? {
            if (edits.none { it.stagesJSON != null }) return daily
            val sessions = detected.associateBy { it.start }.toMutableMap()
            val untimed = mutableSetOf<Long>()
            for (edit in edits) {
                val json = edit.stagesJSON ?: continue
                val stages = AnalyticsEngine.decodeStages(json)
                if (stages.isEmpty() && SleepStageTotals.minutes(json) != null) untimed.add(edit.startTs)
                sessions[edit.startTs] = DetectedSleep(edit.effectiveStartTs, edit.endTs, 0.0, stages, null, null)
            }
            val rows = sessions.entries.toList()
            val indices = SleepStageTotals.mainNightGroupIndices(rows.map {
                SleepStageTotals.NightBlock(it.value.start, it.value.end)
            }, offset, habitual) ?: return daily
            if (indices.any { rows[it].key in untimed }) return null
            val result = night(indices.map { rows[it].value })
            val observed = result.classified > 0
            return daily.copy(
                totalSleepMin = if (observed) result.asleep / 60.0 else null,
                efficiency = result.efficiency,
                deepMin = if (observed) result.deep / 60.0 else null,
                remMin = if (observed) result.rem / 60.0 else null,
                lightMin = if (observed) result.light / 60.0 else null,
                disturbances = if (observed) result.bouts else null,
            )
        }

        fun night(group: List<DetectedSleep>): SleepEvidenceSummary {
            val ordered = group.sortedBy { it.start }
            val parts = ordered.map { summarize(it.start, it.end, it.stages) }
            if (parts.size == 1) return parts.single()
            val reference = parts.maxOfOrNull { it.asleep } ?: 0L
            // Skip only fully classified leading awake stubs, never missing observations.
            val first = parts.indexOfFirst {
                it.efficiency == null || it.span > 240 * 60 ||
                    (it.asleep > 3 * 60 && (it.asleep >= 20 * 60 || it.asleep >= 0.15 * reference))
            }.coerceAtLeast(0)
            val stages = ordered.flatMap { session ->
                session.stages.map { it.copy(start = maxOf(it.start, session.start), end = minOf(it.end, session.end)) }
            }
            return summarize(ordered.getOrNull(first)?.start ?: 0, ordered.maxOfOrNull { it.end } ?: 0, stages)
        }

        fun summarize(start: Long, end: Long, stages: List<StageSegment>): SleepEvidenceSummary {
            // Sweep interval boundaries. The last counter represents an unrecognized label.
            val changes = sortedMapOf<Long, IntArray>()
            for (row in stages) {
                val lo = maxOf(start, row.start)
                val hi = minOf(end, row.end)
                if (hi <= lo) continue
                val label = when (row.stage.trim().lowercase()) {
                    "light" -> 0
                    "deep" -> 1
                    "rem" -> 2
                    "wake", "awake" -> 3
                    else -> 4
                }
                changes.getOrPut(lo) { IntArray(5) }[label]++
                changes.getOrPut(hi) { IntArray(5) }[label]--
            }
            val active = IntArray(5)
            val seconds = LongArray(5)
            var previous = start
            var awake = false
            var bouts = 0
            for ((time, delta) in changes) {
                val label = if (active.count { it > 0 } == 1) active.indexOfFirst { it > 0 } else 4
                seconds[label] += time - previous
                if (label == 3 && !awake) bouts++
                awake = label == 3
                for (i in active.indices) active[i] += delta[i]
                previous = time
            }
            return SleepEvidenceSummary(maxOf(0, end - start), seconds[0], seconds[1], seconds[2], seconds[3], bouts)
        }
    }
}
