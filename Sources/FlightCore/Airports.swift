import Foundation

public enum Airports {
    /// Every airport, biggest first. A few dozen have hand-written names; the rest come from OurAirports.
    public static let all: [Airport] = ranked.map(\.airport)
    private static let byCode = Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0) })
    public static func find(_ code: String) -> Airport? { byCode[code.trimmingCharacters(in: .whitespaces).uppercased()] }

    private static let ranked: [(airport: Airport, rank: Int)] = {
        let own = Dictionary(uniqueKeysWithValues: table.split(separator: "\n").map { line in
            let p = line.split(separator: "|").map(String.init)
            return (p[0], Airport(code: p[0], name: p[1], city: p[2], country: p[3], latitude: Double(p[4])!, longitude: Double(p[5])!, timeZoneID: p[6]))
        })
        let english = Locale(identifier: "en_US")
        var names: [Substring: String] = [:]
        let rows = AirportData.rows.split(separator: "\n").compactMap { line -> (airport: Airport, rank: Int)? in
            let p = line.split(separator: "|")
            guard p.count == 8, let la = Double(p[4]), let lo = Double(p[5]), let rank = Int(p[7]) else { return nil }
            if let a = own[String(p[0])] { return (a, 9) }
            let country = names[p[3]] ?? english.localizedString(forRegionCode: String(p[3])) ?? String(p[3])
            names[p[3]] = country
            return (Airport(code: String(p[0]), name: String(p[1]), city: String(p[2]), country: country, latitude: la, longitude: lo, timeZoneID: String(p[6])), rank)
        }
        return rows.sorted { ($1.rank, $0.airport.code) < ($0.rank, $1.airport.code) }
    }()

    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")) }

    /// Codes for a whole code, city or country name.
    static func codes(named s: String) -> [String]? { places[fold(s)] }
    private static let places: [String: [String]] = {
        var d: [String: [String]] = [:]
        for a in all { for k in Set([fold(a.code), fold(a.city), fold(a.country)]) { d[k, default: []].append(a.code) } }
        return d
    }()

    private static let byCity = Dictionary(grouping: all, by: { fold($0.city) })
    /// An airport by its code, or a city's busiest one.
    static func city(_ s: String, busy: (String) -> Int) -> Airport? {
        if s.count == 3, let a = find(s) { return a }
        guard let l = byCity[fold(s)] else { return nil }; let most = l.map { busy($0.code) }.max() ?? 0; return l.first { busy($0.code) == most }
    }

    private static let searchable = all.map { (airport: $0, city: fold($0.city), text: fold("\($0.city) \($0.name) \($0.country)")) }
    /// Airports matching something half-typed, best first.
    public static func suggestions(for text: String, limit: Int = 4) -> [Airport] {
        let q = fold(text.trimmingCharacters(in: .whitespaces))
        guard q.count >= 2 else { return [] }
        var start: [Airport] = [], inside: [Airport] = []
        for s in searchable {
            if s.city.hasPrefix(q) { start.append(s.airport); if start.count == limit { break } }
            else if inside.count < limit, s.text.hasPrefix(q) || s.text.contains(" " + q) { inside.append(s.airport) }
        }
        return Array((start + inside).prefix(limit))
    }

    private static let table = """
    YYZ|Toronto Pearson|Toronto|Canada|43.677|-79.631|America/Toronto
    YUL|Montréal–Trudeau|Montreal|Canada|45.470|-73.741|America/Toronto
    YVR|Vancouver Intl|Vancouver|Canada|49.195|-123.184|America/Vancouver
    YYC|Calgary Intl|Calgary|Canada|51.114|-114.020|America/Edmonton
    YOW|Ottawa Intl|Ottawa|Canada|45.322|-75.669|America/Toronto
    YHZ|Halifax Stanfield|Halifax|Canada|44.881|-63.509|America/Halifax
    JFK|John F. Kennedy|New York|United States|40.640|-73.779|America/New_York
    LGA|LaGuardia|New York|United States|40.777|-73.873|America/New_York
    EWR|Newark Liberty|Newark|United States|40.693|-74.169|America/New_York
    BOS|Logan|Boston|United States|42.364|-71.005|America/New_York
    DCA|Reagan National|Washington|United States|38.852|-77.038|America/New_York
    ATL|Hartsfield–Jackson|Atlanta|United States|33.637|-84.428|America/New_York
    MIA|Miami Intl|Miami|United States|25.793|-80.291|America/New_York
    MCO|Orlando Intl|Orlando|United States|28.429|-81.309|America/New_York
    ORD|O'Hare|Chicago|United States|41.979|-87.905|America/Chicago
    DFW|Dallas/Fort Worth|Dallas|United States|32.897|-97.038|America/Chicago
    IAH|Bush Intercontinental|Houston|United States|29.984|-95.341|America/Chicago
    AUS|Austin–Bergstrom|Austin|United States|30.194|-97.670|America/Chicago
    MSP|Minneapolis–St Paul|Minneapolis|United States|44.882|-93.222|America/Chicago
    DEN|Denver Intl|Denver|United States|39.862|-104.673|America/Denver
    PHX|Sky Harbor|Phoenix|United States|33.434|-112.012|America/Phoenix
    LAS|Harry Reid|Las Vegas|United States|36.080|-115.152|America/Los_Angeles
    LAX|Los Angeles Intl|Los Angeles|United States|33.942|-118.408|America/Los_Angeles
    SFO|San Francisco Intl|San Francisco|United States|37.619|-122.375|America/Los_Angeles
    SEA|Seattle–Tacoma|Seattle|United States|47.449|-122.309|America/Los_Angeles
    HNL|Daniel K. Inouye|Honolulu|United States|21.319|-157.922|Pacific/Honolulu
    MEX|Benito Juárez|Mexico City|Mexico|19.436|-99.072|America/Mexico_City
    CUN|Cancún Intl|Cancun|Mexico|21.037|-86.877|America/Cancun
    GRU|Guarulhos|São Paulo|Brazil|-23.432|-46.470|America/Sao_Paulo
    LHR|Heathrow|London|United Kingdom|51.471|-0.462|Europe/London
    CDG|Charles de Gaulle|Paris|France|49.013|2.550|Europe/Paris
    AMS|Schiphol|Amsterdam|Netherlands|52.309|4.764|Europe/Amsterdam
    FRA|Frankfurt|Frankfurt|Germany|50.033|8.571|Europe/Berlin
    MAD|Barajas|Madrid|Spain|40.472|-3.561|Europe/Madrid
    BCN|El Prat|Barcelona|Spain|41.297|2.078|Europe/Madrid
    FCO|Fiumicino|Rome|Italy|41.800|12.239|Europe/Rome
    LIS|Humberto Delgado|Lisbon|Portugal|38.774|-9.134|Europe/Lisbon
    KEF|Keflavík|Reykjavik|Iceland|63.985|-22.606|Atlantic/Reykjavik
    IST|Istanbul|Istanbul|Türkiye|41.261|28.742|Europe/Istanbul
    DXB|Dubai Intl|Dubai|United Arab Emirates|25.253|55.364|Asia/Dubai
    DEL|Indira Gandhi|Delhi|India|28.556|77.100|Asia/Kolkata
    SIN|Changi|Singapore|Singapore|1.350|103.994|Asia/Singapore
    HKG|Hong Kong Intl|Hong Kong|Hong Kong|22.309|113.915|Asia/Hong_Kong
    PVG|Pudong|Shanghai|China|31.143|121.805|Asia/Shanghai
    ICN|Incheon|Seoul|South Korea|37.469|126.451|Asia/Seoul
    HND|Haneda|Tokyo|Japan|35.552|139.780|Asia/Tokyo
    NRT|Narita|Tokyo|Japan|35.765|140.386|Asia/Tokyo
    SYD|Kingsford Smith|Sydney|Australia|-33.946|151.177|Australia/Sydney
    """
}
