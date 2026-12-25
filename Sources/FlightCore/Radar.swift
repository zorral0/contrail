import Foundation

/// Where a plane has really been: a thinned-out line of radar points. From adsb.lol, whose data is open (ODbL), so it can stay in the logbook.
public struct Track: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        public var at: Date, place: GeoPoint, feet, kmh: Double
        public init(at: Date, place: GeoPoint, feet: Double, kmh: Double) { self.at = at; self.place = place; self.feet = feet; self.kmh = kmh }
        /// To the second, about ten meters, and whole feet: as fine as it's written down.
        var tidy: Point { func r(_ x: Double) -> Double { (x * 10_000).rounded() / 10_000 }; return .init(at: Date(timeIntervalSince1970: at.timeIntervalSince1970.rounded(.down)), place: .init(latitude: r(place.latitude), longitude: r(place.longitude)), feet: feet.rounded(.down), kmh: kmh.rounded(.down)) }
    }
    /// The transponder's own number, which stays with the plane.
    public var hex: String
    public var registration, type: String?
    public var points: [Point]
    public var tookOff, landed: Date?
    public var heading: Double?
    /// When radar was last asked, and when the whole path was last fetched.
    public var checked: Date, traced: Date?
    public init(hex: String, registration: String? = nil, type: String? = nil, points: [Point] = [], tookOff: Date? = nil, landed: Date? = nil, heading: Double? = nil, checked: Date, traced: Date? = nil) {
        self.hex = hex; self.registration = registration; self.type = type; self.points = points; self.tookOff = tookOff; self.landed = landed; self.heading = heading; self.checked = checked; self.traced = traced
    }

    public var position: LiveStatus.Position? {
        points.last.map { .init(point: $0.place, heading: heading, altitudeFeet: $0.feet, speedKmh: $0.kmh, at: $0.at) }
    }
    /// The path cut wherever radar lost sight of the plane for a while, as happens over oceans.
    public var stretches: [[Point]] {
        var out: [[Point]] = []
        for p in points { if let last = out.last?.last, p.at.timeIntervalSince(last.at) < 1500 { out[out.count - 1].append(p) } else { out.append([p]) } }
        return out
    }
    func phase(at now: Date) -> FlightPhase? {
        if let l = landed { return now.timeIntervalSince(l) > 900 ? .arrived : now >= l ? .taxiingIn : .airborne }
        guard let last = points.last, now.timeIntervalSince(last.at) < 3600 else { return nil }
        return tookOff != nil || last.feet > 500 ? .airborne : nil
    }

    /// Drops points that lie on the line between their neighbors, keeping turns, climbs and gaps.
    public static func thin(_ p: [Point], to limit: Int = 160) -> [Point] {
        guard p.count > limit else { return p }
        var tolerance = 0.4, out = p
        while out.count > limit, tolerance < 80 { out = pass(p, tolerance); tolerance *= 1.6 }
        return out
    }
    private static func pass(_ p: [Point], _ tolerance: Double) -> [Point] {
        var keep = [Bool](repeating: false, count: p.count); keep[0] = true; keep[p.count - 1] = true
        var work = [(0, p.count - 1)]
        while let (a, b) = work.popLast() {
            guard b - a > 1 else { continue }
            var far = 0.0, at = a
            let span = p[b].at.timeIntervalSince(p[a].at)
            for i in (a + 1)..<b {
                // Compare with where, and how high, it would be if it had flown straight from one to the other.
                let share = span > 0 ? p[i].at.timeIntervalSince(p[a].at) / span : 0
                let line = Geo.interpolate(p[a].place, p[b].place, share)
                let off = max(Geo.distanceKm(line, p[i].place), abs(p[a].feet + (p[b].feet - p[a].feet) * share - p[i].feet) / 900)
                if off > far { far = off; at = i }
            }
            if far > tolerance { keep[at] = true; work.append((a, at)); work.append((at, b)) }
        }
        return p.indices.filter { keep[$0] }.map { p[$0] }
    }
}

