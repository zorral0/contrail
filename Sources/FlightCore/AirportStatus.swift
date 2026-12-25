import Foundation

public enum WorldRegion: String, CaseIterable, Sendable {
    case northAmerica = "North America", europe = "Europe", asia = "Asia", middleEast = "Middle East", africa = "Africa", southAmerica = "South America", pacific = "Pacific"
    /// Where the globe turns to show it, and from how far, in kilometers.
    public var view: (center: GeoPoint, km: Double) {
        switch self {
        case .northAmerica: (.init(latitude: 40, longitude: -97), 7_500)
        case .europe: (.init(latitude: 50, longitude: 10), 4_600)
        case .asia: (.init(latitude: 25, longitude: 105), 9_500)
        case .middleEast: (.init(latitude: 27, longitude: 46), 4_600)
        case .africa: (.init(latitude: 3, longitude: 20), 10_500)
        case .southAmerica: (.init(latitude: -16, longitude: -60), 9_000)
        case .pacific: (.init(latitude: -28, longitude: 150), 8_500)
        }
    }
}

/// What the weather station at an airport last reported.
public struct FieldReport: Hashable, Sendable {
    public var at: Date
    public var celsius, windKmh, gustKmh, visibilityMeters, ceilingFeet: Double?
    public var codes: [String]

    /// Weather that tends to slow an airport down, in plain words. `strength` runs from 0 to 1.
    public var trouble: (text: String, icon: String, strength: Double)? {
        var found: [(String, String, Double)] = []
        func has(_ c: String) -> Bool { codes.contains { $0.contains(c) } }
        func heavy(_ c: String) -> Bool { codes.contains { $0.hasPrefix("+") && $0.contains(c) } }
        if has("FZRA") || has("FZDZ") { found.append(("Freezing rain", "cloud.sleet.fill", 0.95)) }
        if has("TS") { found.append(heavy("TS") ? ("Heavy thunderstorms", "cloud.bolt.rain.fill", 0.95) : ("Thunderstorms", "cloud.bolt.rain.fill", codes.contains("VCTS") ? 0.45 : 0.75)) }
        if has("SN") || has("PL") { found.append(heavy("SN") ? ("Heavy snow", "cloud.snow.fill", 0.95) : codes.contains { $0.hasPrefix("-") && $0.contains("SN") } ? ("Light snow", "cloud.snow.fill", 0.35) : ("Snow", "cloud.snow.fill", 0.65)) }
        if has("DS") || has("SS") { found.append(("Dust storm", "sun.dust.fill", 0.85)) }
        if let v = visibilityMeters, v < 1600 { found.append((has("SN") ? "Low visibility in snow" : has("FG") ? (v < 700 ? "Dense fog" : "Fog") : "Low visibility", "cloud.fog.fill", v < 500 ? 0.85 : 0.55)) }
        if let c = ceilingFeet, c < 500 { found.append(("Very low cloud", "cloud.fog.fill", c < 250 ? 0.7 : 0.45)) }
        if let g = gustKmh ?? windKmh, g >= 65 { found.append(("Strong gusts", "wind", g >= 90 ? 0.85 : 0.5)) }
        if heavy("RA"), !has("TS") { found.append(("Heavy rain", "cloud.heavyrain.fill", 0.45)) }
        return found.max { $0.2 < $1.2 }.map { (text: $0.0, icon: $0.1, strength: $0.2) }
    }
}

