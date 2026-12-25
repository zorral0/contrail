import FlightCore
import SwiftUI
import UniformTypeIdentifiers

struct ScreenTitle<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions
    var body: some View { HStack(spacing: 8) { Text(title).font(.system(size: 26, weight: .bold)).accessibilityAddTraits(.isHeader); Spacer(); actions }.frame(height: 36).buttonStyle(Press()) }
}

/// The round menu in the corner of the main pages.
struct MoreMenu: View {
    @Environment(AppModel.self) private var model
    var share: String?
    @State private var importing = false
    @State private var exporting = false
    var body: some View {
        Menu {
            Button("Live Flight Data…", systemImage: "antenna.radiowaves.left.and.right") { model.connecting = true }
            Button("Alerts…", systemImage: "bell") { model.alerting = true }
            Button("Flights in My Calendar…", systemImage: "calendar") { model.reading = true }
            Button("My Other Devices…", systemImage: "macbook.and.iphone") { model.sharing = true }
            Button(model.useMiles ? "Use Kilometers (km)" : "Use Miles (mi)", systemImage: "ruler") { model.useMiles.toggle() }
            if let share { ShareLink(item: share) { Label("Share My Flights", systemImage: "square.and.arrow.up") } }
            Divider()
            Button("Import from a File…", systemImage: "square.and.arrow.down") { importing = true }
            Button("Export to CSV…", systemImage: "square.and.arrow.up") { exporting = true }.disabled(model.flights.isEmpty)
            Divider()
            if model.hasSamples { Button("Remove Example Flights", systemImage: "trash") { model.removeSamples() } } else { Button("Add Example Flights", systemImage: "sparkles") { model.loadSamples() } }
        } label: { RoundIcon(name: "ellipsis") }.menuIndicator(.hidden).buttonStyle(.plain).accessibilityLabel("More")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .calendarEvent]) { r in
            if case .success(let u) = r { model.importFile(u) }
            else if case .failure(let e) = r { model.message = "Couldn't read that file. \(e.localizedDescription)" }
        }
        .fileExporter(isPresented: $exporting, document: CSVFile(LogbookCSV.export(model.flights)), contentType: .commaSeparatedText, defaultFilename: "Contrail flights") { if case .failure(let e) = $0 { model.message = e.localizedDescription } }
    }
}

struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    var text: String
    init(_ t: String) { text = t }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

struct FlightsView: View {
    @Environment(\.low) private var low
    @Environment(AppModel.self) private var model
    let now: Date
    @State private var toDelete: Flight?
    var body: some View {
        let list = model.upcoming(now)
        VStack(spacing: 0) {
            ScreenTitle(title: "My Flights") {
                if low { Button { model.startAdding() } label: { RoundIcon(name: "plus") }.buttonStyle(Press()).accessibilityLabel("Add a flight").keyboardShortcut("n").transition(.opacity) }
                MoveButton()
                MoreMenu(share: list.isEmpty ? nil : list.map(\.summary).joined(separator: "\n"))
            }.padding(.horizontal, 15).padding(.top, low ? 4 : 14).padding(.bottom, 8).geometryGroup()
            if list.isEmpty {
                VStack(spacing: 5) {
                    Text("No Upcoming Flights").font(.system(size: 14, weight: .semibold))
                    (Text("Tap ") + Text(Image(systemName: "plus.circle.fill")) + Text(" to add one")).font(.system(size: 12))
                    if Here.handheld, model.flights.isEmpty, !model.devices.on { Button { model.sharing = true } label: { Text("Get My Flights from My Mac").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.accent).padding(.horizontal, 14).frame(height: 34).background(Ink.accent.opacity(0.13), in: .capsule) }.buttonStyle(Press()).padding(.top, 8) }
                }.foregroundStyle(Ink.soft).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let trips = Trips.group(list)
                        ForEach(Array(trips.enumerated()), id: \.element[0].id) { i, t in
                            if t.count == 1 {
                                if i > 0, trips[i - 1].count == 1 { Hairline().padding(.leading, 78) }
                                row(t[0])
                            } else { trip(t).padding(.horizontal, 8).padding(.vertical, 6) }
                        }
                    }.padding(.bottom, 80)
                }.scrollIndicators(.hidden)
            }
        }
        .asks("Delete \(toDelete?.designator ?? "this flight")?", .init(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            Button("Delete Flight", role: .destructive) { if let f = toDelete { model.delete(f) } }
        }
    }
    private func row(_ f: Flight) -> some View {
        Button { model.open(f) } label: { FlightRow(flight: f, now: now) }.buttonStyle(Press()).glow()
            .contextMenu { Button("Edit", systemImage: "pencil") { model.editing = f }; Button("Delete", systemImage: "trash", role: .destructive) { toDelete = f } }.slides(f.id) { toDelete = f }
    }
    /// Flights you change between share one card, with the stop drawn on the line that joins them.
    private func trip(_ t: [Flight]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("\(t[0].origin.city) to \(t.last!.destination.city)").fontWeight(.bold).lineLimit(1); Spacer(minLength: 6)
                Text("\(t.count - 1) \(t.count == 2 ? "stop" : "stops")").fontWeight(.medium).foregroundStyle(Ink.soft)
            }.font(.system(size: 12)).padding(.horizontal, 12).frame(height: 34)
            Hairline()
            ForEach(Array(t.enumerated()), id: \.element.id) { i, f in
                if i > 0, let c = Connection(from: t[i - 1], to: f) {
                    Button { withAnimation(.panel) { model.stop = model.stop == f.id ? nil : f.id } } label: { ConnectionRow(connection: c, airport: f.origin, open: model.stop == f.id) }.buttonStyle(Press()).accessibilityHint("Shows the steps between gates")
                    if model.stop == f.id { ConnectionSteps(from: t[i - 1], to: f, spare: c.minutes).padding(.leading, 72).padding(.trailing, 12).padding(.bottom, 10).transition(.opacity) }
                }
                row(f).padding(.leading, -8).padding(.trailing, -5)
            }
        }.background(Ink.band, in: .rect(cornerRadius: 16, style: .continuous)).clipShape(.rect(cornerRadius: 16, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line) }
    }
}

