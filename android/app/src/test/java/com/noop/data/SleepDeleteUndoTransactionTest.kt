package com.noop.data

import androidx.room.Room
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Exercise the real Room DAO and transaction boundary, including trigger-induced failures. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], manifest = Config.NONE)
class SleepDeleteUndoTransactionTest {
    private lateinit var db: WhoopDatabase
    private lateinit var dao: WhoopDao
    private lateinit var repo: WhoopRepository
    private val row = SleepSession(
        deviceId = "my-whoop", startTs = 1_700_000_000L, endTs = 1_700_028_800L,
        efficiency = 0.8, restingHr = 52, avgHrv = 60.0, stagesJSON = """{"light":420,"awake":60}""",
        motionJSON = " [ 0.00, 1.25 ] ", sleepStateJSON = "[1,3]", stagingSparse = false,
    )
    private val other = row.copy(deviceId = "my-whoop-noop", userEdited = true, startTsAdjusted = row.startTs + 600)

    @Before fun open() {
        db = Room.inMemoryDatabaseBuilder(
            InstrumentationRegistry.getInstrumentation().targetContext, WhoopDatabase::class.java,
        ).allowMainThreadQueries().build()
        dao = db.whoopDao()
        repo = WhoopRepository(db)
    }

    @After fun close() = db.close()

    private suspend fun current(session: SleepSession) = dao.sleepSession(session.deviceId, session.startTs)

    @Test fun sameOnsetDeleteCapturesTheLatestCompleteRowAndPreservesExistingHiddenMarker() = runBlocking {
        val refreshed = row.copy(efficiency = 0.93, restingHr = 47, avgHrv = 75.0, stagingSparse = true,
            motionJSON = "", sleepStateJSON = null)
        val prior = DismissedSleep(row.deviceId, row.startTs, row.endTs, managementVisible = false)
        dao.upsertSleepSessions(listOf(refreshed, other))
        dao.insertDismissedSleep(listOf(prior))
        val snapshot = repo.deleteSleepSession(row)
        assertEquals(refreshed, snapshot.session)
        assertNull(snapshot.addedMarker)
        assertNull(current(row))
        assertEquals(other, current(other))
        assertTrue(repo.undoDeleteSleepSessions(listOf(snapshot)))
        assertTrue(repo.undoDeleteSleepSessions(listOf(snapshot)))
        assertEquals(refreshed, current(row))
        assertEquals(other, current(other))
        assertEquals(listOf(prior), dao.dismissedSleeps(row.deviceId))
    }

    @Test fun editedNightCannotReturnFromLateAnalysisAndUndoCannotOverwriteAReplacement() = runBlocking {
        dao.upsertSleepSessions(listOf(other))
        val snapshot = repo.deleteSleepSession(other)
        val marker = DismissedSleep(other.deviceId, other.startTs, other.endTs)
        assertEquals(marker, snapshot.addedMarker)
        val drifted = row.copy(deviceId = other.deviceId, startTs = row.startTs + 60)
        repo.upsertSleepSessions(listOf(drifted))
        assertNull(current(drifted))
        val replacement = other.copy(endTs = other.endTs + 300)
        dao.upsertSleepSessions(listOf(replacement))
        assertFalse(repo.undoDeleteSleepSessions(listOf(snapshot)))
        assertEquals(replacement, current(other))
        assertEquals(listOf(marker), dao.dismissedSleeps(other.deviceId))
    }

    @Test fun manualNapAndStaleSelectionDoNotLeaveMarkers() = runBlocking {
        val nap = row.copy(userEdited = true, startTsAdjusted = null)
        dao.upsertSleepSessions(listOf(nap))
        for (stale in listOf(row, nap.copy(endTs = nap.endTs + 1), nap.copy(stagesJSON = null), other)) {
            assertTrue(runCatching { repo.deleteSleepSession(stale) }.isFailure)
            assertEquals(nap, current(nap))
        }
        val snapshot = repo.deleteSleepSession(nap)
        assertNull(snapshot.addedMarker)
        assertTrue(dao.dismissedSleeps(row.deviceId).isEmpty())
        assertTrue(repo.undoDeleteSleepSessions(listOf(snapshot)))
        assertEquals(nap, current(nap))
    }

    @Test fun failedDeleteAndFailedMarkerRemovalBothRollBack() = runBlocking {
        dao.upsertSleepSessions(listOf(row))
        val sql = db.openHelper.writableDatabase
        sql.execSQL("CREATE TRIGGER block_delete BEFORE DELETE ON sleepSession BEGIN SELECT RAISE(ABORT,'injected'); END")
        assertTrue(runCatching { repo.deleteSleepSession(row) }.isFailure)
        assertEquals(row, current(row))
        assertTrue(dao.dismissedSleeps(row.deviceId).isEmpty())
        sql.execSQL("DROP TRIGGER block_delete")
        val snapshot = repo.deleteSleepSession(row)
        sql.execSQL("CREATE TRIGGER block_undo BEFORE DELETE ON dismissedSleep BEGIN SELECT RAISE(ABORT,'injected'); END")
        assertTrue(runCatching { repo.undoDeleteSleepSessions(listOf(snapshot)) }.isFailure)
        assertNull(current(row))
        assertEquals(listOf(snapshot.addedMarker), dao.dismissedSleeps(row.deviceId))
        sql.execSQL("DROP TRIGGER block_undo")
        assertTrue(repo.undoDeleteSleepSessions(listOf(snapshot)))
        assertEquals(row, current(row))
    }

    @Test fun bridgedNightUndoIsAllOrNothing() = runBlocking {
        val left = row.copy(startTs = row.startTs - 7200, endTs = row.startTs - 600)
        val right = row.copy(startTs = row.endTs + 600, endTs = row.endTs + 7200)
        val group = listOf(left, row, right)
        dao.upsertSleepSessions(group)
        val dropped = repo.updateSleepGroupTimes(group, row.startTs, row.endTs)
        assertEquals(listOf(left, right), dropped.map { it.session })
        assertTrue(current(row)!!.userEdited)
        val newer = right.copy(motionJSON = "[3]")
        dao.upsertSleepSessions(listOf(newer))
        assertFalse(repo.undoDeleteSleepSessions(dropped))
        assertNull(current(left))
        assertEquals(newer, current(right))
        assertEquals(2, dao.dismissedSleeps(row.deviceId).size)
    }
}
