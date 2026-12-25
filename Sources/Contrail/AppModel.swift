import FlightCore
import MapKit
import SwiftUI

enum Tab: String, CaseIterable { case flights = "My Flights", friends = "Friends", passport = "Passport" }
/// The three reports that open from the Passport tab.
enum Report: String, Identifiable { case passport, delays, aircraft; var id: String { rawValue } }

@MainActor @Observable final class AppModel {
    private(set) var flights: [Flight] = []
    private(set) var friends: [Friend] = []
    var tab: Tab = .flights { didSet { adding = false; watching = false; stop = nil; selectedID = nil; airport = nil; friendID = nil; frameMap() } }
    var selectedID: UUID? { didSet { if selectedID != oldValue { airport = nil; frameMap() } } }
    /// The Airports page, with every airport's state on the globe.
    var watching = false { didSet { if watching != oldValue { frameMap() } } }
    /// The friend whose flights are open.
    var friendID: UUID? { didSet { if friendID != oldValue { frameMap() } } }
    /// Set while adding a flight for a friend rather than for you.
    private(set) var addingFor: UUID?
    var airport: Airport? {
        didSet {
            if airport != oldValue {
                loadAirportLayout(airport)
                frameMap()
            }
        }
    }
    var airportLayout: AirportLayout?
    var importSession: ImportSession?
    @ObservationIgnored private var layoutTask: Task<Void, Never>?
    var report: Report?
    var year: Int?
    var pastQuery = ""
    var searchingPast = false
    var focusPastSearch = 0
    var useMiles: Bool = Show.useMiles { didSet { Show.useMiles = useMiles } }
    var editing: Flight?
    var adding = false
    var message: String?
    var connecting = false
    var alerting = false
    /// The flight whose connection steps are open in the list.
    var stop: UUID?
    var reading = false
    var sharing = false
    let devices = DeviceSharing()
    let alerts = Alerts()
    let calendar = CalendarReader()
    @ObservationIgnored private var starLevels: [String: AirportStatus.Level] = [:]
    @ObservationIgnored private var starsAt: Date?
    /// Told whenever a flight may have changed, for the phone's Lock Screen and widgets.
    @ObservationIgnored var changed: () -> Void = {}
    /// Moves every half minute, for things that live outside the window.
    private(set) var clock = Date.now
    @ObservationIgnored private var busy: NSObjectProtocol?
    /// Wide windows only: the flights sit at the left instead of along the bottom.
    var atSide = Settings.store.bool(forKey: "atSide") { didSet { Settings.store.set(atSide, forKey: "atSide") } }
    var wide = true
    let live = LiveData()
    let radar = RadarFeed()
    let ports = AirportWatch()
    var camera: MapCameraPosition = .automatic
    #if os(macOS)
    @ObservationIgnored let glider = MapGlider()
    #endif
    /// The part of the map not covered by a panel, and the whole map's height.
    @ObservationIgnored var view = (open: CGSize(width: 700, height: 760), width: CGFloat(1024), height: CGFloat(768))
    private let file = LogbookFile(url: LogbookFile.defaultURL)
    private let friendsFile = FriendsFile()
    private let outcomeLog = DelayOutcomeLog(url: DelayOutcomeLog.defaultURL)
    private var canSave = true
    private var canSaveFriends = true

