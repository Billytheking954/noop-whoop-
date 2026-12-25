import XCTest
import WhoopStore
import JetLagPlanner
@testable import NOOPiOS

@MainActor
final class JetLagIntegrationTests: XCTestCase {
    func testTicketOffsetUsesLocalRulesAtTheInstant() throws {
        let formatter = ISO8601DateFormatter()
        let winter = try XCTUnwrap(formatter.date(from: "2026-12-15T20:00:00Z"))
        for (id, expected) in [("Europe/London", "UTC"), ("Europe/Istanbul", "UTC+3"),
                               ("Asia/Kuala_Lumpur", "UTC+8"), ("Australia/Brisbane", "UTC+10"),
                               ("America/St_Johns", "UTC−3:30")] {
            XCTAssertEqual(JetLagEntry.offset(winter, zone: try XCTUnwrap(TimeZone(identifier: id))), expected)
        }
        let summer = try XCTUnwrap(formatter.date(from: "2026-07-15T20:00:00Z"))
        XCTAssertEqual(JetLagEntry.offset(summer, zone: try XCTUnwrap(TimeZone(identifier: "Europe/London"))), "UTC+1")
    }

    func testRecommendationDurationUsesElapsedTimeAcrossClockChanges() throws {
        let formatter = ISO8601DateFormatter()
        let start = try XCTUnwrap(formatter.date(from: "2027-10-31T00:15:00Z"))
        let end = try XCTUnwrap(formatter.date(from: "2027-10-31T01:45:00Z"))
        // London repeats 01:00: the displayed 01:15–01:45 interval lasts ninety minutes.
        let fold = TravelAdvice(kind: .rest, start: start, end: end, zoneIdentifier: "Europe/London")
        let ordinary = TravelAdvice(kind: .rest, start: start, end: end, zoneIdentifier: "Australia/Brisbane")
        let wallClockDifference = TravelAdvice(kind: .rest, start: start, end: start.addingTimeInterval(30 * 60),
                                               zoneIdentifier: "Europe/London")
        XCTAssertEqual(travelDuration(fold), travelDuration(ordinary))
        XCTAssertNotEqual(travelDuration(fold), travelDuration(wallClockDifference))
        XCTAssertNotEqual(travelDuration(fold), "—")
    }

    private final class Client: JetLagNotificationClient {
        enum Failure: Error { case injected }
        var authorized = true
        var permissionRequests = 0
        var requests: [JetLagPendingRequest] = []
        var removed: [String] = []
        var added: [TravelReminder] = []
        var failAdd = false
        var successfulAddLimit: Int?
        func isAuthorized() async -> Bool { authorized }
        func requestPermission() async throws -> Bool { permissionRequests += 1; return authorized }
        func pending() async -> [JetLagPendingRequest] { requests }
        func remove(_ ids: [String]) { removed += ids; requests.removeAll { ids.contains($0.id) } }
        func add(_ r: TravelReminder) async throws {
            if failAdd || successfulAddLimit.map({ added.count >= $0 }) == true { throw Failure.injected }
            added.append(r); requests.removeAll { $0.id == r.id }
            requests.append(JetLagPendingRequest(id: r.id, fire: r.fire))
        }
    }
    private func now() -> Date { ISO8601DateFormatter().date(from: "2026-12-23T07:00:00Z")! }
    private func timeline() throws -> JourneyTimeline {
        let origin = try JetLagEntry.place("Europe/London"), dest = try JetLagEntry.place("Europe/Paris")
        return try JourneyTimeline(itinerary: Itinerary(flights: [Flight(
            departure: JetLagEntry.endpoint("2026-12-25 20:00", place: origin, occurrence: "ask"),
            arrival: JetLagEntry.endpoint("2026-12-25 22:30", place: dest, occurrence: "ask"))]))
    }
    private func plan() throws -> TravelPlan {
        try AdaptiveSchedule.make(timeline: timeline(), settings: TravelSettings(ageGroup: .adult, cautiousMode: false), sleeps: [], now: now())
    }
    private func url() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json") }

