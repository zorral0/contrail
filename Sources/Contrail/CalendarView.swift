import EventKit
import FlightCore
import SwiftUI

/// Reads flights out of your calendar. Nothing in the calendar is ever changed, and nothing leaves this device.
@MainActor @Observable final class CalendarReader {
    enum State { case idle, looking, denied, done }
    private(set) var state = State.idle
    private(set) var found: [Flight] = []
    /// Adds new flights by itself from now on.
    private(set) var follows = Alerts.defaults.bool(forKey: "calendarFollows")
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var last = Date.distantPast
    private static var seen: Set<String> { get { Set(Alerts.defaults.stringArray(forKey: "calendarSeen") ?? []) } set { Alerts.defaults.set(Array(newValue), forKey: "calendarSeen") } }

    func show(_ f: [Flight], having: [Flight]) { found = Self.fresh(f, having); state = .done }
    func look(having: [Flight]) async {
        state = .looking
        guard !Alerts.testing, (try? await store.requestFullAccessToEvents()) == true else { state = .denied; return }
        show(await read(), having: having)
    }
    func follow(_ on: Bool) { follows = on; Alerts.defaults.set(on, forKey: "calendarFollows"); if on { Self.seen.formUnion(found.map(\.sameness)) } }
    /// New flights since last time. Ones you were already offered, or deleted, don't come back.
    func news(having: [Flight]) async -> [Flight] {
        guard follows, !Alerts.testing, Date.now.timeIntervalSince(last) > 1800, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        last = .now
        let all = await read(), new = Self.fresh(all, having).filter { $0.scheduledArrival > .now && !Self.seen.contains($0.sameness) }
        Self.seen.formUnion(all.map(\.sameness)); return new
    }
    private func read() async -> [Flight] {
        let store = store
        return await Task.detached {
            let p = store.predicateForEvents(withStart: .now - 365 * 86_400, end: .now + 365 * 86_400, calendars: nil)
            return store.events(matching: p).filter { !$0.isAllDay }.compactMap { CalendarEvent(title: $0.title ?? "", place: $0.location ?? "", notes: $0.notes ?? "", start: $0.startDate, end: $0.endDate).flight }
        }.value
    }
    static func fresh(_ f: [Flight], _ having: [Flight]) -> [Flight] {
        var seen = Set(having.map(\.sameness)); return f.sorted { $0.scheduledDeparture > $1.scheduledDeparture }.filter { seen.insert($0.sameness).inserted }
    }
}

struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var skip = Set<UUID>()
    var body: some View {
        let c = model.calendar, picked = c.found.filter { !skip.contains($0.id) }
        VStack(alignment: .leading, spacing: 14) {
            SheetHead(title: "Flights in Your Calendar")
            switch c.state {
            case .idle, .looking:
                Text("Finds flights in your calendar. Nothing leaves \(Here.name).").font(.system(size: 13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
                wide(c.state == .looking ? "Looking…" : "Look in My Calendar", c.state == .looking) { Task { await c.look(having: model.flights) } }
                Text("For TripIt, subscribe to its calendar feed in Apple Calendar first.").font(.system(size: 11.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            case .denied:
                Text("Contrail can’t see your calendar. Turn it on in \(Here.handheld ? "Settings, under Apps, then Contrail" : "System Settings, under Privacy & Security, then Calendars").").font(.system(size: 13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            case .done where c.found.isEmpty:
                Text("No new flights found.").font(.system(size: 13)).foregroundStyle(Ink.soft); following
            case .done:
                ScrollView { VStack(spacing: 0) { ForEach(c.found) { f in
                    Button { if skip.remove(f.id) == nil { skip.insert(f.id) } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: skip.contains(f.id) ? "circle" : "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(skip.contains(f.id) ? Ink.idle : Ink.accent)
                            VStack(alignment: .leading, spacing: 2) { Text("\(f.origin.city) to \(f.destination.city)").font(.system(size: 13, weight: .semibold)); Text("\(f.designator) • \(Show.day(f.scheduledDeparture, f.origin.timeZone, year: true)), \(Show.time(f.scheduledDeparture, f.origin.timeZone))").font(.system(size: 11.5)).foregroundStyle(Ink.soft) }
                            Spacer(); AirlineMark(code: f.airlineCode, size: 18)
                        }.padding(.horizontal, 12).frame(height: 50).contentShape(.rect)
                    }.buttonStyle(Press()).accessibilityAddTraits(skip.contains(f.id) ? [] : .isSelected)
                    if f.id != c.found.last?.id { Hairline().padding(.leading, 40) }
                } } }.scrollIndicators(.hidden).frame(height: min(320, CGFloat(c.found.count) * 51)).card()
                following
                wide(picked.isEmpty ? "Choose a Flight" : "Add \(picked.count) \(picked.count == 1 ? "Flight" : "Flights")", picked.isEmpty) { model.add(picked); dismiss() }
            }
        }.padding(20).foregroundStyle(Ink.text).background(Ink.panel)
        #if os(macOS)
        .frame(width: 400)
        #endif
    }
    @ViewBuilder private var following: some View {
        if !Alerts.testing { Toggle("Add new flights automatically", isOn: .init(get: { model.calendar.follows }, set: { model.calendar.follow($0) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12.5, weight: .medium)) }
    }
    private func wide(_ t: String, _ off: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 38).background(Color(hex: 0x0A74E6), in: .capsule).contentShape(.capsule) }.buttonStyle(Press()).disabled(off).opacity(off ? 0.5 : 1).keyboardShortcut(.defaultAction)
    }
}

enum CalendarFile {
    /// Hands one event to the Calendar app, which asks before adding it.
    @MainActor static func open(_ f: Flight) -> Bool {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(f.airlineCode)\(f.number).ics")
        guard (try? ICS.file([f]).write(to: u, atomically: true, encoding: .utf8)) != nil else { return false }
        #if os(macOS)
        return NSWorkspace.shared.open(u)
        #else
        UIApplication.shared.open(u); return true
        #endif
    }
}
