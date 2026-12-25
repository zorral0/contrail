import FlightCore
import Foundation

/// An airport's runways, terminals and gates. Big airports' shapes come with the app; gates are fetched once from
/// OpenStreetMap and kept, since they hardly ever change.
enum AirportMap {
    private static let folder = LogbookFile.defaultURL.deletingLastPathComponent().appendingPathComponent("airport-maps")

    static func load(_ airport: Airport) async -> AirportLayout? {
        let code = airport.code.uppercased(), bundled = AirportLayout.bundled(code), file = folder.appendingPathComponent("\(code)-2.json")
        if let d = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(AirportLayout.self, from: d), !kept.isEmpty { return merge(bundled, kept, code) }
        guard case .real = Settings.free, let osm = await fetch(airport, bundled) else {
            // An older map without gates still beats none.
            if let d = try? Data(contentsOf: folder.appendingPathComponent("\(code).json")), let old = try? JSONDecoder().decode(AirportLayout.self, from: d), !old.isEmpty { return merge(bundled, old, code) }
            return bundled
        }
        let made = merge(bundled, osm, code)
        if let d = try? JSONEncoder().encode(made) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? d.write(to: file, options: .atomic)
        }
        return made
    }

    /// The box to ask about: around the terminals when they're known, or the middle of the airport.
    private static func box(_ a: Airport, _ l: AirportLayout?, _ span: Double) -> (s: Double, w: Double, n: Double, e: Double) {
        let wide = 1 / max(0.25, cos(a.latitude * .pi / 180)), pts = l?.terminals.flatMap(\.ring) ?? []
        if span > 0.013, let s = pts.map(\.latitude).min(), let n = pts.map(\.latitude).max(), let w = pts.map(\.longitude).min(), let e = pts.map(\.longitude).max(), n - s < 0.06 {
            return (s - 0.003, w - 0.003 * wide, n + 0.003, e + 0.003 * wide)
        }
        let m = Geo.middle(of: pts) ?? a.coordinate
        return (m.latitude - span, m.longitude - span * wide, m.latitude + span, m.longitude + span * wide)
    }
    private static func ask(_ r: URLRequest) async -> (Data, Int)? {
        var r = r; r.setValue(AirportFeeds.agent, forHTTPHeaderField: "User-Agent")
        guard let (d, x) = try? await URLSession.shared.data(for: r), let h = x as? HTTPURLResponse else { return nil }
        return (d, h.statusCode)
    }
    private static func fetch(_ a: Airport, _ bundled: AirportLayout?) async -> AirportLayout? {
        // Overpass sends just the airport's own shapes, but it's often busy.
        let b = box(a, bundled, 0.024), area = String(format: "(%.4f,%.4f,%.4f,%.4f)", b.s, b.w, b.n, b.e)
        var q = URLRequest(url: URL(string: "https://overpass-api.de/api/interpreter")!, timeoutInterval: 9); q.httpMethod = "POST"
        var form = URLComponents(); form.queryItems = [.init(name: "data", value: "[out:json][timeout:8];(node[\"aeroway\"=\"gate\"]\(area);way[\"aeroway\"~\"^(terminal|runway|taxiway)$\"]\(area);relation[\"aeroway\"=\"terminal\"]\(area););(._;>;);out;")]
        q.httpBody = form.percentEncodedQuery.map { Data($0.utf8) }
        if let (d, code) = await ask(q), code == 200, let l = AirportLayout.parseOverpass(d, code: a.code) { return l }
        // The main map sends everything in the box, and refuses boxes with too much in them.
        for span in [0.014, 0.008] {
            guard !Task.isCancelled else { return nil }
            let b = box(a, bundled, span), box = String(format: "%.4f,%.4f,%.4f,%.4f", b.w, b.s, b.e, b.n)
            guard let u = URL(string: "https://api.openstreetmap.org/api/0.6/map.json?bbox=\(box)"), let (d, code) = await ask(URLRequest(url: u, timeoutInterval: 30)) else { return nil }
            if code == 400 { continue }
            return code == 200 ? AirportLayout.parseOverpass(d, code: a.code) : nil
        }
        return nil
    }
    /// The bundled shapes were checked over by hand, so they win where there are any.
    private static func merge(_ b: AirportLayout?, _ o: AirportLayout, _ code: String) -> AirportLayout {
        AirportLayout(code: code, runways: b?.runways.isEmpty == false ? b!.runways : o.runways, terminals: b?.terminals.isEmpty == false ? b!.terminals : o.terminals,
                      taxiways: b?.taxiways.isEmpty == false ? b!.taxiways : Array(o.taxiways.prefix(60)), gates: o.gates ?? [])
    }
}