    func testNotificationReplacementPreservesUnrelatedAlarmsAndDeduplicates() async throws {
        let client = Client()
        client.requests = [.init(id: "strap-alarm", fire: now()), .init(id: TravelDelivery.prefix + "obsolete", fire: now())]
        let count = try await JetLagNotifications.reconcile(plan: plan(), enabled: true, now: now(), client: client)
        XCTAssertGreaterThan(count, 0)
        XCTAssertTrue(client.requests.contains { $0.id == "strap-alarm" })
        XCTAssertEqual(client.removed, [TravelDelivery.prefix + "obsolete"])
        let adds = client.added.count
        _ = try await JetLagNotifications.reconcile(plan: plan(), enabled: true, now: now(), client: client)
        XCTAssertEqual(client.added.count, adds)
        XCTAssertEqual(client.permissionRequests, 0)
    }

    func testDeniedOrDisabledPermissionCancelsOnlyTravelAndNeverPromptsOnRefresh() async throws {
        for disabled in [true, false] {
            let client = Client(); client.authorized = disabled
            client.requests = [.init(id: "alarm", fire: now()), .init(id: TravelDelivery.prefix + "old", fire: now())]
            let count = try await JetLagNotifications.reconcile(plan: plan(), enabled: !disabled, now: now(), client: client)
            XCTAssertEqual(count, 0)
            XCTAssertEqual(client.requests.map(\.id), ["alarm"])
            XCTAssertEqual(client.permissionRequests, 0)
        }
    }

    func testNotificationFailureStillRemovesObsoleteTravelRequests() async throws {
        let client = Client(); client.failAdd = true
        client.requests = [.init(id: "alarm", fire: now()), .init(id: TravelDelivery.prefix + "old", fire: now())]
        do { _ = try await JetLagNotifications.reconcile(plan: plan(), enabled: true, now: now(), client: client); XCTFail("Injected failure ignored") }
        catch { }
        XCTAssertEqual(client.requests.map(\.id), ["alarm"])
    }

    func testFailedReplacementClearsWrongTimeButPreservesCorrectReminders() async throws {
        let p = try plan()
        let desired = TravelDelivery.reminders(plan: p, now: now(), otherPendingCount: 1)
        let first = try XCTUnwrap(desired.first)
        let second = try XCTUnwrap(desired.dropFirst().first)
        for staleFire in [first.fire.addingTimeInterval(-900), nil] {
            let client = Client()
            let valid = JetLagPendingRequest(id: second.id, fire: second.fire)
            let alarm = JetLagPendingRequest(id: "strap-alarm", fire: now())
            client.requests = [.init(id: first.id, fire: staleFire), valid, alarm]
            client.failAdd = true
            do {
                _ = try await JetLagNotifications.reconcile(plan: p, enabled: true, now: now(), client: client)
                XCTFail("Expected replacement failure")
            } catch Client.Failure.injected {}
            XCTAssertEqual(client.requests, [valid, alarm])
            client.failAdd = false
            _ = try await JetLagNotifications.reconcile(plan: p, enabled: true, now: now(), client: client)
            XCTAssertTrue(client.requests.contains(.init(id: first.id, fire: first.fire)))
            XCTAssertFalse(client.added.contains { $0.id == second.id })
        }
    }

