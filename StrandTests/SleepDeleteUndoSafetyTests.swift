import XCTest
import GRDB
import WhoopStore
#if os(iOS)
@testable import NOOPiOS
#elseif os(macOS)
@testable import Strand
#endif

final class SleepDeleteUndoSafetyTests: XCTestCase {
    private let start = 1_700_000_000
    private var end: Int { start + 28_800 }
    private let owner = "my-whoop"
    private let key = DismissedSleepSpans.defaultsKey
    private let defaults = UserDefaults.standard
    private var previous: Any?

    override func setUp() {
        previous = defaults.object(forKey: key)
        defaults.set([String](), forKey: key)
    }

    override func tearDown() {
        defaults.set(previous, forKey: key)
    }

    private func session(endTs: Int? = nil, efficiency: Double? = 0.8, restingHr: Int? = 52,
                         avgHrv: Double? = 60, stagesJSON: String? = #"{"light":420,"awake":60}"#,
                         userEdited: Bool = false, adjusted: Int? = nil, sparse: Bool? = nil,
                         deviceId: String? = "my-whoop") -> CachedSleepSession {
        CachedSleepSession(startTs: start, endTs: endTs ?? end, efficiency: efficiency,
                           restingHr: restingHr, avgHrv: avgHrv, stagesJSON: stagesJSON,
                           userEdited: userEdited, startTsAdjusted: adjusted,
                           stagingSparse: sparse, deviceId: deviceId)
    }

    @MainActor
    private func fixture() async throws -> (WhoopStore, Repository) {
        let store = try await WhoopStore.inMemory()
        try await store.upsertDevice(id: owner, mac: nil, name: "WHOOP")
        _ = try await store.upsertSleepSessions([session()], deviceId: owner)
        return (store, Repository(deviceId: owner, store: store))
    }

    func testSelectionIgnoresOnlyDerivedValuesAndNeverMatchesUnknownOwners() {
        let selected = session()
        let refreshed = session(efficiency: 0.93, restingHr: 47, avgHrv: 75, sparse: true)
        XCTAssertNotEqual(selected, refreshed)
        XCTAssertTrue(refreshed.isSameSleepSelection(as: selected))
        for changed in [session(endTs: end + 1), session(adjusted: start + 1), session(stagesJSON: nil),
                        session(userEdited: true), session(deviceId: "my-whoop-noop"),
                        session(deviceId: nil), session().withStartTs(start + 1)] {
            XCTAssertFalse(changed.isSameSleepSelection(as: selected))
        }
        XCTAssertFalse(session(deviceId: nil).isSameSleepSelection(as: session(deviceId: nil)))
    }

    @MainActor
    func testDeleteAfterVitalsRefreshRestoresLatestCompleteRowAndIsIdempotent() async throws {
        let (store, repo) = try await fixture()
        let selected = session()
        _ = try await store.upsertSleepSessions([session(efficiency: 0.93, restingHr: 47, avgHrv: 75,
                                                         sparse: true)], deviceId: owner)
        _ = try await store.persistSessionMotion(deviceId: owner, sessionStart: start, motionEpochs: [0.2, 0.4])
        _ = try await store.persistSessionSleepState(deviceId: owner, sessionStart: start, states: [1, 3])
        let before = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        guard case let .deleted(snapshot) = await repo.deleteSleepSessionOutcome(session: selected)
        else { return XCTFail("A vitals refresh left the selection intact") }
        XCTAssertEqual(snapshot.record, before)
        XCTAssertEqual(snapshot.session.restingHr, 47)
        let missing = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        XCTAssertNil(missing)
        for _ in 0..<2 {
            let result = await repo.undoDeleteSleepSessionOutcome(snapshot)
            let actual = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
            XCTAssertEqual(result, .restored)
            XCTAssertEqual(actual, before)
            XCTAssertEqual(defaults.stringArray(forKey: key), [])
        }
    }