    init() {
        do { flights = SampleData.refresh(try file.load(), now: .now) } catch {
            // Keep the original file and start fresh instead of overwriting it.
            if error is LogbookFile.Failure { canSave = false; message = "\(error.localizedDescription) Changes won't be saved." }
            else if let kept = try? file.setAside() { message = "Your logbook couldn't be read. The original was kept as \(kept.lastPathComponent)." }
            else { canSave = false; message = "Your logbook couldn't be read, so changes won't be saved." }
        }
        if canSave { devices.start(with: flights) }
        do { friends = try friendsFile.load() } catch { canSaveFriends = false; message = message ?? "Your friends’ flights couldn’t be read, so changes to them won’t be saved." }
        let args = ProcessInfo.processInfo.arguments // used for screenshots during development
        if let i = args.firstIndex(of: "--tab"), i + 1 < args.count, let t = Tab(rawValue: args[i + 1]) { tab = t }
        if args.contains("--add") { adding = true }
        if args.contains("--airports") { watching = true }
        if let i = args.firstIndex(of: "--region"), i + 1 < args.count { ports.region = WorldRegion(rawValue: args[i + 1]) }
        if let i = args.firstIndex(of: "--friend"), i + 1 < args.count { friendID = friends.first { $0.firstName == args[i + 1] }?.id }
        if args.contains("--connect") { connecting = true }
        if let i = args.firstIndex(of: "--open"), i + 1 < args.count { selectedID = flights.first { $0.number == args[i + 1] }?.id }
        if let i = args.firstIndex(of: "--airport"), i + 1 < args.count {
            let a = Airports.find(args[i + 1])
            airport = a
            loadAirportLayout(a)
        }
        if let i = args.firstIndex(of: "--report"), i + 1 < args.count { report = Report(rawValue: args[i + 1]) }
        if let i = args.firstIndex(of: "--year"), i + 1 < args.count, let y = Int(args[i + 1]) { year = y }
        if args.contains("--alerts") { alerting = true }
        if args.contains("--calendar") { reading = true }
        if args.contains("--devices") { sharing = true }
        if let i = args.firstIndex(of: "--ics"), i + 1 < args.count, let t = try? String(contentsOfFile: args[i + 1], encoding: .utf8) { calendar.show(ICS.events(t).compactMap(\.flight), having: flights); reading = true }
        frameMap()
        alerts.open = { [weak self] id in guard let self else { return }; if let a = id.airportCode.flatMap(Airports.find) { show(a); return }; guard let f = find(id) else { return }; tab = owner(id) == nil ? .flights : .friends; open(f) }
        remind()
        // Runs for as long as the app does, so alerts keep coming with the window closed.
        Task { [weak self] in while let self { await refresh(); await follow(); try? await Task.sleep(for: .seconds(60)) } }
        Task { [weak self] in while let self { await track(); try? await Task.sleep(for: .seconds(15)) } }
        Task { [weak self] in while let self { await watchAirports(); try? await Task.sleep(for: .seconds(30)) } }
        Task { [weak self] in while let self { await share(); try? await Task.sleep(for: .seconds(30)) } }
        Task { [weak self] in while let self { clock = .now; stayAwake(); changed(); try? await Task.sleep(for: .seconds(30)) } }
    }

