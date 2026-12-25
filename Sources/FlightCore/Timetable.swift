import Foundation

/// When flights usually leave and arrive, worked out from a few recent days of open flight tracking. It isn't the airline's schedule, so times are close rather than exact.
public struct Timetable: Sendable {
    public struct Leg: Hashable, Sendable, Identifiable {
        /// The code tickets use, and the airline that does the flying.
        public let airline, flownBy: String
        /// Nil when the plane doesn't broadcast its flight number.
        public let number: String?
        public let from, to: String
        /// Local clock times in minutes after midnight, each at its own airport.
        public let departs, arrives: Int
        public let type: String
        /// How many of the days looked at it flew.
        public let days: Int
        public var id: String { "\(airline)\(flownBy)\(number ?? "-\(departs)")\(from)\(to)" }
        public var aircraft: String { type.isEmpty ? "" : AircraftTypes.name(type) }
        /// False when only the route is known.
        public var timed: Bool { departs >= 0 }
        public init(airline: String, flownBy: String, number: String?, from: String, to: String, departs: Int, arrives: Int, type: String, days: Int) { self.airline = airline; self.flownBy = flownBy; self.number = number; self.from = from; self.to = to; self.departs = departs; self.arrives = arrives; self.type = type; self.days = days }
    }
    public struct Airport: Hashable, Sendable {
        public let code: String
        /// Usual minutes between gate and runway. Nil when too few planes were seen moving.
        public let taxiOut, taxiIn: Int?
        /// Airline flights on an average day.
        public let departures, arrivals: Int
    }

    public let legs: [Leg]
    public let airports: [String: Airport]
    public let days: Int
    /// The same days, with ones that have hours missing counting for less.
    public let whole: Double
    public let from, to: String
    private let byAirline: [String: Range<Int>]
    private let byRoute: [String: [Int32]]
    public static let empty = Timetable("")

    public init(_ text: String) {
        var legs: [Leg] = [], airports: [String: Airport] = [:], days = 0, whole = 0.0, first = "", last = "", code = "", icao = "", ranges: [String: Range<Int>] = [:], start = 0
        func close() { if !code.isEmpty, legs.count > start { ranges[code] = (ranges[code]?.lowerBound ?? start)..<legs.count } }
        // Codes and types repeat thousands of times, so each is kept once.
        var kept: [Substring: String] = [:]; func one(_ s: Substring) -> String { if let k = kept[s] { return k }; let v = String(s); kept[s] = v; return v }
        text.enumerateLines { line, _ in
            let p = line.split(separator: " ")
            switch p.first {
            case "#": if p.count > 3 { first = String(p[1]); last = String(p[2]); days = Int(p[3]) ?? 0; whole = p.count > 4 ? Double(p[4]) ?? Double(days) : Double(days) }
            case "@": if p.count > 5 { let c = one(p[1]), o = Int(p[2]) ?? 0, i = Int(p[3]) ?? 0; airports[c] = Airport(code: c, taxiOut: o > 0 ? o : nil, taxiIn: i > 0 ? i : nil, departures: Int(p[4]) ?? 0, arrivals: Int(p[5]) ?? 0) }
            case "*": close(); if p.count > 2 { if String(p[1]) != code { start = legs.count }; code = one(p[1]); icao = one(p[2]) }
            default: if p.count == 7, let d = Int(p[3]), let a = Int(p[4]), let n = Int(p[6]) { legs.append(Leg(airline: code, flownBy: icao, number: p[0] == "-" ? nil : String(p[0]), from: one(p[1]), to: one(p[2]), departs: d, arrives: a, type: p[5] == "-" ? "" : one(p[5]), days: n)) }
            }
        }
        close()
        var routes: [String: [Int32]] = [:]; for (i, l) in legs.enumerated() { routes[l.from + l.to, default: []].append(Int32(i)) }
        self.legs = legs; self.airports = airports; self.days = days; self.whole = max(1, whole); from = first; to = last; byAirline = ranges; byRoute = routes
    }
    /// Reads the packed file the app carries.
    public init?(packed: Data) { guard let d = try? (packed as NSData).decompressed(using: .zlib) as Data, let s = String(data: d, encoding: .utf8) else { return nil }; self.init(s) }

    /// SkyWest and Republic fly for several airlines under each one's numbers. The hub at one end says which.
    private static let hubs: [String: Set<String>] = ["UA": ["ORD", "DEN", "IAH", "EWR", "IAD", "SFO", "LAX"], "DL": ["ATL", "MSP", "DTW", "SLC", "SEA", "LGA", "JFK", "BOS", "LAX", "RDU", "AUS"], "AA": ["DFW", "CLT", "PHX", "ORD", "MIA", "PHL", "LGA", "DCA", "LAX", "JFK"], "AS": ["SEA", "PDX", "SAN", "SFO", "ANC", "LAX"]]

