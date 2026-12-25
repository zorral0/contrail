import FlightCore
import SwiftUI

/// Where settings live. Copies running on test data keep their own, so trying something out never changes yours.
enum Settings {
    static let testing = ProcessInfo.processInfo.environment["CONTRAIL_DATA"] != nil
    static let store = testing ? UserDefaults(suiteName: "local.contrail.test")! : UserDefaults.standard
    /// The free sources. Test copies stay off the network unless told otherwise: CONTRAIL_FREE is a stand-in on this computer, or "real".
    enum Free { case real, standIn(URL), off }
    static let free: Free = {
        guard let v = ProcessInfo.processInfo.environment["CONTRAIL_FREE"] else { return testing ? .off : .real }
        if v == "real" { return .real }
        guard let u = URL(string: v), ["127.0.0.1", "localhost"].contains(u.host()) else { return .off }
        return .standIn(u)
    }()
}

/// The free radar network: when to look, and staying within its daily limit.
@MainActor @Observable final class RadarFeed {
    private(set) var on = Settings.store.object(forKey: "freeRadar") as? Bool ?? true
    private(set) var allowance = Allowance()
    private(set) var problem: Radar.Failure?
    /// When each flight was last looked for, so one that can't be seen isn't asked about every minute.
    private(set) var looked: [UUID: Date] = [:]
    private(set) var looking: UUID?
    @ObservationIgnored private var radar: Radar?

    init() {
        if let d = Settings.store.data(forKey: "radarAllowance"), let a = try? JSONDecoder().decode(Allowance.self, from: d) { allowance = a }
        let base: URL? = switch Settings.free { case .real: URL(string: "https://api.adsb.lol/"); case .standIn(let u): u.appending(path: "radar/"); case .off: nil }
        guard let base else { return }
        radar = Radar(base: base, allowed: { [weak self] in await self?.open ?? false }, asked: { [weak self] in await self?.count() })
    }
    var available: Bool { on && radar != nil }
    private var open: Bool { on && allowance.open(.now) }
    private func count() { allowance.add(.now); Settings.store.set(try? JSONEncoder().encode(allowance), forKey: "radarAllowance") }
    func turn(_ v: Bool) { on = v; Settings.store.set(v, forKey: "freeRadar"); looked = [:]; problem = nil }

    /// Several flights in the air at once share the day's allowance.
    func due(_ all: [Flight], now: Date) -> [Flight] {
        guard available else { return [] }
        let live = all.filter { $0.radarInterval(at: now) != nil }, share = Double(max(1, live.count))
        return live.filter { f in now.timeIntervalSince(max(looked[f.id] ?? .distantPast, f.track?.checked ?? .distantPast)) >= f.radarInterval(at: now)! * share }.sorted { $0.estimatedDeparture < $1.estimatedDeparture }
    }
    func follow(_ f: Flight) async -> Track? {
        guard let radar else { return nil }
        looked[f.id] = .now; looking = f.id; defer { looking = nil }
        do { let t = try await radar.follow(f); problem = nil; return t } catch { problem = error as? Radar.Failure ?? .offline; return nil }
    }
}

/// How airports around the world are running.
@MainActor @Observable final class AirportWatch {
    private(set) var all: [String: AirportStatus] = Dictionary(HubList.airports.map { ($0.code, AirportStatus(airport: $0)) }, uniquingKeysWith: { a, _ in a })
    private(set) var checked: Date?
    /// When the FAA last answered, and when FlightAware was last asked about the rest of the world.
    private(set) var faaAt: Date?
    private(set) var worldAt: Date?
    private(set) var loading = false
    private(set) var failed = false
    var region: WorldRegion?
    private(set) var starred = Set(Settings.store.stringArray(forKey: "starredAirports") ?? [])
    @ObservationIgnored private var world: [String: [AirportStatus.Issue]] = [:]

    func star(_ a: Airport) { if starred.remove(a.code) == nil { starred.insert(a.code) }; Settings.store.set(starred.sorted(), forKey: "starredAirports") }
    func age(_ now: Date) -> TimeInterval { checked.map { now.timeIntervalSince($0) } ?? .infinity }

    func refresh(also extra: [Airport] = []) async {
        guard !loading else { return }
        loading = true; defer { loading = false }
        var seen = Set<String>(); let list = (HubList.airports + extra + starred.compactMap(Airports.find)).filter { seen.insert($0.code).inserted }
        let a: AirportFeeds.Answer
        switch Settings.free {
        case .real: a = await AirportFeeds.fetch(list)
        case .standIn(let u): a = await AirportFeeds.fetch(list, faa: u.appending(path: "faa/"), weather: u.appending(path: "metar"))
        case .off: return
        }
        failed = a.issues == nil && a.reports == nil
        guard !failed else { return }
        if a.issues != nil { faaAt = .now }
        if let w = worldAt, Date.now.timeIntervalSince(w) > 3600 { world = [:]; worldAt = nil }
        var out: [String: AirportStatus] = [:]
        for code in Set(list.map(\.code)).union(a.issues.map { Array($0.keys) } ?? []) {
            guard let port = Airports.find(code) else { continue }
            var s = AirportStatus(airport: port); let old = all[code]
            s.issues = a.issues.map { $0[code] ?? [] } ?? old?.issues.filter { $0.source == .faa } ?? []
            // The FAA knows its own airports best. FlightAware fills in everywhere else.
            if s.issues.isEmpty, let w = world[code] { s.issues = w }
            // A report more than three hours old says nothing about now.
            s.report = (a.reports?[code] ?? (a.reports == nil ? old?.report : nil)).flatMap { Date.now.timeIntervalSince($0.at) < 3 * 3600 ? $0 : nil }
            s.runways = a.details[code]?.runways; s.deicing = a.details[code]?.deicing ?? false
            out[code] = s
        }
        withAnimation(.swap) { all = out; checked = .now }
    }
    /// What FlightAware says about the rest of the world, asked only when you tap because it's paid for.
    func add(world w: [String: [AirportStatus.Issue]]) {
        world = w; worldAt = .now; var out = all
        for (code, issues) in w { guard let a = Airports.find(code) else { continue }; var s = out[code] ?? AirportStatus(airport: a); if s.issues.isEmpty { s.issues = issues; out[code] = s } }
        withAnimation(.swap) { all = out }
    }

    /// What's going on at both ends that could hold a flight up. Fades out for flights further ahead, when it will have passed.
    func conditions(for f: Flight, now: Date) -> DelayModel.Conditions {
        let wait = f.estimatedDeparture.timeIntervalSince(now) / 3600, near = min(1, max(0, (7 - wait) / 4))
        guard near > 0 else { return .init() }
        let a = all[f.origin.code], b = all[f.destination.code]
        return .init(hold: max(a?.departureHold ?? 0, b?.arrivalHold ?? 0) * near, weather: max(a?.report?.trouble?.strength ?? 0, (b?.report?.trouble?.strength ?? 0) * 0.7) * near)
    }
}