    @MainActor
    func testChangedBoundsAreStaleAndCannotInstallAMarker() async throws {
        let (store, repo) = try await fixture()
        _ = try await store.applySleepEdit(deviceId: owner, detectedStartTs: start, newStartTs: start + 600,
                                           newEndTs: end)
        let before = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        for selection in [session(), session(deviceId: nil), session(deviceId: "unknown")] {
            let result = await repo.deleteSleepSessionOutcome(session: selection)
            XCTAssertEqual(result, .stale)
        }
        let after = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        XCTAssertEqual(before, after)
        XCTAssertEqual(defaults.stringArray(forKey: key), [])
    }

    @MainActor
    func testEditedComputedDeletionBlocksReanalysisAndManualNapDoesNot() async throws {
        let (store, repo) = try await fixture()
        let computed = owner + "-noop"
        _ = try await store.upsertSleepSessions([session()], deviceId: computed)
        _ = try await store.applySleepEdit(deviceId: computed, detectedStartTs: start,
                                           newStartTs: start + 600, newEndTs: end - 600)
        let row = try await store.sleepDeletionRecord(deviceId: computed, startTs: start)
        let current = try XCTUnwrap(row)
        let deletion = await repo.deleteSleepSession(session: current.session)
        let snapshot = try XCTUnwrap(deletion)
        XCTAssertTrue(snapshot.addedTombstone)
        let writes = try await store.upsertSleepSessions([session().withStartTs(start + 5)], deviceId: computed)
        XCTAssertEqual(writes, 0)
        let restored = await repo.undoDeleteSleepSession(snapshot)
        XCTAssertTrue(restored)
        let after = try await store.sleepDeletionRecord(deviceId: computed, startTs: start)
        XCTAssertEqual(after, current)
        _ = try await store.insertManualSleepSession(deviceId: computed, startTs: end + 60,
            endTs: end + 1800, efficiency: nil, stagesJSON: nil)
        let nap = try await store.sleepDeletionRecord(deviceId: computed, startTs: end + 60)
        let removed = await repo.deleteSleepSession(session: try XCTUnwrap(nap).session)
        XCTAssertEqual(removed?.addedTombstone, false)
        XCTAssertEqual(defaults.stringArray(forKey: key), [])
    }

    @MainActor
    func testReplacedAndBusyAreDistinctAndNeitherLiftsTheMarker() async throws {
        let (store, repo) = try await fixture()
        let result = await repo.deleteSleepSession(session: session())
        let snapshot = try XCTUnwrap(result)
        let markers = defaults.stringArray(forKey: key)
        guard SleepDismissalBackup.shared.beginChange() else { return XCTFail("Unexpected contention") }
        let busy = await repo.undoDeleteSleepSessionOutcome(snapshot)
        SleepDismissalBackup.shared.endChange()
        XCTAssertEqual(busy, .busy)
        XCTAssertEqual(defaults.stringArray(forKey: key), markers)
        _ = try await store.upsertSleepSessions([session(endTs: end + 300, userEdited: true)], deviceId: owner)
        let before = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        let outcome = await repo.undoDeleteSleepSessionOutcome(snapshot)
        let legacy = await repo.undoDeleteSleepSession(snapshot)
        let after = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        XCTAssertEqual(outcome, .replaced)
        XCTAssertFalse(legacy)
        XCTAssertEqual(before, after)
        XCTAssertEqual(defaults.stringArray(forKey: key), markers)
    }