    /// The flight to show in the menu bar: within a day of leaving, or on its way.
    var next: Flight? { upcoming(clock).first { !$0.cancelled && $0.estimatedDeparture.timeIntervalSince(clock) < 86_400 } }
    /// True for flights you reach from another one, where there's nothing to leave home for.
    func connects(_ f: Flight) -> Bool { Trips.group(flights.filter { !$0.cancelled }).contains { $0.dropFirst().contains { $0.id == f.id } } }
    func following(_ f: Flight) -> Flight? { Trips.group(flights.filter { !$0.cancelled }).lazy.compactMap { t in t.firstIndex { $0.id == f.id }.flatMap { $0 + 1 < t.count ? t[$0 + 1] : nil } }.first }
    /// Days until you leave the place a flight takes you, if a later flight says so.
    func stay(after f: Flight) -> Double? { flights.filter { !$0.cancelled && $0.origin == f.destination && $0.scheduledDeparture > f.scheduledArrival }.map { $0.scheduledDeparture.timeIntervalSince(f.scheduledArrival) / 86_400 }.min() }
    /// One round of every check that's due.
    func look() async { await refresh(); await track(); await watchAirports() }
    func remind() { alerts.plan(flights, now: .now) }
    private func follow() async {
        let new = await calendar.news(having: flights); guard !new.isEmpty else { return }
        add(new); for f in new { alerts.tell([.init(.airport, "Added from your calendar", "\(f.designator), \(f.origin.city) to \(f.destination.city).")], about: f.id) }
    }
    /// Asks macOS not to slow the app down while there's a flight to watch.
    private func stayAwake() {
        let need = alerts.on && (live.on || radar.available) && next != nil
        if need, busy == nil { busy = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching your flight") }
        else if !need, let b = busy { ProcessInfo.processInfo.endActivity(b); busy = nil }
    }

    var selected: Flight? { find(selectedID) }
    func find(_ id: UUID?) -> Flight? { guard let id else { return nil }; return flights.first { $0.id == id } ?? friends.lazy.flatMap(\.flights).first { $0.id == id } }
    /// The friend a flight belongs to, or nil for your own.
    func owner(_ id: UUID) -> Friend? { friends.first { $0.flights.contains { $0.id == id } } }
    var friend: Friend? { friends.first { $0.id == friendID } }
    /// The list a new flight would join.
    var joining: [Flight] { friends.first { $0.id == addingFor }?.flights ?? flights }
    var hasSamples: Bool { flights.contains { $0.isSample == true } }
    func upcoming(_ now: Date) -> [Flight] { flights.filter { !$0.isOver(now) }.sorted { $0.scheduledDeparture < $1.scheduledDeparture } }
    func past(_ now: Date) -> [Flight] { flights.filter { $0.isOver(now) }.sorted { $0.scheduledDeparture > $1.scheduledDeparture } }

    /// Flights drawn on the map: the open one, your history, or the next one and any that connect to it.
    func onMap(_ now: Date) -> [Flight] {
        if airport != nil { return [] }
        if let s = selected { return [s] }
        if watching { return [] }
        if tab == .friends {
            // One friend's next trip, or everyone who's flying now or next.
            if let f = friend { return Trips.group(f.flights.filter { !$0.isOver(now) }).first ?? [] }
            let next = friends.compactMap { $0.flights.filter { !$0.isOver(now) && !$0.cancelled }.min { $0.scheduledDeparture < $1.scheduledDeparture } }
            let up = next.filter { $0.isMoving(now) }; return up.isEmpty ? Array(next.sorted { $0.scheduledDeparture < $1.scheduledDeparture }.prefix(1)) : up
        }
        if tab == .passport { return past(now).filter { !$0.cancelled && (year == nil || $0.year == year) } }
        return Trips.group(upcoming(now)).first ?? []
    }
    func show(_ a: Airport?) { withAnimation(.panel) { airport = a } }
    private func loadAirportLayout(_ a: Airport?) {
        layoutTask?.cancel()
        guard let a else { airportLayout = nil; return }
        let bundled = AirportLayout.bundled(a.code)
        airportLayout = bundled
        if bundled?.gates?.isEmpty == false { return }
        layoutTask = Task { [weak self] in
            let fetched = await AirportMap.load(a)
            guard !Task.isCancelled, let self, self.airport?.code == a.code else { return }
            if let fetched, fetched != self.airportLayout {
                self.airportLayout = fetched
                self.frameMap(seconds: 0.9)
            }
        }
    }
    func importText(_ text: String) {
        importSession = ImportSession.from(text: text, existing: joining); importSession?.friend = addingFor
    }
    func paste(_ text: String, for friend: UUID) { addingFor = friend; importText(text) }
    func openPasteImport() {
        importSession = ImportSession(source: "Paste", pasteMode: true); importSession?.friend = addingFor
    }
    func importFile(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            if text.contains("BEGIN:VCALENDAR") {
                calendar.show(ICS.events(text).compactMap(\.flight), having: flights)
                reading = true
                return
            }
            importSession = ImportSession.from(text: text, existing: joining); importSession?.friend = addingFor
        } catch {
            message = "Couldn't read that file. \(error.localizedDescription)"
        }
    }
    func open(_ f: Flight) { withAnimation(.panel) { selectedID = f.id } }
    func searchPast(_ query: String? = nil) {
        report = nil
        if tab != .passport { tab = .passport }
        else { adding = false; selectedID = nil; airport = nil }
        if let query { pastQuery = query }
        searchingPast = true
        focusPastSearch += 1
    }
    func startAdding(for friend: UUID? = nil) { addingFor = friend; withAnimation(.swap) { selectedID = nil; airport = nil; watching = false; adding = true } }
    func stopAdding() { withAnimation(.swap) { adding = false } }
    func finishAdding(_ f: Flight) { if let w = addingFor { add([f], to: w) } else { save(f) }; withAnimation(.panel) { adding = false; selectedID = f.id } }
    func watch() { withAnimation(.panel) { if watching, airport == nil, selectedID == nil { watching = false } else { adding = false; selectedID = nil; airport = nil; watching = true } } }
    func close() { withAnimation(.panel) { selectedID = nil } }
    func save(_ f: Flight) {
        if owner(f.id) != nil { put(f); keepFriends(); return }
        if let i = flights.firstIndex(where: { $0.id == f.id }) { flights[i] = f } else { flights.append(f) }
        persist()
    }
    /// Puts a changed flight back where it came from.
    private func put(_ f: Flight) {
        if let i = flights.firstIndex(where: { $0.id == f.id }) { flights[i] = f; return }
        for k in friends.indices { if let i = friends[k].flights.firstIndex(where: { $0.id == f.id }) { friends[k].flights[i] = f } }
    }
    // MARK: Friends

