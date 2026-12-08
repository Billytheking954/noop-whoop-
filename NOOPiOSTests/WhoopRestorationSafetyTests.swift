import XCTest
@testable import NOOPiOS

@MainActor
final class WhoopRestorationSafetyTests: XCTestCase {
    func testRestoredTransportCannotPublishSecurePairingOrHistoryReadiness() {
        let state = LiveState()
        let manager = BLEManager(state: state, collector: nil)
        state.connected = true
        state.bonded = true
        state.encryptedBond = true
        state.historyReady = true

        manager.resetRestoredHandshake()

        XCTAssertTrue(state.connected, "Restoration keeps the transport available")
        XCTAssertFalse(state.bonded)
        XCTAssertFalse(state.encryptedBond)
        XCTAssertFalse(state.historyReady, "History awaits this connection's confirmed handshake")
    }

    func testRestorationKeepsTheSuppressedLiveHRFallbackAcrossRepeatedResets() {
        let id = UUID().uuidString
        defer { HelloSuppressionStore.setSuppressed(id, false) }
        HelloSuppressionStore.setSuppressed(id, true)
        let state = LiveState()
        let manager = BLEManager(state: state, collector: nil)

        manager.resetRestoredHandshake()
        manager.resetRestoredHandshake()

        XCTAssertTrue(HelloSuppressionStore.suppressed(id))
        XCTAssertFalse(shouldSendClientHello(suppressedForDevice: HelloSuppressionStore.suppressed(id),
                                            userInitiated: false))
        XCTAssertTrue(shouldSendClientHello(suppressedForDevice: HelloSuppressionStore.suppressed(id),
                                           userInitiated: true))
        XCTAssertFalse(state.encryptedBond)
        XCTAssertFalse(state.historyReady)
    }
}