/// Written as one short line of text, so a logbook with hundreds of paths stays small and readable.
extension Track: Codable {
    private enum Key: String, CodingKey { case hex, registration, type, path, tookOff, landed, heading, checked, traced }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        hex = try c.decode(String.self, forKey: .hex); registration = try c.decodeIfPresent(String.self, forKey: .registration); type = try c.decodeIfPresent(String.self, forKey: .type)
        tookOff = try c.decodeIfPresent(Date.self, forKey: .tookOff); landed = try c.decodeIfPresent(Date.self, forKey: .landed); heading = try c.decodeIfPresent(Double.self, forKey: .heading)
        checked = try c.decode(Date.self, forKey: .checked); traced = try c.decodeIfPresent(Date.self, forKey: .traced)
        points = try c.decode(String.self, forKey: .path).split(separator: " ").compactMap { s in
            let v = s.split(separator: ",").compactMap { Double($0) }
            return v.count == 5 ? Point(at: Date(timeIntervalSince1970: v[0]), place: .init(latitude: v[1], longitude: v[2]), feet: v[3], kmh: v[4]) : nil
        }
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(hex, forKey: .hex); try c.encodeIfPresent(registration, forKey: .registration); try c.encodeIfPresent(type, forKey: .type)
        try c.encodeIfPresent(tookOff, forKey: .tookOff); try c.encodeIfPresent(landed, forKey: .landed); try c.encodeIfPresent(heading, forKey: .heading)
        try c.encode(checked, forKey: .checked); try c.encodeIfPresent(traced, forKey: .traced)
        func short(_ x: Double) -> String { String((x * 10_000).rounded() / 10_000) }
        try c.encode(points.map { "\(Int($0.at.timeIntervalSince1970)),\(short($0.place.latitude)),\(short($0.place.longitude)),\(Int($0.feet)),\(Int($0.kmh))" }.joined(separator: " "), forKey: .path)
    }
}

extension Flight {
    /// Names this flight may use on the radio, likeliest first. Regional partners fly under their own.
    public var callsigns: [String] {
        let digits = String(number.drop { $0 == "0" })
        guard !digits.isEmpty else { return [] }
        var out: [String] = []
        // FlightAware's own id starts with the name it's tracking.
        if let id = live?.id.split(separator: "-").first.map(String.init), id.count >= 4, id.contains(where: \.isLetter), id.contains(where: \.isNumber) { out.append(id.uppercased()) }
        if let icao = Airlines.find(airlineCode)?.icao, !icao.isEmpty { out.append(icao + digits) }
        let partners: [String: [String]] = ["AC": ["JZA", "ROU"], "WS": ["WEN"], "UA": ["SKW", "RPA", "GJS"], "DL": ["EDV", "SKW", "RPA"], "AA": ["ENY", "JIA", "RPA", "SKW"], "AS": ["QXE", "SKW"], "LH": ["CLH"], "KL": ["KLC"], "BA": ["CFE"], "IB": ["ANE", "IBS"], "QF": ["QLK"]]
        if digits.count >= 3 { out += (partners[airlineCode.uppercased()] ?? []).map { $0 + digits } }
        var seen = Set<String>(); return out.filter { seen.insert($0).inserted }
    }

    /// The best radar position there is, from either source.
    public var position: LiveStatus.Position? { isSample == true ? nil : [live?.position, track?.position].compactMap { $0 }.max { $0.at < $1.at } }

    /// Seconds to wait between looks at the free radar, or nil when there's nothing to see.
    public func radarInterval(at now: Date) -> TimeInterval? {
        guard isSample != true, !cancelled, track?.landed == nil, live?.reachedGate == nil, !callsigns.isEmpty || !tail.isEmpty else { return nil }
        guard now > estimatedDeparture - 900, now < max(estimatedArrival, scheduledArrival) + 3 * 3600 else { return nil }
        guard let t = track, let last = t.points.last else { return now.timeIntervalSince(estimatedDeparture) < 3600 ? 180 : 600 }
        // Often near the ground, where things change, and rarely once it's out of range.
        if now.timeIntervalSince(last.at) > 900 { return 420 }
        return last.feet < 20_000 ? 60 : 150
    }
    public func needsRadar(at now: Date) -> Bool { radarInterval(at: now).map { now.timeIntervalSince(track?.checked ?? .distantPast) >= $0 } ?? false }

