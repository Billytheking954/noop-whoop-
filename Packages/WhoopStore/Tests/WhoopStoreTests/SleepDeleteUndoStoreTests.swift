import XCTest
import GRDB
@testable import WhoopStore

/// #65 undo, the DB half. The Repository (app target, unrunnable headless) resolves the owning
/// namespace and drives these store calls; these tests pin the store-level guarantees the undo relies
/// on: (a) a deleted row restores VERBATIM into whichever namespace owned it, (b) restoring a
/// `userEdited` night preserves the flag so the next analyze pass does NOT re-score it as a detected
/// twin (HAZARD 2), and (c) the delete + restore never leaks into the OTHER namespace. Paired with
/// `DismissedSleepSpansTests` (the tombstone-lift half) this covers the whole undo path.
final class SleepDeleteUndoStoreTests: XCTestCase {

    private let computed = "my-whoop-noop"
    private let imported = "my-whoop"

    /// The same session as it reads back from `deviceId`. `sleepSessions` stamps the device it read the
    /// row from, and a hand-built session carries no provenance, so a whole-value expectation has to
    /// state it. The write takes its device from the `upsertSleepSessions` argument, never from this
    /// field, so a session's `deviceId` is an output of the read and not an input to the write.
    private func readBack(_ s: CachedSleepSession, from deviceId: String) -> CachedSleepSession {
        CachedSleepSession(startTs: s.startTs, endTs: s.endTs, efficiency: s.efficiency,
                           restingHr: s.restingHr, avgHrv: s.avgHrv, stagesJSON: s.stagesJSON,
                           userEdited: s.userEdited, startTsAdjusted: s.startTsAdjusted,
                           stagingSparse: s.stagingSparse, deviceId: deviceId)
    }

    private func session(start: Int, end: Int, edited: Bool = false, stages: String? = "[]",
                         startAdjusted: Int? = nil) -> CachedSleepSession {
        CachedSleepSession(startTs: start, endTs: end, efficiency: 0.9, restingHr: 50,
                           avgHrv: 60, stagesJSON: stages, userEdited: edited,
                           startTsAdjusted: startAdjusted)
    }

    func testSchemaAndVerbatimSnapshotIncludingNullAndNoncanonicalTracks() async throws {
        let store = try await WhoopStore.inMemory()
        let columns = try await store.columnNamesForTest(table: "sleepSession")
        XCTAssertEqual(Set(columns), ["deviceId", "startTs", "endTs", "efficiency", "restingHr", "avgHrv",
                                     "stagesJSON", "userEdited", "startTsAdjusted", "stagingSparse",
                                     "motionJSON", "sleepStateJSON"])
        for (index, track) in [nil, "", " [ 1.00, 0.01 ] ", "not JSON"].enumerated() {
            let start = 1700000000 + index
            let owner = computed
            try await store.registryWriter.write { db in
                try db.execute(sql: """
                    INSERT INTO sleepSession (deviceId, startTs, endTs, efficiency, restingHr, avgHrv,
                        stagesJSON, userEdited, startTsAdjusted, stagingSparse, motionJSON, sleepStateJSON)
                    VALUES (?, ?, ?, 0.8125, 44, 63.5, ?, 1, ?, ?, ?, ?)
                    """, arguments: [owner, start, start + 3000, track, start + 10,
                                      index == 0 ? nil : index % 2, track, track])
            }
            // The oracle is a raw SQL read, independent of the production decoder.
            func raw() async throws -> [DatabaseValue] {
                try await store.registryWriter.read { db in
                    let row = try Row.fetchOne(db, sql: "SELECT * FROM sleepSession WHERE deviceId = ? AND startTs = ?",
                                               arguments: [owner, start])
                    return row?.map { $0.1 } ?? []
                }
            }
            let before = try await raw()
            XCTAssertEqual(before.count, 12)
            let captured = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
            let record = try XCTUnwrap(captured)
            let deleted = try await store.deleteSleepSessionIfUnchanged(record)
            XCTAssertTrue(deleted)
            let afterDelete = try await raw()
            XCTAssertTrue(afterDelete.isEmpty)
            let restored = try await store.restoreDeletedSleepSession(record)
            XCTAssertTrue(restored)
            let after = try await raw()
            XCTAssertEqual(after, before)
        }
    }

