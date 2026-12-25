import FlightCore
import SwiftUI
import UserNotifications

/// Alerts about an airport carry its code where a flight's would carry the flight.
extension UUID {
    init(airport code: String) { let c = Array(code.utf8.prefix(3)) + [0, 0, 0]; self.init(uuid: (0xA1, 0x12, 0x90, 0x27, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, c[0], c[1], c[2])) }
    var airportCode: String? { let u = uuid; return u.0 == 0xA1 && u.1 == 0x12 && u.2 == 0x90 && u.3 == 0x27 && u.4 == 0 && u.5 == 0 ? String(decoding: [u.13, u.14, u.15], as: UTF8.self) : nil }
}

/// Alerts and reminders. Copies running on test data write them down but never reach the system.
@MainActor @Observable final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    struct Item: Codable, Identifiable { var id = UUID(); let at: Date, title, body: String, flight: UUID? }
    static let testing = Settings.testing, defaults = Settings.store

    private(set) var on = defaults.bool(forKey: "alerts")
    private(set) var blocked = false
    private(set) var recent: [Item] = []
    var reminders = defaults.object(forKey: "reminders") as? Bool ?? true { didSet { Self.defaults.set(reminders, forKey: "reminders") } }
    var menuBar = defaults.object(forKey: "menuBar") as? Bool ?? true { didSet { Self.defaults.set(menuBar, forKey: "menuBar") } }
    @ObservationIgnored var open: (UUID) -> Void = { _ in }
    @ObservationIgnored private let file = LogbookFile.defaultURL.deletingLastPathComponent().appendingPathComponent("alerts.json")
    @ObservationIgnored private var planned: [Reminder] = []
    private var center: UNUserNotificationCenter? { Self.testing ? nil : .current() }

    override init() {
        super.init()
        if let d = try? Data(contentsOf: file), let r = try? JSONDecoder().decode([Item].self, from: d) { recent = r }
        center?.delegate = self
    }
    /// Asks macOS for permission the first time.
    func turn(_ want: Bool) async {
        if want, let center {
            let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            blocked = !ok; if !ok { on = false; return }
        }
        on = want; blocked = false; planned = []; Self.defaults.set(want, forKey: "alerts")
        if !want { center?.removeAllPendingNotificationRequests() }
    }
    func check() async { guard on, let center else { return }; blocked = await center.notificationSettings().authorizationStatus == .denied }

    func tell(_ news: [News], about f: UUID) {
        guard on, !news.isEmpty else { return }
        for n in news { recent.insert(.init(at: .now, title: n.title, body: n.body, flight: f), at: 0); send(n.title, n.body, f, id: UUID().uuidString, after: nil) }
        recent = Array(recent.prefix(20))
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(recent).write(to: file, options: .atomic)
    }
    func sendTest(flight: Flight?) {
        let title = "Contrail Test Notification"
        let body = flight.map { "Alerts are working for \($0.designator) (\($0.origin.code) → \($0.destination.code))." } ?? "Flight alerts and reminders are working."
        let id = flight?.id ?? UUID()
        recent.insert(.init(at: .now, title: title, body: body, flight: flight?.id), at: 0)
        recent = Array(recent.prefix(20))
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(recent).write(to: file, options: .atomic)
        send(title, body, id, id: "test-\(UUID().uuidString)", after: nil)
    }
    /// Sets the reminders again whenever a flight changes, so they carry the latest times.
    func plan(_ flights: [Flight], now: Date) {
        let d = Self.defaults
        let next = on && reminders ? Array(Reminder.plan(flights.filter { $0.isSample != true }, travel: d.object(forKey: "travelMinutes") as? Double ?? 45, airport: d.object(forKey: "airportMinutes") as? Double ?? 60, now: now).sorted { $0.at < $1.at }.prefix(40)) : []
        guard next != planned else { return }
        planned = next; center?.removeAllPendingNotificationRequests()
        for r in next { send(r.title, r.body, r.flight, id: r.id, after: r.at.timeIntervalSince(now)) }
    }
    private func send(_ title: String, _ body: String, _ f: UUID, id: String, after: TimeInterval?) {
        guard let center else { return }
        let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default; c.userInfo = ["flight": f.uuidString]; c.threadIdentifier = f.uuidString
        center.add(.init(identifier: id, content: c, trigger: after.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0), repeats: false) }))
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard let id = (r.notification.request.content.userInfo["flight"] as? String).flatMap(UUID.init) else { return }
        await MainActor.run { open(id) }
    }
}

struct SheetHead: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var body: some View { HStack { Text(title).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader); Spacer(); Button { dismiss() } label: { RoundIcon(name: "xmark") }.buttonStyle(Press()).accessibilityLabel("Close").keyboardShortcut(.cancelAction) } }
}