/// How an airport is running, from whoever reports on it.
public struct AirportStatus: Hashable, Sendable, Identifiable {
    public enum Level: Int, Comparable, Sendable { case clear, watch, minor, major; public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue } }
    public enum Source: String, Hashable, Sendable { case faa = "FAA", flightAware = "FlightAware" }
    public struct Issue: Hashable, Sendable {
        public enum Kind: Int, Hashable, Sendable { case closed, groundStop, groundDelay, departures, arrivals, delays }
        public var kind: Kind, reason: String?
        /// Average, or the low end where only a range is given, and the longest, in minutes.
        public var minutes, longest: Double?
        public var trend, until: String?
        public var source: Source
        public init(kind: Kind, reason: String? = nil, minutes: Double? = nil, longest: Double? = nil, trend: String? = nil, until: String? = nil, source: Source = .faa) {
            self.kind = kind; self.reason = reason; self.minutes = minutes; self.longest = longest; self.trend = trend; self.until = until; self.source = source
        }
        public var level: Level {
            switch kind {
            case .closed, .groundStop: .major
            default: (minutes ?? 0) >= 45 || (longest ?? 0) >= 90 ? .major : .minor
            }
        }
        public var title: String {
            switch kind {
            case .closed: "Airport Closed"
            case .groundStop: "Ground Stop"
            case .groundDelay: "Arrivals Metered"
            case .departures: "Departure Delays"
            case .arrivals: "Arrival Delays"
            case .delays: "Delays"
            }
        }
        /// For the titles that need explaining, what they mean for someone with a ticket.
        public var meaning: String? {
            switch kind {
            case .closed: until.map { "Until \($0)" }
            case .groundStop: "Inbound flights held" + (until.map { " until \($0)" } ?? "")
            case .groundDelay: "Inbound flights leaving late"
            case .departures, .arrivals, .delays: nil
            }
        }
    }
    public struct Runways: Hashable, Sendable { public var landing, leaving: String, perHour: Int? }

    public var id: String { airport.code }
    public let airport: Airport
    public var issues: [Issue] = []
    public var report: FieldReport?
    public var runways: Runways?
    public var deicing = false
    public init(airport: Airport) { self.airport = airport }

    public var level: Level { max(issues.map(\.level).max() ?? .clear, (report?.trouble?.strength ?? 0) >= 0.5 ? .watch : .clear) }
    public var worst: Issue? { issues.max { ($0.level, $0.longest ?? $0.minutes ?? 0) < ($1.level, $1.longest ?? $1.minutes ?? 0) } }

    /// Minutes a flight leaving here is likely being held by air traffic control.
    public var departureHold: Double { issues.filter { [.departures, .delays].contains($0.kind) }.map(Self.middle).max() ?? 0 }
    /// Minutes a flight to here is likely being held before it leaves.
    public var arrivalHold: Double { max(issues.filter { [.groundDelay].contains($0.kind) }.map(Self.middle).max() ?? 0, issues.contains { $0.kind == .groundStop } ? 45 : 0) }
    private static func middle(_ i: Issue) -> Double { i.kind == .groundDelay || i.longest == nil ? i.minutes ?? 0 : ((i.minutes ?? 0) + i.longest!) / 2 }
}