    func testUnrepresentedColumnRefusesDeleteWithoutLosingTheRow() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertSleepSessions([session(start: 400, end: 900)], deviceId: computed)
        let captured = try await store.sleepDeletionRecord(deviceId: computed, startTs: 400)
        let record = try XCTUnwrap(captured)
        try await store.registryWriter.write { db in
            try db.execute(sql: "ALTER TABLE sleepSession ADD COLUMN futureEvidence TEXT DEFAULT 'retained'")
        }
        do {
            _ = try await store.deleteSleepSessionIfUnchanged(record)
            XCTFail("A column outside the snapshot must stop deletion")
        } catch let error as CocoaError { XCTAssertEqual(error.code, .coderInvalidValue) }
        let evidence = try await store.registryWriter.read { db in
            try String.fetchOne(db, sql: "SELECT futureEvidence FROM sleepSession")
        }
        XCTAssertEqual(evidence, "retained")
    }

    func testUndoRollsBackAnIncompleteWriteAndCanBeRetried() async throws {
        let store = try await WhoopStore.inMemory()
        _ = try await store.upsertSleepSessions([session(start: 400, end: 900)], deviceId: computed)
        let captured = try await store.sleepDeletionRecord(deviceId: computed, startTs: 400)
        let record = try XCTUnwrap(captured)
        let deleted = try await store.deleteSleepSessionIfUnchanged(record)
        XCTAssertTrue(deleted)
        try await store.registryWriter.write { db in
            try db.execute(sql: """
                CREATE TRIGGER lose_stages AFTER INSERT ON sleepSession
                BEGIN UPDATE sleepSession SET stagesJSON = NULL WHERE startTs = NEW.startTs; END
                """)
        }
        do {
            _ = try await store.restoreDeletedSleepSession(record)
            XCTFail("A partial restore must not commit")
        } catch let error as CocoaError { XCTAssertEqual(error.code, .fileWriteUnknown) }
        let missing = try await store.sleepDeletionRecord(deviceId: computed, startTs: 400)
        XCTAssertNil(missing)
        try await store.registryWriter.write { db in try db.execute(sql: "DROP TRIGGER lose_stages") }
        let retry = try await store.restoreDeletedSleepSession(record)
        XCTAssertTrue(retry)
    }

    func testLateDetectorWriteCannotResurrectAnEditedNightOrBlockAnExplicitImport() async throws {
        let store = try await WhoopStore.inMemory()
        let key = DismissedSleepSpans.defaultsKey
        let defaults = UserDefaults.standard
        let prior = defaults.object(forKey: key)
        defer { defaults.set(prior, forKey: key) }
        let candidates = [session(start: 1100, end: 2500), session(start: 2000, end: 3900)]
        defaults.set(["1000:2000"], forKey: key)
        let computedWrites = try await store.upsertSleepSessions(candidates, deviceId: computed)
        let importedWrites = try await store.upsertSleepSessions(candidates, deviceId: imported)
        XCTAssertEqual(computedWrites, 1)
        XCTAssertEqual(importedWrites, 2)
        let rows = try await store.sleepSessions(deviceId: computed, from: 0, to: 5000, limit: 10)
        XCTAssertEqual(rows.map(\.startTs), [2000])
    }

    // MARK: - Restore into the ORIGINAL namespace (HAZARD 2)

    func testUndoRestoresComputedRowIntoComputedNamespaceOnly() async throws {
        let store = try await WhoopStore.inMemory()
        let row = session(start: 1000, end: 5000)
        try await store.upsertSleepSessions([row], deviceId: computed)

        // Delete (the delete half of deleteSleepSession) resolves computed-first.
        let deleted = try await store.deleteSleepSession(deviceId: computed, startTs: 1000)
        XCTAssertEqual(deleted, 1)

        // Undo restores the snapshot into the SAME (computed) namespace.
        _ = try await store.upsertSleepSessions([row], deviceId: computed)

        let computedRows = try await store.sleepSessions(deviceId: computed, from: 0, to: 100_000, limit: 100)
        let importedRows = try await store.sleepSessions(deviceId: imported, from: 0, to: 100_000, limit: 100)
        XCTAssertEqual(computedRows, [readBack(row, from: computed)], "restored verbatim into computed")
        XCTAssertTrue(importedRows.isEmpty, "undo never leaks into the imported namespace")
    }

    func testUndoRestoresImportedRowIntoImportedNamespaceOnly() async throws {
        let store = try await WhoopStore.inMemory()
        let row = session(start: 2000, end: 8000)
        try await store.upsertSleepSessions([row], deviceId: imported)

        // The delete resolves computed-first (0 rows), then falls back to imported.
        let computedDeleted = try await store.deleteSleepSession(deviceId: computed, startTs: 2000)
        XCTAssertEqual(computedDeleted, 0, "no computed row owns this night")
        let importedDeleted = try await store.deleteSleepSession(deviceId: imported, startTs: 2000)
        XCTAssertEqual(importedDeleted, 1)

        // Undo restores into imported, NOT computed (the bug the brief guards against).
        _ = try await store.upsertSleepSessions([row], deviceId: imported)

        let computedRows = try await store.sleepSessions(deviceId: computed, from: 0, to: 100_000, limit: 100)
        let importedRows = try await store.sleepSessions(deviceId: imported, from: 0, to: 100_000, limit: 100)
        XCTAssertEqual(importedRows, [readBack(row, from: imported)], "restored verbatim into imported")
        XCTAssertTrue(computedRows.isEmpty, "an imported night must never resurrect as a computed twin")
    }

    // MARK: - userEdited preserved on restore (HAZARD 2)

    func testUndoRestoresUserEditedNightWithFlagIntact() async throws {
        let store = try await WhoopStore.inMemory()
        // A hand-corrected night: userEdited, an adjusted onset, custom stages.
        let edited = session(start: 3000, end: 9000, edited: true,
                             stages: "[{\"start\":3200,\"end\":9000,\"stage\":\"deep\"}]",
                             startAdjusted: 3200)
        try await store.upsertSleepSessions([edited], deviceId: computed)

        _ = try await store.deleteSleepSession(deviceId: computed, startTs: 3000)
        // Undo re-inserts the snapshot verbatim.
        _ = try await store.upsertSleepSessions([edited], deviceId: computed)

        let rows = try await store.sleepSessions(deviceId: computed, from: 0, to: 100_000, limit: 100)
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows[0].userEdited, "the correction flag survives undo so analyze won't re-detect a twin")
        XCTAssertEqual(rows[0].startTsAdjusted, 3200)
        XCTAssertEqual(rows[0].endTs, 9000)
        XCTAssertEqual(rows[0].stagesJSON, edited.stagesJSON)
    }

    // MARK: - motion + band-state survive undo (Deep Timeline tracks; Android parity)

    /// A user-edited night is not re-detected, so Undo must itself restore both tracks.
    /// Exercise the production snapshot, conditional delete and atomic restore end to end.
    func testUndoRestoresUserEditedNightMotionAndBandStateTracks() async throws {
        let store = try await WhoopStore.inMemory()
        let edited = session(start: 4000, end: 10_000, edited: true)
        try await store.upsertSleepSessions([edited], deviceId: computed)

        // Populate the per-epoch tracks the Deep Timeline reads.
        let motion: [Double] = [0.1, 0.9, 0.3, 0.0, 1.2]
        let bandState: [Int] = [0, 1, 2, 3, 1]
        _ = try await store.persistSessionMotion(deviceId: computed, sessionStart: 4000, motionEpochs: motion)
        _ = try await store.persistSessionSleepState(deviceId: computed, sessionStart: 4000, states: bandState)

        let recordBeforeDelete = try await store.sleepDeletionRecord(deviceId: computed, startTs: 4000)
        let record = try XCTUnwrap(recordBeforeDelete)
        let deleted = try await store.deleteSleepSessionIfUnchanged(record)
        XCTAssertTrue(deleted)

        let motionAfterDelete = try await store.testReadSessionMotion(deviceId: computed, sessionStart: 4000)
        let stateAfterDelete = try await store.testReadSessionSleepState(deviceId: computed, sessionStart: 4000)
        XCTAssertNil(motionAfterDelete, "delete removes the motion track with the row")
        XCTAssertNil(stateAfterDelete)

        let restored = try await store.restoreDeletedSleepSession(record)
        XCTAssertTrue(restored)
        let recordAfterUndo = try await store.sleepDeletionRecord(deviceId: computed, startTs: 4000)
        XCTAssertEqual(recordAfterUndo, record, "Undo preserves all persisted columns and raw JSON")

        let motionAfterUndo = try await store.testReadSessionMotion(deviceId: computed, sessionStart: 4000)
        let stateAfterUndo = try await store.testReadSessionSleepState(deviceId: computed, sessionStart: 4000)
        XCTAssertEqual(motionAfterUndo, motion, "the Deep Timeline motion track survives undo")
        XCTAssertEqual(stateAfterUndo, bandState, "the Band Sleep State track survives undo")
    }

    func testConditionalDeleteAndUndoRejectSameOwnerReplacement() async throws {
        let store = try await WhoopStore.inMemory()
        let start = 5_000
        let otherOwner = "other-whoop"
        let original = session(start: start, end: 10_000, edited: true)
        try await store.upsertSleepSessions([original], deviceId: computed)
        try await store.upsertSleepSessions([original], deviceId: otherOwner)
        let originalSnapshot = try await store.sleepDeletionRecord(deviceId: computed, startTs: start)
        let record = try XCTUnwrap(originalSnapshot)
        let otherSnapshot = try await store.sleepDeletionRecord(deviceId: otherOwner, startTs: start)
        XCTAssertNotNil(otherSnapshot)

        // A sync may replace the selected row after the editor captures it.
        _ = try await store.persistSessionMotion(deviceId: computed, sessionStart: start, motionEpochs: [0.4])
        let staleDelete = try await store.deleteSleepSessionIfUnchanged(record)
        XCTAssertFalse(staleDelete)
        let replacementSnapshot = try await store.sleepDeletionRecord(deviceId: computed, startTs: start)
        XCTAssertNotNil(replacementSnapshot?.motionJSON)
        XCTAssertNotEqual(replacementSnapshot, originalSnapshot)

        // A replacement inserted after a successful deletion must win over stale Undo.
        let current = try XCTUnwrap(replacementSnapshot)
        let deleted = try await store.deleteSleepSessionIfUnchanged(current)
        XCTAssertTrue(deleted)
        try await store.upsertSleepSessions([original], deviceId: computed)
        let staleUndo = try await store.restoreDeletedSleepSession(current)
        XCTAssertFalse(staleUndo)
        let finalSnapshot = try await store.sleepDeletionRecord(deviceId: computed, startTs: start)
        let untouchedOtherOwner = try await store.sleepDeletionRecord(deviceId: otherOwner, startTs: start)
        XCTAssertEqual(finalSnapshot, record)
        XCTAssertEqual(untouchedOtherOwner, otherSnapshot)
    }
}
