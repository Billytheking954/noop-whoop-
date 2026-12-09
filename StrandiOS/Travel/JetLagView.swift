#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import StrandDesign
import JetLagPlanner

struct JetLagView: View {
    @EnvironmentObject private var travel: JetLagController
    @State private var flightEditor = false
    @State private var editingIndex: Int?
    @State private var preferences = false
    @State private var sleepEditor = false
    @State private var restEditor = false
    @State private var exporting = false
    @State private var importing = false
    @State private var exportFile = JetLagExport(data: Data())
    @State private var localError: String?

    var body: some View {
        ScreenScaffold(title: "Jet Lag", subtitle: "Experimental travel guidance") {
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                    Text("Protect sleep. Treat timing as approximate.").font(StrandFont.headline)
                    Text("Sleep records do not measure your body-clock phase. Follow tiredness, cabin instructions and safety needs before this plan. No medication or light-therapy dose is prescribed.")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
            }
            if let error = localError ?? travel.error {
                NoopCard { Text(verbatim: error).font(StrandFont.caption).foregroundStyle(StrandPalette.textPrimary) }
            }
            if let timeline = travel.timeline, let document = travel.document {
                controls(document)
                itinerary(timeline)
                if let plan = document.plan {
                    advice(plan)
                    NoopCard {
                        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                            Text("Timing and safety").font(StrandFont.headline)
                            Text(verbatim: "\(plan.recordedNights) recent main sleep records · \(document.history.count) previous recommendations retained")
                                .font(StrandFont.caption)
                            ForEach(plan.notes, id: \.self) { Text(verbatim: $0).font(StrandFont.caption) }
                            Text("Recording zones during stays are inferred from your tickets. Review them after diversions or unrecorded travel. A logged sleep with an explicit zone takes priority for the travel plan.")
                                .font(StrandFont.caption)
                            Text("Reminders cover the next 48 hours. Open NOOP after new sleep, a flight change or at least daily to refresh them. Permission, Focus and iOS policy can silence delivery. These reminders do not set a strap or phone wake alarm.")
                                .font(StrandFont.caption)
                        }.foregroundStyle(StrandPalette.textSecondary)
                    }
                }
            } else {
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                        Text("Your journey stays on this iPhone.").font(StrandFont.headline)
                        Text("Enter dated ticket times in each airport's time zone. No internet or flight lookup is needed.").font(StrandFont.body)
                        Button("Add journey") { editingIndex = nil; flightEditor = true }
                        Button("Import travel document") { importing = true }
                    }
                }
            }
            if travel.busy { ProgressView().accessibilityLabel("Saving travel plan") }
        }
        .sheet(isPresented: $flightEditor) {
            JetLagFlightEditor(existing: editingIndex.flatMap { travel.timeline?.itinerary.flights[$0] },
                               previous: previousFlight) { flight in
                let current = travel.timeline
                var flights = current?.itinerary.flights ?? []
                if let editingIndex { flights[editingIndex] = flight } else { flights.append(flight) }
                let timeline = try JourneyTimeline(itinerary: Itinerary(flights: flights), rests: current?.rests ?? [])
                travel.save(timeline: timeline, settings: travel.document?.settings ?? TravelSettings(homeZone: flight.departure.place.zone.identifier))
            }
        }
        .sheet(isPresented: $preferences) {
            if let document = travel.document, let timeline = travel.timeline {
                JetLagPreferences(settings: document.settings) { travel.save(timeline: timeline, settings: $0) }
            }
        }
        .sheet(isPresented: $sleepEditor) {
            JetLagSleepEditor { travel.recordSleep($0) }
        }
        .sheet(isPresented: $restEditor) {
            if let timeline = travel.timeline {
                JetLagRestEditor(timeline: timeline) { rest in
                    let changed = try JourneyTimeline(itinerary: timeline.itinerary, rests: timeline.rests + [rest])
                    travel.save(timeline: changed, settings: travel.document!.settings)
                }
            }
        }
        .fileExporter(isPresented: $exporting, document: exportFile, contentType: .json,
                      defaultFilename: "NOOP-JetLag") { result in
            if case .failure(let error) = result { localError = String(describing: error) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scope = url.startAccessingSecurityScopedResource()
                defer { if scope { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 4_000_000 else { throw TravelDocumentStore.Failure.tooLarge }
                let data = try Data(contentsOf: url)
                _ = try TravelDocumentStore.decode(data)
                travel.importDocument(data)
            } catch { localError = "Import failed; your saved plan was kept. " + String(describing: error) }
        }
    }

    private var previousFlight: Flight? {
        guard let flights = travel.timeline?.itinerary.flights else { return nil }
        if let editingIndex { return editingIndex > 0 ? flights[editingIndex - 1] : nil }
        return flights.last
    }

    private func controls(_ document: TravelDocument) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Button("Travel preferences") { preferences = true }
                Button("Refresh travel plan") { travel.forceRefresh() }
                Button("Log or correct travel sleep") { sleepEditor = true }
                Button(document.settings.notifications ? "Turn travel reminders off" : "Enable travel reminders") {
                    travel.setNotifications(!document.settings.notifications)
                }
                Text(verbatim: "\(travel.reminderCount) upcoming local reminders · " +
                     (travel.reminderPermission ? "permission available" : "notification permission unavailable"))
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                Button("Export travel backup") {
                    do {
                        exportFile = JetLagExport(data: try TravelDocumentStore.encode(document)); exporting = true
                    } catch { localError = String(describing: error) }
                }
                Button("Import travel document") { importing = true }
                Text("Travel exports contain tickets, sleep inputs and advice. Keep a separate health-data backup; travel documents do not replace it.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func itinerary(_ timeline: JourneyTimeline) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("Flights and stays").font(StrandFont.headline)
                ForEach(Array(timeline.itinerary.flights.enumerated()), id: \.offset) { i, flight in
                    VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                        Text(verbatim: flight.departure.place.name + " → " + flight.arrival.place.name).font(StrandFont.body)
                        Text(verbatim: JetLagClock.label(flight.departure.instant, zone: flight.departure.place.zone.identifier)).font(StrandFont.caption)
                        Text(verbatim: JetLagClock.label(flight.arrival.instant, zone: flight.arrival.place.zone.identifier)).font(StrandFont.caption)
                        HStack(spacing: NoopMetrics.space3) {
                            Button("Edit ticket") { editingIndex = i; flightEditor = true }
                            if timeline.itinerary.flights.count > 1 && i == timeline.itinerary.flights.count - 1 {
                                Button("Remove last leg", role: .destructive) { removeLastLeg(timeline) }
                            }
                        }.font(StrandFont.caption)
                    }
                }
                Button("Add onward flight") { editingIndex = nil; flightEditor = true }
                Button("Add optional flight or connection rest") { restEditor = true }
                ForEach(Array(timeline.rests.enumerated()), id: \.offset) { i, rest in
                    Text(verbatim: JetLagClock.label(rest.window.starts.instant, zone: rest.window.starts.place.zone.identifier)).font(StrandFont.caption)
                    Button("Remove optional rest", role: .destructive) {
                        do {
                            var rests = timeline.rests; rests.remove(at: i)
                            travel.save(timeline: try JourneyTimeline(itinerary: timeline.itinerary, rests: rests), settings: travel.document!.settings)
                        } catch { localError = String(describing: error) }
                    }.font(StrandFont.caption)
                }
            }
        }
    }

    private func removeLastLeg(_ timeline: JourneyTimeline) {
        do {
            let changed = try JourneyTimeline(itinerary: Itinerary(flights: Array(timeline.itinerary.flights.dropLast())), rests: timeline.rests)
            travel.save(timeline: changed, settings: travel.document!.settings)
        } catch { localError = "Remove rest windows belonging to this leg before removing its ticket." }
    }

    private func advice(_ plan: TravelPlan) -> some View {
        // Minute updates belong only to this visible view; background delivery uses saved boundaries.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    Text("Now and next").font(StrandFont.headline)
                    if now >= plan.validUntil {
                        Text("This plan needs an update. Reopen NOOP to refresh recorded sleep and advice.").font(StrandFont.body)
                    } else {
                        let current = plan.active(at: now)
                        if current.isEmpty { Text("No timed action now. Rest if you need it.").font(StrandFont.body) }
                        ForEach(current) { adviceRow($0) }
                        if let next = plan.next(at: now) {
                            Text("Next").strandOverline()
                            adviceRow(next)
                        }
                    }
                }
            }
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    Text("Upcoming guidance").font(StrandFont.headline)
                    ForEach(Array(plan.advice.filter { $0.end > now }.prefix(60))) { adviceRow($0) }
                }
            }
        }
    }

    private func adviceRow(_ item: TravelAdvice) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            Text(verbatim: item.title).font(StrandFont.headline)
            Text(verbatim: JetLagClock.range(item)).font(StrandFont.caption).monospacedDigit()
            Text(verbatim: item.detail).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            if let feedback = travel.document?.feedback.last(where: { $0.adviceID == item.id }) {
                Text(verbatim: feedback.outcome == .completed ? "Recorded as completed" : "Recorded as skipped")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            } else {
                HStack(spacing: NoopMetrics.space3) {
                    Button("Done") { travel.feedback(item, outcome: .completed) }
                    Button("Skipped") { travel.feedback(item, outcome: .skipped) }
                }.font(StrandFont.caption)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct JetLagExport: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct JetLagPreferences: View {
    @Environment(\.dismiss) private var dismiss
    @State var settings: TravelSettings
    let save: (TravelSettings) -> Void
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Habitual sleep") {
                    JetLagZonePicker(label: "Home time zone", selection: $settings.homeZone)
                    Stepper("Preferred wake hour: \(settings.wakeMinutes / 60)", value: Binding(
                        get: { settings.wakeMinutes / 60 }, set: { settings.wakeMinutes = $0 * 60 + settings.wakeMinutes % 60 }), in: 0...23)
                    Picker("Preferred wake minute", selection: Binding(get: { settings.wakeMinutes % 60 },
                        set: { settings.wakeMinutes = settings.wakeMinutes / 60 * 60 + $0 })) {
                        ForEach(0..<60, id: \.self) { Text(verbatim: String(format: "%02d", $0)).tag($0) }
                    }
                    Stepper("Sleep opportunity: \(settings.sleepHours, specifier: "%.1f") hours", value: $settings.sleepHours,
                            in: settings.ageGroup.minimumSleepHours...12, step: 0.5)
                }
                Section("Age and safety") {
                    Picker("Age group", selection: $settings.ageGroup) {
                        Text("Unconfirmed").tag(TravelAgeGroup.unknown)
                        Text("Under 13").tag(TravelAgeGroup.child)
                        Text("13–17").tag(TravelAgeGroup.teen)
                        Text("18–64").tag(TravelAgeGroup.adult)
                        Text("65 or older").tag(TravelAgeGroup.olderAdult)
                    }.onChange(of: settings.ageGroup) { _, age in
                        settings.sleepHours = max(settings.sleepHours, age.minimumSleepHours)
                        if age != .adult { settings.usesCaffeine = false }
                    }
                    if settings.ageGroup.supportsTimedLight {
                        Toggle("Enable approximate light timing", isOn: Binding(get: { !settings.cautiousMode }, set: { settings.cautiousMode = !$0 }))
                    }
                    Text("Leave light timing off with an uncertain sleep pattern, eye disease, bipolar disorder, photosensitive medication or clinician concerns. Only ordinary, comfortable daylight is suggested; no treatment lamp is prescribed.")
                    if settings.ageGroup == .adult { Toggle("I already use caffeine and it is suitable for me", isOn: $settings.usesCaffeine) }
                    Text("The plan protects age-related minimum sleep opportunity and never recommends caffeine to minors or an unconfirmed age. It does not certify fitness to drive or treat a sleep disorder.")
                }
                if let error { Text(verbatim: error) }
            }
            .navigationTitle("Travel preferences")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    do { try settings.validate(); save(settings); dismiss() }
                    catch { self.error = String(describing: error) }
                } }
            }
        }.tint(StrandPalette.accent)
    }
}

