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
    @State private var selectedGuidanceDay: DateComponents?
    @State private var calendarPresented = false
    @State private var showingSettings = false
    @State private var showingSafety = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScreenScaffold(title: LocalizedStringKey(travelText("Jet Lag", table: "JetLag")), subtitle: LocalizedStringKey(travelText("Experimental travel guidance", table: "JetLag"))) {
            if let error = localError ?? travel.error {
                NoopCard { Text(verbatim: error).font(StrandFont.caption).foregroundStyle(StrandPalette.textPrimary) }
            }
            if let timeline = travel.timeline, let document = travel.document {
                if document.settings.ageGroup == .unknown || document.settings.ageGroup == .child {
                    Text(travelText("Automatic sleep guidance requires a confirmed age of 13 or older. Children need an individual plan with a parent and clinician.", table: "JetLag"))
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    Button { preferences = true } label: {
                        Label(travelText("Age group", table: "JetLag"), systemImage: "person.crop.circle")
                            .frame(minHeight: 44)
                    }
                }
                if let plan = document.plan {
                    advice(plan, timeline: timeline, document: document)
                }
            } else {
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                        Text(travelText("Your journey stays on this iPhone.", table: "JetLag")).font(StrandFont.headline)
                        Text(travelText("Enter dated ticket times in each airport's time zone. No internet or flight lookup is needed.", table: "JetLag")).font(StrandFont.body)
                        Button(travelText("Add journey", table: "JetLag")) { editingIndex = nil; flightEditor = true }
                        Button(travelText("Import travel document", table: "JetLag")) { importing = true }
                    }
                }
            }
            if travel.busy { ProgressView().accessibilityLabel(travelText("Saving travel plan", table: "JetLag")) }
        }
        .toolbar {
            if travel.timeline != nil, travel.document != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sleepEditor = true } label: {
                            Label(travelText("Log or correct travel sleep", table: "JetLag"), systemImage: "bed.double")
                        }
                        Button { showingSettings = true } label: {
                            Label(travelText("Journey & settings", table: "JetLag"), systemImage: "slider.horizontal.3")
                        }
                        Button { showingSafety = true } label: {
                            Label(travelText("Guidance & safety", table: "JetLag"), systemImage: "info.circle")
                        }
                    } label: {
                        Label(travelText("Journey & settings", table: "JetLag"), systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showingSettings) {
            ScreenScaffold(title: LocalizedStringKey(travelText("Journey & settings", table: "JetLag"))) {
                if let timeline = travel.timeline, let document = travel.document {
                    if let error = localError ?? travel.error {
                        Text(verbatim: error).font(StrandFont.caption)
                    }
                    itinerary(timeline)
                    controls(document)
                }
            }
        }
        .navigationDestination(isPresented: $showingSafety) {
            ScreenScaffold(title: LocalizedStringKey(travelText("Guidance & safety", table: "JetLag"))) {
                if let document = travel.document { safety(document) }
            }
        }
        .sheet(isPresented: $flightEditor) {
            JetLagFlightEditor(existing: editingIndex.flatMap { travel.timeline?.itinerary.flights[$0] },
                               previous: previousFlight) { flight in
                let current = travel.timeline
                var flights = current?.itinerary.flights ?? []
                if let editingIndex { flights[editingIndex] = flight } else { flights.append(flight) }
                let timeline = try JourneyTimeline(itinerary: Itinerary(flights: flights), rests: current?.rests ?? [])
                travel.save(timeline: timeline, settings: travel.document?.settings ?? TravelSettings(homeZone: flight.departure.place.zone.identifier, wakeMinutes: 390, sleepHours: 9))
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
                _ = try TravelDocumentStore.decodeImport(data)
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
                Button(travelText("Travel preferences", table: "JetLag")) { preferences = true }
                Button(travelText("Refresh travel plan", table: "JetLag")) { travel.forceRefresh() }
                Button(travelText("Log or correct travel sleep", table: "JetLag")) { sleepEditor = true }
                ForEach(document.sleeps.filter(\.manual), id: \.id) { sleep in
                    Text(verbatim: JetLagClock.label(sleep.end, zone: sleep.zoneIdentifier ?? document.settings.homeZone))
                        .font(StrandFont.caption)
                    Button(travelText("Remove travel sleep entry", table: "JetLag"), role: .destructive) {
                        travel.removeTravelSleep(id: sleep.id)
                    }.font(StrandFont.caption)
                }
                Button(document.settings.notifications ? travelText("Turn travel reminders off", table: "JetLag") : travelText("Enable travel reminders", table: "JetLag")) {
                    travel.setNotifications(!document.settings.notifications)
                }
                Text(verbatim: String(format: travelText("%lld upcoming local reminders · %@", table: "JetLag"), Int64(travel.reminderCount),
                     travel.reminderPermission ? travelText("permission available", table: "JetLag") : travelText("notification permission unavailable", table: "JetLag")))
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                Button(travelText("Export travel backup", table: "JetLag")) {
                    do {
                        exportFile = JetLagExport(data: try TravelDocumentStore.encode(document)); exporting = true
                    } catch { localError = String(describing: error) }
                }
                Button(travelText("Import travel document", table: "JetLag")) { importing = true }
                Text(travelText("Travel exports contain tickets, sleep inputs and advice. Keep a separate health-data backup; travel documents do not replace it.", table: "JetLag"))
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func itinerary(_ timeline: JourneyTimeline) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text(travelText("Flights and stays", table: "JetLag")).font(StrandFont.headline)
                ForEach(Array(timeline.itinerary.flights.enumerated()), id: \.offset) { i, flight in
                    VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                        Text(verbatim: flight.departure.place.name + " → " + flight.arrival.place.name).font(StrandFont.body)
                        Text(verbatim: JetLagClock.label(flight.departure.instant, zone: flight.departure.place.zone.identifier)).font(StrandFont.caption)
                        Text(verbatim: JetLagClock.label(flight.arrival.instant, zone: flight.arrival.place.zone.identifier)).font(StrandFont.caption)
                        HStack(spacing: NoopMetrics.space3) {
                            Button(travelText("Edit ticket", table: "JetLag")) { editingIndex = i; flightEditor = true }
                            if timeline.itinerary.flights.count > 1 && i == timeline.itinerary.flights.count - 1 {
                                Button(travelText("Remove last leg", table: "JetLag"), role: .destructive) { removeLastLeg(timeline) }
                            }
                        }.font(StrandFont.caption)
                    }
                }
                Button(travelText("Add onward flight", table: "JetLag")) { editingIndex = nil; flightEditor = true }
                Button(travelText("Add optional flight or connection rest", table: "JetLag")) { restEditor = true }
                ForEach(Array(timeline.rests.enumerated()), id: \.offset) { i, rest in
                    Text(verbatim: JetLagClock.label(rest.window.starts.instant, zone: rest.window.starts.place.zone.identifier)).font(StrandFont.caption)
                    Button(travelText("Remove optional rest", table: "JetLag"), role: .destructive) {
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

    private func safety(_ document: TravelDocument) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text(travelText("Sleep-based estimates, not measured body-clock phase. Rest when tired; never drive drowsy. Cabin instructions and safety take priority. No medication or light-therapy dose is prescribed.", table: "JetLag"))
                if let plan = document.plan {
                    Text(verbatim: String(format: travelText("%lld recent main sleep records · %lld previous recommendations retained", table: "JetLag"), Int64(plan.recordedNights), Int64(document.history.count)))
                    ForEach(plan.notes, id: \.self) { Text(verbatim: travelText($0)) }
                    ForEach(TravelAdvice.Kind.allCases.filter { !$0.isCaffeine }, id: \.self) { kind in
                        let sample = TravelAdvice(kind: kind, start: plan.generatedAt, end: plan.validUntil, zoneIdentifier: document.settings.homeZone)
                        Text(verbatim: travelText(sample.title)).font(StrandFont.headline)
                        Text(verbatim: travelText(sample.detail))
                    }
                }
                Text(travelText("Recording zones during stays are inferred from your tickets. Review them after diversions or unrecorded travel. A logged sleep with an explicit zone takes priority for the travel plan.", table: "JetLag"))
                Text(travelText("Reminders cover the next 48 hours. Open NOOP after new sleep, a flight change or at least daily to refresh them. Permission, Focus and iOS policy can silence delivery. These reminders do not set a strap or phone wake alarm.", table: "JetLag"))
            }.font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
        }
    }

    private func advice(_ plan: TravelPlan, timeline: JourneyTimeline, document: TravelDocument) -> some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            let days = TravelDayTimeline(timeline: timeline, plan: plan, history: document.history, now: now, usesCaffeine: document.settings.usesCaffeine)
            let selected = days.selectedDate(selectedGuidanceDay.flatMap { days.calendar.date(from: $0) }, now: now)
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(selected, format: Date.FormatStyle(timeZone: days.calendar.timeZone).weekday().day().month()).font(StrandFont.headline)
                        Spacer()
                        dateButtons
                    }
                    VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                        Text(selected, format: Date.FormatStyle(timeZone: days.calendar.timeZone).weekday().day().month()).font(StrandFont.headline)
                        dateButtons
                    }
                }
                Button { showingSafety = true } label: {
                    Label(travelText("Protect sleep. Treat timing as approximate.", table: "JetLag"), systemImage: "info.circle")
                        .multilineTextAlignment(.leading)
                }.font(StrandFont.caption)
                Text(travelText("Recommendations use local dates at each journey stage. Flights use destination time.", table: "JetLag"))
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: NoopMetrics.space2) {
                            ForEach(days.dates, id: \.self) { date in
                                Button { selectedGuidanceDay = days.calendar.dateComponents([.year, .month, .day], from: date) } label: {
                                    VStack(spacing: NoopMetrics.space1) {
                                        Text(date, format: Date.FormatStyle(timeZone: days.calendar.timeZone).weekday(.abbreviated))
                                        Text(date, format: Date.FormatStyle(timeZone: days.calendar.timeZone).day().month(.abbreviated))
                                    }
                                    .font(StrandFont.caption)
                                    .padding(NoopMetrics.space2)
                                    .frame(minWidth: 56, minHeight: 48)
                                    .background(date == selected ? StrandPalette.accent.opacity(0.18) : StrandPalette.surfaceRaised)
                                    .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.space2))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(date, format: Date.FormatStyle(timeZone: days.calendar.timeZone).weekday(.wide).day().month(.wide).year()))
                                .accessibilityAddTraits(date == selected ? .isSelected : [])
                                .id(date)
                            }
                        }
                    }
                    .onAppear { proxy.scrollTo(selected, anchor: .center) }
                    .onChange(of: selected) { _, date in
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                            proxy.scrollTo(date, anchor: .center)
                        }
                    }
                }
                if now >= plan.validUntil {
                    Text(travelText("This plan needs an update. Reopen NOOP to refresh recorded sleep and advice.", table: "JetLag")).font(StrandFont.caption)
                    Button(travelText("Refresh travel plan", table: "JetLag")) { travel.forceRefresh() }
                }
                let items = days.recommendations(on: selected)
                let events = ticketEvents(timeline, selected: selected, calendar: days.calendar)
                if items.isEmpty && events.isEmpty {
                    Text(travelText("No recommendations for this day.", table: "JetLag")).font(StrandFont.body)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(merged(items, events: events)) { entry in
                            if let item = entry.action {
                        adviceRow(item, now: now, plan: plan, timeline: timeline, document: document,
                                  selected: selected, calendar: days.calendar, continuing: days.continuesFromPreviousDay(item, on: selected))
                        } else {
                            Label(entry.label, systemImage: entry.icon)
                                .font(StrandFont.subhead).monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, NoopMetrics.space3)
                        }
                        Divider()
                    }
                }
            }
            .environment(\.calendar, days.calendar)
            .environment(\.timeZone, days.calendar.timeZone)
            .sheet(isPresented: $calendarPresented) {
                NavigationStack {
                    DatePicker(travelText("Guidance day", table: "JetLag"), selection: Binding(
                        get: { selected }, set: { selectedGuidanceDay = days.calendar.dateComponents([.year, .month, .day], from: $0) }),
                        in: days.dates.first!...days.dates.last!, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.timeZone, days.calendar.timeZone)
                        .padding(NoopMetrics.space3)
                        .navigationTitle(travelText("Guidance day", table: "JetLag"))
                        .toolbar { ToolbarItem(placement: .confirmationAction) {
                            Button(travelText("Done", table: "JetLag")) { calendarPresented = false }
                        } }
                }.presentationDetents([.large])
            }
        }
    }

    private struct Entry: Identifiable {
        let id: String
        let instant: Date
        let action: TravelAdvice?
        let label: String
        let icon: String
    }

    private func ticketEvents(_ timeline: JourneyTimeline, selected: Date, calendar: Calendar) -> [Entry] {
        var result: [Entry] = []
        for (index, flight) in timeline.itinerary.flights.enumerated() {
            for (point, departing) in [(flight.departure, true), (flight.arrival, false)] {
                let zone = point.place.zone.identifier
                let text = JetLagEntry.text(point.instant, zone: zone)
                guard text.prefix(10) == JetLagEntry.text(selected, zone: calendar.timeZone.identifier).prefix(10) else { continue }
                let verb = departing ? "Depart " : "Arrive "
                result.append(Entry(id: verb + String(index), instant: point.instant, action: nil,
                    label: verb + point.place.name + " · " + String(text.suffix(5)) + " · " +
                        JetLagEntry.offset(point.instant, zone: point.place.zone),
                    icon: departing ? "airplane.departure" : "airplane.arrival"))
            }
        }
        return result
    }

    private func merged(_ items: [TravelAdvice], events: [Entry]) -> [Entry] {
        let actions = items.map { Entry(id: $0.id, instant: $0.start, action: $0, label: "", icon: "") }
        return (events + actions).sorted { $0.instant < $1.instant }
    }

    private var dateButtons: some View {
        HStack(spacing: NoopMetrics.space3) {
            Button { selectedGuidanceDay = nil } label: {
                Text(travelText("Today", table: "JetLag")).frame(minWidth: 44, minHeight: 44)
            }
            Button { calendarPresented = true } label: {
                Label(travelText("Calendar", table: "JetLag"), systemImage: "calendar")
                    .frame(minHeight: 44)
            }
        }.font(StrandFont.caption)
    }

    private func adviceRow(_ item: TravelAdvice, now: Date, plan: TravelPlan, timeline: JourneyTimeline,
                           document: TravelDocument, selected: Date, calendar: Calendar, continuing: Bool) -> some View {
        let state = TravelRecommendationState.resolve(item, at: now, validUntil: plan.validUntil, feedback: document.feedback,
                                                       historical: !plan.advice.contains { $0.id == item.id })
        // A carryover belongs to last night's sleep. Lead with its endpoint on the
        // waking day, but keep live sleep and missed opportunities unambiguous.
        let wake = continuing && item.kind == .sleep && !item.flightOpportunity
            && (state == .upcoming || state == .elapsed || state == .completed)
            && endsOnDay(item, selected: selected, calendar: calendar)
        let range = TravelTimelineClock.range(item, timeline: timeline, browsingDay: selected, calendar: calendar)
        return HStack(alignment: .top, spacing: NoopMetrics.space2) {
            Image(systemName: state == .completed ? "checkmark.circle.fill" : state == .current ? "circle.inset.filled" : "circle")
                .foregroundStyle(state == .current ? StrandPalette.accent : StrandPalette.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                if wake, let zone = TimeZone(identifier: item.zoneIdentifier) {
                    Text("Wake").font(StrandFont.headline)
                    Text(verbatim: String(JetLagEntry.text(item.end, zone: item.zoneIdentifier).suffix(5)) + " · " +
                         TravelTimelineClock.zoneLabel(zone, at: item.end))
                        .font(StrandFont.subhead).monospacedDigit()
                } else {
                    Text(verbatim: travelActionTitle(item)).font(StrandFont.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: range).font(StrandFont.subhead).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                if wake && state != .upcoming {
                    Text(verbatim: travelText(state.rawValue)).strandOverline()
                } else if !wake && (state != .upcoming || continuing) {
                    Text(verbatim: travelText(state.rawValue) + (continuing ? " · " + travelText("Continues from previous day", table: "JetLag") : ""))
                        .strandOverline()
                }
                if let context = TravelWidgetSnapshot.context(for: item, in: timeline),
                   showsTravelContext(context, for: item) {
                    Text(verbatim: context)
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
                DisclosureGroup(travelText("Details", table: "JetLag")) {
                    if wake {
                        Text(verbatim: travelText(item.title) + " · " + range).font(StrandFont.caption).monospacedDigit()
                    }
                    Text(verbatim: travelText(item.detail)).font(StrandFont.subhead)
                        .fixedSize(horizontal: false, vertical: true)
                    if state == .current || state == .elapsed {
                        HStack(spacing: NoopMetrics.space3) {
                            Button { travel.feedback(item, outcome: .completed) } label: {
                                Text(travelText("Done", table: "JetLag")).frame(minWidth: 44, minHeight: 44)
                            }
                            Button { travel.feedback(item, outcome: .skipped) } label: {
                                Text(travelText("Skipped", table: "JetLag")).frame(minWidth: 44, minHeight: 44)
                            }
                        }.font(StrandFont.caption)
                    }
                }.font(StrandFont.caption)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, NoopMetrics.space3)
    }

    private func endsOnDay(_ item: TravelAdvice, selected: Date, calendar: Calendar) -> Bool {
        guard let zone = TimeZone(identifier: item.zoneIdentifier) else { return false }
        var local = calendar
        local.timeZone = zone
        let units: Set<Calendar.Component> = [.year, .month, .day]
        return local.dateComponents(units, from: item.end) == calendar.dateComponents(units, from: selected)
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
                Section(travelText("Habitual sleep", table: "JetLag")) {
                    JetLagZonePicker(label: travelText("Home time zone", table: "JetLag"), selection: $settings.homeZone)
                    Stepper(String(format: travelText("Preferred wake hour: %lld", table: "JetLag"), Int64(settings.wakeMinutes / 60)), value: Binding(
                        get: { settings.wakeMinutes / 60 }, set: { settings.wakeMinutes = $0 * 60 + settings.wakeMinutes % 60 }), in: 0...23)
                    Picker(travelText("Preferred wake minute", table: "JetLag"), selection: Binding(get: { settings.wakeMinutes % 60 },
                        set: { settings.wakeMinutes = settings.wakeMinutes / 60 * 60 + $0 })) {
                        ForEach(0..<60, id: \.self) { Text(verbatim: String(format: "%02d", $0)).tag($0) }
                    }
                    Stepper(String(format: travelText("Sleep opportunity: %.1f hours", table: "JetLag"), settings.sleepHours), value: $settings.sleepHours,
                            in: settings.ageGroup.minimumSleepHours...12, step: 0.5)
                }
                Section(travelText("Age and safety", table: "JetLag")) {
                    Picker(travelText("Age group", table: "JetLag"), selection: $settings.ageGroup) {
                        Text(travelText("Unconfirmed", table: "JetLag")).tag(TravelAgeGroup.unknown)
                        Text(travelText("Under 13", table: "JetLag")).tag(TravelAgeGroup.child)
                        Text(travelText("13–17", table: "JetLag")).tag(TravelAgeGroup.teen)
                        Text(travelText("18–64", table: "JetLag")).tag(TravelAgeGroup.adult)
                        Text(travelText("65 or older", table: "JetLag")).tag(TravelAgeGroup.olderAdult)
                    }.onChange(of: settings.ageGroup) { _, age in
                        settings.sleepHours = max(settings.sleepHours, age.minimumSleepHours)
                        if age != .adult { settings.usesCaffeine = false }
                    }
                    if settings.ageGroup.supportsTimedLight {
                        Toggle(travelText("Enable approximate light timing", table: "JetLag"), isOn: Binding(get: { !settings.cautiousMode }, set: { settings.cautiousMode = !$0 }))
                        Text(travelText("With this off, sleep changes stay within 30 minutes per day and targeted light is withheld.", table: "JetLag"))
                    }
                    Text(travelText("Leave light timing off with an uncertain sleep pattern, eye disease, bipolar disorder, photosensitive medication or clinician concerns. Only ordinary, comfortable daylight is suggested; no treatment lamp is prescribed.", table: "JetLag"))
                    Text(travelText("The plan protects age-related minimum sleep opportunity. It does not certify fitness to drive or treat a sleep disorder.", table: "JetLag"))
                }
                if let error { Text(verbatim: error) }
            }
            .navigationTitle(travelText("Travel preferences", table: "JetLag"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(travelText("Cancel", table: "JetLag")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(travelText("Save", table: "JetLag")) {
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
                            if selection == zone { Image(systemName: "checkmark").accessibilityLabel(travelText("Selected", table: "JetLag")) }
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
    @State private var departureOccurrence = "ask"
    @State private var arrivalOccurrence = "ask"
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
                Section(travelText("Dated ticket times", table: "JetLag")) {
                    JetLagZonePicker(label: travelText("Departure time zone", table: "JetLag"), selection: $from)
                    TextField(travelText("Departure: YYYY-MM-DD HH:mm", table: "JetLag"), text: $departure).textInputAutocapitalization(.never)
                    JetLagOccurrencePicker(value: $departureOccurrence, label: travelText("Departure repeated hour", table: "JetLag"))
                    JetLagZonePicker(label: travelText("Arrival time zone", table: "JetLag"), selection: $to)
                    TextField(travelText("Arrival: YYYY-MM-DD HH:mm", table: "JetLag"), text: $arrival).textInputAutocapitalization(.never)
                    JetLagOccurrencePicker(value: $arrivalOccurrence, label: travelText("Arrival repeated hour", table: "JetLag"))
                    Text(travelText("Enter the dates printed on the ticket, including a different arrival date. Times are resolved in each named zone. Skipped DST times are rejected; repeated hours need an explicit choice. Check all times against your airline.", table: "JetLag"))
                    if let error { Text(verbatim: error) }
                }
            }.navigationTitle(travelText("Flight ticket", table: "JetLag"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(travelText("Cancel", table: "JetLag")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(travelText("Save", table: "JetLag")) {
                    do {
                        let origin = try JetLagEntry.place(from, preserving: originIdentity)
                        let dest = try JetLagEntry.place(to, preserving: existing?.arrival.place)
                        let flight = try Flight(departure: JetLagEntry.endpoint(departure, place: origin, occurrence: departureOccurrence),
                                                arrival: JetLagEntry.endpoint(arrival, place: dest, occurrence: arrivalOccurrence))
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
    @State private var startOccurrence = "ask"
    @State private var endOccurrence = "ask"
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                JetLagZonePicker(label: travelText("Sleep recording time zone", table: "JetLag"), selection: $zone)
                TextField(travelText("Sleep start: YYYY-MM-DD HH:mm", table: "JetLag"), text: $start)
                JetLagOccurrencePicker(value: $startOccurrence, label: travelText("Sleep-start repeated hour", table: "JetLag"))
                TextField(travelText("Wake: YYYY-MM-DD HH:mm", table: "JetLag"), text: $end)
                JetLagOccurrencePicker(value: $endOccurrence, label: travelText("Wake repeated hour", table: "JetLag"))
                Text(travelText("This record updates travel guidance only. It does not rewrite your recorded health history.", table: "JetLag"))
                if let error { Text(verbatim: error) }
            }.navigationTitle(travelText("Travel sleep", table: "JetLag"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(travelText("Cancel", table: "JetLag")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(travelText("Save", table: "JetLag")) {
                    do {
                        let p = try JetLagEntry.place(zone)
                        let sleep = try TravelSleep(start: JetLagEntry.endpoint(start, place: p, occurrence: startOccurrence).instant,
                                                    end: JetLagEntry.endpoint(end, place: p, occurrence: endOccurrence).instant,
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
    @State private var startOccurrence = "ask"
    @State private var endOccurrence = "ask"
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Toggle(travelText("Rest on a flight", table: "JetLag"), isOn: $flight).onChange(of: flight) { _, _ in index = 0 }
                let count = flight ? timeline.itinerary.flights.count : timeline.itinerary.connections.count
                Picker(travelText("Flight or connection number", table: "JetLag"), selection: $index) {
                    ForEach(0..<count, id: \.self) { Text(verbatim: String($0 + 1)).tag($0) }
                }
                Text(travelText("Enter the rest using the destination zone of the selected flight, or the connection's own zone.", table: "JetLag"))
                TextField(travelText("Rest start: YYYY-MM-DD HH:mm", table: "JetLag"), text: $start)
                JetLagOccurrencePicker(value: $startOccurrence, label: travelText("Rest-start repeated hour", table: "JetLag"))
                TextField(travelText("Rest end: YYYY-MM-DD HH:mm", table: "JetLag"), text: $end)
                JetLagOccurrencePicker(value: $endOccurrence, label: travelText("Rest-end repeated hour", table: "JetLag"))
                if let error { Text(verbatim: error) }
            }.navigationTitle(travelText("Optional rest", table: "JetLag"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(travelText("Cancel", table: "JetLag")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(travelText("Save", table: "JetLag")) {
                    do {
                        let p: Place
                        if flight { p = timeline.itinerary.flights[index].arrival.place }
                        else {
                            guard timeline.itinerary.connections.indices.contains(index) else { throw PlannerError.invalidRestDuration }
                            p = timeline.itinerary.connections[index].arrival.place
                        }
                        let rest = try PlannedRest(window: RestWindow(starts: JetLagEntry.endpoint(start, place: p, occurrence: startOccurrence),
                                                                      ends: JetLagEntry.endpoint(end, place: p, occurrence: endOccurrence)),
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
    var label: String = travelText("If a clock hour repeats", table: "JetLag")
    var body: some View {
        Picker(label, selection: $value) {
            Text(travelText("Require a choice", table: "JetLag")).tag("ask")
            Text(travelText("Earlier occurrence", table: "JetLag")).tag("earlier")
            Text(travelText("Later occurrence", table: "JetLag")).tag("later")
        }
    }
}

enum JetLagEntry {
    static func place(_ zone: String, preserving original: Place? = nil) throws -> Place {
        if let original, original.zone.identifier == zone { return original }
        return try Place(id: zone, name: String(zone.split(separator: "/").last ?? Substring(zone)).replacingOccurrences(of: "_", with: " "), zoneIdentifier: zone)
    }
    static func offset(_ date: Date, zone: TimeZone) -> String {
        let minutes = zone.secondsFromGMT(for: date) / 60
        if minutes == 0 { return "UTC" }
        let sign = minutes < 0 ? "−" : "+"
        let fraction = abs(minutes) % 60
        return "UTC" + sign + String(abs(minutes) / 60) + (fraction == 0 ? "" : String(format: ":%02d", fraction))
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
