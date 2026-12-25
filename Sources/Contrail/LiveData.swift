import FlightCore
import Security
import SwiftUI

/// The connection to FlightAware: your key, what's been spent, and when to leave a flight alone.
@MainActor @Observable final class LiveData {
    private(set) var on = false
    private(set) var budget = Budget()
    private(set) var problem: AeroAPI.Failure?
    private(set) var lastRefresh: Date?
    private(set) var lastRefreshedFlight: String?
    private(set) var refreshing = false
    @ObservationIgnored private var api: AeroAPI?
    @ObservationIgnored private var rest: [UUID: Date] = [:]
    @ObservationIgnored private var counted = Date.distantPast
    /// A stand-in service on this computer, for trying the app out. Your real key is never read or sent when it's set.
    nonisolated private static let standIn = ProcessInfo.processInfo.environment["CONTRAIL_API"].flatMap(URL.init).flatMap { ["127.0.0.1", "localhost"].contains($0.host()) ? $0 : nil }
    private static let store = standIn == nil ? "liveBudget" : "liveBudget.test"

    init() {
        if let d = Settings.store.data(forKey: Self.store), let b = try? JSONDecoder().decode(Budget.self, from: d) { budget = b }
        if Self.standIn != nil { if !CommandLine.arguments.contains("--no-key") { start("test") } }
        // A copy running on test data leaves your key alone.
        else if ProcessInfo.processInfo.environment["CONTRAIL_DATA"] == nil, let k = Keychain.read() { start(k) }
    }
    private func client(_ key: String) -> AeroAPI {
        let left: @Sendable () async -> Double = { [weak self] in await self?.budget.left(.now) ?? 0 }, paid: @Sendable (Double) async -> Void = { [weak self] c in await self?.pay(c) }
        if let u = Self.standIn { return AeroAPI(key: key, base: u, left: left, paid: paid) }
        return AeroAPI(key: key, left: left, paid: paid)
    }
    private func start(_ key: String) { api = client(key); on = true }
    private func pay(_ c: Double) { if c > 0 { budget.add(c, .now); keep() } }
    private func keep() { Settings.store.set(try? JSONEncoder().encode(budget), forKey: Self.store) }

    /// Tries the key before keeping it.
    func connect(_ key: String) async throws {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines), c = client(k)
        budget.learn(try await c.usage(since: Budget.start(.now)), .now); keep()
        if Self.standIn == nil { try Keychain.write(k) }
        api = c; on = true; problem = nil; rest = [:]; counted = .now
    }
    func disconnect() { if Self.standIn == nil { Keychain.remove() }; api = nil; on = false; problem = nil; lastRefresh = nil; lastRefreshedFlight = nil }

    /// Flights that couldn't be found are left alone for a while instead of being paid for every minute.
    func resting(_ f: Flight, _ now: Date) -> Bool { rest[f.id].map { $0 > now } ?? false }
    func refresh(_ f: Flight) async -> Result<Flight, AeroAPI.Failure> {
        guard let api else { return .failure(.badKey) }
        refreshing = true; defer { refreshing = false }
        if Date.now.timeIntervalSince(counted) > 6 * 3600 { counted = .now; if let t = try? await api.usage(since: Budget.start(.now)) { budget.learn(t, .now); keep() } }
        do { let n = try await api.refresh(f); problem = nil; rest[f.id] = nil; lastRefresh = .now; lastRefreshedFlight = f.designator; return .success(n) } catch {
            let e = error as? AeroAPI.Failure ?? .offline
            problem = e == .notFound ? nil : e; rest[f.id] = .now + (e == .notFound ? 6 * 3600 : 300); return .failure(e)
        }
    }
    func board(_ a: Airport, departures: Bool) async throws -> [BoardFlight] { guard let api else { throw AeroAPI.Failure.badKey }; return try await api.board(a, departures: departures) }
    func delay(at a: Airport) async throws -> LiveStatus.Delay? { guard let api else { throw AeroAPI.Failure.badKey }; return try await api.delay(at: a) }
    func worldDelays() async throws -> [String: [AirportStatus.Issue]] { guard let api else { throw AeroAPI.Failure.badKey }; return try await api.worldDelays() }
    func find(airline: Airline, number: String, day: Date) async throws -> [Flight] { guard let api else { throw AeroAPI.Failure.badKey }; return try await api.find(airline: airline, number: number, day: day) }
    func find(from: Airport, to: Airport, day: Date) async throws -> [Flight] { guard let api else { throw AeroAPI.Failure.badKey }; return try await api.find(from: from, to: to, day: day) }
}