struct JetLagZonePicker: View {
    let label: String
    @Binding var selection: String
    @State private var query = ""
    var body: some View {
        NavigationLink {
            List {
                ForEach(TimeZone.knownTimeZoneIdentifiers.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }, id: \.self) { zone in
                    Button { selection = zone } label: {
                        HStack {
                            Text(verbatim: zone.replacingOccurrences(of: "_", with: " "))
                            if selection == zone { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                        }
                    }
                }
            }.searchable(text: $query).navigationTitle(Text(verbatim: label))
        } label: {
            VStack(alignment: .leading) {
                Text(verbatim: label)
                Text(verbatim: selection).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }
}

private struct JetLagFlightEditor: View {
    @Environment(\.dismiss) private var dismiss
    private let existing: Flight?
    private let originIdentity: Place?
    private let save: (Flight) throws -> Void
    @State private var from: String
    @State private var to: String
    @State private var departure: String
    @State private var arrival: String
    @State private var occurrence = "ask"
    @State private var error: String?
    init(existing: Flight?, previous: Flight?, save: @escaping (Flight) throws -> Void) {
        self.existing = existing; self.save = save
        originIdentity = existing?.departure.place ?? previous?.arrival.place
        let from = existing?.departure.place.zone.identifier ?? previous?.arrival.place.zone.identifier ?? "Europe/London"
        let to = existing?.arrival.place.zone.identifier ?? "Australia/Sydney"
        let start = existing?.departure.instant ?? max(Date().addingTimeInterval(86400), previous?.arrival.instant.addingTimeInterval(86400) ?? .distantPast)
        _from = State(initialValue: from); _to = State(initialValue: to)
        _departure = State(initialValue: JetLagEntry.text(start, zone: from))
        _arrival = State(initialValue: JetLagEntry.text(existing?.arrival.instant ?? start.addingTimeInterval(14 * 3600), zone: to))
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Dated ticket times") {
                    JetLagZonePicker(label: "Departure time zone", selection: $from)
                    TextField("Departure: YYYY-MM-DD HH:mm", text: $departure).textInputAutocapitalization(.never)
                    JetLagZonePicker(label: "Arrival time zone", selection: $to)
                    TextField("Arrival: YYYY-MM-DD HH:mm", text: $arrival).textInputAutocapitalization(.never)
                    JetLagOccurrencePicker(value: $occurrence)
                    Text("Enter the dates printed on the ticket, including a different arrival date. Times are resolved in each named zone. Skipped DST times are rejected; repeated hours need an explicit choice. Check all times against your airline.")
                    if let error { Text(verbatim: error) }
                }
            }.navigationTitle("Flight ticket")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    do {
                        let origin = try JetLagEntry.place(from, preserving: originIdentity)
                        let dest = try JetLagEntry.place(to, preserving: existing?.arrival.place)
                        let flight = try Flight(departure: JetLagEntry.endpoint(departure, place: origin, occurrence: occurrence),
                                                arrival: JetLagEntry.endpoint(arrival, place: dest, occurrence: occurrence))
                        try save(flight); dismiss()
                    } catch { self.error = JetLagEntry.message(error) }
                } }
            }
        }.tint(StrandPalette.accent)
    }
}

