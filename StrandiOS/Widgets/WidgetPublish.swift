#if os(iOS)
import Foundation
import WidgetKit
import WhoopStore

extension WidgetSnapshot {
    // Nil is an unknown configuration: keep fresh timelines until WidgetKit answers successfully.
    @MainActor static var installedGlanceWidgetKinds: Set<String>?
    static let glanceWidgetKinds: Set<String> = ["NOOPWidget", "HeartRateWidget", "StressWidget"]

    /// The ACTIVE device's charge for the widget (#2075).
    ///
    /// `LiveState.batteryPct` is the WHOOP's, and `LiveState` is one object every live source writes
    /// into, so publishing it unconditionally put the strap's charge on the widget while a ring was the
    /// active device. Same rule as the Live Console, through the same seam.
    ///
    /// `@MainActor` like both publishers that call it: `AppModel.deviceRegistry` and `LiveState` are
    /// main-actor isolated, so a nonisolated helper cannot read them.
    @MainActor
    static func activeBatteryPct(from model: AppModel) -> Int? {
        LiveConsoleReadout.batteryPercent(
            activeIsWhoop: LiveConsoleReadout.activeIsWhoop(
                devices: model.deviceRegistry?.devices ?? [],
                activeId: model.deviceRegistry?.activeDeviceId,
            ),
            whoopPct: model.live.batteryPct,
            ringPct: model.live.ouraBatteryPct,
        )
    }

    /// Only Recovery follows the last scored night. Effort belongs to the current day,
    /// and each vital can have a different latest reading, just as on Today.
    @MainActor
    static func dailyFields(days: [DailyMetric], logical: String, local: String)
        -> (key: String, recovery: Double?, strain: Double?, hrv: Double?, restingHr: Int?) {
        let current = Repository.resolveToday(days: days, logicalKey: logical, localKey: local)
        let key = current?.day ?? logical
        let anchor = Repository.widgetAnchor(days: days, logicalKey: logical, localKey: local)
        let hrv = current?.avgHrv ?? Repository.lastHrvDay(days: days, todayKey: key)?.avgHrv
        let rhr = current?.restingHr ?? Repository.lastRestingHrDay(days: days, todayKey: key)?.restingHr
        return (key, anchor?.recovery, current?.strain, hrv, rhr)
    }

    static func roundedReading(_ value: Double?) -> Int? {
        value.flatMap { Int(exactly: $0.rounded()) }
    }