struct AlertsView: View {
    @Environment(AppModel.self) private var model
    @State private var sentTest = false
    var body: some View {
        @Bindable var alerts = model.alerts
        VStack(alignment: .leading, spacing: 14) {
            SheetHead(title: "Alerts")
            VStack(spacing: 0) {
                row("Flight Alerts", "Delays, gates, cancellations and bags", .init(get: { alerts.on }, set: { v in Task { await alerts.turn(v); model.remind() } }))
                Hairline().padding(.leading, 12)
                row("Reminders", "Check-in and when to leave", .init(get: { alerts.reminders }, set: { alerts.reminders = $0; model.remind() })).disabled(!alerts.on).opacity(alerts.on ? 1 : 0.5)
                #if os(macOS)
                Hairline().padding(.leading, 12)
                row("Next Flight in the Menu Bar", "", $alerts.menuBar)
                #endif
            }.card()
            if alerts.blocked {
                HStack { Text("\(Here.handheld ? "iOS" : "macOS") is blocking Contrail’s notifications.").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.bad); Spacer()
                    #if os(macOS)
                    Link("Open Settings", destination: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!).font(.system(size: 12, weight: .semibold))
                    #endif
                }
            }
            Text(model.live.on ? "\(Here.handheld ? "iOS limits checks while Contrail is closed. Open it on the day you fly." : "Alerts arrive while Contrail is running.")" : "Delay and gate alerts need FlightAware. Connect it in ⋯ > Live Flight Data.").font(.system(size: 11.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            Button {
                alerts.sendTest(flight: model.next ?? model.selected)
                withAnimation(.swap) { sentTest = true }
                Task { try? await Task.sleep(for: .seconds(2)); withAnimation(.swap) { sentTest = false } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: sentTest ? "checkmark.circle.fill" : "bell.badge")
                    Text(sentTest ? (Alerts.testing ? "Test Logged (Test Copy)" : "Test Notification Sent") : "Send Test Notification")
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(alerts.on && !alerts.blocked ? Ink.text : Ink.soft)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(Ink.raised, in: .capsule)
                .contentShape(.capsule)
            }.buttonStyle(Press()).disabled(!alerts.on || alerts.blocked)
            if !alerts.recent.isEmpty {
                Text("Recent").font(.system(size: 14, weight: .bold)).padding(.top, 4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { ForEach(alerts.recent) { i in
                        Button { if let a = i.flight?.airportCode.flatMap(Airports.find) { model.alerting = false; model.show(a) } else if let f = model.find(i.flight) { model.alerting = false; model.open(f) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) { Text(i.title).font(.system(size: 12.5, weight: .semibold)); Spacer(); Text(i.at, format: .relative(presentation: .numeric, unitsStyle: .narrow)).font(.system(size: 11)).foregroundStyle(Ink.soft) }
                                Text(i.body).font(.system(size: 11.5)).foregroundStyle(Ink.soft).multilineTextAlignment(.leading)
                            }.padding(.vertical, 8).contentShape(.rect)
                        }.buttonStyle(Press()); if i.id != alerts.recent.last?.id { Hairline() }
                    } }
                }.scrollIndicators(.hidden).frame(maxHeight: 210)
            }
        }.padding(20).foregroundStyle(Ink.text).background(Ink.panel).task { await alerts.check() }
        #if os(macOS)
        .frame(width: 400)
        #endif
    }
    private func row(_ t: String, _ n: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 13, weight: .semibold)); if !n.isEmpty { Text(n).font(.system(size: 11)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) } }.frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small).padding(.horizontal, 12).padding(.vertical, 10)
    }
}

#if os(macOS)
/// The next flight, one click from anywhere.
struct MenuBarFlight: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(spacing: 0) {
            if let f = model.next {
                Button { show(f) } label: { FlightRow(flight: f, now: model.clock) }.buttonStyle(Press()).padding(.vertical, 2)
                let signs = [f.terminal.map { ("Terminal", $0) }, f.gate.map { ("Gate", $0) }, f.seat.map { ("Seat", $0) }, f.phase(at: model.clock) == .scheduled ? nil : f.baggage.map { ("Bags", $0) }].compactMap { $0 }
                if !signs.isEmpty { Hairline(); HStack(spacing: 0) { ForEach(signs, id: \.0) { s in VStack(spacing: 1) { Text(s.0).font(.system(size: 10.5)).foregroundStyle(Ink.soft); Text(s.1).font(.system(size: 14, weight: .semibold)) }.frame(maxWidth: .infinity) } }.padding(.vertical, 9) }
            }
            Hairline()
            HStack { Button("Open Contrail") { show(nil) }; Spacer(); Button("Quit") { NSApp.terminate(nil) } }.buttonStyle(Press()).font(.system(size: 12, weight: .medium)).padding(.horizontal, 15).frame(height: 36)
        }.frame(width: 330).foregroundStyle(Ink.text).background(Ink.panel).fontDesign(.rounded)
    }
    private func show(_ f: Flight?) {
        if let f { model.open(f) }
        if let w = NSApp.windows.first(where: { $0.styleMask.contains(.resizable) && $0.canBecomeMain }) { w.makeKeyAndOrderFront(nil) } else { openWindow(id: "atlas") }
        NSApp.activate()
    }
}
#endif