extension Flight {
    var summary: String { "\(designator), \(origin.city) (\(origin.code)) to \(destination.city) (\(destination.code)), \(Show.day(scheduledDeparture, origin.timeZone)), \(Show.time(estimatedDeparture, origin.timeZone)) to \(Show.time(estimatedArrival, destination.timeZone))" }
    /// The right end of a row: a grey word or two, then what it comes to.
    func brief(_ now: Date) -> (lead: String, value: String, color: Color) {
        switch phase(at: now) {
        case .cancelled: return ("", "Canceled", Ink.bad)
        case .arrived: let p = punctuality(departure: false); return ("Arrived", p.text, p.color)
        case .taxiingIn: return ("At the gate in", Show.span(estimatedArrival.timeIntervalSince(now)), punctuality(departure: false).color)
        case .airborne: return ("Landing in", Show.span(landing.timeIntervalSince(now)), punctuality(departure: false).color)
        case .taxiingOut: return ("Takeoff in", Show.span(takeoff.timeIntervalSince(now)), punctuality(departure: true).color)
        case .scheduled: if statusIsLive(now) { let p = punctuality(departure: true); return ("Departs", p.text, p.color) }; return (Show.day(scheduledDeparture, origin.timeZone), "", Ink.soft)
        }
    }
}

struct FlightRow: View {
    let flight: Flight, now: Date
    var past = false
    var body: some View {
        let live = past || flight.statusIsLive(now), b = flight.brief(now)
        HStack(spacing: 0) {
            Countdown(flight: flight, now: now, past: past).frame(width: 64).padding(.leading, 6)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    AirlineMark(code: flight.airlineCode, size: 12.5); Text(flight.designator).foregroundStyle(Ink.soft); Spacer(minLength: 4)
                    (Text(b.lead.isEmpty || b.value.isEmpty ? b.lead : b.lead + " ").foregroundColor(Ink.soft) + Text(b.value).fontWeight(.semibold).foregroundColor(b.color)).lineLimit(1)
                }.font(.system(size: 11.5, weight: .medium))
                (Text(flight.origin.city).fontWeight(.semibold) + Text(" to ").foregroundColor(Ink.soft) + Text(flight.destination.city).fontWeight(.semibold)).font(.system(size: 13.5)).lineLimit(1).minimumScaleFactor(0.8)
                RouteTimes(flight: flight, live: live, progress: flight.isUnderWay(now) ? PositionEstimator.estimate(for: flight, now: now).progress : nil)
            }.padding(.leading, 8).padding(.trailing, 15)
        }.padding(.vertical, 12).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// The left column: a big number with a small unit, or the date for past flights.