private struct JetLagSleepEditor: View {
    @Environment(\.dismiss) private var dismiss
    let save: (TravelSleep) -> Void
    @State private var zone = TimeZone.current.identifier
    @State private var start = ""
    @State private var end = ""
    @State private var occurrence = "ask"
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                JetLagZonePicker(label: "Sleep recording time zone", selection: $zone)
                TextField("Sleep start: YYYY-MM-DD HH:mm", text: $start)
                TextField("Wake: YYYY-MM-DD HH:mm", text: $end)
                JetLagOccurrencePicker(value: $occurrence)
                Text("This record updates travel guidance only. It does not rewrite your recorded health history.")
                if let error { Text(verbatim: error) }
            }.navigationTitle("Travel sleep")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    do {
                        let p = try JetLagEntry.place(zone)
                        let sleep = try TravelSleep(start: JetLagEntry.endpoint(start, place: p, occurrence: occurrence).instant,
                                                    end: JetLagEntry.endpoint(end, place: p, occurrence: occurrence).instant,
                                                    zoneIdentifier: zone, manual: true)
                        try sleep.validate()
                        guard sleep.end <= Date() else { throw TravelFailure.invalidSleep }
                        save(sleep); dismiss()
                    } catch { self.error = JetLagEntry.message(error) }
                } }
            }
        }.tint(StrandPalette.accent)
    }
}

