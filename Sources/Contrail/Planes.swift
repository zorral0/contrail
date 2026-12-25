import FlightCore
import SceneKit
import SwiftUI

#if os(macOS)
typealias PlatformImage = NSImage
typealias PlatformColor = NSColor
#else
typealias PlatformImage = UIImage
typealias PlatformColor = UIColor
#endif

/// Picks the closest real aircraft and paint for a flight.
struct Plane: Hashable, Sendable {
    let model, airline, body: String, engine: String?
    /// The plane whose published paint this one borrows, and any words on it to leave behind.
    var from: String?, erase: [[Int]] = []
    /// The sheet of paint, when it belongs to another version of the same plane.
    var skin: String?
    /// How far back the front half of a borrowed design runs before it gives way to the tail's, for airlines with a long name.
    var join = 0.57
    /// The type being shown, with "a" or "an", when it isn't the type being flown.
    var standIn: String?

    private struct Paint: Decodable { let model, airline, body: String; let engine, skin: String? }
    /// The app carries only the list of paints. Models are read from the project while the artwork is being drawn.
    private static let folder = ProcessInfo.processInfo.environment["CONTRAIL_PLANES"].map { URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL?.appending(path: "Art")
    static let everyPaint: [Plane] = (folder.flatMap { try? JSONDecoder().decode([Paint].self, from: Data(contentsOf: $0.appending(path: "liveries.json"))) } ?? []).map { Plane(model: $0.model, airline: $0.airline, body: $0.body, engine: $0.engine, skin: $0.skin) }

    /// Airlines whose design is published for one plane and moved onto another they fly: "airline:plane it comes from@words to leave behind=how far back its name reaches".
    private static let borrowed = [
        "38M": "ACA:320 SWA:b738 ROU:321 SIA:b78xt ARG:b738 ESR:b738 CHH:b738 ETH:b738 NOS:b738 ENT:b738 BLX:b738 SKY:b738 TVP:b738 TOM:b789g AIC:788 SWG:b738",
        "73G": "SWA:b738 UAL:738 WJA:738 ASA:738 GLO:738 VOZ:738 CMP:738 KLM:738 ETH:b738 ARG:b738 LGL:738 CES:738 SVA:320 DAH:738 CCA:738",
        "E75": "ENY:CR9",
        "E70": "ENY:CR9 JAL:738",
        "32Q": "UAL:738 PGT:320 KAL:738 CEB:320 CAL:738 ANZ:320 AXM:320 TSC:738 ETD:789 AZU:a332r CPA:b738 CES:320 QFA:738 TGW:320 KLM:738 MEA:320 THA:333 ICE:738 KAC:320 APJ:320 UZB:320 AIZ:763 TRA:738 CHH:b738",
        "bcs3": "JBU:E90 ACA:320 QLK:320 AFR:320 LZB:320 CYP:320 CTN:320 ANG:738",
        "32N": "AZU:a332r HXA:CR9 CHH:b738",
        "DH4": "JZA:E75 ANA:320 DLH:E90",
        "712": "ASA:738",
        "39M": "AMX:738 FDB:738 LNI:738",
        "E90": "QLK:320 ARG:b738 JAL:738 SAS:320 ASL:320 PEV:E70 RJA:E75",
        "CR7": "EDV:CR9 JZA:CR9",
        "359": "AFR:77W JAL:77W THY:77W IBE:333 KAL:77W CCA:77W CES:333 UAE:77W FJI:333 SWR:320 KAC:77W EDW:333 MSR:77W PAL:77W AIC:788 AFL:77W",
        "332": "ASA:738 LAN:789 AIZ:763",
        "AT7": "AZU:e190 MDA:E90 FIN:E90 ANE:CR9 AEE:320 OAL:320 QFA:dh8d CTN:DH4",
        "320": "THA:333 VOE:319 AIZ:763 ROU:321 RYR:738 GLO:738 DAH:738 HXA:CR9 TUX:AT7 ENT:b738 AZU:a332r",
        "739": "KAL:738 LNI:738 KLM:738 SCX:b738 OMA:738",
        "33N": "CEB:a333r CFG:332 KAC:332 UAE:332 ACI:332 DAH:332",
        "321": "KAL:738 CES:320 TSC:738 QFA:738 ETD:789 CEB:320 AXM:320 DAH:738",
        "78X": "KAL:333",
        "AT4": "JAL:738",
        "e295": "KLM:E75 RJA:E75 LOT:E75 IBB:AT7 SWR:320 TGW:320 LGL:738",
        "789": "OMA:788 KAL:333 CHH:788 CCA:333 AFR:332 ETH:788 CES:333 QTR:788 EVA:77W NOS:b738 ASA:738 MSR:333 RJA:788 AIC:788 UIA:321 BLX:b738",
        "772": "EVA:77W CAL:77W THY:77W ETH:359 CSN:77W AZU:a332r",
        "748": "CPA:77W",
        "333": "ASA:738 CHH:a332r EVA:77W AVA:332 TOM:b789g LNI:738 AIZ:763 CFG:332",
        "77W": "CES:333 REU:b788t GIA:333 ETH:359",
        "35K": "JAL:77W BAW:77W VIR:789 ETD:789 PAL:77W",
        "E29": "TGW:320 RJA:E75 VOZ:738 WIF:DH4 SWR:320",
        "319": "CES:320 WZZ:320 AIZ:763 UAE:332",
        "738": "ROU:321 ISR:320 REU:b788t",
        "788": "ELY:789 TFL:763 ETD:789 AZU:a332r",
        "388": "ANA:77W",
        "763": "AZU:a332r ETH:b738",
    ]
    static let everyWorn: [Plane] = borrowed.sorted { $0.key < $1.key }.flatMap { m, list in list.split(separator: " ").map { x in
        func part(_ mark: Character) -> [String] { x.split(separator: mark).dropFirst().map { String($0.prefix { !":#@=".contains($0) }) } }
        let who = String(x.prefix(3)); return Plane(model: m, airline: who, body: "\(m)-\(who)", engine: nil, from: part(":").first, erase: part("@").map { $0.split(separator: ",").compactMap { Int($0) } }, join: part("=").first.flatMap { Double($0) }.map { $0 / 100 } ?? 0.57)
    } }

    private static let names = ["223": "an Airbus A220-300", "bcs3": "an Airbus A220-300", "bcs1": "an Airbus A220-100", "319": "an Airbus A319", "320": "an Airbus A320", "321": "an Airbus A321", "31N": "an Airbus A319neo", "32N": "an Airbus A320neo", "32Q": "an Airbus A321neo", "a320": "an Airbus A320", "a320neo": "an Airbus A320neo", "a320pw": "an Airbus A320neo",
        "332": "an Airbus A330-200", "333": "an Airbus A330-300", "339": "an Airbus A330-900neo", "342": "an Airbus A340-200", "343": "an Airbus A340-300", "345": "an Airbus A340-500", "346": "an Airbus A340-600", "359": "an Airbus A350-900", "388": "an Airbus A380",
        "712": "a Boeing 717", "733": "a Boeing 737-300", "735": "a Boeing 737-500", "736": "a Boeing 737-600", "73G": "a Boeing 737-700", "738": "a Boeing 737-800", "739": "a Boeing 737-900", "38M": "a Boeing 737 MAX 8", "39M": "a Boeing 737 MAX 9", "744": "a Boeing 747-400", "752": "a Boeing 757-200", "753": "a Boeing 757-300", "763": "a Boeing 767-300",
        "772": "a Boeing 777-200", "77W": "a Boeing 777-300ER", "788": "a Boeing 787-8", "789": "a Boeing 787-9", "35K": "an Airbus A350-1000", "33N": "an Airbus A330-900neo", "764": "a Boeing 767-400", "748": "a Boeing 747-8", "E29": "an Embraer 190-E2", "78X": "a Boeing 787-10", "E70": "an Embraer 170", "E75": "an Embraer 175", "E90": "an Embraer 190", "E95": "an Embraer 195", "e295": "an Embraer 195-E2", "ER4": "an Embraer ERJ 145",
        "CR2": "a CRJ200", "CR7": "a CRJ700", "CR9": "a CRJ900", "AT4": "an ATR 42", "AT7": "an ATR 72", "DH3": "a Dash 8-300", "DH4": "a Dash 8-400"]
    /// The first set of models goes by longer names. Each one is the same plane as one of these.
    private static let same = ["a332": "332", "a333": "333", "b738": "738", "b788": "788", "b789": "789", "b78x": "78X", "e170": "E70", "e175": "E75", "e190": "E90", "e195": "E95", "dh8d": "DH4", "dh8c": "DH3"]
    private static func name(_ m: String) -> String? { names[m] ?? same[String(m.prefix(4))].flatMap { names[$0] } }
    /// Every model of a type, the ones with the most airlines first.
    private static let versions: [String: [String]] = ["223": ["223", "bcs3"], "221": ["bcs1"], "320": ["320", "a320"], "32N": ["32N", "a320pw", "a320neo"], "332": ["332", "a332r", "a332g", "a332p"], "333": ["333", "a333r", "a333g", "a333p"], "738": ["738", "b738"], "788": ["788", "b788g", "b788t"], "789": ["789", "b789g", "b789t"], "78X": ["78X", "b78xg", "b78xt"], "339": ["339", "33N"],
        "E70": ["E70", "e170"], "E75": ["E75", "e175"], "E90": ["E90", "e190"], "E95": ["E95", "e195"], "E2": ["e295"], "DH4": ["DH4", "dh8d"], "DH3": ["DH3", "dh8c"]]

    /// The type's own code, then the ones that look most like it. They never cross from one size of plane to another.
    private static func kinds(_ aircraft: String) -> (exact: String?, alike: String) {
        let t = aircraft.uppercased(); func has(_ x: String...) -> Bool { x.contains { t.contains($0) } }
        let new = has("NEO", "LR", "A19N", "A20N", "A21N")
        if has("A220", "CS100", "CS300", "BD-500", "BCS") { return has("100", "BCS1") ? ("221", "223") : ("223", "221") }
        if has("A318") { return (nil, "319 31N 320 32N") }
        if has("A319", "A19N") { return new ? ("31N", "319 32N 320 32Q 321") : ("319", "31N 320 32N 321 32Q") }
        if has("A321", "A21N") { return new ? ("32Q", "321 32N 320 31N 319") : ("321", "32Q 320 32N 319 31N") }
        if has("A320", "A20N") { return new ? ("32N", "320 32Q 321 31N 319") : ("320", "32N 321 32Q 319 31N") }
        if has("737", "B38M", "B39M") {
            if has("MAX", "38M", "39M", "37M") { return has("MAX 9", "39M", "MAX9") ? ("39M", "39M 38M 739 738") : has("MAX 10") ? (nil, "39M 38M 739 738") : has("MAX 7", "37M", "MAX7") ? (nil, "38M 73G 738") : ("38M", "738 39M 739") }
            return has("-900", "739") ? ("739", "738 39M 38M") : has("-800", " 800", "738") ? ("738", "38M 739 39M") : has("-700", " 700") ? ("73G", "738 736 38M 733") : has("-600") ? ("736", "73G 738 735") : has("-500") ? ("735", "733 736 73G 738") : has("-300") ? ("733", "735 73G 738") : has("-400") ? (nil, "733 738") : (nil, "738 73G 739 38M 733")
        }
        if has("717") { return ("712", "CR9") }
        if has("727", "MD-8", "MD-9", "MD8", "MD9", "DC-9") { return (nil, "712 CR9 738") }
        if has("757") { return has("-300") ? ("753", "752 321 739") : ("752", "753 321 739") }
        if has("767") { return has("-300") ? ("763", "764 332 788 789") : has("-400") ? ("764", "763 332 789") : (nil, "763 332 788 789") }
        if has("777") { return has("-300") ? ("77W", "772 789 333") : has("-200", "777F") ? ("772", "77W 789 333") : (nil, "77W 772 789 333") }
        if has("787") { return has("787-8") ? ("788", "789 78X 332 763") : has("787-10") ? ("78X", "789 788 333") : has("787-9") ? ("789", "78X 788 333 332") : (nil, "789 788 78X 333") }
        if has("747") { return has("-400") ? ("744", "748 388 346") : has("-8") ? ("748", "744 388 346") : (nil, "744 748 388 346") }
        if has("A350", "A35K", "A359") { return has("1000", "35K") ? ("35K", "359 77W 789 333") : ("359", "35K 789 333 772") }
        if has("A380") { return ("388", "744 346 77W") }
        if has("A340") { return has("-200") ? ("342", "343 332") : has("-500") ? ("345", "343 346") : has("-600") ? ("346", "345 343") : ("343", "342 333 346") }
        if has("A330", "A300", "A310", "A332", "A333", "A338", "A339") { return has("-900", "A339") ? ("339", "333 332 789") : has("-800", "A338") ? (nil, "339 332 333 789") : has("-200", " 200", "A332") ? ("332", "333 339 763 788") : has("-300", " 300", "A333") ? ("333", "332 339 789") : (nil, "332 333 763") }
        if has("MD-11", "DC-10") { return (nil, "333 772 332") }
        if has("E295", "E195-E2", "195-E2", "195 E2") { return ("E2", "E29 E95 E90 E75") }
        if has("E290", "E190-E2", "190-E2", "190 E2") { return ("E29", "E90 E2 E95 E75") }
        if has("ERJ-1", "ERJ 1", "ERJ1", "E135", "E140", "E145", "E45X", "EMB-1", "EMB 1") && !has("170", "175", "190", "195") { return has("145") ? ("ER4", "CR2 CR7") : (nil, "ER4 CR2 CR7") }
        if has("195") { return ("E95", "E90 E2 E75 E70") }
        if has("190") { return ("E90", "E95 E75 E70 E2") }
        if has("170") { return ("E70", "E75 E90 CR7") }
        if has("175", "E75") { return ("E75", "E70 E90 CR9 CR7") }
        if has("CRJ") { return has("900", "CRJ9") ? ("CR9", "CR7 CR2 E75") : has("1000", "CRJX") ? (nil, "CR9 CR7 E75") : has("700", "CRJ7", "550") ? ("CR7", "CR9 CR2 E70") : has("200", "100", "CRJ2", "CRJ1") ? ("CR2", "CR7 ER4 CR9") : (nil, "CR9 CR7 CR2 E75") }
        if has("EMBRAER", "REGIONAL JET", "FOKKER", "SUPERJET", "AVRO", "BAE 146") { return (nil, "E90 E75 E70 E95 CR9") }
        if has("ATR") { return has("42") ? ("AT4", "AT7 DH3") : has("72") ? ("AT7", "AT4 DH4") : (nil, "AT7 AT4 DH4") }
        if has("DASH", "DHC", "DH8", "Q400", "Q300", "Q200", "SAAB", "TURBOPROP") { return has("400", "Q4", "DH8D") ? ("DH4", "DH3 AT7") : has("-300", "Q300", "DH8C") ? ("DH3", "DH4 AT4") : (nil, "DH3 DH4 AT4 AT7") }
        return (nil, "")
    }
    private static func models(_ aircraft: String) -> (exact: [String], alike: [String]) {
        let k = kinds(aircraft); func all(_ c: String) -> [String] { versions[c] ?? [c] }
        return (k.exact.map(all) ?? [], k.alike.split(separator: " ").flatMap { all(String($0)) })
    }
    /// Regional partners and sister airlines, in case the airline's own name was never painted on a type. They wear the same design.
    private static let sisters = ["ACA": ["JZA"], "JZA": ["ACA"], "DAL": ["EDV"], "EDV": ["DAL"], "AAL": ["ENY"], "ENY": ["AAL"], "DLH": ["CLH"], "CLH": ["DLH"], "AMX": ["SLI"], "SLI": ["AMX"], "AFR": ["HOP"], "HOP": ["AFR"], "QFA": ["QLK"], "QLK": ["QFA"], "AEA": ["OVA"], "IBE": ["IBS", "ANE"], "IBS": ["IBE"], "FIN": ["FCM"], "THY": ["AJA"], "TUI": ["TOM"], "TOM": ["TUI"], "TFL": ["TOM"], "ANA": ["AKX"],
        "RZO": ["SAT"], "SAT": ["RZO"], "TAR": ["TUX"], "NAX": ["NOZ"], "NOZ": ["NAX", "NRS"], "NSZ": ["NOZ"], "EJU": ["EZY"], "EZS": ["EZY"], "WUK": ["WZZ"], "WMT": ["WZZ"], "CFE": ["BAW"], "TAM": ["LAN"], "LAN": ["TAM"], "RUK": ["RYR"], "LDM": ["RYR"], "EWE": ["EWG"], "JJP": ["JST"], "AIQ": ["AXM"], "AWQ": ["AXM"], "XAX": ["AXM"], "AXM": ["XAX", "IAD"], "CGA": ["CEB"], "TVF": ["TRA"]]

    static func pick(aircraft: String, airline: String) -> Plane? {
        let (exact, alike) = models(aircraft), code = airline.trimmingCharacters(in: .whitespaces).uppercased(), known = Airlines.find(code)
        let icao = known?.icao.isEmpty == false ? known?.icao : code.count == 3 ? code : nil
        func named(_ p: Plane?) -> Plane? { p.map { var q = $0; q.standIn = exact.contains($0.model) ? nil : name($0.model); return q } }
        // With no type to go on, show one the airline does fly.
        let list = exact.isEmpty && alike.isEmpty ? "320 32N 738 38M 319 321 32Q 73G E2 223 221 E75 E90 E95 789 788 78X 333 332 77W 772 359 763 DH4 DH3 AT7 CR9 E70".split(separator: " ").flatMap { versions[String($0)] ?? [String($0)] } : exact + alike
        func first(_ of: [String: Plane], _ models: [String]) -> Plane? { for a in [icao].compactMap({ $0 }) + (icao.flatMap { sisters[$0] } ?? []) { if let p = models.lazy.compactMap({ of["\($0)-\(a)"] }).first { return p } }; return nil }
        if let p = first(painted, exact) ?? first(painted, list) { return named(p) }
        return named(list.lazy.compactMap { painted["\($0)-blank"] }.first)
    }
    /// Every plane there is a picture of, by its picture's name.
    private static let painted = Dictionary((everyPaint + everyWorn).map { ("\($0.model)-\($0.airline)", $0) }, uniquingKeysWith: { a, _ in a })
    static func topModel(for aircraft: String) -> String {
        let k = kinds(aircraft); return ([k.exact].compactMap { $0 } + k.alike.split(separator: " ").map(String.init)).lazy.compactMap { shape[$0] }.first ?? "738"
    }
    /// One view from above for each shape of plane.
    private static let shape = ["223": "bcs3", "221": "bcs3", "319": "319", "31N": "319", "320": "32N", "32N": "32N", "321": "32Q", "32Q": "32Q", "332": "332", "333": "333", "339": "333", "342": "343", "343": "343", "345": "346", "346": "346", "359": "359", "35K": "35K", "388": "388", "712": "712", "733": "733", "735": "733", "736": "733", "73G": "73G", "738": "738", "739": "739", "38M": "738", "39M": "739", "744": "744", "748": "748", "752": "752", "753": "753",
        "763": "763", "764": "764", "772": "772", "77W": "77W", "788": "788", "789": "789", "78X": "78X", "E70": "E75", "E75": "E75", "E90": "E90", "E95": "E90", "E29": "E90", "E2": "e295", "ER4": "ER4", "CR2": "CR2", "CR7": "CR7", "CR9": "CR9", "AT4": "AT7", "AT7": "AT7", "DH3": "DH4", "DH4": "DH4"]
    static let tops = Set(shape.values).sorted()
    static func named(_ model: String, _ airline: String) -> Plane? { everyPaint.first { $0.model == model && $0.airline == airline } }

    /// The model, nose toward -x, centered on its middle.
    func node() -> SCNNode? {
        guard let dir = Self.folder, let d = try? Data(contentsOf: dir.appending(path: "\(model).mesh")), d.count > 8, d.prefix(4) == Data("CTM1".utf8) else { return nil }
        func num<T>(_ at: Int, _: T.Type) -> T { d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: T.self) } }
        let root = SCNNode(); var at = 8
        for _ in 0..<num(4, UInt32.self) {
            guard at + 25 <= d.count else { return nil }
            let slot = d[at], c = (0..<4).map { num(at + 1 + $0 * 4, Float.self) }, nv = Int(num(at + 17, UInt32.self)), ni = Int(num(at + 21, UInt32.self)); at += 25
            guard at + nv * 32 + ni * 4 <= d.count else { return nil }
            let v = d.subdata(in: at..<(at + nv * 32)); at += nv * 32
            let i = d.subdata(in: at..<(at + ni * 4)); at += ni * 4
            func source(_ s: SCNGeometrySource.Semantic, _ n: Int, _ o: Int) -> SCNGeometrySource { .init(data: v, semantic: s, vectorCount: nv, usesFloatComponents: true, componentsPerVector: n, bytesPerComponent: 4, dataOffset: o, dataStride: 32) }
            let g = SCNGeometry(sources: [source(.vertex, 3, 0), source(.normal, 3, 12), source(.texcoord, 2, 24)], elements: [.init(data: i, primitiveType: .triangles, primitiveCount: ni / 3, bytesPerIndex: 4)])
            let m = SCNMaterial(); m.name = "\(slot)"; m.lightingModel = .physicallyBased; m.isDoubleSided = true; m.roughness.contents = 0.38; m.metalness.contents = 0.0
            func paint(_ name: String) { let heic = dir.appending(path: "\(name).heic"); m.diffuse.contents = FileManager.default.fileExists(atPath: heic.path) ? heic : dir.appending(path: "\(name).jpg"); m.diffuse.wrapS = .repeat; m.diffuse.wrapT = .repeat; m.diffuse.mipFilter = .linear; m.diffuse.maxAnisotropy = 8 }
            func flat(_ w: CGFloat, _ metal: CGFloat = 0) { m.diffuse.contents = PlatformColor(white: w, alpha: 1); m.metalness.contents = metal }
            switch slot {
            case 0: paint(skin ?? body)
            case 1: if let engine { paint(engine) } else { flat(0.85) }
            case 3: flat(0.03); m.roughness.contents = 0.12
            case 4: flat(0.25, 0.6)
            case 5: flat(0.72); m.roughness.contents = 0.5
            default:
                let lum = (c[0] + c[1] + c[2]) / 3
                m.diffuse.contents = PlatformColor(red: CGFloat(c[0]), green: CGFloat(c[1]), blue: CGFloat(c[2]), alpha: 1); m.metalness.contents = lum > 0.35 && lum < 0.85 ? 0.7 : 0.1
            }
            g.materials = [m]; root.addChildNode(SCNNode(geometry: g))
        }
        let (a, b) = root.boundingBox
        root.position = SCNVector3(-(a.x + b.x) / 2, -(a.y + b.y) / 2, -(a.z + b.z) / 2)
        let out = SCNNode(); out.addChildNode(root); return out
    }

    /// Every airline with published paint, and one plane that wears it.
    static var tails: [(icao: String, plane: Plane)] {
        var seen = Set<String>()
        return ["789", "77W", "359", "333", "332", "772", "320", "321", "319", "738", "739", "223", "E90", "E95", "E75", "E70", "e295", "AT7", "DH4", "763", "752", "744", "388", "a333g", "b738", "bcs1", "dh8d", "b789g"].flatMap { m in everyPaint.filter { $0.model == m } }.compactMap { $0.airline != "blank" && seen.insert($0.airline).inserted ? ($0.airline, $0) : nil }
    }
}

