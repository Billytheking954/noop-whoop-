import Foundation
import XCTest
@testable import JetLagPlanner

final class ItineraryStoreTests: XCTestCase {
    private func location() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("itinerary.json")
    }

    private func fixture() throws -> JourneyTimeline {
        let sydney = try Place(id: "SYD", name: "Sydney", zoneIdentifier: "Australia/Sydney")
        let manila = try Place(id: "MNL", name: "Manila", zoneIdentifier: "Asia/Manila")
        let cebu = try Place(id: "CEB", name: "Cebu", zoneIdentifier: "Asia/Manila")
        let start = try LocalClock(year: 2027, month: 1, day: 3, hour: 10, minute: 15).instant(at: sydney)
        func time(_ seconds: Double, _ place: Place) -> DatedLocalTime {
            DatedLocalTime(instant: start.addingTimeInterval(seconds), place: place)
        }
        let first = try Flight(departure: time(0, sydney), arrival: time(28_800, manila))
        let second = try Flight(departure: time(39_600, manila), arrival: time(46_800, cebu))
        let rest = PlannedRest(window: try RestWindow(starts: time(30_000, manila), ends: time(36_000, manila)),
                               placement: .connection(index: 0))
        return try JourneyTimeline(itinerary: Itinerary(flights: [first, second]), rests: [rest])
    }

    private func altered(_ original: Data, _ edit: (inout [String: Any]) -> Void) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        edit(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    private func assertRejected(_ data: Data, store: ItineraryStore, file: URL,
                                original: Data, file lineFile: StaticString = #filePath,
                                line: UInt = #line) async throws {
        do {
            try await store.importDocument(data)
            XCTFail("Invalid import was accepted", file: lineFile, line: line)
        } catch { }
        XCTAssertEqual(try Data(contentsOf: file), original, file: lineFile, line: line)
        let restored = try await store.load()
        XCTAssertEqual(restored?.itinerary, try fixture().itinerary, file: lineFile, line: line)
    }

    func testRemoteURLIsRejectedBeforeAnyReadOrWrite() async throws {
        let store = ItineraryStore(fileURL: URL(string: "https://example.invalid/itinerary.json")!)
        do {
            _ = try await store.load()
            XCTFail("Remote reads must be rejected")
        } catch { XCTAssertEqual(error as? ItineraryStore.Failure, .invalidFileURL) }
        do {
            try await store.save(fixture())
            XCTFail("Remote writes must be rejected")
        } catch { XCTAssertEqual(error as? ItineraryStore.Failure, .invalidFileURL) }
    }

    func testMissingDocumentMeansNoPlanWithoutCreatingFile() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let result = try await ItineraryStore(fileURL: file).load()
        XCTAssertNil(result)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testRoundTripAfterRelaunchKeepsZonesRestAndTimelineBoundaries() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let original = try fixture()
        try await ItineraryStore(fileURL: file).save(original)
        let loaded = try await ItineraryStore(fileURL: file).load()
        let restored = try XCTUnwrap(loaded)
        XCTAssertEqual(restored.itinerary, original.itinerary)
        XCTAssertEqual(restored.rests, original.rests)
        let events = original.itinerary.flights.flatMap { [$0.departure.instant, $0.arrival.instant] }
            + original.rests.flatMap { [$0.window.starts.instant, $0.window.ends.instant] }
        for event in events {
            XCTAssertEqual(restored.at(event), original.at(event))
        }
        XCTAssertEqual(restored.itinerary.flights[0].departure.place.zone.identifier, "Australia/Sydney")
        XCTAssertEqual(restored.itinerary.flights[0].arrival.place.zone.identifier, "Asia/Manila")
    }

    func testCorruptImportPreservesLastGoodPlan() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = ItineraryStore(fileURL: file)
        try await store.save(fixture())
        let original = try Data(contentsOf: file)
        try await assertRejected(Data("{truncated".utf8), store: store, file: file, original: original)
    }

    func testCorruptSavedDocumentIsReportedAndPreserved() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let corrupt = Data("{truncated".utf8)
        try corrupt.write(to: file)
        do {
            _ = try await ItineraryStore(fileURL: file).load()
            XCTFail("Corrupt stored plan should throw")
        } catch { }
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
    }

    func testFutureVersionIsExplicitlyRejectedWithoutReplacingPlan() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = ItineraryStore(fileURL: file)
        try await store.save(fixture())
        let original = try Data(contentsOf: file)
        let future = Data("{\"version\":2,\"futurePayload\":true}".utf8)
        do {
            try await store.importDocument(future)
            XCTFail("Future version should throw")
        } catch {
            XCTAssertEqual(error as? ItineraryStore.Failure, .unsupportedVersion(2))
        }
        XCTAssertEqual(try Data(contentsOf: file), original)
        try future.write(to: file)
        do {
            _ = try await ItineraryStore(fileURL: file).load()
            XCTFail("Future saved version should throw")
        } catch {
            XCTAssertEqual(error as? ItineraryStore.Failure, .unsupportedVersion(2))
        }
        XCTAssertEqual(try Data(contentsOf: file), future)
    }

    func testInvalidDecodedPlaceDatesOrderAndRestPreserveLastGood() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = ItineraryStore(fileURL: file)
        try await store.save(fixture())
        let original = try Data(contentsOf: file)
        for invalid in try [
            altered(original) { $0["flights"] = [] },
            altered(original) {
                var flights = $0["flights"] as! [[String: Any]]
                var departure = flights[0]["departure"] as! [String: Any]
                departure["zoneIdentifier"] = "Invalid/Nowhere"
                flights[0]["departure"] = departure
                $0["flights"] = flights
            },
            altered(original) {
                var flights = $0["flights"] as! [[String: Any]]
                var arrival = flights[0]["arrival"] as! [String: Any]
                arrival["secondsSince1970"] = 0
                flights[0]["arrival"] = arrival
                $0["flights"] = flights
            },
            altered(original) {
                var flights = $0["flights"] as! [[String: Any]]
                flights.reverse()
                $0["flights"] = flights
            },
            altered(original) {
                var rests = $0["rests"] as! [[String: Any]]
                rests[0]["index"] = -1
                $0["rests"] = rests
            },
            altered(original) {
                var rests = $0["rests"] as! [[String: Any]]
                rests.append(rests[0])
                $0["rests"] = rests
            },
            altered(original) {
                var flights = $0["flights"] as! [[String: Any]]
                var departure = flights[0]["departure"] as! [String: Any]
                departure["secondsSince1970"] = 1e100
                flights[0]["departure"] = departure
                $0["flights"] = flights
            }
        ] {
            try await assertRejected(invalid, store: store, file: file, original: original)
        }
    }

    func testOutOfRangeInMemoryTimestampCannotReplaceLastGood() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = ItineraryStore(fileURL: file)
        let plan = try fixture()
        try await store.save(plan)
        let original = try Data(contentsOf: file)
        let departure = plan.itinerary.flights[0].departure
        let arrival = DatedLocalTime(instant: Date(timeIntervalSince1970: 1e100), place: departure.place)
        let flight = try Flight(departure: departure, arrival: arrival)
        let invalid = try JourneyTimeline(itinerary: Itinerary(flights: [flight]))
        do {
            try await store.save(invalid)
            XCTFail("Out-of-range timestamp should throw")
        } catch { }
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testAtomicWriteFailureIsReportedAndExistingDestinationSurvives() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        // A nonempty directory cannot be replaced with a document. No permission assumptions.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let marker = file.appendingPathComponent("keep.txt")
        let original = Data("existing destination".utf8)
        try original.write(to: marker)
        do {
            try await ItineraryStore(fileURL: file).save(fixture())
            XCTFail("Failed atomic replacement should throw")
        } catch { }
        XCTAssertEqual(try Data(contentsOf: marker), original)
    }

    func testSavingReplacementSurvivesReopenWithoutStaleRest() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = ItineraryStore(fileURL: file)
        let original = try fixture()
        try await store.save(original)
        let replacement = try JourneyTimeline(itinerary: original.itinerary)
        try await store.save(replacement)
        let restored = try await ItineraryStore(fileURL: file).load()
        XCTAssertEqual(restored?.itinerary, replacement.itinerary)
        XCTAssertEqual(restored?.rests, [])
        XCTAssertNil(restored?.at(original.rests[0].window.starts.instant).activeRest)
    }

    func testValidImportCanBeOpenedByNewStore() async throws {
        let file = try location()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let importedFile = file.deletingLastPathComponent().appendingPathComponent("imported.json")
        let plan = try fixture()
        try await ItineraryStore(fileURL: file).save(plan)
        try await ItineraryStore(fileURL: importedFile).importDocument(Data(contentsOf: file))
        let restored = try await ItineraryStore(fileURL: importedFile).load()
        XCTAssertEqual(restored?.itinerary, plan.itinerary)
        XCTAssertEqual(restored?.rests, plan.rests)
    }
}
