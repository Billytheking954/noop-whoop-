#if os(iOS)
import Foundation
import Combine
import WidgetKit
import WhoopStore
import JetLagPlanner

/// Owns one isolated travel document. FIFO operations serialize load/save/widget/reminder replacement;
/// a slow save cannot publish an older plan over a newer edit. Failures keep the last readable state.
@MainActor
final class JetLagController: ObservableObject {
    @Published private(set) var document: TravelDocument?
    @Published private(set) var error: String?
    @Published private(set) var reminderCount = 0
    @Published private(set) var reminderPermission = false
    @Published private(set) var busy = false
    private let store: TravelDocumentStore
    private let client: JetLagNotificationClient
    private let publish: (TravelWidgetSnapshot?) throws -> Void
    private var work: Task<Void, Never>?
    private var loaded = false
    private var loadFailed = false
    private var refreshKey: String?
    private var cachedSleeps: [CachedSleepSession] = []
    private var cachedSleepSnapshotAvailable = false
    private var queued = 0

    var timeline: JourneyTimeline? { try? document?.timeline() }

    init(fileURL: URL? = nil, client: JetLagNotificationClient? = nil,
         publish: ((TravelWidgetSnapshot?) throws -> Void)? = nil) {
        let url = fileURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("JetLagPlan-v1.json")
        store = TravelDocumentStore(fileURL: url)
        self.client = client ?? SystemJetLagNotificationClient()
        self.publish = publish ?? { snapshot in
            guard let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName) else {
                throw JetLagUIFailure.widgetContainerUnavailable
            }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let data = try snapshot.map { try encoder.encode($0) }
            if defaults.data(forKey: TravelWidgetStorage.key) != data {
                if let data { defaults.set(data, forKey: TravelWidgetStorage.key) }
                else { defaults.removeObject(forKey: TravelWidgetStorage.key) }
                WidgetCenter.shared.reloadTimelines(ofKind: TravelWidgetStorage.kind)
            }
        }
    }

    func waitForOperations() async { await work?.value }
    func forceRefresh() {
        refreshKey = nil
        refresh(sleeps: cachedSleeps, updateRecordedSleep: cachedSleepSnapshotAvailable)
    }

    func refresh(sleeps: [CachedSleepSession], now: Date = Date(), reconcileDelivery: Bool = false,
                 updateRecordedSleep: Bool = true) {
        cachedSleeps = sleeps
        cachedSleepSnapshotAvailable = updateRecordedSleep
        let relevant = sleeps.filter { Double($0.endTs) >= now.timeIntervalSince1970 - 14 * 86400 }
        let raw = relevant.map { "\($0.effectiveStartTs):\($0.endTs)" }.sorted().joined(separator: ",")
        let key = raw + "|\(updateRecordedSleep)|\(Int(now.timeIntervalSince1970 / 86400))|\(TimeZone.current.identifier)"
        // Foreground reconciliation must observe permission/capacity changes and extend the rolling
        // reminder window even when no sleep changed. The engine still reuses its unchanged plan.
        guard key != refreshKey || reconcileDelivery else { return }
        refreshKey = key
        enqueue { [self] in
            do {
                if !loaded {
                    do { document = try await store.load(); loaded = true; loadFailed = false }
                    catch {
                        loadFailed = true
                        _ = try? await JetLagNotifications.reconcile(plan: nil, enabled: false, now: now, client: client)
                        try? publish(nil)
                        throw error
                    }
                }
                guard var candidate = document else {
                    // No saved plan is an explicit empty snapshot, never a sample itinerary.
                    reminderCount = try await JetLagNotifications.reconcile(plan: nil, enabled: false, now: now, client: client)
                    try publish(nil)
                    return
                }
                let original = try TravelDocumentStore.encode(candidate)
                candidate.sleeps = observations(for: candidate, now: now)
                try candidate.recalculate(now: now)
                if try TravelDocumentStore.encode(candidate) != original { try await store.save(candidate) }
                document = candidate
                try await deliver(candidate, now: now)
                error = nil
            } catch { fail(error) }
        }
    }

    func save(timeline: JourneyTimeline, settings: TravelSettings, now: Date = Date()) {
        enqueue { [self] in
            do {
                if !loaded && !loadFailed {
                    do { document = try await store.load(); loaded = true; loadFailed = false }
                    catch { loadFailed = true; throw error }
                }
                guard !loadFailed else { throw JetLagUIFailure.unreadableSavedPlan }
                var candidate = try TravelDocument(timeline: timeline, settings: settings)
                if let current = document {
                    candidate.sleeps = current.sleeps; candidate.history = current.history
                    candidate.feedback = current.feedback
                    // The engine separately checks its trajectory configuration. Reminder permission
                    // or optional caffeine changes must not advance the proposed sleep schedule.
                    if current.itineraryData == candidate.itineraryData { candidate.plan = current.plan }
                    candidate.history += current.plan?.advice.filter { $0.start <= now } ?? []
                    var seen = Set<String>()
                    candidate.history = Array(candidate.history.reversed().filter { seen.insert($0.id).inserted }.prefix(200).reversed())
                }
                candidate.sleeps = observations(for: candidate, now: now)
                try await commit(candidate, now: now)
            } catch { fail(error) }
        }
    }

    func recordSleep(_ sleep: TravelSleep, now: Date = Date()) {
        enqueue { [self] in
            do {
                try sleep.validate()
                guard var candidate = document else { return }
                candidate.sleeps.removeAll { old in
                    let overlap = min(old.end, sleep.end).timeIntervalSince(max(old.start, sleep.start))
                    return old.id == sleep.id || (overlap > 0 &&
                        overlap >= min(old.end.timeIntervalSince(old.start), sleep.end.timeIntervalSince(sleep.start)) * 0.5)
                }
                candidate.sleeps.append(sleep)
                candidate.sleeps = Array(candidate.sleeps.sorted { $0.end < $1.end }.suffix(100))
                try await commit(candidate, now: now)
            } catch { fail(error) }
        }
    }

    func removeTravelSleep(id: String, now: Date = Date()) {
        enqueue { [self] in
            do {
                guard var candidate = document else { return }
                candidate.sleeps.removeAll { $0.manual && $0.id == id }
                candidate.sleeps = observations(for: candidate, now: now)
                try await commit(candidate, now: now)
            } catch { fail(error) }
        }
    }

    func feedback(_ advice: TravelAdvice, outcome: TravelFeedback.Outcome, now: Date = Date()) {
        enqueue { [self] in
            do {
                guard var candidate = document else { return }
                candidate.feedback.removeAll { $0.adviceID == advice.id }
                candidate.feedback.append(TravelFeedback(advice: advice, outcome: outcome, at: now))
                candidate.feedback = Array(candidate.feedback.suffix(200))
                try await commit(candidate, now: now)
            } catch { fail(error) }
        }
    }

    func setNotifications(_ enabled: Bool, now: Date = Date()) {
        enqueue { [self] in
            do {
                guard var candidate = document else { return }
                let allowed = enabled ? try await client.requestPermission() : false
                candidate.settings.notifications = enabled && allowed
                try await commit(candidate, now: now)
            } catch { fail(error) }
        }
    }

    func importDocument(_ data: Data, now: Date = Date()) {
        enqueue { [self] in
            do {
                var candidate = try TravelDocumentStore.decodeImport(data)
                // Import never grants reminder permission or starts alerts without the user's action.
                candidate.settings.notifications = false
                try await commit(candidate, now: now)
                loaded = true; loadFailed = false
            } catch { fail(error) }
        }
    }

    private func observations(for candidate: TravelDocument, now: Date) -> [TravelSleep] {
        // An unavailable repository cache is not an authoritative empty history. Keep banked travel
        // inputs until hydration/read recovery succeeds; the engine still ages out stale evidence.
        guard cachedSleepSnapshotAvailable else { return candidate.sleeps }
        let timeline = try? candidate.timeline()
        let manual = candidate.sleeps.filter(\.manual)
        let records = cachedSleeps.filter {
            $0.endTs <= Int(now.timeIntervalSince1970) && $0.endTs >= Int(now.timeIntervalSince1970 - 14 * 86400)
        }.map { s -> TravelSleep in
            let start = Date(timeIntervalSince1970: Double(s.effectiveStartTs))
            let end = Date(timeIntervalSince1970: Double(s.endTs))
            // A ticket can locate a stay, not a biological phase. Pre-travel recording zones remain
            // unknown. In-flight records retain nil rather than inventing an acquisition zone.
            var zone: String?
            if let timeline, let first = timeline.itinerary.flights.first, start > first.arrival.instant,
               !timeline.itinerary.flights.contains(where: { start < $0.arrival.instant && $0.departure.instant < end }) {
                zone = AdaptiveSchedule.place(at: end, in: timeline).zone.identifier
            }
            return TravelSleep(start: start, end: end, zoneIdentifier: zone)
        }
        let notOverridden = records.filter { record in
            !manual.contains { m in
                let overlap = min(m.end, record.end).timeIntervalSince(max(m.start, record.start))
                return overlap > 0 && overlap >= min(m.end.timeIntervalSince(m.start), record.end.timeIntervalSince(record.start)) * 0.5
            }
        }
        var ids = Set<String>()
        return Array((manual + notOverridden).filter { ids.insert($0.id).inserted }
            .sorted { $0.end < $1.end }.suffix(100))
    }

    private func commit(_ value: TravelDocument, now: Date) async throws {
        var candidate = value
        try candidate.recalculate(now: now)
        try await store.save(candidate)
        document = candidate
        loaded = true
        try await deliver(candidate, now: now)
        error = nil
    }

    private func deliver(_ candidate: TravelDocument, now: Date) async throws {
        var failure: Error?
        reminderPermission = await client.isAuthorized()
        do {
            reminderCount = try await JetLagNotifications.reconcile(plan: candidate.plan,
                enabled: candidate.settings.notifications, now: now, client: client)
        } catch {
            reminderCount = await client.pending().filter { $0.id.hasPrefix(TravelDelivery.prefix) }.count
            failure = error
        }
        if let plan = candidate.plan {
            do {
                let timeline = try candidate.timeline()
                if let last = timeline.itinerary.flights.last {
                    try publish(TravelWidgetSnapshot(plan: plan, destination: last.arrival.place.name,
                                                    destinationZone: last.arrival.place.zone.identifier,
                                                    timeline: timeline))
                }
            } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = work
        queued += 1; busy = true
        work = Task { @MainActor [self] in
            await previous?.value
            await operation()
            queued -= 1; busy = queued > 0
        }
    }
    private func fail(_ failure: Error) {
        error = "Travel update failed; the last saved plan is kept. " + String(describing: failure)
        refreshKey = nil
    }
}

enum JetLagUIFailure: Error { case unreadableSavedPlan, widgetContainerUnavailable }

enum JetLagClock {
    static func label(_ date: Date, zone: String) -> String {
        let f = DateFormatter(); f.locale = .autoupdatingCurrent
        f.timeZone = TimeZone(identifier: zone); f.dateFormat = "EEE d MMM yyyy HH:mm zzz"
        return f.string(from: date) + " [" + zone + "]"
    }
    static func range(_ advice: TravelAdvice) -> String {
        label(advice.start, zone: advice.zoneIdentifier) + " – " + label(advice.end, zone: advice.zoneIdentifier)
    }
}
#endif
