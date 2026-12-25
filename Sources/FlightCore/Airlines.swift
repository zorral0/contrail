import Foundation

public struct Airline: Hashable, Sendable, Identifiable {
    public let code, icao, name: String
    public var id: String { code }
    public init(code: String, icao: String, name: String) { self.code = code; self.icao = icao; self.name = name }
}

public enum Airlines {
    public static let all: [Airline] = {
        var seen = Set<String>()
        return (table + "\n" + AirlineData.rows).split(separator: "\n").compactMap { let p = $0.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }; return p.count == 3 && seen.insert(p[0]).inserted ? Airline(code: p[0], icao: p[1], name: p[2]) : nil }
    }()
    /// The ones worth looking for in loose text. The rest have codes like IT, ME and UP, which turn up in ordinary writing.
    static let common = Array(all.prefix(table.split(separator: "\n").count)), commonCodes = Set(common.map(\.code))
    private static let byCode = Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0) })
    private static let icaos = Dictionary(all.filter { !$0.icao.isEmpty }.map { ($0.icao, $0) }, uniquingKeysWith: { a, _ in a })
    static func byICAO(_ code: String) -> Airline? { icaos[code] }
    public static func find(_ code: String) -> Airline? { byCode[code.trimmingCharacters(in: .whitespaces).uppercased()] }

    private static let byName = Dictionary(all.flatMap { a in [(Airports.fold(a.name), a), (Airports.fold(a.name).replacingOccurrences(of: #" (air ?lines|airways|air|aviation)$"#, with: "", options: .regularExpression), a)] }, uniquingKeysWith: { a, _ in a })
    /// The airline with exactly this name, give or take "Airlines" on the end.
    static func named(_ s: String) -> Airline? { let k = Airports.fold(s); return k.count < 3 ? nil : byName[k] ?? byName[k.replacingOccurrences(of: #" (air ?lines|airways|air)$"#, with: "", options: .regularExpression)] }

    /// Airlines matching a half-typed name or code, best first. The list itself runs from most to least likely.
    public static func suggestions(for text: String, limit: Int = 4) -> [Airline] {
        let q = Airports.fold(text.trimmingCharacters(in: .whitespaces)); guard !q.isEmpty else { return [] }
        let exact = all.filter { $0.code.lowercased() == q || $0.icao.lowercased() == q }
        let start = all.filter { Airports.fold($0.name).hasPrefix(q) }, word = q.count < 2 ? [] : all.filter { Airports.fold($0.name).contains(" " + q) }
        var seen = Set<String>(); return Array((exact + start + word).filter { seen.insert($0.code).inserted }.prefix(limit))
    }

    /// Splits "AC123", "ac 123" or "Air Canada 123" into an airline and a flight number.
    public static func flight(in text: String) -> (airline: Airline, number: String)? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let r = t.range(of: #"\d{1,4}$"#, options: .regularExpression), r.lowerBound > t.startIndex else { return nil }
        let name = t[..<r.lowerBound].trimmingCharacters(in: .whitespaces), digits = String(t[r]), number = String(digits.drop { $0 == "0" })
        guard !number.isEmpty else { return nil }
        if let a = find(name) ?? all.first(where: { $0.icao == name.uppercased() || Airports.fold($0.name) == Airports.fold(name) }) { return (a, number) }
        // Codes such as 5J or B6 hold a digit of their own. Any other two-character code is accepted as typed.
        if t.count > 2, let a = find(String(t.prefix(2))), t.dropFirst(2).allSatisfy(\.isNumber) { return (a, String(t.dropFirst(2))) }
        if name.count == 2, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { let c = name.uppercased(); return (Airline(code: c, icao: "", name: c), number) }
        return nil
    }

    /// The airline's alliance, as of late 2026.
    public static func alliance(_ code: String) -> String? {
        switch code {
        case "AC", "UA", "LH", "LX", "OS", "SN", "TP", "A3", "TK", "MS", "ET", "SA", "AI", "LO", "AV", "CM", "NZ", "SQ", "TG", "NH", "OZ", "BR", "CA", "AZ": "Star Alliance"
        case "AA", "AS", "HA", "BA", "AY", "IB", "QR", "AT", "CX", "JL", "QF", "MH", "FJ": "oneworld"
        case "DL", "AF", "KL", "SK", "UX", "VS", "SV", "KQ", "AM", "AR", "KE", "CI", "MU", "VN", "GA": "SkyTeam"
        default: nil
        }
    }
    private static let sites = ["AC": "aircanada.com", "WS": "westjet.com", "PD": "flyporter.com", "TS": "airtransat.com", "F8": "flyflair.com", "UA": "united.com", "DL": "delta.com", "AA": "aa.com", "WN": "southwest.com", "B6": "jetblue.com", "AS": "alaskaair.com", "F9": "flyfrontier.com", "HA": "hawaiianairlines.com", "SY": "suncountry.com", "G4": "allegiantair.com", "BA": "britishairways.com", "VS": "virginatlantic.com", "LH": "lufthansa.com", "AF": "airfrance.com", "KL": "klm.com", "LX": "swiss.com", "OS": "austrian.com", "SN": "brusselsairlines.com", "SK": "flysas.com", "AY": "finnair.com", "FI": "icelandair.com", "IB": "iberia.com", "VY": "vueling.com", "UX": "aireuropa.com", "TP": "flytap.com", "AZ": "ita-airways.com", "EI": "aerlingus.com", "FR": "ryanair.com", "U2": "easyjet.com", "W6": "wizzair.com", "DY": "norwegian.com", "LO": "lot.com", "BT": "airbaltic.com", "LS": "jet2.com", "BY": "tui.co.uk", "HV": "transavia.com", "PC": "flypgs.com", "A3": "aegeanair.com", "TK": "turkishairlines.com", "LY": "elal.com", "EK": "emirates.com", "QR": "qatarairways.com", "EY": "etihad.com", "FZ": "flydubai.com", "SV": "saudia.com", "GF": "gulfair.com", "MS": "egyptair.com", "AT": "royalairmaroc.com", "ET": "ethiopianairlines.com", "KQ": "kenya-airways.com", "SA": "flysaa.com", "AI": "airindia.com", "6E": "goindigo.in", "SG": "spicejet.com", "JL": "jal.co.jp", "NH": "ana.co.jp", "KE": "koreanair.com", "OZ": "flyasiana.com", "CX": "cathaypacific.com", "SQ": "singaporeair.com", "TG": "thaiairways.com", "MH": "malaysiaairlines.com", "GA": "garuda-indonesia.com", "VN": "vietnamairlines.com", "CI": "china-airlines.com", "BR": "evaair.com", "QF": "qantas.com", "NZ": "airnewzealand.com", "VA": "virginaustralia.com", "FJ": "fijiairways.com", "AM": "aeromexico.com", "AV": "avianca.com", "CM": "copaair.com", "LA": "latamairlines.com", "AR": "aerolineas.com.ar"]
    /// Nil when we don't know the address for certain.
    public static func website(_ code: String) -> String? { sites[code].map { "www." + $0 } }

    private static let table = """
    AC|ACA|Air Canada
    WS|WJA|WestJet
    PD|POE|Porter
    TS|TSC|Air Transat
    F8|FLE|Flair
    UA|UAL|United
    DL|DAL|Delta
    AA|AAL|American
    WN|SWA|Southwest
    B6|JBU|JetBlue
    AS|ASA|Alaska
    NK|NKS|Spirit
    F9|FFT|Frontier
    HA|HAL|Hawaiian
    SY|SCX|Sun Country
    G4|AAY|Allegiant
    BA|BAW|British Airways
    VS|VIR|Virgin Atlantic
    LH|DLH|Lufthansa
    AF|AFR|Air France
    KL|KLM|KLM
    LX|SWR|SWISS
    OS|AUA|Austrian
    SN|BEL|Brussels Airlines
    SK|SAS|SAS
    AY|FIN|Finnair
    FI|ICE|Icelandair
    IB|IBE|Iberia
    VY|VLG|Vueling
    UX|AEA|Air Europa
    TP|TAP|TAP Air Portugal
    AZ|ITY|ITA Airways
    EI|EIN|Aer Lingus
    FR|RYR|Ryanair
    U2|EZY|easyJet
    W6|WZZ|Wizz Air
    DY|NAX|Norwegian
    LO|LOT|LOT
    BT|BTI|airBaltic
    LS|EXS|Jet2
    BY|TOM|TUI Airways
    HV|TRA|Transavia
    PC|PGT|Pegasus
    A3|AEE|Aegean
    TK|THY|Turkish Airlines
    LY|ELY|El Al
    EK|UAE|Emirates
    QR|QTR|Qatar Airways
    EY|ETD|Etihad
    FZ|FDB|flydubai
    SV|SVA|Saudia
    GF|GFA|Gulf Air
    MS|MSR|EgyptAir
    AT|RAM|Royal Air Maroc
    ET|ETH|Ethiopian
    KQ|KQA|Kenya Airways
    SA|SAA|South African Airways
    AI|AIC|Air India
    6E|IGO|IndiGo
    SG|SEJ|SpiceJet
    SQ|SIA|Singapore Airlines
    TR|TGW|Scoot
    CX|CPA|Cathay Pacific
    JL|JAL|Japan Airlines
    NH|ANA|All Nippon Airways
    KE|KAL|Korean Air
    OZ|AAR|Asiana
    CI|CAL|China Airlines
    BR|EVA|EVA Air
    CA|CCA|Air China
    MU|CES|China Eastern
    CZ|CSN|China Southern
    HU|CHH|Hainan Airlines
    TG|THA|Thai Airways
    MH|MAS|Malaysia Airlines
    AK|AXM|AirAsia
    GA|GIA|Garuda Indonesia
    VN|HVN|Vietnam Airlines
    PR|PAL|Philippine Airlines
    5J|CEB|Cebu Pacific
    QF|QFA|Qantas
    JQ|JST|Jetstar
    VA|VOZ|Virgin Australia
    NZ|ANZ|Air New Zealand
    FJ|FJI|Fiji Airways
    AM|AMX|Aeroméxico
    Y4|VOI|Volaris
    VB|VIV|Viva
    CM|CMP|Copa
    AV|AVA|Avianca
    LA|LAN|LATAM
    G3|GLO|Gol
    AD|AZU|Azul
    AR|ARG|Aerolíneas Argentinas
    WG|SWG|Sunwing
    """
}

/// Reads a typed day: "today", "Friday", "10/5", "Dec 3", "3 Dec 2024".
public enum DayText {
    public static func parse(_ text: String, now: Date, calendar: Calendar = .current) -> Date? {
        let t = Airports.fold(text).replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return nil }
        let today = calendar.startOfDay(for: now)
        for (word, n) in [("today", 0), ("tomorrow", 1), ("yesterday", -1)] where t.count >= 3 && word.hasPrefix(t) { return calendar.date(byAdding: .day, value: n, to: today) }
        var english = Calendar(identifier: .gregorian); english.locale = Locale(identifier: "en_US")
        if t.count >= 3, let d = english.weekdaySymbols.firstIndex(where: { $0.lowercased().hasPrefix(t) }) {
            return calendar.date(byAdding: .day, value: (d + 1 - calendar.component(.weekday, from: today) + 7) % 7, to: today)
        }
        func make(_ y: Int?, _ m: Int, _ d: Int) -> Date? {
            guard (1...12).contains(m), (1...31).contains(d) else { return nil }
            func day(_ y: Int) -> Date? { calendar.date(from: DateComponents(year: y, month: m, day: d)).flatMap { calendar.component(.day, from: $0) == d ? $0 : nil } }
            if let y { return day(y < 100 ? 2000 + y : y) }
            // Without a year, take whichever is nearest, since trips are added before and after they happen.
            let y = calendar.component(.year, from: today)
            return [y - 1, y, y + 1].compactMap(day).min { abs($0.timeIntervalSince(today)) < abs($1.timeIntervalSince(today)) }
        }
        let parts = t.split { " /-.".contains($0) }.map(String.init), n = parts.map { Int($0) }
        guard (2...3).contains(parts.count) else { return nil }
        if parts.count == 3, let y = n[0], y > 31 { return n[1].flatMap { m in n[2].flatMap { make(y, m, $0) } } }
        let year = parts.count == 3 ? n[2] : nil
        if parts.count == 3, year == nil { return nil }
        func month(_ s: String) -> Int? { s.count < 3 ? nil : english.monthSymbols.firstIndex { $0.lowercased().hasPrefix(s) }.map { $0 + 1 } }
        if let m = n[0], let d = n[1] { return m > 12 ? make(year, d, m) : make(year, m, d) }
        if let m = month(parts[0]), let d = n[1] { return make(year, m, d) }
        if let m = month(parts[1]), let d = n[0] { return make(year, m, d) }
        return nil
    }
}