private struct JetLagRestEditor: View {
    @Environment(\.dismiss) private var dismiss
    let timeline: JourneyTimeline
    let save: (PlannedRest) throws -> Void
    @State private var flight = true
    @State private var index = 0
    @State private var start = ""
    @State private var end = ""
    @State private var occurrence = "ask"
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Toggle("Rest on a flight", isOn: $flight).onChange(of: flight) { _, _ in index = 0 }
                let count = flight ? timeline.itinerary.flights.count : timeline.itinerary.connections.count
                Picker("Flight or connection number", selection: $index) {
                    ForEach(0..<count, id: \.self) { Text(verbatim: String($0 + 1)).tag($0) }
                }
                Text("Enter the rest using the destination zone of the selected flight, or the connection's own zone.")
                TextField("Rest start: YYYY-MM-DD HH:mm", text: $start)
                TextField("Rest end: YYYY-MM-DD HH:mm", text: $end)
                JetLagOccurrencePicker(value: $occurrence)
                if let error { Text(verbatim: error) }
            }.navigationTitle("Optional rest")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    do {
                        let p: Place
                        if flight { p = timeline.itinerary.flights[index].arrival.place }
                        else {
                            guard timeline.itinerary.connections.indices.contains(index) else { throw PlannerError.invalidRestDuration }
                            p = timeline.itinerary.connections[index].arrival.place
                        }
                        let rest = try PlannedRest(window: RestWindow(starts: JetLagEntry.endpoint(start, place: p, occurrence: occurrence),
                                                                      ends: JetLagEntry.endpoint(end, place: p, occurrence: occurrence)),
                                                   placement: flight ? .onFlight(index: index) : .connection(index: index))
                        try save(rest); dismiss()
                    } catch { self.error = JetLagEntry.message(error) }
                } }
            }
        }.tint(StrandPalette.accent)
    }
}

