import Foundation

/// The few things worth knowing before you land somewhere new: money, plugs and who to call.
public struct CountryGuide: Sendable, Hashable {
    public let code, currency: String
    /// Letters of the plug types in use, most common first.
    public let plugs: [String]
    public let volts: Int
    /// The number to call, in plain words when there's more than one.
    public let emergency: String

    /// Country, currency, plugs, volts, emergency.
    private static let table = """
    US|USD|A B|120|911
    CA|CAD|A B|120|911
    PR|USD|A B|120|911
    VI|USD|A B|120|911
    MX|MXN|A B|127|911
    GB|GBP|G|230|999 or 112
    GG|GBP|G|230|999 or 112
    JE|GBP|G|230|999 or 112
    IM|GBP|G|230|999 or 112
    GI|GIP|G C|230|999 or 112
    IE|EUR|G|230|112 or 999
    DE|EUR|F C|230|112
    FR|EUR|E C|230|112
    GP|EUR|E C|230|112
    MQ|EUR|E C|230|112
    ES|EUR|F C|230|112
    PT|EUR|F C|230|112
    IT|EUR|L F C|230|112
    NL|EUR|F C|230|112
    BE|EUR|E C|230|112
    LU|EUR|F C|230|112
    AT|EUR|F C|230|112
    FI|EUR|F C|230|112
    GR|EUR|F C|230|112
    MT|EUR|G|230|112
    CY|EUR|G|230|112
    SI|EUR|F C|230|112
    SK|EUR|E C|230|112
    HR|EUR|F C|230|112
    BG|EUR|F C|230|112
    EE|EUR|F C|230|112
    LV|EUR|F C|230|112
    LT|EUR|F C|230|112
    CH|CHF|J C|230|112
    NO|NOK|F C|230|112
    SE|SEK|F C|230|112
    DK|DKK|K E C|230|112
    FO|DKK|K C|230|112
    IS|ISK|F C|230|112
    PL|PLN|E C|230|112
    CZ|CZK|E C|230|112
    HU|HUF|F C|230|112
    RO|RON|F C|230|112
    RS|RSD|F C|230|112
    MK|MKD|F C|230|112
    AL|ALL|F C|230|112
    TR|TRY|F C|230|112
    GE|GEL|F C|220|112
    AM|AMD|F C|230|112
    KZ|KZT|F C|220|112
    IL|ILS|H C|230|100 for police, 101 for an ambulance
    AE|AED|G|230|999 for police, 998 for an ambulance
    QA|QAR|G|240|999
    BH|BHD|G|230|999
    KW|KWD|G|240|112
    OM|OMR|G|240|9999
    SA|SAR|G|230|999 for police, 997 for an ambulance
    JO|JOD|G J C|230|911
    EG|EGP|F C|220|122 for police, 123 for an ambulance
    MA|MAD|E C|220|19 for police, 15 for an ambulance
    ZA|ZAR|M N C|230|112 from a mobile
    KE|KES|G|240|999 or 112
    JP|JPY|A|100|110 for police, 119 for an ambulance
    KR|KRW|F C|220|112 for police, 119 for an ambulance
    CN|CNY|A I|220|110 for police, 120 for an ambulance
    TW|TWD|A B|110|110 for police, 119 for an ambulance
    HK|HKD|G|220|999
    MO|MOP|G|230|999
    SG|SGD|G|230|999 for police, 995 for an ambulance
    MY|MYR|G|240|999
    TH|THB|A B C O|230|191 for police, 1669 for an ambulance
    VN|VND|A C|220|113 for police, 115 for an ambulance
    PH|PHP|A B|220|911
    ID|IDR|C F|230|112
    IN|INR|D C M|230|112
    LK|LKR|G D|230|119 for police, 1990 for an ambulance
    NP|NPR|C D M|230|100 for police, 102 for an ambulance
    AU|AUD|I|230|000
    NZ|NZD|I|230|111
    FJ|FJD|I|240|917 for police, 911 for an ambulance
    BR|BRL|N C|127|190 for police, 192 for an ambulance
    AR|ARS|I C|220|911
    CL|CLP|L C|220|133 for police, 131 for an ambulance
    PE|PEN|A C|220|105 for police, 106 for an ambulance
    CO|COP|A B|110|123
    EC|USD|A B|120|911
    UY|UYU|L F C|230|911
    PA|USD|A B|120|911
    CR|CRC|A B|120|911
    DO|DOP|A B|120|911
    JM|JMD|A B|110|119 for police, 110 for an ambulance
    BS|BSD|A B|120|919 or 911
    BM|BMD|A B|120|911
    KY|KYD|A B|120|911
    AG|XCD|A B|230|911 or 999
    TT|TTD|A B|115|999 for police, 811 for an ambulance
    AW|AWG|A B F|127|911
    """
    private static let all: [String: CountryGuide] = {
        let english = Locale(identifier: "en_US")
        return Dictionary(table.split(separator: "\n").compactMap { l in
            let p = l.trimmingCharacters(in: .whitespaces).split(separator: "|").map(String.init); guard p.count == 5, let v = Int(p[3]), let name = english.localizedString(forRegionCode: p[0]) else { return nil }
            return (name, CountryGuide(code: p[0], currency: p[1], plugs: p[2].split(separator: " ").map(String.init), volts: v, emergency: p[4]))
        }, uniquingKeysWith: { a, _ in a })
    }()
    public static func find(_ country: String) -> CountryGuide? { all[country] ?? (country == "USA" ? all["United States"] : country == "Turkey" ? all["Türkiye"] : country == "Hong Kong" ? all["Hong Kong SAR China"] : country == "Macau" ? all["Macao SAR China"] : nil) }
    static var count: Int { all.count }

    /// How your chargers from home will do there.
    public func plugNote(from home: CountryGuide?) -> String {
        let types = plugs.count == 1 ? "type \(plugs[0])" : "types \(plugs.dropLast().joined(separator: ", ")) and \(plugs.last!)"
        guard let home else { return "\(types.prefix(1).uppercased() + types.dropFirst()), \(volts) V" }
        func fits(_ p: String) -> Bool { plugs.contains(p) || p == "A" && plugs.contains("B") || p == "C" && !Set(plugs).isDisjoint(with: ["E", "F", "J", "K", "L", "N", "O"]) || (p == "E" || p == "F") && !Set(plugs).isDisjoint(with: ["E", "F"]) }
        let ok = fits(home.plugs[0]), far = abs(volts - home.volts) > 60
        // Two-pin plugs go in, three-pin ones may not.
        if ok, home.plugs.contains("B"), !plugs.contains("B") { return "Two-pin plugs fit. Three-pin need an adapter" }
        return ok ? "Your plugs fit" + (far ? ", \(volts) V" : "") : "Adapter for \(types)" + (far ? ", \(volts) V" : "")
    }
}
