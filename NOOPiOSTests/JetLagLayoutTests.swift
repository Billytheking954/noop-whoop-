import XCTest
import SwiftUI
import UIKit
import JetLagPlanner
@testable import NOOPiOS

/// Simulator attachments for narrow, standard and large iPhones, including accessibility text.
/// Uses isolated files and inert delivery; no user itinerary or system notification is touched.
@MainActor
final class JetLagLayoutTests: XCTestCase {
    private final class SilentClient: JetLagNotificationClient {
        func isAuthorized() async -> Bool { false }
        func requestPermission() async throws -> Bool { false }
        func pending() async -> [JetLagPendingRequest] { [] }
        func remove(_ ids: [String]) {}
        func add(_ reminder: TravelReminder) async throws {}
    }

    func testDayTimelineIPhoneLayoutAttachmentsPreserveDocument() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let now = Date()
        let origin = try JetLagEntry.place("Europe/London")
        let destination = try JetLagEntry.place("Australia/Brisbane")
        let flight = try Flight(departure: .init(instant: now.addingTimeInterval(2 * 86400), place: origin),
                                arrival: .init(instant: now.addingTimeInterval(2 * 86400 + 18 * 3600), place: destination))
        let timeline = try JourneyTimeline(itinerary: Itinerary(flights: [flight]))
        var document = try TravelDocument(timeline: timeline, settings: TravelSettings(ageGroup: .teen))
        let wake = now.addingTimeInterval(-3600)
        document.sleeps = [TravelSleep(start: wake.addingTimeInterval(-6 * 3600), end: wake, zoneIdentifier: origin.zone.identifier)]
        try document.recalculate(now: now)
        let store = TravelDocumentStore(fileURL: file)
        try await store.save(document)
        let controller = JetLagController(fileURL: file, client: SilentClient(), publish: { _ in })
        controller.refresh(sleeps: [], now: now, updateRecordedSleep: false)
        await controller.waitForOperations()
        XCTAssertNil(controller.error)
        let saved = try Data(contentsOf: file)
        let cases: [(CGFloat, CGFloat, DynamicTypeSize)] = [
            (320, 568, .large), (390, 844, .large), (430, 932, .large), (390, 844, .accessibility3)
        ]
        for (width, height, type) in cases {
            let host = UIHostingController(rootView: NavigationStack {
                JetLagView().environmentObject(controller)
            }.environment(\.dynamicTypeSize, type))
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.frame = window.bounds
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            // SwiftUI needs a run-loop turn to resolve the scroll reader's selected-date anchor.
            try await Task.sleep(for: .milliseconds(200))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "JetLag-\(Int(width))x\(Int(height))-\(type)"
            attachment.lifetime = .keepAlways
            add(attachment)
            window.isHidden = true
        }
        XCTAssertEqual(try Data(contentsOf: file), saved, "Browsing or layout changed persisted recommendations")
    }
}
