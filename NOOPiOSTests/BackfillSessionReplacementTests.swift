import XCTest
import WhoopProtocol
import WhoopStore
@testable import NOOPiOS

@MainActor
final class BackfillSessionReplacementTests: XCTestCase {
    private final class PausingStore: BackfillStoreWriting {
        enum Stage: CaseIterable { case decoded, raw, cursor }
        enum Failure: Error { case injected }
        let stage: Stage
        let entered: XCTestExpectation
        var continuation: CheckedContinuation<Void, Error>?
        var events: [String] = []
        var devices: [String] = []
        init(stage: Stage, entered: XCTestExpectation) { self.stage = stage; self.entered = entered }
        private func pause(_ at: Stage) async throws {
            events.append(String(describing: at))
            if stage == at {
                try await withCheckedThrowingContinuation { continuation in
                    self.continuation = continuation
                    entered.fulfill()
                }
            }
        }
        func insert(_ streams: Streams, deviceId: String) async throws
            -> (hr: Int, rr: Int, events: Int, battery: Int,
                spo2: Int, skinTemp: Int, resp: Int, gravity: Int) {
            devices.append(deviceId)
            try await pause(.decoded)
            return (streams.hr.count, 0, 0, 0, 0, 0, 0, 0)
        }
        func enqueueRawBatch(_ meta: RawBatchMeta, frames: [[UInt8]]) async throws { try await pause(.raw) }
        func setCursor(_ name: String, _ value: Int) async throws { try await pause(.cursor) }
        func cursor(_ name: String) async throws -> Int? { nil }
        func resume(failing: Bool) {
            let pending = continuation; continuation = nil
            if failing { pending?.resume(throwing: Failure.injected) }
            else { pending?.resume(returning: ()) }
        }
    }

    private func end(_ trim: UInt32) -> [UInt8] {
        func le(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
        return frameFromPayload(le(1_700_000_000) + [0, 0] + le(0) + le(trim), type: 49, cmd: 2)
    }

    func testOldSuccessCannotAcknowledgeOrTallyAfterSessionReplacement() async {
        await checkReplacement(failing: false)
    }

    func testOldFailureCannotStallTheReplacementSession() async {
        await checkReplacement(failing: true)
    }

    private func checkReplacement(failing: Bool) async {
        for stage in PausingStore.Stage.allCases {
            let entered = expectation(description: "paused at \(stage)")
            let store = PausingStore(stage: stage, entered: entered)
            var acknowledgements: [UInt32] = []
            let b = Backfiller(store: store, deviceId: "original-strap",
                ackTrim: { trim, _ in acknowledgements.append(trim) }, enableRawCapture: true,
                extract: { _, _, _, _, _, _ in Streams(hr: [HRSample(ts: 1_700_000_000, bpm: 72)]) })
            b.begin(family: .whoop4)
            await b.ingest(frameFromPayload([1], type: 50))
            let pending = Task { await b.ingest(end(20)) }
            await fulfillment(of: [entered], timeout: 10)
            guard store.continuation != nil else { pending.cancel(); return }

            b.timeoutFired() // The old store operation is already in flight.
            b.deviceId = "replacement-strap"
            b.begin(family: .whoop4)
            store.resume(failing: failing)
            await pending.value

            XCTAssertTrue(acknowledgements.isEmpty, "\(stage)")
            XCTAssertFalse(b.persistStalled, "Old errors must not poison a new offload: \(stage)")
            XCTAssertEqual(b.sessionRowsPersisted, 0, "\(stage)")
            XCTAssertNil(b.lastAckedTrim, "\(stage)")
            XCTAssertEqual(store.devices, ["original-strap"])
            if stage == .decoded { XCTAssertEqual(store.events, ["decoded"]) }
            if stage == .raw { XCTAssertEqual(store.events, ["decoded", "raw"]) }
        }
    }

    func testMetadataAfterTimeoutCannotAdvanceCursorOrAcknowledge() async {
        let entered = XCTestExpectation(description: "unused decoded gate")
        let store = PausingStore(stage: .decoded, entered: entered)
        var acknowledgements: [UInt32] = []
        let b = Backfiller(store: store, deviceId: "strap", ackTrim: { trim, _ in acknowledgements.append(trim) })
        b.begin(family: .whoop4)
        b.timeoutFired()
        // No awaitable store operation is permitted for a closed chunk.
        await b.ingest(end(30))
        XCTAssertTrue(store.events.isEmpty)
        XCTAssertTrue(acknowledgements.isEmpty)
    }
}