    /// True where this flight could be, so another plane with a similar name is never mistaken for it.
    func couldBe(at p: GeoPoint, _ now: Date) -> Bool {
        let whole = distanceKm, a = Geo.distanceKm(origin.coordinate, p), b = Geo.distanceKm(p, destination.coordinate)
        if a + b > whole * 1.35 + 250 { return false }
        // It can't have gone further than its time in the air allows.
        return a < max(60, now.timeIntervalSince(scheduledDeparture - 900) / 3600 * 1150)
    }

    /// Takes in what radar saw. The airline's own times win when there are any.
    public mutating func learn(_ t: Track, now: Date) {
        let old = track; track = t
        if let r = t.registration, !r.isEmpty, tail.isEmpty || live == nil { tail = r }
        if let k = t.type.map(AircraftTypes.name), !k.isEmpty, aircraft.isEmpty || live == nil { aircraft = k }
        if let l = live, now.timeIntervalSince(l.checked) < 3600 { return }
        let taxi = PositionEstimator.taxi(for: blockMinutes * 60)
        func minute(_ d: Date) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded() * 60) }
        if let off = t.tookOff { estimatedDeparture = minute(off - taxi.out) }
        if let on = t.landed { estimatedArrival = minute(on + taxi.in) }
        else if let eta = t.arrival(at: destination, now: now) {
            let new = minute(eta + taxi.in)
            // A minute either way is noise, so leave the clock on the wall alone.
            if old?.tookOff == nil || abs(new.timeIntervalSince(estimatedArrival)) >= 120 { estimatedArrival = max(new, estimatedDeparture + 600) }
        }
    }
}

extension Track {
    /// When it should touch down, from how far it has left to go and how fast it's going.
    func arrival(at to: Airport, now: Date) -> Date? {
        guard landed == nil, let p = points.last, p.feet > 1500, now.timeIntervalSince(p.at) < 3600 else { return nil }
        let left = Geo.distanceKm(p.place, to.coordinate), slow = min(left, 230)
        // Still climbing: it will speed up. Descending into an airport averages far less than cruise.
        let cruise = p.feet > 24_000 ? max(500, p.kmh) : max(780, p.kmh)
        return p.at + ((left - slow) / cruise + slow / 460) * 3600 + 180
    }
}