public enum HubList {
    /// The airports watched around the world: our code, the weather service's code, region.
    static let table = """
    NA ATL KATL|DFW KDFW|DEN KDEN|ORD KORD|LAX KLAX|JFK KJFK|LAS KLAS|MCO KMCO|MIA KMIA|CLT KCLT|SEA KSEA|PHX KPHX|EWR KEWR|SFO KSFO|IAH KIAH|BOS KBOS|FLL KFLL|MSP KMSP|LGA KLGA|DTW KDTW|PHL KPHL|SLC KSLC|DCA KDCA|IAD KIAD|SAN KSAN|BWI KBWI|TPA KTPA|AUS KAUS|BNA KBNA|MDW KMDW|PDX KPDX|STL KSTL|HNL PHNL|ANC PANC|SJU TJSJ|MSY KMSY|RDU KRDU|YYZ CYYZ|YVR CYVR|YUL CYUL|YYC CYYC|YEG CYEG|YOW CYOW|YHZ CYHZ|YWG CYWG|YTZ CYTZ|YYT CYYT|MEX MMMX|CUN MMUN|GDL MMGL|PTY MPTO
    EU LHR EGLL|LGW EGKK|STN EGSS|MAN EGCC|EDI EGPH|DUB EIDW|CDG LFPG|ORY LFPO|NCE LFMN|AMS EHAM|BRU EBBR|FRA EDDF|MUC EDDM|BER EDDB|DUS EDDL|HAM EDDH|ZRH LSZH|GVA LSGG|VIE LOWW|MAD LEMD|BCN LEBL|PMI LEPA|LIS LPPT|OPO LPPR|FCO LIRF|MXP LIMC|VCE LIPZ|ATH LGAV|CPH EKCH|ARN ESSA|OSL ENGM|HEL EFHK|KEF BIKF|WAW EPWA|PRG LKPR|BUD LHBP|OTP LROP|IST LTFM|SAW LTFJ
    AS HND RJTT|NRT RJAA|KIX RJBB|CTS RJCC|ICN RKSI|GMP RKSS|PEK ZBAA|PKX ZBAD|PVG ZSPD|SHA ZSSS|CAN ZGGG|SZX ZGSZ|CTU ZUUU|HKG VHHH|TPE RCTP|MNL RPLL|SGN VVTS|HAN VVNB|BKK VTBS|KUL WMKK|SIN WSSS|CGK WIII|DPS WADD|DEL VIDP|BOM VABB|BLR VOBL|MAA VOMM|HYD VOHS|CMB VCBI|KTM VNKT
    ME DXB OMDB|AUH OMAA|DOH OTHH|RUH OERK|JED OEJN|KWI OKKK|BAH OBBI|MCT OOMS|AMM OJAI|TLV LLBG|BEY OLBA
    AF CAI HECA|JNB FAOR|CPT FACT|NBO HKJK|ADD HAAB|LOS DNMM|ACC DGAA|CMN GMMN|ALG DAAG|TUN DTTA|DAR HTDA|MRU FIMP
    SA GRU SBGR|GIG SBGL|BSB SBBR|CGH SBSP|EZE SAEZ|AEP SABE|SCL SCEL|LIM SPJC|BOG SKBO|MDE SKRG|UIO SEQM|MVD SUMU
    PA SYD YSSY|MEL YMML|BNE YBBN|PER YPPH|ADL YPAD|AKL NZAA|WLG NZWN|CHC NZCH|NAN NFFN|PPT NTAA|GUM PGUM
    """
    private static let entries: [(code: String, icao: String, region: WorldRegion)] = {
        let regions: [Substring: WorldRegion] = ["NA": .northAmerica, "EU": .europe, "AS": .asia, "ME": .middleEast, "AF": .africa, "SA": .southAmerica, "PA": .pacific]
        return table.split(separator: "\n").flatMap { line -> [(String, String, WorldRegion)] in
            guard let r = regions[line.prefix(2)] else { return [] }
            return line.dropFirst(3).split(separator: "|").map { let p = $0.split(separator: " "); return (String(p[0]), String(p[1]), r) }
        }
    }()
    public static let airports: [Airport] = entries.compactMap { Airports.find($0.code) }
    private static let codes = Dictionary(entries.map { ($0.code, $0.icao) }, uniquingKeysWith: { a, _ in a })
    private static let back = Dictionary(entries.map { ($0.icao, $0.code) }, uniquingKeysWith: { a, _ in a })
    private static let regions = Dictionary(entries.map { ($0.code, $0.region) }, uniquingKeysWith: { a, _ in a })

    /// The four-letter code weather stations use. Smaller American and Canadian airports just add a letter.
    public static func icao(_ a: Airport) -> String? { codes[a.code] ?? (a.country == "United States" && a.longitude > -127 && a.longitude < -65 ? "K" + a.code : a.country == "Canada" ? "C" + a.code : nil) }
    public static func airport(icao: String) -> Airport? {
        let c = icao.uppercased()
        if let k = back[c] { return Airports.find(k) }
        if c.count == 4, c.hasPrefix("K") || c.hasPrefix("C") { return Airports.find(String(c.dropFirst())) }
        return Airports.find(c)
    }
    public static func region(_ a: Airport) -> WorldRegion {
        if let r = regions[a.code] { return r }
        switch (a.latitude, a.longitude) {
        case (13..., ..<(-50)): return .northAmerica
        case (..<13, (-95)..<(-30)): return .southAmerica
        case (34..., (-30)..<45): return .europe
        case (12..., 34..<63): return .middleEast
        case (..<38, (-26)..<60): return .africa
        case (..<(-10), 100...), (..<30, 130...), (..<30, ..<(-120)): return .pacific
        default: return .asia
        }
    }
}

/// Free, official sources: the FAA for American airports, and the world's airport weather stations through NOAA.
public enum AirportFeeds {
    // MARK: FAA

