import Foundation

/// The weather an airport's own forecasters expect, hour by hour, read from its TAF.
public struct SkyHour: Hashable, Sendable, Identifiable {
    public let at: Date
    /// What could slow the airport down, or nil when nothing stands out.
    public let text, icon: String?
    /// From 0 to 1, with passing or merely possible weather counting for less.
    public let strength: Double
    public let certain: Bool
    public var id: Date { at }
}

public enum SkyOutlook {
    public static func hours(_ data: Data, from now: Date, count: Int = 24) -> [SkyHour] {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], let taf = all.first, let parts = taf["fcsts"] as? [[String: Any]], let last = taf["validTimeTo"] as? Double else { return [] }
        let start = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600
        func number(_ v: Any?) -> Double? { v as? Double ?? (v as? String).flatMap { Double($0.replacingOccurrences(of: "+", with: "")) } }
        func report(_ p: [String: Any], over base: FieldReport?, at t: Date) -> FieldReport {
            let sky = (p["clouds"] as? [[String: Any]])?.filter { ["BKN", "OVC", "OVX", "VV"].contains($0["cover"] as? String ?? "") }.compactMap { number($0["base"]) }.min() ?? number(p["vertVis"])
            let codes = (p["wxString"] as? String)?.split(separator: " ").map(String.init)
            return FieldReport(at: t, celsius: nil, windKmh: number(p["wspd"]).map { $0 * 1.852 } ?? base?.windKmh, gustKmh: number(p["wgst"]).map { $0 * 1.852 } ?? (p["wspd"] is NSNull ? base?.gustKmh : nil),
                               visibilityMeters: number(p["visib"]).map { $0 * 1609.34 } ?? base?.visibilityMeters, ceilingFeet: sky ?? ((p["clouds"] as? [Any])?.isEmpty == false ? nil : base?.ceilingFeet), codes: codes ?? base?.codes ?? [])
        }
        return (0..<count).compactMap { h in
            let t = start + Double(h) * 3600, date = Date(timeIntervalSince1970: t); guard t < last else { return nil }
            var base: FieldReport?, passing: [(FieldReport, Double)] = []
            for p in parts {
                guard let a = number(p["timeFrom"]), let b = number(p["timeTo"]), a < t + 3600 else { continue }
                switch p["fcstChange"] as? String {
                case nil, "FM": base = report(p, over: nil, at: date)
                case "BECMG": base = report(p, over: base, at: date)
                default: if b > t { passing.append((report(p, over: base, at: date), (number(p["probability"]) ?? 50) / 100)) }
                }
            }
            let sure = base?.trouble, maybe = passing.compactMap { r, c in r.trouble.map { ($0, $0.strength * max(0.45, c)) } }.max { $0.1 < $1.1 }
            if let m = maybe, m.1 > (sure?.strength ?? 0) { return SkyHour(at: date, text: m.0.text, icon: m.0.icon, strength: m.1, certain: false) }
            return SkyHour(at: date, text: sure?.text, icon: sure?.icon, strength: sure?.strength ?? 0, certain: true)
        }
    }

    /// The day ahead in one sentence.
    public static func summary(_ h: [SkyHour], time: (Date) -> String) -> String? {
        guard !h.isEmpty else { return nil }
        guard let i = h.firstIndex(where: { $0.strength >= 0.3 }) else { return nil }
        // Only the first spell, so its name and its hours belong together.
        let end = h[i...].firstIndex { $0.strength < 0.3 }, spell = h[i..<(end ?? h.count)], sure = spell.contains { $0.certain }
        let what = spell.max { $0.strength < $1.strength }?.text ?? "Rough weather"
        let from = i == 0 ? "now" : "from \(time(h[i].at))", to = end.map { " to \(time(h[$0].at))" } ?? ""
        return "\(what) \(sure ? "" : "possible ")\(from)\(to)"
    }
    public static func url(_ icao: String) -> URL { URL(string: "https://aviationweather.gov/api/data/taf?ids=\(icao)&format=json")! }
}