    @MainActor
    static func publish(from model: AppModel) async {
        await refreshWidgetPresence()
        // Allow extra calendar days for the pre-04:00 key and DST. No need to read years
        // of Rest history for Today's two-day carry window.
        let series = await model.repo.exploreSeries(key: "sleep_performance", source: "my-whoop",
                                                    days: TodayView.carryFreshnessDays + 2)
        let stress = await StressDayCurve.today(repo: model.repo)
        let now = Date()
        let fields = dailyFields(days: model.repo.days, logical: Repository.logicalDayKey(now),
                                 local: Repository.localDayKey(now))
        let restScore = TodayView.restScoreForDay(series, day: fields.key, isToday: true)
        // #313: honour the user's Effort scale at publish time. The widget extension cannot read the
        // app's plain `@AppStorage(UnitPrefs.effortScaleKey)` (it is not in the App Group), so we
        // pre-format the display string here and keep the 0–100 int for the ring fill (the fill
        // fraction is scale-independent: 38/100 == 8.0/21).
        let effortScale = UnitPrefs.resolveEffortScale(
            UserDefaults.standard.string(forKey: UnitPrefs.effortScaleKey) ?? ""
        )
        let strain: Double? = fields.strain.flatMap { roundedReading($0) == nil ? nil : $0 }
        let effortDisplay: String? = strain.map { stored in
            if effortScale == .whoop {
                return String(format: "%.1f", UnitFormatter.effortValue(stored, scale: .whoop))
            }
            return String(format: "%.0f", stored.rounded())
        }
        // #2040: today's stress curve. Self-gating on a cheap heart-rate fingerprint, so a publish that
        // changed nothing costs one indexed COUNT and no rows. Only the FULL path scores it; the live
        // fast path below reuses the previous snapshot and so carries the curve forward untouched.
        // The widget's own point type is built HERE, at the one place that needs it: `StressPoint`
        // lives in the iOS/widget shared sources, and the producer is now also read by the Today card,
        // which is compiled for macOS too.
        let stressPoints: [StressPoint]? = stress.map { scored in
            scored.result.timeline.map {
                // `startTs` is the wall-clock bucket start with the local shift already undone, so it
                // is a true instant and formats correctly against the device's zone.
                StressPoint(ts: Int64($0.startTs), level: $0.level, moving: $0.maskedForActivity)
            }
        }
        // Loaded ONCE for the carry-forward below. Reaching for `load()` in each of the two arguments
        // would decode the App Group blob twice on any publish that could not score, and this file
        // already went to the trouble of removing one such decode from the live path.
        let storedStress: WidgetSnapshot? = stress == nil ? load() : nil
        let snap = WidgetSnapshot(
            recovery: roundedReading(fields.recovery),
            bpm: model.bpm ?? model.live.heartRate,
            batteryPct: activeBatteryPct(from: model),
            bonded: model.live.bonded,
            updated: Date(),
            // Stored 0–100 axis for ring fill; display string carries the #313 scale.
            effort: roundedReading(strain),
            rest: roundedReading(restScore),
            hrv: roundedReading(fields.hrv),
            restingHr: fields.restingHr,
            effortDisplay: effortDisplay,
            effortWhoop: effortScale == .whoop,
            // nil when the curve could not be scored at all, which must not blank a widget that already
            // has one: carry the stored values forward instead of publishing an absence.
            stressSeries: stressPoints ?? storedStress?.stressSeries,
            stressDay: stress?.day ?? storedStress?.stressDay
        )
        saveAndReloadIfChanged(snap)
    }

    /// Publish fields that come directly from the live BLE state without re-reading the Rest metric
    /// series. HR is admitted once a minute and battery arrives about every eight minutes; routing those
    /// hooks through the full `publish` path used to query Rest history every time even
    /// though none of the score fields could have changed. Reusing the last full snapshot keeps every score
    /// byte-identical and changes only the three live fields. A cold start with no snapshot falls back to a
    /// full build so this fast path can never publish an incomplete first glance. The first live update
    /// after a local-day rollover also takes the full path so the score anchor advances with Today.
    @MainActor
    static func publishLive(from model: AppModel) async {
        let now = Date()
        guard var snap = load(), !liveUpdateRequiresFullBuild(previous: snap, now: now) else {
            await publish(from: model)
            return
        }
        // The loaded value IS the current on-disk state (this runs on the main actor, so nothing else
        // rewrote it between here and the save); hand it to the dedup so the live path reads the App Group
        // ONCE per tick instead of loading it again inside saveAndReloadIfChanged.
        let previous = snap
        snap.bpm = model.bpm ?? model.live.heartRate
        snap.batteryPct = Self.activeBatteryPct(from: model)
        snap.bonded = model.live.bonded
        snap.updated = now
        saveAndReloadIfChanged(snap, previous: previous)
    }