/// Live positions and flown paths from adsb.lol, a volunteer radar network that's free and needs no key.
/// Only a flight's radio name or a plane's number is ever sent.
public actor Radar {
    public enum Failure: Error, Equatable { case offline, resting, odd }
    /// One plane, seen just now.
    public struct Sighting: Sendable, Hashable {
        public let hex: String, callsign, registration, type: String?
        public let point: Track.Point, heading: Double?, ground: Bool
        public var position: LiveStatus.Position { .init(point: point.place, heading: heading, altitudeFeet: point.feet, speedKmh: point.kmh, at: point.at) }
    }
    struct Raw: Sendable, Equatable { var at: Date, place: GeoPoint, feet: Double?, kmh: Double, newLeg: Bool, callsign: String? }

    private let base: URL, session: URLSession
    private let allowed: @Sendable () async -> Bool, asked: @Sendable () async -> Void
    private var wait = Date.distantPast, last = Date.distantPast
    public init(base: URL = URL(string: "https://api.adsb.lol/")!, session: URLSession = .shared, allowed: @escaping @Sendable () async -> Bool, asked: @escaping @Sendable () async -> Void) {
        self.base = base; self.session = session; self.allowed = allowed; self.asked = asked
    }

    private func get(_ path: String) async throws -> Data? {
        guard Date.now >= wait, await allowed() else { throw Failure.resting }
        // One question a second is plenty, and polite.
        let gap = 1 - Date.now.timeIntervalSince(last); last = .now + max(0, gap)
        if gap > 0 { try await Task.sleep(for: .seconds(gap)) }
        var r = URLRequest(url: base.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.setValue("Contrail/0.1 (personal flight tracker)", forHTTPHeaderField: "User-Agent")
        await asked()
        guard let (data, reply) = try? await session.data(for: r), let http = reply as? HTTPURLResponse else { throw Failure.offline }
        switch http.statusCode {
        case 200: return data
        case 404: return nil
        case 429: wait = .now + min(6 * 3600, max(60, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 180)); throw Failure.resting
        default: throw Failure.odd
        }
    }
    public func planes(callsign: String) async throws -> [Sighting] { try await get("v2/callsign/\(callsign)").map(Self.sightings) ?? [] }
    public func planes(registration: String) async throws -> [Sighting] { try await get("v2/reg/\(registration)").map(Self.sightings) ?? [] }
    public func planes(hex: String) async throws -> [Sighting] { try await get("v2/hex/\(hex)").map(Self.sightings) ?? [] }
    func trace(hex: String) async throws -> [Raw] { try await get("1/trace/full/\(hex)").map(Self.points) ?? [] }

    static func sightings(_ data: Data) -> [Sighting] {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let ac = j["ac"] as? [[String: Any]] else { return [] }
        let now = (j["now"] as? Double).map { Date(timeIntervalSince1970: $0 > 1e11 ? $0 / 1000 : $0) } ?? .now
        return ac.compactMap { a in
            guard let hex = a["hex"] as? String, !hex.hasPrefix("~"), let la = a["lat"] as? Double, let lo = a["lon"] as? Double else { return nil }
            func text(_ k: String) -> String? { (a[k] as? String)?.trimmingCharacters(in: .whitespaces).nonEmpty }
            let ground = a["alt_baro"] as? String == "ground"
            let feet = ground ? 0 : a["alt_baro"] as? Double ?? a["alt_geom"] as? Double ?? 0
            return Sighting(hex: hex.lowercased(), callsign: text("flight"), registration: text("r"), type: text("t"),
                            point: .init(at: now - (a["seen_pos"] as? Double ?? 0), place: .init(latitude: la, longitude: lo), feet: max(0, feet), kmh: (a["gs"] as? Double ?? 0) * 1.852),
                            heading: a["track"] as? Double ?? a["true_heading"] as? Double, ground: ground)
        }
    }
    static func points(_ data: Data) -> [Raw] {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let start = j["timestamp"] as? Double, let rows = j["trace"] as? [[Any]] else { return [] }
        var name: String?
        return rows.compactMap { r in
            guard r.count > 6, let t = r[0] as? Double, let la = r[1] as? Double, let lo = r[2] as? Double else { return nil }
            if r.count > 8, let more = r[8] as? [String: Any], let f = (more["flight"] as? String)?.trimmingCharacters(in: .whitespaces).nonEmpty { name = f }
            return Raw(at: Date(timeIntervalSince1970: start + t), place: .init(latitude: la, longitude: lo), feet: r[3] is String ? nil : r[3] as? Double ?? 0, kmh: (r[4] as? Double ?? 0) * 1.852, newLeg: ((r[6] as? Int) ?? 0) & 2 != 0, callsign: name)
        }
    }

    /// Picks this flight out of everything the plane did in the last day.
    static func leg(of raw: [Raw], for f: Flight, now: Date) -> (points: [Track.Point], tookOff: Date?, landed: Date?)? {
        // Split where it left the ground, and where the network itself says one flight ended and another began.
        var legs: [[Raw]] = [], prior: Raw?
        for p in raw {
            let up = prior?.feet == nil && prior != nil && p.feet != nil
            if legs.isEmpty || up || (p.newLeg && p.feet != nil) { legs.append(prior.map { up && $0.feet == nil ? [$0, p] : [p] } ?? [p]) } else { legs[legs.count - 1].append(p) }
            prior = p
        }
        let names = Set(f.callsigns)
        let mine = legs.compactMap { l -> ([Raw], Double)? in
            let air = l.filter { $0.feet != nil }
            guard air.count >= 2, let a = air.first, let b = air.last, b.at > f.scheduledDeparture - 3600, a.at < f.scheduledArrival + 6 * 3600 else { return nil }
            guard Geo.distanceKm(a.place, f.origin.coordinate) < 120 || (l.contains { $0.callsign.map(names.contains) ?? false } && f.couldBe(at: a.place, a.at)) else { return nil }
            guard f.couldBe(at: b.place, b.at + 3600) else { return nil }
            return (l, abs(a.at.timeIntervalSince(f.scheduledDeparture + 900)))
        }.min { $0.1 < $1.1 }?.0
        guard let mine else { return nil }
        let air = mine.filter { $0.feet != nil }, first = air[0], last = air[air.count - 1]
        let left = (mine.first?.feet == nil || (first.feet ?? 0) < 6000) && Geo.distanceKm(first.place, f.origin.coordinate) < 40
        var landed: Date?
        if Geo.distanceKm(last.place, f.destination.coordinate) < 25 {
            if let down = mine.first(where: { $0.at > last.at && $0.feet == nil }) { landed = down.at }
            else if (last.feet ?? 0) < 4000, now.timeIntervalSince(last.at) > 480 { landed = last.at + 60 }
        }
        return (Track.thin(air.map { .init(at: $0.at, place: $0.place, feet: $0.feet ?? 0, kmh: $0.kmh) }), left ? first.at : nil, landed)
    }

    /// Looks for a flight and returns what radar now knows about it. Nil when it hasn't been seen at all.
    public func follow(_ f: Flight, now: Date = .now) async throws -> Track? {
        var t = f.track, seen: Sighting?
        if let t { seen = try await planes(hex: t.hex).first } else {
            for name in f.callsigns { seen = try await planes(callsign: name).first { f.couldBe(at: $0.point.place, now) }; if seen != nil { break } }
            if seen == nil, !f.tail.isEmpty, f.live != nil || now > f.estimatedDeparture { seen = try await planes(registration: f.tail).first { f.couldBe(at: $0.point.place, now) } }
        }
        // Parked at the gate under the right name, but not on its way yet.
        if t == nil, let s = seen, s.ground, Geo.distanceKm(s.point.place, f.origin.coordinate) < 15 { return nil }
        guard t != nil || seen != nil else { return nil }
        if t == nil, let s = seen { t = Track(hex: s.hex, checked: now) }
        guard var track = t else { return nil }
        track.checked = now
        if let s = seen { track.registration = s.registration ?? track.registration; track.type = s.type ?? track.type }

        let quiet = track.points.last.map { now.timeIntervalSince($0.at) } ?? .infinity
        let nearEnd = track.points.last.map { Geo.distanceKm($0.place, f.destination.coordinate) < 60 } ?? false
        // The whole path is a big answer, so fetch it only at the start, after losing sight of the plane, and once it's down.
        let down = seen?.ground == true && nearEnd || seen == nil && quiet > 480
        if track.points.isEmpty || (quiet > 600 || down), now.timeIntervalSince(track.traced ?? .distantPast) > (down && nearEnd ? 240 : 900) {
            track.traced = now
            if let l = Self.leg(of: try await trace(hex: track.hex), for: f, now: now) { track.points = l.points; track.tookOff = l.tookOff ?? track.tookOff; track.landed = l.landed }
        }
        if let s = seen, track.landed == nil {
            if s.ground {
                if nearEnd, Geo.distanceKm(s.point.place, f.destination.coordinate) < 15 { track.landed = min(s.point.at, (track.points.last?.at ?? s.point.at) + 300) }
            } else if s.point.at > (track.points.last?.at ?? .distantPast) + 20, f.couldBe(at: s.point.place, now) {
                track.points = Track.thin(track.points + [s.point], to: 220); track.heading = s.heading
            }
        }
        return track.points.isEmpty ? nil : track
    }
}

/// Keeps a day's use of the free radar under its limit.
public struct Allowance: Codable, Sendable, Equatable {
    /// The network gives everyone 500 a day.
    public static let limit = 450
    public private(set) var day = 0, used = 0
    public init() {}
    private static func number(_ d: Date) -> Int { Int(d.timeIntervalSince1970 / 86_400) }
    public func spent(_ now: Date) -> Int { day == Self.number(now) ? used : 0 }
    public func open(_ now: Date) -> Bool { spent(now) < Self.limit }
    public mutating func add(_ now: Date) { let d = Self.number(now); if day != d { day = d; used = 0 }; used += 1 }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }
