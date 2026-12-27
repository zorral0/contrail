import Foundation

/// Runway, terminal, and taxiway geometry for one airport, sourced from OpenStreetMap (ODbL).
public struct AirportLayout: Codable, Hashable, Sendable {
    public struct Runway: Codable, Hashable, Sendable, Identifiable {
        public var id: String { "\(ref)-\(points.first?.latitude ?? 0)-\(points.first?.longitude ?? 0)" }
        public let ref: String
        public let widthMeters: Double
        public let points: [GeoPoint]

        public init(ref: String, widthMeters: Double = 45, points: [GeoPoint]) {
            self.ref = ref
            self.widthMeters = widthMeters
            self.points = points
        }

        public var midpoint: GeoPoint {
            guard !points.isEmpty else { return GeoPoint(latitude: 0, longitude: 0) }
            if points.count == 2 { return Geo.interpolate(points[0], points[1], 0.5) }
            return points[points.count / 2]
        }

        public var polygon: [GeoPoint] {
            Geo.ribbon(along: points, widthMeters: widthMeters)
        }

        /// The number painted at each end, and the way you'd be heading over it. 10L is at the western end, because that's where planes heading east begin.
        public var ends: [(name: String, place: GeoPoint, heading: Double)] {
            guard let a = points.first, let b = points.last, points.count >= 2 else { return [] }
            let names = ref.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }, out = Geo.bearing(a, b)
            guard names.count == 2 else { return names.first.map { [($0, a, out)] } ?? [] }
            func compass(_ n: String) -> Double { (Double(n.prefix { $0.isNumber }) ?? 0) * 10 }
            let off = abs((compass(names[0]) - out + 540).truncatingRemainder(dividingBy: 360) - 180)
            let (first, second) = off <= 90 ? (names[0], names[1]) : (names[1], names[0])
            return [(first, a, out), (second, b, (out + 180).truncatingRemainder(dividingBy: 360))]
        }
    }

    public struct Gate: Codable, Hashable, Sendable, Identifiable {
        public var id: String { "\(name)-\(place.latitude)-\(place.longitude)" }
        public let name: String, place: GeoPoint
        public init(name: String, place: GeoPoint) { self.name = name; self.place = place }
    }

    public struct Terminal: Codable, Hashable, Sendable, Identifiable {
        public var id: String { "\(name ?? "term")-\(ring.first?.latitude ?? 0)-\(ring.first?.longitude ?? 0)" }
        public let name: String?
        public let shortLabel: String?
        public let ring: [GeoPoint]

        public init(name: String?, shortLabel: String?, ring: [GeoPoint]) {
            self.name = name
            self.shortLabel = shortLabel
            self.ring = ring
        }

        public var center: GeoPoint {
            Geo.middle(of: ring) ?? ring.first ?? GeoPoint(latitude: 0, longitude: 0)
        }
    }

    public let code: String
    public let runways: [Runway]
    public let terminals: [Terminal]
    public let taxiways: [[GeoPoint]]
    public let gates: [Gate]?

    public init(code: String, runways: [Runway], terminals: [Terminal], taxiways: [[GeoPoint]] = [], gates: [Gate]? = nil) {
        self.gates = gates
        self.code = code
        self.runways = runways
        self.terminals = terminals
        self.taxiways = taxiways
    }

    public var allPoints: [GeoPoint] {
        runways.flatMap(\.points) + terminals.flatMap(\.ring)
    }

    /// Enough gate signs to find your way, none closer together than `meters`. `first` always get a sign.
    public func signs(every meters: Double, first: [String] = []) -> [Gate] {
        let all = gates ?? [], own = all.filter { first.contains($0.name) }
        var out = own
        // Starting from the outermost gates spreads signs along each pier instead of bunching them at its root.
        let hub = Geo.middle(of: all.map(\.place))
        for g in all.sorted(by: { a, b in guard let hub else { return a.name < b.name }; return (Geo.distanceKm(hub, a.place), a.name) > (Geo.distanceKm(hub, b.place), b.name) }) where !out.contains(where: { Geo.distanceKm($0.place, g.place) * 1000 < meters }) { out.append(g) }
        return out
    }

    public var isEmpty: Bool { runways.isEmpty && terminals.isEmpty }

    /// Terminals by name. The map has an outline for every building, so piers, lounges and hangars don't count. Nil when the names can't tell.
    public var terminalNames: [String]? {
        var seen = Set<String>(), out: [String] = []
        for name in terminals.compactMap(\.name) {
            if name.contains("ターミナル"), let t = Self.shortenTerminalLabel(name) { if seen.insert(String(t.dropFirst())).inserted { out.append(String(t.dropFirst())) }; continue }
            let n = name.lowercased(), words = n.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            guard let i = words.firstIndex(where: { $0 == "terminal" || $0 == "terminals" }), !["executive", "cargo", "private", "fbo", "general", "ferry", "bus"].contains(where: words.contains) else { continue }
            // "Terminal 5C" is a pier of terminal 5; "International Terminal Main Hall" is the international terminal.
            let after = i + 1 < words.count ? words[i + 1] : "", number = after.prefix { $0.isNumber }
            let key = !number.isEmpty ? String(number) : after.count == 1 ? after : ["international", "domestic", "north", "south", "east", "west", "main", "central"].first { words.contains($0) } ?? ""
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(key)
        }
        return out.isEmpty ? nil : out
    }

    /// The few characters on a terminal's sign: "Heathrow Terminal 5" is T5, "Concourse B" is B, "第3旅客ターミナル" is T3.
    /// Nil for buildings nobody would look for, such as links, lounges and offices.
    public static func shortenTerminalLabel(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        func first(_ pattern: String) -> String? {
            guard let r = raw.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
            return String(raw[r])
        }
        if first(#"\b(link|connector|executive|cargo|private|fbo|general|ferry|bus|aviation|corporativa|building 8\d+)\b"#) != nil { return nil }
        // Piers and concourses go by their letter, even where the name says which terminal they belong to.
        if let m = first(#"\b(concourse|flugsteig|boarding area|satellite|pier)\s+[a-z](?![\w/])"#) ?? first(#"\b[a-z]-(pier|gates)\b"#).map({ "x " + $0.prefix(1) }) { return m.suffix(1).uppercased() }
        if let m = first(#"第\d+(旅客)?ターミナル"#) { return "T" + m.filter(\.isASCII) }
        if let m = first(#"\bterminal\s+\d+[a-z]?(?![\w.])"#) ?? first(#"\bT\d+[a-z]?(?![\w.])"#) { return "T" + (m.split(separator: " ").last.map(String.init) ?? "").uppercased().replacingOccurrences(of: "T", with: "") }
        if let m = first(#"\b(north|south|east|west|main|domestic|international)\s+terminal\b"#) ?? first(#"\bzone\s+(domesti|internation)"#) {
            let n = m.lowercased(); return n.contains("internation") ? "Intl" : n.contains("domesti") ? "Domestic" : n.split(separator: " ").first.map { $0.capitalized }
        }
        return nil
    }
    /// One sign for each terminal, over its biggest building.
    public var terminalSigns: [Gate] {
        var best: [String: (size: Double, place: GeoPoint)] = [:]
        for t in terminals {
            guard let n = Self.shortenTerminalLabel(t.name) else { continue }
            let la = t.ring.map(\.latitude)
            let lo = t.ring.map(\.longitude)
            let spanLat = (la.max() ?? 0) - (la.min() ?? 0)
            let spanLon = (lo.max() ?? 0) - (lo.min() ?? 0)
            let size = spanLat * spanLon
            if size > best[n]?.size ?? -1 { best[n] = (size, t.center) }
        }
        return best.map { Gate(name: $0.key, place: $0.value.place) }.sorted { $0.name < $1.name }
    }

    public static func bundled(_ code: String) -> AirportLayout? {
        BundledAirportLayouts.all[code.uppercased()]
    }

    /// Decodes an Overpass API JSON response into runways, terminals, and simplified taxiways.
    public static func parseOverpass(_ data: Data, code: String) -> AirportLayout? {
        struct Response: Decodable {
            struct Member: Decodable { let type: String; let ref: Int64; let role: String? }
            struct Element: Decodable {
                let type: String
                let id: Int64
                let lat: Double?
                let lon: Double?
                let nodes: [Int64]?
                let members: [Member]?
                let tags: [String: String]?
            }
            let elements: [Element]
        }
        guard let resp = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        var nodes: [Int64: GeoPoint] = [:]
        var wayPoints: [Int64: [GeoPoint]] = [:]
        var ways: [Response.Element] = []
        var relations: [Response.Element] = []
        var gates: [Gate] = []
        for el in resp.elements {
            switch el.type {
            case "node":
                if let la = el.lat, let lo = el.lon {
                    nodes[el.id] = GeoPoint(latitude: la, longitude: lo)
                    // Some gates carry two names, one for each side of the border: "E69/F69".
                    if el.tags?["aeroway"] == "gate", let n = (el.tags?["ref"] ?? el.tags?["name"])?.split(whereSeparator: { "/;,".contains($0) }).first?.trimmingCharacters(in: .whitespaces), (1...4).contains(n.count) { gates.append(.init(name: n, place: .init(latitude: la, longitude: lo))) }
                }
            case "way":
                ways.append(el)
            case "relation":
                relations.append(el)
            default: break
            }
        }
        for w in ways {
            if let ids = w.nodes {
                wayPoints[w.id] = ids.compactMap { nodes[$0] }
            }
        }

        var runways: [Runway] = []
        var terminals: [Terminal] = []
        var taxiways: [[GeoPoint]] = []

        func parseWidth(_ s: String?) -> Double {
            guard let s else { return 45 }
            let digits = s.prefix { $0.isNumber || $0 == "." }
            guard let v = Double(digits), v >= 10, v <= 150 else { return 45 }
            return v
        }
        func polylineLengthMeters(_ pts: [GeoPoint]) -> Double {
            zip(pts, pts.dropFirst()).reduce(0) { $0 + Geo.distanceKm($1.0, $1.1) * 1000 }
        }
        func isClosed(_ pts: [GeoPoint]) -> Bool {
            guard pts.count >= 4, let a = pts.first, let b = pts.last else { return false }
            return Geo.distanceKm(a, b) * 1000 < 25
        }
        func simplify(_ pts: [GeoPoint], step: Int = 2, maxPoints: Int = 60) -> [GeoPoint] {
            guard pts.count > maxPoints else { return pts }
            var out: [GeoPoint] = []
            for (i, p) in pts.enumerated() where i == 0 || i == pts.count - 1 || i % step == 0 { out.append(p) }
            return out
        }

        for w in ways {
            guard let tags = w.tags, let pts = wayPoints[w.id], pts.count >= 2 else { continue }
            switch tags["aeroway"] {
            case "runway":
                let len = polylineLengthMeters(pts)
                guard len >= 400 else { continue }
                let ref = tags["ref"] ?? ""
                runways.append(Runway(ref: ref, widthMeters: parseWidth(tags["width"]), points: simplify(pts, step: 2, maxPoints: 16)))
            case "terminal":
                if isClosed(pts) {
                    let name = tags["name"] ?? tags["ref"]
                    terminals.append(Terminal(name: name, shortLabel: shortenTerminalLabel(name), ring: simplify(pts, step: 2, maxPoints: 48)))
                }
            case "taxiway":
                if taxiways.count < 160 && polylineLengthMeters(pts) >= 60 {
                    taxiways.append(simplify(pts, step: 3, maxPoints: 16))
                }
            default: break
            }
        }

        for rel in relations {
            guard let tags = rel.tags, tags["aeroway"] == "terminal", tags["type"] == "multipolygon", let members = rel.members else { continue }
            let outerWays = members.filter { $0.type == "way" && ($0.role == "outer" || ($0.role ?? "").isEmpty) }.compactMap { wayPoints[$0.ref] }.filter { $0.count >= 2 }
            for ring in stitchRings(outerWays) where ring.count >= 4 {
                let name = tags["name"] ?? tags["ref"]
                terminals.append(Terminal(name: name, shortLabel: shortenTerminalLabel(name), ring: simplify(ring, step: 2, maxPoints: 56)))
            }
        }

        guard !runways.isEmpty || !terminals.isEmpty || !gates.isEmpty else { return nil }
        return AirportLayout(code: code.uppercased(), runways: runways, terminals: terminals, taxiways: taxiways, gates: gates)
    }

    private static func stitchRings(_ segments: [[GeoPoint]]) -> [[GeoPoint]] {
        var remaining = segments
        var rings: [[GeoPoint]] = []
        while !remaining.isEmpty {
            var current = remaining.removeFirst()
            var progressed = true
            while progressed {
                progressed = false
                guard let tail = current.last else { break }
                if current.count >= 4, let head = current.first, Geo.distanceKm(head, tail) * 1000 < 15 { break }
                if let idx = remaining.firstIndex(where: { seg in
                    guard let s = seg.first, let e = seg.last else { return false }
                    return Geo.distanceKm(tail, s) * 1000 < 15 || Geo.distanceKm(tail, e) * 1000 < 15
                }) {
                    var seg = remaining.remove(at: idx)
                    if let s = seg.first, Geo.distanceKm(tail, s) * 1000 >= 15 { seg.reverse() }
                    current.append(contentsOf: seg.dropFirst())
                    progressed = true
                }
            }
            if current.count >= 4 { rings.append(current) }
        }
        return rings
    }
}