struct Countdown: View {
    let flight: Flight, now: Date, past: Bool
    var body: some View {
        VStack(spacing: 1) {
            if !past, flight.isMoving(now) {
                Image(systemName: "airplane").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text).frame(width: 27, height: 27).background(Ink.raised, in: .circle)
                unit("", flight.phase(at: now) == .airborne ? "IN AIR" : "TAXIING").padding(.top, 3)
            } else { let v = value; Text(v.0).font(.figure(23, .semibold)).contentTransition(.numericText(countsDown: true)); unit(v.1, v.2) }
        }.animation(.swap, value: value.0)
    }
    private func unit(_ n: String, _ s: String) -> some View { (Text(n.isEmpty ? "" : n + " ").foregroundColor(Ink.text) + Text(s).foregroundColor(Ink.soft)).font(.system(size: 8.5, weight: .semibold)).lineLimit(1).fixedSize() }
    private var value: (String, String, String) {
        if past {
            func part(_ s: Date.FormatStyle) -> String { var s = s; s.timeZone = flight.origin.timeZone; return flight.scheduledDeparture.formatted(s) }
            return (part(.dateTime.day()), part(.dateTime.month(.abbreviated)).uppercased(), part(.dateTime.year()))
        }
        let m = max(0, Int(flight.estimatedDeparture.timeIntervalSince(now) / 60))
        if m >= 1440 { return ("\(m / 1440)", "", m < 2880 ? "DAY" : "DAYS") }
        if m >= 600 { return ("\(m / 60)", "", "HOURS") }
        if m >= 60 { return ("\(m / 60)h", "\(m % 60)", m % 60 == 1 ? "MINUTE" : "MINUTES") }
        return ("\(m)", "", m == 1 ? "MINUTE" : "MINUTES")
    }
}

/// The stop between two flights, on the line that joins them.
struct ConnectionRow: View {
    let connection: Connection, airport: Airport
    var open = false
    var body: some View {
        let (t, c): (String, Color) = switch connection.risk { case .comfortable: ("Plenty of Time", Ink.good); case .tight: ("Tight", Ink.warn); case .missed: ("At Risk", Ink.bad) }
        HStack(spacing: 0) {
            ZStack { Capsule().fill(c.opacity(0.7)).frame(width: 2); Circle().fill(Ink.panel).stroke(c, lineWidth: 2).frame(width: 9, height: 9) }.frame(width: 64).padding(.vertical, -5).padding(.leading, -2)
            VStack(alignment: .leading, spacing: 1) {
                Text("Layover in \(airport.city)").font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                (Text(connection.minutes > 0 ? Show.long(connection.minutes * 60) : "Not enough time").foregroundColor(Ink.soft) + Text(" • ").foregroundColor(Ink.soft) + Text(t).fontWeight(.semibold).foregroundColor(c)).font(.system(size: 11))
            }.padding(.leading, 8); Spacer(minLength: 4)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft).rotationEffect(.degrees(open ? 180 : 0))
        }.padding(.trailing, 12).frame(height: 44).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// Everything between one gate and the next, with how long each part usually takes.
struct ConnectionSteps: View {
    let from: Flight, to: Flight, spare: Double
    var body: some View {
        let g = ConnectionGuide(from: from, to: to), left = spare - g.minutes
        VStack(alignment: .leading, spacing: 0) {
            ForEach(g.steps, id: \.title) { s in
                HStack(spacing: 10) {
                    Image(systemName: s.icon).font(.system(size: 13)).foregroundStyle(Ink.soft).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) { Text(s.title).font(.system(size: 12, weight: .semibold)); if !s.note.isEmpty { Text(s.note).font(.system(size: 10.5)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.85) } }
                    Spacer(minLength: 4); Text("\(Int(s.minutes))min").font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Ink.soft)
                }.frame(height: 37).accessibilityElement(children: .combine)
            }
            Hairline().padding(.vertical, 6)
            HStack { Text("About \(Show.long(g.minutes * 60))").font(.system(size: 12, weight: .semibold)); Spacer(); Text(left >= 0 ? "\(Show.long(left * 60)) to spare" : "\(Show.long(-left * 60)) short").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(spare >= g.minutes * 1.25 ? Ink.good : left >= 0 ? Ink.warn : Ink.bad) }
        }
    }
}