private struct JetLagOccurrencePicker: View {
    @Binding var value: String
    var body: some View {
        Picker("If a clock hour repeats", selection: $value) {
            Text("Require a choice").tag("ask")
            Text("Earlier occurrence").tag("earlier")
            Text("Later occurrence").tag("later")
        }
    }
}

enum JetLagEntry {
    static func place(_ zone: String, preserving original: Place? = nil) throws -> Place {
        if let original, original.zone.identifier == zone { return original }
        return try Place(id: zone, name: String(zone.split(separator: "/").last ?? Substring(zone)).replacingOccurrences(of: "_", with: " "), zoneIdentifier: zone)
    }
    static func text(_ date: Date, zone: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: zone)
        f.dateFormat = "yyyy-MM-dd HH:mm"; return f.string(from: date)
    }
    static func endpoint(_ text: String, place: Place, occurrence: String) throws -> DatedLocalTime {
        guard text.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$"#, options: .regularExpression) != nil else { throw PlannerError.invalidLocalDate }
        let parts = text.split(whereSeparator: { "- :".contains($0) }).compactMap { Int($0) }
        guard parts.count == 5 else { throw PlannerError.invalidLocalDate }
        let choice: RepeatedTimeChoice? = occurrence == "earlier" ? .earlier : (occurrence == "later" ? .later : nil)
        let clock = LocalClock(year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4])
        return DatedLocalTime(instant: try clock.instant(at: place, repeatedTime: choice), place: place)
    }
    static func message(_ error: Error) -> String {
        if error as? PlannerError == .ambiguousLocalTime { return "This local hour repeats. Choose the earlier or later occurrence shown on the ticket." }
        if error as? PlannerError == .nonexistentLocalTime { return "This local time does not exist because the clocks change. Check the date and ticket time." }
        return "Check dated times and connected leg order. Arrival must follow departure. Existing rest windows must still fit; remove or edit them first. " + String(describing: error)
    }
}
#endif
