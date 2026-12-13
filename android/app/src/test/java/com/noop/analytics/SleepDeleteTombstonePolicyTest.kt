package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Test

class SleepDeleteTombstonePolicyTest {
    @Test fun detectedAndEditedRowsUseTheImmutableKeyWhileManualAdditionsRemainUnmarked() {
        // Captured from the compiled Swift DismissedSleepSpans.deletionWindow for all 40 inputs.
        val expected = listOf(
            "1000:2000 1000:2000 1000:2000 1000:2000 1000:2000 none 1000:2000 1000:2000 1000:2000 1000:1001",
            "1000:1001 1000:1001 1000:1001 1000:1001 1000:1001 none 1000:1001 1000:1001 1000:1001 1000:1001",
            "1000:91000 1000:91000 1000:91000 1000:91000 1000:91000 none 1000:91000 1000:91000 1000:91000 1000:1001",
            "none none none none none none none none none none",
        )
        val actual = listOf(1000L to 2000L, 1000L to 800L, 1000L to 91000L,
            Long.MAX_VALUE to Long.MAX_VALUE).map { (start, end) ->
            listOf(false, true).flatMap { edited ->
                listOf(null, 500L, 1000L, 1100L, 87400L).map { adjusted ->
                    DismissedSleepGuard.deletionWindow(start, end, edited, adjusted)?.let {
                        "${it.first}:${it.second}"
                    } ?: "none"
                }
            }.joinToString(" ")
        }
        assertEquals(expected, actual)
    }
}