    /// Every leg flown under a flight number, the most regular first.
    public func legs(_ airline: String, _ number: String) -> [Leg] {
        func with(_ code: String) -> [Leg] { byAirline[code].map { legs[$0].filter { $0.number == number } } ?? [] }
        var found = with(airline)
        if found.isEmpty, let hub = Self.hubs[airline] { found = ["OO", "YX"].flatMap(with).filter { hub.contains($0.from) || hub.contains($0.to) } }
        return found.sorted { ($1.days, $0.departs) < ($0.days, $1.departs) }
    }
    /// A route over the day. Flights whose number isn't known are left out unless asked for.
    public func legs(from: String, to: String, airline: String? = nil, unnumbered: Bool = false) -> [Leg] {
        (byRoute[from + to] ?? []).map { legs[Int($0)] }.filter { (unnumbered || $0.number != nil) && (airline == nil || $0.airline == airline || Self.hubs[airline!] != nil && ["OO", "YX"].contains($0.airline)) }.sorted { ($0.departs, $1.days) < ($1.departs, $0.days) }
    }
    /// Where an airline flies from an airport, busiest first.
    public func destinations(from: String, airline: String? = nil) -> [String] {
        var n: [String: Int] = [:]; for l in legs where l.from == from && (airline == nil || l.airline == airline) { n[l.to, default: 0] += l.days }
        return n.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }
}

/// Routes for flight numbers that weren't in the air on the days the timetable was made from. No times, only where they go.
public struct RouteBook: Sendable {
    private var blocks: [String: Substring] = [:]
    public init(_ text: String) {
        for b in text.split(separator: "*") { let end = b.firstIndex(of: "\n") ?? b.endIndex; blocks[b[..<end].trimmingCharacters(in: .whitespaces)] = b[end...] }
    }
    public init?(packed: Data) { guard let d = try? (packed as NSData).decompressed(using: .zlib) as Data, let s = String(data: d, encoding: .utf8) else { return nil }; self.init(s) }
    public func routes(_ airline: String, _ number: String) -> [(from: String, to: String)] {
        guard let b = blocks[airline] else { return [] }
        return b.split(separator: "\n").lazy.filter { $0.hasPrefix(number + " ") }.compactMap { let p = $0.split(separator: " "); return p.count == 3 ? (String(p[1]), String(p[2])) : nil }
    }
}

/// What a normal day looks like at an airport.
public struct AirportDay: Sendable {
    public struct Share: Hashable, Sendable, Identifiable { public let code: String; public let perDay: Double; public var id: String { code } }
    public struct Route: Hashable, Sendable, Identifiable { public let code: String; public let perDay: Double; public let minutes: Int; public let airlines: [String]; public var id: String { code } }
    public let code: String
    /// Flights leaving and landing in each local hour of an average day.
    public let leaving, landing: [Double]
    public let airlines: [Share]
    public let routes: [Route]
    public let types: [Share]
    public let board: [Timetable.Leg], boardIn: [Timetable.Leg]
    public let taxiOut, taxiIn: Int?
    /// Where it stands among all airports by departures, the busiest being 1.
    public let rank: Int
    public let countries: Int
    /// Departures a day whose destination is known, which airline and plane shares are measured against.
    public let known: Double
    public var departures: Double { leaving.reduce(0, +) }
    public var arrivals: Double { landing.reduce(0, +) }
    public var busiest: Int? { let t = zip(leaving, landing).map(+); return t.max().flatMap { m in m > 0 ? t.firstIndex(of: m) : nil } }
    /// The farthest place with a flight on most days.
    public let farthest: Route?

    public init?(_ code: String, in t: Timetable) {
        guard let a = t.airports[code], t.days > 0 else { return nil }
        let out = t.legs.filter { $0.from == code }, into = t.legs.filter { $0.to == code }, n = t.whole
        guard out.count + into.count > 3 else { return nil }
        func hours(_ l: [Timetable.Leg], _ at: KeyPath<Timetable.Leg, Int>) -> [Double] { var h = [Double](repeating: 0, count: 24); for x in l { h[x[keyPath: at] / 60 % 24] += Double(x.days) / n }; return h }
        func share(_ l: [Timetable.Leg], _ by: KeyPath<Timetable.Leg, String>) -> [Share] { var c: [String: Int] = [:]; for x in l { c[x[keyPath: by], default: 0] += x.days }; return c.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { Share(code: $0.key, perDay: Double($0.value) / n) } }
        // Where one end of a flight went unseen it has no route, so the hours are scaled up to every flight counted here.
        func whole(_ h: [Double], _ n: Int) -> [Double] { let s = h.reduce(0, +); return s > 0 && Double(n) > s ? h.map { $0 * Double(n) / s } : h }
        self.code = code; leaving = whole(hours(out, \.departs), a.departures); landing = whole(hours(into, \.arrives), a.arrivals); known = Double(out.map(\.days).reduce(0, +)) / n; airlines = share(out, \.airline); types = share(out.filter { !$0.type.isEmpty }, \.type)
        let here = Airports.find(code)
        let places = Dictionary(grouping: out, by: \.to).map { to, l in
            let names = share(l, \.airline).map(\.code), there = Airports.find(to)
            let m = here.flatMap { h in there.map { Int(FlightTimes.typicalBlockMinutes(h, $0)) } } ?? 0
            return Route(code: to, perDay: Double(l.map(\.days).reduce(0, +)) / n, minutes: m, airlines: names)
        }.sorted { ($1.perDay, $0.code) < ($0.perDay, $1.code) }
        routes = places; board = out.sorted { $0.departs < $1.departs }; boardIn = into.sorted { $0.arrives < $1.arrives }
        taxiOut = a.taxiOut; taxiIn = a.taxiIn
        rank = 1 + t.airports.values.count { $0.departures > a.departures }
        countries = Set(places.compactMap { Airports.find($0.code)?.country }).count
        farthest = here.flatMap { h in places.filter { $0.perDay >= 0.4 }.compactMap { r in Airports.find(r.code).map { (r, Geo.distanceKm(h.coordinate, $0.coordinate)) } }.max { $0.1 < $1.1 }?.0 }
    }
}