    func befriend(_ name: String) { let f = Friend(name: name, tint: ((friends.map(\.tint).max() ?? -1) + 1) % 8); withAnimation(.swap) { friends.append(f); friendID = f.id }; keepFriends() }
    func rename(_ id: UUID, _ name: String) { if let i = friends.firstIndex(where: { $0.id == id }) { friends[i].name = name; keepFriends() } }
    func unfriend(_ id: UUID) { withAnimation(.swap) { if owner(selectedID ?? UUID())?.id == id { selectedID = nil }; friendID = nil; friends.removeAll { $0.id == id } }; keepFriends() }
    func add(_ new: [Flight], to id: UUID) {
        guard let i = friends.firstIndex(where: { $0.id == id }) else { return }
        // Their booking codes and seats are theirs.
        friends[i].flights += new.map { var f = $0; f.bookingCode = nil; f.seat = nil; f.notes = nil; return f }; keepFriends(); Task { await track() }
    }
    private func keepFriends(frame: Bool = true) {
        if frame { frameMap() }
        guard canSaveFriends else { return }
        do { try friendsFile.save(friends) } catch { message = "Couldn’t save your friends’ flights. \(error.localizedDescription)" }
    }

    // MARK: Free sources

    /// Looks for flights on the free radar. `only` asks about one right away.
    func track(only: Flight? = nil) async {
        for f in only.map({ [$0] }) ?? radar.due(flights + friends.flatMap(\.flights), now: .now) {
            guard let t = await radar.follow(f) else { continue }
            // It may have been edited or deleted while the answer was on its way.
            guard let old = find(f.id), old.sameness == f.sameness, old.destination == f.destination else { continue }
            let now = Date.now, mine = owner(f.id) == nil; var new = old; new.learn(t, now: now)
            let news = News.changes(from: old, to: &new, now: now)
            withAnimation(.swap) { put(new) }
            if mine {
                persist(frame: false); alerts.tell(news, about: f.id)
                if old.phase(at: now) != .arrived, new.phase(at: now) == .arrived { outcomeLog.record(flight: new, now: now) }
            } else { keepFriends(frame: false) }
        }
    }
    /// Checks on airports often while you're looking at them, and now and then on the day of a flight.
    private func watchAirports() async {
        let now = Date.now, soon = flights.filter { !$0.isOver(now) && !$0.cancelled && $0.estimatedDeparture.timeIntervalSince(now) < 86_400 }
        if ports.age(now) > (watching || airport != nil ? 300 : alerts.on && !ports.starred.isEmpty ? 900 : soon.isEmpty ? .infinity : 1200) { await ports.refresh(also: soon.flatMap { [$0.origin, $0.destination] } + [airport].compactMap { $0 }) }
        tellStars()
        // Written down once, while nobody knows yet how it will turn out.
        for f in flights where Outlook.due(f, now: now) && ports.checked != nil {
            let c = ports.conditions(for: f, now: now), o = await Task.detached { Outlook(f, conditions: c, now: now) }.value
            if var g = flights.first(where: { $0.id == f.id }) { g.outlook = o; put(g); persist(frame: false) }
        }
    }
    /// Says so when an airport you've starred gets into trouble, and when it's over.
    private func tellStars() {
        guard alerts.on, let at = ports.checked, at != starsAt else { return }; starsAt = at
        for code in ports.starred { guard let s = ports.all[code] else { continue }
            let old = starLevels[code]; starLevels[code] = s.level; guard let old, old != s.level else { continue }
            if s.level >= .minor, s.level > old, let i = s.worst { alerts.tell([.init(.airport, "\(i.title) at \(code)", [i.meaning, i.reason].compactMap { $0 }.joined(separator: ". "))], about: UUID(airport: code)) }
            else if old >= .minor, s.level < .minor { alerts.tell([.init(.airport, "\(s.airport.city) Is Moving Again", "\(code) has no reported delays now.")], about: UUID(airport: code)) }
        }
    }
    func checkAirports() async { await ports.refresh(also: [airport].compactMap { $0 }) }
    func checkWorld() async { do { ports.add(world: try await live.worldDelays()) } catch { message = error.localizedDescription } }
    /// Checks every flight that's due, one after another. `only` asks about one flight right away.
    func refresh(only: Flight? = nil) async {
        if let only, radar.available, only.radarInterval(at: .now) != nil { await track(only: only) }
        guard live.on else { if let only, !radar.available || only.radarInterval(at: .now) == nil { connecting = true }; return }
        // Friends' flights are only paid for when you ask.
        if let only, owner(only.id) != nil {
            switch await live.refresh(only) { case .success(let new): if var g = find(only.id), g.mergeLive(from: new, fetchedFrom: only) { withAnimation(.swap) { put(g) }; keepFriends(frame: false) }; case .failure(let e): message = e.localizedDescription }
            return
        }
        let now = Date.now, due = only.map { [$0] } ?? flights.filter { $0.needsCheck(at: now) && !live.resting($0, now) }.sorted { $0.scheduledDeparture < $1.scheduledDeparture }
        for f in due {
            let r = await live.refresh(f)
            // It may have been edited or deleted while the answer was on its way.
            guard let i = flights.firstIndex(where: { $0.id == f.id }) else { continue }
            switch r {
            case .success(let new):
                let old = flights[i]
                var merged = old
                guard merged.mergeLive(from: new, fetchedFrom: f) else { continue }
                let now = Date.now
                var news = News.changes(from: old, to: &merged, now: now)
                let before = flights; withAnimation(.swap) { flights[i] = merged }; persist(frame: false)
                if old.phase(at: now) != .arrived, merged.phase(at: now) == .arrived { outcomeLog.record(flight: merged, now: now) }
                for t in Trips.group(before.filter { !$0.cancelled }) { for (a, b) in zip(t, t.dropFirst()) where a.id == f.id || b.id == f.id {
                    if let n = News.connection(was: (a, b), now: (a.id == f.id ? merged : a, b.id == f.id ? merged : b)), merged.phase(at: now) != .arrived { news.append(n) }
                } }
                alerts.tell(news, about: f.id)
            case .failure(let e): if only != nil { message = e.localizedDescription }; if e == .badKey || e == .spent || e == .offline { return }
            }
        }
    }
    func delete(_ f: Flight) {
        if selectedID == f.id { selectedID = nil }
        if let w = owner(f.id), let i = friends.firstIndex(where: { $0.id == w.id }) { friends[i].flights.removeAll { $0.id == f.id }; keepFriends(); return }
        flights.removeAll { $0.id == f.id }; persist()
    }
    func add(_ new: [Flight]) { flights += new; persist() }
    func loadSamples() { flights.removeAll { $0.isSample == true }; add(SampleData.flights(now: .now)) }
    func removeSamples() { selectedID = nil; flights.removeAll { $0.isSample == true }; persist() }

    private func persist(frame: Bool = true) {
        if frame { frameMap() }
        remind(); changed()
        guard canSave else { return }
        do { try file.save(flights) } catch { message = "Couldn't save your logbook. \(error.localizedDescription)" }
        devices.note(flights)
    }
    /// Brings in what your other devices changed, and leaves them what changed here.
    func share() async {
        guard canSave, devices.on else { return }
        devices.note(flights)
        guard let new = await devices.sync() else { return }
        // Anything that changed here in the meantime goes in on the next round.
        let mine = Dictionary(flights.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), count = flights.count
        let list = new.map { n in mine[n.id].map { SharedFlights.plain($0) == n ? $0 : n } ?? n } + flights.filter { $0.isSample == true }
        withAnimation(.swap) { flights = list; if let s = selectedID, find(s) == nil { selectedID = nil } }
        persist(frame: count != list.count && selected == nil)
    }

    /// About as far out as the map goes on a phone, in meters. Less toward the poles.
    private static func reach(_ latitude: Double) -> Double { max(12_000_000, 23_800_000 - max(0, abs(latitude) - 48.5) * 445_000) }
    /// Turns the globe to face the routes in view, close enough to fill the space beside the panel. It takes its time, long after the sheet has settled.
    func frameMap(nudge: Bool = false, seconds: Double = 2.2) {
        let target: MapShot
        if let a = airport {
            if let layout = airportLayout, layout.code == a.code, !layout.allPoints.isEmpty {
                let pts = layout.allPoints
                let m = Geo.middle(of: pts) ?? a.coordinate
                let lens = tan(15 * Double.pi / 180) / Double(max(120, view.height / 2))
                let w = max(90, Double(view.open.width) / 2 - 48) * lens
                let h = max(90, Double(view.open.height) / 2 - 58) * lens
                let far = min(9_000, max(3_200, Geo.cameraDistance(toSee: pts, from: m, halfWidth: w, halfHeight: h)))
                target = MapShot(m, distance: far)
            } else {
                target = MapShot(a.coordinate, distance: 6_500)
            }
        } else if watching, selected == nil {
            let v = ports.region?.view ?? (center: GeoPoint(latitude: 38, longitude: -62), km: 16_000)
            target = MapShot(v.center, distance: v.km * 1000 * max(1, 620 / Double(max(200, min(view.open.width, view.open.height * 1.3)))))
        } else {
            let now = Date.now, flat = Settings.store.bool(forKey: "flatMap"), tall = !wide && view.height > view.open.width, limit = flat ? 38_000_000.0 : 23_000_000
            // Leave room at the edges for the city names and weather.
            let sky = Settings.store.bool(forKey: "mapWeather")
            let lens = tan(15 * Double.pi / 180) / Double(view.height / 2), side = (selected != nil || tall && tab != .passport ? 95.0 : wide || tab == .passport ? 35 : 66) + (sky ? 50 : 0) + (wide && !atSide ? 35 : 0)
            let w = max(110, Double(view.open.width) / 2 - side) * lens, h = max(120, Double(view.open.height) / 2 - 80) * lens
            #if os(macOS)
            let top = { [view] in min(limit, Geo.ceiling(at: $0, width: view.width, height: view.height)) }
            #endif
            func path(_ f: Flight) -> [GeoPoint] { [0, 0.25, 0.5, 0.75, 1].map { Geo.interpolate(f.origin.coordinate, f.destination.coordinate, $0) } }
            func fit(_ p: [GeoPoint]) -> (center: GeoPoint, far: Double)? {
                if flat { return Geo.flatCamera(toSee: p, halfWidth: w, halfHeight: h).map { ($0.center, $0.distance) } }
                // Past about 65° around the globe, a place is edge-on or out of sight.
                guard let m = Geo.middle(of: p) else { return nil }
                #if os(macOS)
                return Geo.standpoint(toSee: p, from: m, halfWidth: w, halfHeight: h, ceiling: top).map { ($0.center, $0.distance) } ?? (m, .infinity)
                #else
                if p.contains(where: { Geo.angle(m, $0) > 1.13 }) { return (m, .infinity) }
                let far = Geo.cameraDistance(toSee: p, from: m, halfWidth: w, halfHeight: h)
                guard tall else { return (m, far) }
                // Measured on a phone: from high up, the more of a tall screen the box covers, the wider the map's lens gets and the closer its camera is than it says.
                let c = Double(max(0, 1 - view.open.height / view.height)), k = 1 + 0.645 * c + 1.165 * c * c
                return (m, min(far, Geo.cameraDistance(toSee: p, from: m, halfWidth: w * k, halfHeight: h * k) + 4_300_000 * c))
                #endif
            }
            var points: [GeoPoint] = []
            // A trip that wraps around the globe can't be seen at once, least of all on the flat map, so stop at the legs that fit in the open part.
            for f in onMap(now) {
                let more = points + path(f)
                if !points.isEmpty, tab != .passport, (fit(more)?.far ?? .infinity) > limit { break }
                points = more
            }
            if let f = selected, let p = f.inboundPlane(now) { points.append(p.point) }
            if let t = selected?.track { points += stride(from: 0, to: t.points.count, by: 8).map { t.points[$0].place } }
            var shot = fit(points)
            // When the map can't back up far enough for the whole crossing, keep the end that matters in sight: where you leave, then the plane, then where you land.
            #if os(macOS)
            if !flat, let f = selected ?? (tab == .passport ? nil : onMap(now).first), (shot?.far ?? .infinity) > limit {
                let a = f.origin.coordinate, b = f.destination.coordinate
                func sees(_ p: GeoPoint, _ k: Double) -> Bool { let c = Geo.interpolate(a, b, k); return Geo.angle(c, p) <= 1.13 && Geo.cameraDistance(toSee: [p], from: c, halfWidth: w, halfHeight: h) <= top(c.latitude) }
                let near = stride(from: 0.5, to: 0.02, by: -0.02).first { sees(a, $0) } ?? 0.02, last = stride(from: 0.5, to: 0.98, by: 0.02).first { sees(b, $0) } ?? 0.98
                let c = Geo.interpolate(a, b, min(last, max(near, PositionEstimator.estimate(for: f, now: now).progress))); shot = (c, top(c.latitude))
            }
            #else
            if tall, !flat, let f = selected ?? (tab == .passport ? nil : onMap(now).first), (shot?.far ?? .infinity) > Self.reach(shot?.center.latitude ?? 0) {
                let near = min(0.5, 0.24 / max(0.24, Geo.angle(f.origin.coordinate, f.destination.coordinate)))
                let c = Geo.interpolate(f.origin.coordinate, f.destination.coordinate, min(1 - near, max(near, PositionEstimator.estimate(for: f, now: now).progress))); shot = (c, Self.reach(c.latitude))
            }
            #endif
            let far = points.isEmpty ? min(limit, 9_000_000 * max(1, 900 / Double(max(200, view.open.width)))) : min(limit, max(250_000, shot?.far ?? limit))
            var center = shot?.center ?? GeoPoint(latitude: 40, longitude: -95)
            #if os(macOS)
            // Names stick out to the right, where the map's buttons are, so leave more room there than beside the panel.
            if !flat, wide, atSide, selected != nil, !points.isEmpty { center.longitude = Geo.move(center, bearing: 90, km: 20 * lens * far / 1000).longitude }
            #endif
            target = MapShot(center, distance: far)
        }
        if nudge {
            // Step away first, so the map lays its markers out again even when the target hasn't changed.
            camera = .automatic
            Task { try? await Task.sleep(for: .milliseconds(80)); look(at: target, seconds: seconds) }
        } else { look(at: target, seconds: seconds) }
    }
    private func look(at shot: MapShot, seconds: Double) {
        #if os(macOS)
        // Until the first frame is set, a map you've dragged still counts as yours.
        var taken = false
        glider.go(to: shot, seconds: seconds) { [weak self] p in
            guard let self, !(taken && camera.positionedByUser) else { return false }
            taken = true; camera = p; return true
        }
        #else
        withAnimation(.smooth(duration: seconds)) { camera = .camera(MapCamera(centerCoordinate: shot.center.cl, distance: shot.distance)) }
        #endif
    }
}

extension Flight {
    func isOver(_ now: Date) -> Bool { cancelled ? scheduledDeparture < now : phase(at: now) == .arrived }
    /// Where the plane that will fly this flight is now, until it reaches the gate.
    func inboundPlane(_ now: Date) -> (point: GeoPoint, heading: Double, flying: Bool)? {
        guard phase(at: now) == .scheduled, let leg = inbound.first(where: { $0.estimatedArrival > now }) else { return nil }
        let e = PositionEstimator.estimate(origin: leg.origin, destination: leg.destination, departure: leg.estimatedDeparture, arrival: leg.estimatedArrival, now: now)
        return (e.point, e.heading, e.progress > 0)
    }
}

extension GeoPoint { var cl: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) } }