    /// Persist and ask WidgetKit for a new timeline only when a rendered field changed. The snapshot's
    /// timestamp is metadata only (no widget family displays it), so an otherwise-identical publish is a
    /// true no-op rather than an App-Group write plus an extension reload.
    /// `previous` lets the live fast path pass the snapshot it already loaded (it runs on the main actor,
    /// so that value is still current); the full publish path omits it and this loads once for the dedup.
    @MainActor
    static func saveAndReloadIfChanged(_ snap: WidgetSnapshot, previous: WidgetSnapshot? = nil,
        persist: ((WidgetSnapshot, [HrPoint]) -> Void)? = nil,
        reload: (String) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0) }) {
        let previous = previous ?? load()
        let save = persist ?? { value, series in value.save(previousSeries: series) }
        if renderedContentChanged(from: previous, to: snap) {
            save(snap, previous?.hrSeries ?? [])
            let kinds = installedGlanceWidgetKinds ?? glanceWidgetKinds
            for kind in kinds.sorted() { reload(kind) }
            if kinds.isEmpty { WidgetTelemetry.noteNoWidget() }
            else { WidgetTelemetry.noteReloaded() }
        } else if WidgetSnapshot.traceNeedsPoint(previous: previous, bpm: snap.bpm, now: snap.updated) {
            // A steady heart changes nothing the header renders, so the branch above declines — but the
            // TRACE still wants this minute's point, or it stops advancing at rest and prunes to empty
            // (#1957). Persist without a reload: the point is for the next timeline WidgetKit builds,
            // and spending a reload a minute is exactly what the dedup above exists to avoid.
            save(snap, previous?.hrSeries ?? [])
            WidgetTelemetry.noteDeclined()
        } else if liveUpdateRequiresFullBuild(previous: previous, now: snap.updated) {
            // The rollover's visible values can legitimately match yesterday's. Persist the fresh day
            // stamp once without spending a redundant WidgetKit reload, so later live ticks stay fast.
            save(snap, previous?.hrSeries ?? [])
            WidgetTelemetry.noteDeclined()
        } else {
            // Nothing at all to do. Counted rather than left as a silent fall-through: an outcome that
            // records nothing is exactly how the Android counters came to report publishes that never
            // went anywhere as if they had.
            WidgetTelemetry.noteDeclined()
        }
    }

    /// Ask WidgetKit whether any widget is actually installed, and remember the answer.
    ///
    /// Only on the full publish path: it is already `async`, and the once-a-minute live path has no
    /// `await` to spend on an XPC round trip it does not need. The answer changes when a user adds or
    /// removes a widget, which is exactly when the app is being foregrounded anyway, so a value from
    /// the last full publish is fresh enough for a diagnostic.
    ///
    /// A failure leaves the previous answer in place rather than guessing, and "never asked" counts as
    /// installed — over-reporting reloads is the safe direction for a figure meant to show a cost.
    @MainActor
    private static func refreshWidgetPresence() async {
        let installed: Set<String>? = await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let widgets): continuation.resume(returning: Set(widgets.map(\.kind)).intersection(glanceWidgetKinds))
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
        if let installed {
            installedGlanceWidgetKinds = installed
            WidgetTelemetry.noteWidgetsInstalled(!installed.isEmpty)
        }
    }

    /// #114/#169: HR is the ONE high-frequency widget-publish trigger — `model.bpm` moves every few
    /// seconds during activity, unlike battery (~8 min) or connection flips (rare). Left ungated, the
    /// `model.$bpm` hook rewrote the shared snapshot + called `reloadAllTimelines()` on every tick (and,
    /// before the live-only fast path, also re-read the full Rest series). This caps HR-DRIVEN publishes
    /// to one per `interval`, mirroring Android's `PushGate` 60 s `HR_REFRESH_MS` cadence. Only the bpm
    /// hook consults it; the low-frequency score/battery/connection/scenePhase publish sites stay ungated,
    /// exactly as before. `@MainActor` (the hook already runs there), so the timestamp needs no locking.
    @MainActor
    enum HRPublishThrottle {
        static let interval: TimeInterval = 60
        private static var lastPublishedAt: Date = .distantPast
        /// True (and stamps `now`) when at least `interval` has elapsed since the last HR-driven publish;
        /// false to skip this HR change. The first call always admits (`.distantPast`).
        static func admit(now: Date = Date()) -> Bool {
            guard now.timeIntervalSince(lastPublishedAt) >= interval else {
                WidgetTelemetry.noteGated(now: now)
                return false
            }
            lastPublishedAt = now
            WidgetTelemetry.noteAdmitted(now: now)
            return true
        }
    }
}
#endif