/// Keeps the key in the system keychain, on this device only.
enum Keychain {
    private static var item: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.contrail.flightaware", kSecAttrAccount: "aeroapi"] }
    struct Failure: LocalizedError { let code: OSStatus; var errorDescription: String? { "The keychain wouldn’t save the key (\(code))." } }
    static func read() -> String? {
        var q = item; q[kSecReturnData] = true; var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func write(_ key: String) throws {
        remove()
        var q = item; q[kSecValueData] = Data(key.utf8); q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly; q[kSecAttrLabel] = "Contrail FlightAware key"
        let s = SecItemAdd(q as CFDictionary, nil); guard s == errSecSuccess else { throw Failure(code: s) }
    }
    static func remove() { SecItemDelete(item as CFDictionary) }
}

struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var trying = false
    @State private var wrong: String?
    @State private var removing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Live Flight Data").font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader); Spacer(); Button { dismiss() } label: { RoundIcon(name: "xmark") }.buttonStyle(Press()).accessibilityLabel("Close").keyboardShortcut(.cancelAction) }
            free
            if model.live.on { connected } else { entry }
        }.padding(20).foregroundStyle(Ink.text).background(Ink.panel)
        #if os(macOS)
        .frame(width: 400)
        #endif
        .asks("Disconnect FlightAware?", $removing, note: "This removes your key. Your flights stay.") { Button("Disconnect", role: .destructive) { model.live.disconnect() } }
    }
    private var free: some View {
        let used = model.radar.allowance.spent(.now)
        return Toggle(isOn: .init(get: { model.radar.on }, set: { model.radar.turn($0) })) {
            VStack(alignment: .leading, spacing: 2) { Text("Radar").font(.system(size: 13, weight: .semibold)); Text("Live positions from adsb.lol").font(.system(size: 11)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true); if used > 0 { Text("\(used) of \(Allowance.limit) checks used today").font(.system(size: 11)).foregroundStyle(Ink.soft).monospacedDigit() } }.frame(maxWidth: .infinity, alignment: .leading)
        }.toggleStyle(.switch).controlSize(.small).padding(12).card()
    }
    @ViewBuilder private var entry: some View {
        Text("Connect FlightAware for gates, delays and baggage belts.").font(.system(size: 13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 10) {
            step(1, "Create a Personal AeroAPI account. The first $5 a month is free.")
            Link(destination: URL(string: "https://www.flightaware.com/aeroapi/signup/personal")!) { Text("Open FlightAware").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.accent) }.padding(.leading, 28)
            step(2, "Create an API key and paste it here.")
        }
        SecureField("API key", text: $key).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 11).frame(height: 38).background(Ink.raised, in: .rect(cornerRadius: 10, style: .continuous)).onSubmit { go() }
        if let wrong { Text(wrong).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.bad).fixedSize(horizontal: false, vertical: true) }
        Button { go() } label: { Group { if trying { ProgressView().controlSize(.small) } else { Text("Connect") } }.font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 38).background(Color(hex: 0x0A74E6), in: .capsule).contentShape(.capsule) }
            .buttonStyle(Press()).disabled(trying || key.trimmingCharacters(in: .whitespaces).isEmpty).opacity(key.isEmpty ? 0.5 : 1).keyboardShortcut(.defaultAction)
        Text("Stored in your keychain and only sent to FlightAware.").font(.system(size: 11)).foregroundStyle(Ink.soft)
    }
    @ViewBuilder private var connected: some View {
        let b = model.live.budget, spent = Budget.limit - b.left(.now)
        HStack(spacing: 8) {
            Circle().fill(model.live.problem == nil ? Ink.good : Ink.warn).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.live.problem?.localizedDescription ?? "Connected to FlightAware").font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(refreshStatus).font(.system(size: 11)).foregroundStyle(Ink.soft).monospacedDigit()
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Used this month").font(.system(size: 12.5, weight: .medium)); Spacer(); Text(spent.formatted(.currency(code: "USD"))).font(.system(size: 12.5, weight: .semibold)).monospacedDigit() }
            GeometryReader { g in Capsule().fill(Ink.raised).overlay(alignment: .leading) { Capsule().fill(spent > 4 ? Ink.warn : Ink.good).frame(width: max(5, g.size.width * min(1, spent / Budget.limit))) } }.frame(height: 5).accessibilityHidden(true)
            Text("Updates pause at \(Budget.limit.formatted(.currency(code: "USD"))). FlightAware’s free limit is $5.").font(.system(size: 11)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            Text("Flight data © FlightAware").font(.system(size: 11)).foregroundStyle(Ink.soft); Spacer()
            Button("Disconnect") { removing = true }.buttonStyle(Press()).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.bad)
        }
    }
    private var refreshStatus: String {
        if model.live.refreshing { return "Checking for updates…" }
        guard let last = model.live.lastRefresh else { return "Not checked yet" }
        let suffix = model.live.lastRefreshedFlight.map { " (\($0))" } ?? ""
        let ago = Date.now.timeIntervalSince(last)
        return ago < 60 ? "Last updated just now\(suffix)" : "Last updated \(Show.span(ago)) ago\(suffix)"
    }
    private func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(n)").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 18).background(Ink.raised, in: .circle); Text(t).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
    }
    private func go() {
        guard !trying else { return }
        trying = true; wrong = nil
        Task {
            do { try await model.live.connect(key); key = ""; await model.refresh() } catch { wrong = error.localizedDescription }
            trying = false
        }
    }
}