/// The artwork drawn by PlaneArt when the app is built.
@MainActor enum Art {
    private static var kept: [String: Image?] = [:]
    static func image(_ name: String) -> Image? {
        if let k = kept[name] { return k }
        var made: Image?
        if let u = Bundle.main.resourceURL?.appending(path: "Art/\(name)"), let d = (try? Data(contentsOf: u.appendingPathExtension("heic"))) ?? (try? Data(contentsOf: u.appendingPathExtension("png"))), let i = PlatformImage(data: d) {
            #if os(macOS)
            made = Image(nsImage: i)
            #else
            made = Image(uiImage: i)
            #endif
        }
        kept[name] = .some(made); return made
    }
}

/// The aircraft from the side, nose left.
struct PlaneSide: View {
    let plane: Plane
    var body: some View {
        if let i = Art.image("Side/\(plane.body)") ?? Art.image("Side/\(plane.model)-blank") { i.resizable().interpolation(.high).aspectRatio(contentMode: .fit).accessibilityHidden(true) }
    }
}

/// The aircraft from above, nose up.
struct MapPlane: View {
    var size: CGFloat = 52
    var aircraft: String = ""
    var airline: String? = nil
    var body: some View {
        let model = aircraft.isEmpty ? "738" : Plane.topModel(for: aircraft)
        if let i = Art.image("Top-\(model)") ?? Art.image("Top") {
            i.resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: size, height: size)
                .overlay(alignment: .bottom) {
                    if let airline, !airline.isEmpty {
                        Capsule().fill(Livery.palette(airline).primary)
                            .frame(width: max(2.2, size * 0.08), height: max(5, size * 0.2))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 0.4))
                            .offset(y: -size * 0.08)
                    }
                }
                .overlay(alignment: .top) {
                    // Every plane leads the sleigh in December.
                    if Calendar.current.component(.month, from: .now) == 12 { Circle().fill(Color(hex: 0xFF3B30)).frame(width: size * 0.14).shadow(color: Color(hex: 0xFF3B30), radius: size * 0.12).offset(y: -size * 0.02) }
                }.accessibilityHidden(true)
        }
    }
}