    /// Reads the FAA's list of ground stops, delay programs, delays and closures.
    public static func faa(_ data: Data) -> [String: [AirportStatus.Issue]] {
        let p = XMLParser(data: data), d = Reader(); p.delegate = d; p.parse(); return d.out
    }
    /// "1 hour and 15 minutes" as minutes.
    static func minutes(_ s: String?) -> Double? {
        guard let s = s?.lowercased() else { return nil }
        var total = 0.0, last: Double?
        for w in s.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." }) {
            if let n = Double(w) { last = n } else if w.hasPrefix("hour") || w == "hr" || w == "hrs", let n = last { total += n * 60; last = nil } else if w.hasPrefix("min"), let n = last { total += n; last = nil }
        }
        return total > 0 ? total : nil
    }
    /// The FAA writes in its own shorthand: "WX:Thunderstorms", "TM Initiatives:MIT:VOL", "RWY:Construction".
    static func plain(_ s: String?) -> String? {
        guard var t = s?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty else { return nil }
        let parts = t.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
        let whole = ["VOL": "Heavy traffic", "WX": "Weather", "RWY": "Runway work", "EQ": "Equipment trouble", "OTHER": "", "TM INITIATIVES": "Traffic control", "STOP": "Traffic control", "MIT": "Traffic control", "MULTI-TAXI": "Heavy traffic"]
        if parts.count > 1 { let end = parts.last!; t = whole[end.uppercased()] ?? (["VOLUME", "COMPACTED DEMAND", "MULTI-TAXI"].contains(end.uppercased()) ? "Heavy traffic" : end) }
        else { t = whole[t.uppercased()] ?? (["VOLUME", "COMPACTED DEMAND"].contains(t.uppercased()) ? "Heavy traffic" : t) }
        guard !t.isEmpty else { return nil }
        if t == t.uppercased() { t = t.lowercased() }
        return t.prefix(1).uppercased() + t.dropFirst()
    }
    /// Most "closures" are for a few private planes. Only believe one that names no exceptions.
    static func reallyClosed(_ notice: String) -> Bool {
        let n = " " + notice.uppercased() + " "
        guard n.contains("CLSD") else { return true }
        return n.contains("AD AP CLSD") && ![" TO ", " EXC ", " PPR ", "TRANSIENT", " GA ", "NON SKED"].contains { n.contains($0) }
    }
    private final class Reader: NSObject, XMLParserDelegate {
        var out: [String: [AirportStatus.Issue]] = [:]
        private var text = "", v: [String: String] = [:], type = ""
        private static let rows: Set<String> = ["Program", "Ground_Delay", "Delay", "Airport"]
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            text = ""; if Self.rows.contains(e) { v = [:]; type = "" }; if e == "Arrival_Departure" { type = a["Type"] ?? "" }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
        func parser(_ p: XMLParser, foundCDATA d: Data) { text += String(decoding: d, as: UTF8.self) }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { v[e] = t }; text = ""
            guard Self.rows.contains(e), let code = v["ARPT"], let a = AirportFeeds.place(code) else { return }
            let why = AirportFeeds.plain(v["Reason"]), until = v["End_Time"] ?? v["Reopen"]
            let issue: AirportStatus.Issue? = switch e {
            case "Program": .init(kind: .groundStop, reason: why, until: until)
            case "Ground_Delay": .init(kind: .groundDelay, reason: why, minutes: AirportFeeds.minutes(v["Avg"]), longest: AirportFeeds.minutes(v["Max"]))
            case "Delay": .init(kind: type.lowercased().hasPrefix("arr") ? .arrivals : .departures, reason: why, minutes: AirportFeeds.minutes(v["Min"]), longest: AirportFeeds.minutes(v["Max"]), trend: v["Trend"])
            default: AirportFeeds.reallyClosed(v["Reason"] ?? "") ? .init(kind: .closed, reason: (v["Reason"] ?? "").contains("CLSD") ? nil : why, until: until) : nil
            }
            if let issue { out[a, default: []].append(issue) }
        }
    }
    static func place(_ code: String) -> String? { let c = code.trimmingCharacters(in: .whitespaces).uppercased(); return c.count == 4 ? HubList.airport(icao: c)?.code : c.count == 3 ? c : nil }

    /// Runways in use and deicing, which the FAA lists airport by airport.
    public static func details(_ data: Data) -> [String: (runways: AirportStatus.Runways?, deicing: Bool)] {
        struct Row: Decodable {
            struct Config: Decodable { let arrivalRunwayConfig, departureRunwayConfig: String?; let arrivalRate: Int? }
            struct Ice: Decodable { let expTime: String? }
            let airportId: String, airportConfig: Config?, deicing: Ice?
        }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [:] }
        return Dictionary(rows.map { r in (r.airportId, (r.airportConfig.flatMap { c in c.arrivalRunwayConfig.map { .init(landing: $0, leaving: c.departureRunwayConfig ?? "", perHour: c.arrivalRate) } }, r.deicing != nil)) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: Weather stations

    public static func reports(_ data: Data) -> [String: FieldReport] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [:] }
        var out: [String: FieldReport] = [:]
        for r in rows {
            guard let icao = r["icaoId"] as? String, let a = HubList.airport(icao: icao), let at = r["obsTime"] as? Double else { continue }
            func n(_ k: String) -> Double? { r[k] as? Double ?? (r[k] as? String).flatMap { Double($0.replacingOccurrences(of: "+", with: "")) } }
            let clouds = (r["clouds"] as? [[String: Any]] ?? []).filter { ["BKN", "OVC", "OVX", "VV"].contains($0["cover"] as? String ?? "") }.compactMap { $0["base"] as? Double }
            out[a.code] = FieldReport(at: Date(timeIntervalSince1970: at), celsius: n("temp"), windKmh: n("wspd").map { $0 * 1.852 }, gustKmh: n("wgst").map { $0 * 1.852 }, visibilityMeters: n("visib").map { $0 * 1609.34 },
                                      ceilingFeet: clouds.min(), codes: (r["wxString"] as? String ?? "").split(separator: " ").map(String.init))
        }
        return out
    }

    // MARK: Asking

    public static let agent = "Contrail/0.1 (personal flight tracker)"
    private static func ask(_ u: URL, _ s: URLSession) async -> Data? {
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25); r.setValue(agent, forHTTPHeaderField: "User-Agent")
        guard let (d, x) = try? await s.data(for: r), (x as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }
    public struct Answer: Sendable { public var issues: [String: [AirportStatus.Issue]]?, details: [String: (runways: AirportStatus.Runways?, deicing: Bool)] = [:], reports: [String: FieldReport]? }
    /// Everything free in three questions, whatever the number of airports.
    public static func fetch(_ airports: [Airport], faa: URL = URL(string: "https://nasstatus.faa.gov/api/")!, weather: URL = URL(string: "https://aviationweather.gov/api/data/metar")!, session: URLSession = .shared) async -> Answer {
        async let a = ask(faa.appending(path: "airport-status-information"), session), b = ask(faa.appending(path: "airport-events"), session)
        async let c = ask(weather.appending(queryItems: [.init(name: "ids", value: airports.compactMap(HubList.icao).joined(separator: ",")), .init(name: "format", value: "json")]), session)
        let (x, y, z) = await (a, b, c)
        return Answer(issues: x.map(Self.faa), details: y.map(Self.details) ?? [:], reports: z.map(Self.reports))
    }
}

extension AeroAPI {
    /// Every airport FlightAware says is running late, anywhere. Two pages at most, about 10¢.
    public func worldDelays() async throws -> [String: [AirportStatus.Issue]] {
        struct Reply: Decodable { struct Row: Decodable { struct Why: Decodable { let reason: String? }; let airport: String, delaySecs: Double?, reasons: [Why]? }; let delays: [Row] }
        let r: Reply = try await get(["airports", "delays"], ["max_pages": "2"], cost: 0.05, pages: 2)
        return Dictionary(r.delays.compactMap { d in
            guard let a = HubList.airport(icao: d.airport), let s = d.delaySecs, s >= 600 else { return nil }
            return (a.code, [.init(kind: .delays, reason: AirportFeeds.plain(d.reasons?.compactMap(\.reason).first), minutes: s / 60, source: .flightAware)])
        }, uniquingKeysWith: { a, _ in a })
    }
}
