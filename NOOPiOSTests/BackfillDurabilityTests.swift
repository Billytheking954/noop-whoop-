import XCTest
import WhoopProtocol
import WhoopStore
@testable import NOOPiOS

@MainActor
final class BackfillDurabilityTests: XCTestCase {
    private final class Store: BackfillStoreWriting {
        enum Stage: CaseIterable { case decoded, raw, cursor }
        enum Failure: Error { case injected }
        var failing: Stage?
        var rows: [Int: Int] = [1_699_999_999: 65]
        var savedCursor = 10
        var events: [String] = []
        var raw: [[UInt8]] = []
        var offeredHR: [HRSample] = []

        func insert(_ streams: Streams, deviceId: String) async throws
            -> (hr: Int, rr: Int, events: Int, battery: Int,
                spo2: Int, skinTemp: Int, resp: Int, gravity: Int) {
            events.append("decoded")
            if failing == .decoded { throw Failure.injected }
            offeredHR = streams.hr
            var inserted = 0
            for row in streams.hr where rows[row.ts] == nil {
                rows[row.ts] = row.bpm
                inserted += 1
            }
            return (inserted, 0, 0, 0, 0, 0, 0, 0)
        }
        func enqueueRawBatch(_ meta: RawBatchMeta, frames: [[UInt8]]) async throws {
            events.append("raw")
            if failing == .raw { throw Failure.injected }
            raw = frames
        }
        func setCursor(_ name: String, _ value: Int) async throws {
            events.append("cursor")
            if failing == .cursor { throw Failure.injected }
            savedCursor = value
        }
        func cursor(_ name: String) async throws -> Int? { savedCursor }
    }

    private func end(_ trim: UInt32) -> [UInt8] {
        func le(_ value: UInt32) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        return frameFromPayload(le(1_700_000_000) + [0, 0] + le(0) + le(trim), type: 49, cmd: 2)
    }

    private func backfiller(_ store: Store) -> Backfiller {
        Backfiller(store: store, deviceId: "synthetic-travel-strap",
                   ackTrim: { _, _ in store.events.append("ack") }, enableRawCapture: true,
                   extract: { _, _, _, _, _, _ in
                       Streams(hr: [HRSample(ts: 1_700_000_000, bpm: 72)])
                   })
    }

    // These inject a decoded row, rather than claiming to replay a hardware capture.
    // They exercise the real async persistence/cursor/ack path and its later empty END guard.
    func testEachPersistenceFailureHoldsAllLaterAcknowledgementsAndRetainsEarlierHistory() async {
        for stage in Store.Stage.allCases {
            let store = Store()
            store.failing = stage
            let b = backfiller(store)
            b.begin(family: .whoop4)
            await b.ingest(frameFromPayload([1], type: 50))
            await b.ingest(end(20))
            await b.ingest(end(30)) // Metadata-only must not trim past the failed chunk.

            XCTAssertTrue(b.persistStalled, "\(stage)")
            XCTAssertFalse(store.events.contains("ack"), "\(stage)")
            XCTAssertEqual(store.savedCursor, 10, "\(stage)")
            XCTAssertEqual(store.rows[1_699_999_999], 65, "\(stage)")
        }
    }

    func testFreshSessionReplaysPartiallyCommittedChunkWithoutDuplicatingRows() async {
        let store = Store()
        store.failing = .raw // Decoded data lands before this failure.
        let b = backfiller(store)
        b.begin(family: .whoop4)
        await b.ingest(frameFromPayload([1], type: 50))
        await b.ingest(end(20))
        XCTAssertEqual(store.rows.count, 2)
        XCTAssertEqual(store.savedCursor, 10)
        XCTAssertFalse(store.events.contains("ack"))

        store.failing = nil
        store.events = []
        b.begin(family: .whoop4)
        await b.ingest(frameFromPayload([1], type: 50))
        await b.ingest(end(20))

        XCTAssertFalse(b.persistStalled)
        XCTAssertEqual(store.rows.count, 2)
        XCTAssertEqual(store.rows[1_699_999_999], 65)
        XCTAssertEqual(store.rows[1_700_000_000], 72)
        XCTAssertEqual(store.savedCursor, 20)
        XCTAssertEqual(store.events, ["decoded", "raw", "cursor", "ack"])
    }

    // Exercise the production extractor and reject classifier, including the archive-failure
    // boundary. Both synthetic layouts carry the same Unix second and heart rate.
    func testMixedChunkMustArchiveRejectedBytesBeforeAcknowledgement() async {
        for family in [DeviceFamily.whoop4, .whoop5] {
            let store = Store()
            let unix: [UInt8] = [0, 0xf1, 0x53, 0x65] // 1_700_000_000 little endian
            var payload = [UInt8](repeating: 0, count: family == .whoop4 ? 83 : 109)
            payload[4..<8] = unix[...]
            payload[family == .whoop4 ? 14 : 11] = 72
            let record = family == .whoop4
                ? frameFromPayload(payload, type: 47, seq: 24)
                : puffinCommandFrame(cmd: 0, seq: 18, payload: payload, type: 47)
            var corrupt = record
            corrupt[family == .whoop4 ? 3 : 6] ^= 0xff // Header broken, payload CRC intact.
            let endFrame = family == .whoop4 ? end(20)
                : puffinCommandFrame(cmd: 2, seq: 0,
                                     payload: unix + [0, 0, 0, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0], type: 49)
            var archiveAvailable = false
            let b = Backfiller(store: store, deviceId: "synthetic-travel-strap", ackTrim: { trim, _ in
                XCTAssertEqual(trim, 20)
                store.events.append("ack")
            }, enableRawCapture: true, rejectedSink: { frames, trim, source in
                XCTAssertEqual(frames, [corrupt])
                XCTAssertEqual(trim, 20)
                XCTAssertEqual(source, family)
                store.events.append("archive")
                return archiveAvailable
            })
            for available in [false, true] {
                archiveAvailable = available
                store.events.removeAll()
                b.begin(family: family)
                await b.ingest(corrupt)
                await b.ingest(record)
                await b.ingest(endFrame)
                // The store deduplicates by second, so check the pre-storage rows too.
                XCTAssertEqual(store.offeredHR, [HRSample(ts: 1_700_000_000, bpm: 72)])
                XCTAssertEqual(store.rows[1_700_000_000], 72)
                XCTAssertEqual(b.persistStalled, !available)
                if available {
                    XCTAssertEqual(store.raw, [corrupt, record])
                    XCTAssertEqual(store.events, ["decoded", "archive", "raw", "cursor", "ack"])
                    XCTAssertEqual(store.savedCursor, 20)
                } else {
                    await b.ingest(endFrame) // An empty END must also stay blocked.
                    XCTAssertEqual(store.events, ["decoded", "archive"])
                    XCTAssertEqual(store.savedCursor, 10)
                }
            }
        }
    }
}