    func testQueuedPreferenceEditsPersistAndPublishInOrder() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let client = Client()
        var snapshots: [TravelWidgetSnapshot?] = []
        let controller = JetLagController(fileURL: file, client: client, publish: { snapshots.append($0) })
        let first = TravelSettings(ageGroup: .adult)
        var second = first; second.ageGroup = .olderAdult
        controller.save(timeline: try timeline(), settings: first, now: now())
        controller.save(timeline: try timeline(), settings: second, now: now())
        await controller.waitForOperations()
        let reopened = try await TravelDocumentStore(fileURL: file).load()
        XCTAssertEqual(reopened?.settings, second)
        XCTAssertEqual(controller.document?.settings, second)
        XCTAssertEqual(snapshots.count, 2)
        XCTAssertNil(controller.error)
        XCTAssertFalse(controller.busy)
    }

    func testFailedSaveCannotPublishUnsavedGuidance() async throws {
        let file = url().appendingPathComponent("missing-parent.json")
        let client = Client(); var published = 0
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in published += 1 })
        controller.save(timeline: try timeline(), settings: TravelSettings(), now: now())
        await controller.waitForOperations()
        XCTAssertNil(controller.document)
        XCTAssertNotNil(controller.error)
        XCTAssertEqual(published, 0)
        XCTAssertTrue(client.added.isEmpty)
    }

    func testUnreadableSourceIsPreservedAndStaleAdviceIsCancelled() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let bytes = Data("unreadable travel document".utf8); try bytes.write(to: file)
        let client = Client(); client.requests = [.init(id: TravelDelivery.prefix + "old", fire: now())]
        var snapshots: [TravelWidgetSnapshot?] = []
        let controller = JetLagController(fileURL: file, client: client, publish: { snapshots.append($0) })
        controller.refresh(sleeps: [], now: now())
        await controller.waitForOperations()
        controller.save(timeline: try timeline(), settings: TravelSettings(), now: now())
        await controller.waitForOperations()
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertNotNil(controller.error)
        XCTAssertTrue(client.requests.isEmpty)
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertNil(snapshots[0])
    }

    func testWidgetFailureDoesNotLeaveObsoleteNotificationsAndSavedPlanRemainsReadable() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let client = Client(); client.requests = [.init(id: TravelDelivery.prefix + "old", fire: now())]
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in throw Client.Failure.injected })
        controller.save(timeline: try timeline(), settings: TravelSettings(), now: now())
        await controller.waitForOperations()
        XCTAssertNotNil(controller.error)
        XCTAssertTrue(client.requests.isEmpty)
        let saved = try await TravelDocumentStore(fileURL: file).load()
        XCTAssertNotNil(saved?.plan)
    }

    func testCorruptImportKeepsPlanAndValidImportDoesNotEnableReminders() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let client = Client()
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in })
        controller.save(timeline: try timeline(), settings: TravelSettings(), now: now())
        await controller.waitForOperations()
        let before = try Data(contentsOf: file)
        controller.importDocument(Data("bad".utf8), now: now())
        await controller.waitForOperations()
        XCTAssertEqual(try Data(contentsOf: file), before)
        var d = try TravelDocumentStore.decode(before); d.settings.notifications = true
        controller.importDocument(try TravelDocumentStore.encode(d), now: now())
        await controller.waitForOperations()
        XCTAssertEqual(controller.document?.settings.notifications, false)
        XCTAssertEqual(client.permissionRequests, 0)
    }

    func testNativeTicketEntryRejectsSydneyGapAndResolvesLordHoweHalfHourFold() throws {
        let syd = try JetLagEntry.place("Australia/Sydney"), lord = try JetLagEntry.place("Australia/Lord_Howe")
        XCTAssertThrowsError(try JetLagEntry.endpoint("2027-10-03 02:15", place: syd, occurrence: "ask"))
        XCTAssertThrowsError(try JetLagEntry.endpoint("2027-04-04 01:45", place: lord, occurrence: "ask"))
        let first = try JetLagEntry.endpoint("2027-04-04 01:45", place: lord, occurrence: "earlier")
        let last = try JetLagEntry.endpoint("2027-04-04 01:45", place: lord, occurrence: "later")
        XCTAssertEqual(last.instant.timeIntervalSince(first.instant), 1800)
        let old = try Place(id: "SIN", name: "Singapore", zoneIdentifier: "Asia/Singapore")
        XCTAssertEqual(try JetLagEntry.place("Asia/Singapore", preserving: old), old)
    }

    func testManualCorrectionAndRemovalAffectOnlyTravelInputs() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let client = Client()
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in })
        controller.save(timeline: try timeline(), settings: TravelSettings(), now: now())
        let first = TravelSleep(start: now().addingTimeInterval(-8 * 3600), end: now(), zoneIdentifier: "Europe/London", manual: true)
        let corrected = TravelSleep(start: now().addingTimeInterval(-6 * 3600), end: now(), zoneIdentifier: "Europe/London", manual: true)
        controller.recordSleep(first, now: now())
        controller.recordSleep(corrected, now: now())
        await controller.waitForOperations()
        XCTAssertEqual(controller.document?.sleeps, [corrected])
        controller.removeTravelSleep(id: corrected.id, now: now())
        await controller.waitForOperations()
        XCTAssertEqual(controller.document?.sleeps, [])
    }

    func testTravelCatalogIsIncludedInTheNativeBundle() {
        XCTAssertNotEqual(Bundle.main.localizedString(forKey: "Protect sleep. Treat timing as approximate.",
                                                     value: "missing", table: "JetLag"), "missing")
    }

    func testColdNotificationTapWaitsForTheNativeShell() {
        let presenter = NotificationPresenter.shared
        presenter.onJetLagTapped = nil
        defer { presenter.onJetLagTapped = nil }
        presenter.receiveJetLagTap()
        presenter.receiveJetLagTap()
        var opens = 0
        presenter.onJetLagTapped = { opens += 1 }
        XCTAssertEqual(opens, 1)
        presenter.receiveJetLagTap()
        XCTAssertEqual(opens, 2)
    }

    func testPartialReminderFailureReportsTheActualRemainingCount() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let client = Client(); client.successfulAddLimit = 1
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in })
        controller.save(timeline: try timeline(), settings: TravelSettings(ageGroup: .adult, notifications: true), now: now())
        await controller.waitForOperations()
        XCTAssertNotNil(controller.error)
        XCTAssertEqual(controller.reminderCount, 1)
        XCTAssertEqual(client.requests.filter { $0.id.hasPrefix(TravelDelivery.prefix) }.count, 1)
        XCTAssertNotNil(controller.document?.plan)
    }

    func testForegroundReconcilesPermissionWithoutMovingTheUnchangedSleepPlan() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let client = Client()
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in })
        controller.save(timeline: try timeline(), settings: TravelSettings(ageGroup: .adult, notifications: true), now: now())
        controller.refresh(sleeps: [], now: now())
        await controller.waitForOperations()
        let before = controller.document?.plan
        XCTAssertTrue(controller.reminderPermission)
        XCTAssertGreaterThan(controller.reminderCount, 0)
        client.authorized = false
        controller.refresh(sleeps: [], now: now(), reconcileDelivery: true)
        await controller.waitForOperations()
        XCTAssertFalse(controller.reminderPermission)
        XCTAssertEqual(controller.reminderCount, 0)
        XCTAssertEqual(controller.document?.plan, before)
        XCTAssertEqual(client.permissionRequests, 0)
    }

    func testOvernightAtArrivalUsesDestinationAndMalformedRowsDoNotBlockUpdates() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let journey = try timeline()
        let arrival = try XCTUnwrap(journey.itinerary.flights.first?.arrival.instant)
        let start = Int(arrival.timeIntervalSince1970)
        let end = start + 8 * 3600
        let wake = arrival.addingTimeInterval(8 * 3600)
        let controller = JetLagController(fileURL: file, client: Client(), publish: { _ in })
        controller.save(timeline: journey, settings: TravelSettings(ageGroup: .adult), now: now())
        await controller.waitForOperations()
        func row(_ onset: Int) -> CachedSleepSession {
            CachedSleepSession(startTs: onset, endTs: end, efficiency: nil, restingHr: nil,
                               avgHrv: nil, stagesJSON: nil)
        }
        let rows = [row(start), row(end), row(end - 90000)]
        controller.refresh(sleeps: rows, now: wake.addingTimeInterval(-1))
        await controller.waitForOperations()
        XCTAssertEqual(controller.document?.sleeps, [])
        controller.refresh(sleeps: rows, now: wake)
        await controller.waitForOperations()
        XCTAssertNil(controller.error)
        XCTAssertEqual(controller.document?.sleeps, [TravelSleep(start: arrival, end: wake, zoneIdentifier: "Europe/Paris")])
    }

    func testUnavailableSleepCachePreservesBankedInputsUntilAnAuthoritativeSnapshotArrives() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        let sleep = TravelSleep(start: now().addingTimeInterval(-8 * 3600), end: now(), zoneIdentifier: "Europe/London")
        var saved = try TravelDocument(timeline: timeline(), settings: TravelSettings(ageGroup: .adult), sleeps: [sleep])
        try saved.recalculate(now: now())
        try await TravelDocumentStore(fileURL: file).save(saved)
        let client = Client()
        let controller = JetLagController(fileURL: file, client: client, publish: { _ in })
        controller.refresh(sleeps: [], now: now(), updateRecordedSleep: false)
        await controller.waitForOperations()
        XCTAssertEqual(controller.document?.sleeps, [sleep])
        XCTAssertEqual(controller.document?.plan?.recordedNights, 1)
        controller.refresh(sleeps: [], now: now(), updateRecordedSleep: true)
        await controller.waitForOperations()
        XCTAssertEqual(controller.document?.sleeps, [])
        XCTAssertEqual(controller.document?.plan?.recordedNights, 0)
    }
    func testForegroundKeepsImminentReminderButStillCancelsChangedOrAcknowledgedAdvice() async throws {
        let p = try plan()
        let reminder = try XCTUnwrap(TravelDelivery.reminders(plan: p, now: now(), otherPendingCount: 0).first)
        for seconds in [60.0, 30, 1] {
            let client = Client()
            client.requests = [.init(id: reminder.id, fire: reminder.fire), .init(id: "strap-alarm", fire: reminder.fire)]
            let opening = reminder.fire.addingTimeInterval(-seconds)
            _ = try await JetLagNotifications.reconcile(plan: p, enabled: true, now: opening, client: client)
            XCTAssertTrue(client.requests.contains { $0.id == reminder.id })
            XCTAssertFalse(client.added.contains { $0.id == reminder.id })
            XCTAssertFalse(client.removed.contains(reminder.id))
            _ = try await JetLagNotifications.reconcile(plan: p, enabled: false, now: opening, client: client)
            XCTAssertEqual(client.requests.map(\.id), ["strap-alarm"])
        }
        let opening = reminder.fire.addingTimeInterval(-30)
        let empty = Client()
        _ = try await JetLagNotifications.reconcile(plan: p, enabled: true, now: opening, client: empty)
        XCTAssertFalse(empty.added.contains { $0.id == reminder.id }, "Do not create a new imminent alert")
        let changed = Client(); changed.requests = [.init(id: reminder.id, fire: reminder.fire.addingTimeInterval(1))]
        _ = try await JetLagNotifications.reconcile(plan: p, enabled: true, now: opening, client: changed)
        XCTAssertTrue(changed.removed.contains(reminder.id), "Same ID with changed time is not a valid pending request")
        let acknowledged = try AdaptiveSchedule.make(timeline: timeline(), settings: TravelSettings(ageGroup: .adult, cautiousMode: false),
            sleeps: [], now: now(), previous: p,
            feedback: [TravelFeedback(advice: reminder.advice, outcome: .completed, at: now())])
        let client = Client(); client.requests = [.init(id: reminder.id, fire: reminder.fire)]
        _ = try await JetLagNotifications.reconcile(plan: acknowledged, enabled: true, now: opening, client: client)
        XCTAssertTrue(client.removed.contains(reminder.id))
    }

    func testRecoveredTravelFileCanBeEditedWithoutImportOrRelaunch() async throws {
        let file = url(); defer { try? FileManager.default.removeItem(at: file) }
        try Data("temporarily unreadable".utf8).write(to: file)
        let controller = JetLagController(fileURL: file, client: Client(), publish: { _ in })
        controller.refresh(sleeps: [], now: now())
        await controller.waitForOperations()
        XCTAssertNotNil(controller.error)
        let valid = try TravelDocument(timeline: timeline(), settings: TravelSettings(ageGroup: .adult))
        try await TravelDocumentStore(fileURL: file).save(valid)
        controller.refresh(sleeps: [], now: now())
        await controller.waitForOperations()
        var settings = valid.settings; settings.wakeMinutes += 30
        controller.save(timeline: try timeline(), settings: settings, now: now())
        await controller.waitForOperations()
        XCTAssertNil(controller.error)
        let reopened = try await TravelDocumentStore(fileURL: file).load()
        XCTAssertEqual(reopened?.settings.wakeMinutes, settings.wakeMinutes)
    }

    func testNewImminentAlertCannotConsumeTheLastSchedulingSlot() async throws {
        let p = try plan()
        let first = try XCTUnwrap(TravelDelivery.reminders(plan: p, now: now(), otherPendingCount: 0).first)
        let opening = first.fire.addingTimeInterval(-30)
        let expected = try XCTUnwrap(TravelDelivery.reminders(plan: p, now: opening, otherPendingCount: 0).first)
        let client = Client()
        client.requests = (0..<59).map { .init(id: "other-\($0)", fire: opening.addingTimeInterval(3600)) }
        let count = try await JetLagNotifications.reconcile(plan: p, enabled: true, now: opening, client: client)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(client.added.map(\.id), [expected.id])
        XCTAssertEqual(client.requests.count, 60)
    }

}