    @MainActor
    func testFailureAtCapacityRestoresPreviousMarkersAndRetryWorks() async throws {
        let (store, repo) = try await fixture()
        let old = (1...DismissedSleepSpans.hardCap).map { "\($0 * 10):\($0 * 10 + 5)" }
        defaults.set(old, forKey: key)
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_delete BEFORE DELETE ON sleepSession BEGIN SELECT RAISE(ABORT, 'injected'); END")
        }
        let result = await repo.deleteSleepSessionOutcome(session: session())
        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(defaults.stringArray(forKey: key), old)
        try await store.registryWriter.write { db in try db.execute(sql: "DROP TRIGGER refuse_delete") }
        let deleted = await repo.deleteSleepSession(session: session())
        let snapshot = try XCTUnwrap(deleted)
        let marked = defaults.stringArray(forKey: key)
        XCTAssertEqual(marked?.count, old.count)
        XCTAssertTrue(marked?.contains("\(start):\(end)") == true)
        try await store.registryWriter.write { db in
            try db.execute(sql: "CREATE TRIGGER refuse_undo BEFORE INSERT ON sleepSession BEGIN SELECT RAISE(ABORT, 'injected'); END")
        }
        let failed = await repo.undoDeleteSleepSessionOutcome(snapshot)
        XCTAssertEqual(failed, .unavailable)
        XCTAssertEqual(defaults.stringArray(forKey: key), marked)
        try await store.registryWriter.write { db in try db.execute(sql: "DROP TRIGGER refuse_undo") }
        let success = await repo.undoDeleteSleepSessionOutcome(snapshot)
        XCTAssertEqual(success, .restored)
        XCTAssertEqual(defaults.stringArray(forKey: key), old)
    }

    @MainActor
    func testInterruptedCapCleanupDoesNotBreakExportOrOverwriteIndependentChangesOnUndo() async throws {
        let (store, repo) = try await fixture()
        let old = (1...DismissedSleepSpans.hardCap).map { "\($0 * 10):\($0 * 10 + 5)" }
        let interrupted = old + ["\(start):\(end)", "corrupt"]
        defaults.set(interrupted, forKey: key)
        let exported = try SleepDismissalBackup.decode(SleepDismissalBackup.encode(from: defaults))
        XCTAssertEqual(exported.count, old.count)
        XCTAssertEqual(exported.first, "\(start):\(end)")
        XCTAssertFalse(exported.contains(old[0]))
        XCTAssertEqual(defaults.stringArray(forKey: key), interrupted)
        defaults.set(old, forKey: key)
        let deletion = await repo.deleteSleepSession(session: session())
        let snapshot = try XCTUnwrap(deletion)
        defaults.set(["\(start):\(end)", "900:910"], forKey: key)
        let undo = await repo.undoDeleteSleepSessionOutcome(snapshot)
        XCTAssertEqual(undo, .restored)
        XCTAssertEqual(defaults.stringArray(forKey: key), ["900:910"])
    }

    @MainActor
    func testStaleSameOnsetActionsAndTimersCannotAffectTheNextDelete() async throws {
        let (store, repo) = try await fixture()
        let first = await repo.deleteSleepSession(session: session())
        let snapshot = try XCTUnwrap(first)
        var presentation = SleepUndoPresentation()
        presentation.present(snapshot)
        let firstID = try XCTUnwrap(presentation.banner?.id)
        let request = try XCTUnwrap(presentation.begin(firstID))
        presentation.expire(firstID)
        XCTAssertNil(presentation.begin(firstID))
        XCTAssertEqual(presentation.banner?.phase, .restoring)
        let undone = await repo.undoDeleteSleepSessionOutcome(snapshot)
        XCTAssertEqual(undone, .restored)
        let second = await repo.deleteSleepSession(session: session())
        let next = try XCTUnwrap(second)
        presentation.present(next)
        let newID = try XCTUnwrap(presentation.banner?.id)
        XCTAssertNotEqual(newID, firstID)
        for outcome: SleepUndoOutcome in [.restored, .unavailable, .busy, .replaced] {
            presentation.complete(request.id, outcome: outcome)
            presentation.expire(firstID)
            XCTAssertEqual(presentation.banner?.id, newID)
        }
        let stale = await repo.undoDeleteSleepSessionOutcome(snapshot)
        XCTAssertEqual(stale, .replaced)
        let missing = try await store.sleepDeletionRecord(deviceId: owner, startTs: start)
        XCTAssertNil(missing)
        let retry = try XCTUnwrap(presentation.begin(newID))
        presentation.complete(retry.id, outcome: .unavailable)
        presentation.expire(newID)
        XCTAssertEqual(presentation.banner?.phase, .retry)
        let final = try XCTUnwrap(presentation.begin(try XCTUnwrap(presentation.banner?.id)))
        presentation.complete(final.id, outcome: .replaced)
        XCTAssertEqual(presentation.banner?.canUndo, false)
        presentation.expire(try XCTUnwrap(presentation.banner?.id))
        XCTAssertNil(presentation.banner)
    }
}
