import FlightCore
#if os(macOS)
import SceneKit
import SwiftUI
import UniformTypeIdentifiers

/// Draws the aircraft illustrations the app ships with: `Contrail --bake <folder> [AIRLINE …]`, run once by run.sh.
/// Every picture is square on with flat, hand-set shading, the way side-view artwork is drawn, not a lit 3D view.
@MainActor enum PlaneArt {
    enum View { case side, top, fin }

    static func runIfAsked() {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--bake"), i + 1 < a.count else { return }
        let out = URL(fileURLWithPath: a[i + 1]), only = Set(a.dropFirst(i + 2))
        for d in ["Side", "Tails"] { try? FileManager.default.createDirectory(at: out.appending(path: d), withIntermediateDirectories: true) }
        /// The big side views are saved as HEIC, which keeps the clear background at a tenth of the size.
        func save(_ c: CGImage?, _ name: String) {
            guard let c else { print("failed", name); return }
            let small = name.hasPrefix("Side/"), u = out.appending(path: name + (small ? ".heic" : ".png")); guard let d = CGImageDestinationCreateWithURL(u as CFURL, (small ? UTType.heic : UTType.png).identifier as CFString, 1, nil) else { print("failed", name); return }
            CGImageDestinationAddImage(d, c, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary); if !CGImageDestinationFinalize(d) { print("failed", name) }
        }
        let wide = 1600
        func shrunk(_ c: CGImage?, _ w: Int) -> CGImage? { guard let c, let x = CGContext(data: nil, width: w, height: c.height * w / c.width, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }; x.interpolationQuality = .high; x.draw(c, in: CGRect(x: 0, y: 0, width: w, height: x.height)); return x.makeImage() }
        func wanted(_ p: Plane) -> Bool { only.isEmpty || only.contains(p.airline) }
        for p in Plane.everyPaint where wanted(p) { autoreleasepool { save(draw(p, .side, width: wide), "Side/\(p.body)") } }
        for p in Plane.everyWorn where wanted(p) { autoreleasepool { save(shrunk(worn(p, width: 2000), wide), "Side/\(p.body)") } }
        for (icao, p) in Plane.tails where wanted(p) { autoreleasepool { save(draw(p, .fin, width: 240), "Tails/\(icao)") } }
        for m in Plane.tops where only.isEmpty { if let p = Plane.named(m, "blank") { autoreleasepool { save(draw(p, .top, width: 220), "Top-\(m)") } } }
        if only.isEmpty, let p = Plane.named("738", "blank") { save(draw(p, .top, width: 220), "Top"); save(draw(p, .top, width: 1000), "Icon") }
        save(clouds(1600, 620), "Clouds")
        exit(0)
    }

    // MARK: Paint borrowed from another plane

    /// One plane's paint seen flat from the side, with nothing in the way of it.
    private struct Skin {
        var px: [Float], w: Int, h: Int, crown = 0, belly = 0, nose = 0, tail = 0, finTop = 0
        /// Per column, where the body starts and ends; per row above the crown, where the fin does.
        var body: [(Int, Int)] = [], fin: [(Int, Int)] = []
        /// The line up the middle of the fin: x = lean * y + foot.
        var lean = 0.0, foot = 0.0
        /// The fin's color at its front and back edge, row by row, for where another fin reaches farther.
        var rim: [(SIMD3<Float>, SIMD3<Float>)] = []
        func at(_ x: Double, _ y: Double) -> SIMD3<Float> {
            let i = min(w - 2, max(0, Int(x))), j = min(h - 2, max(0, Int(y))), u = Float(min(1, max(0, x - Double(i)))), v = Float(min(1, max(0, y - Double(j))))
            func p(_ i: Int, _ j: Int) -> SIMD3<Float> { let k = (j * w + i) * 4; return SIMD3(px[k], px[k + 1], px[k + 2]) }
            return (p(i, j) * (1 - u) + p(i + 1, j) * u) * (1 - v) + (p(i, j + 1) * (1 - u) + p(i + 1, j + 1) * u) * v
        }
    }
    /// The little traffic planes have three-letter names. Their engines and wings share the body's skin.
    private static func small(_ m: String) -> Bool { m.count == 3 }
    /// Half the width of the cabin, in meters. Anything farther out is wing or engine.
    private static func half(_ m: String) -> CGFloat {
        if small(m) { return ["33": 2.82, "34": 2.82, "35": 2.98, "38": 3.57, "39": 1.88, "31": 1.98, "32": 1.98, "22": 1.76, "73": 1.88, "71": 1.67, "74": 3.25, "75": 1.88, "76": 2.52, "77": 3.1, "78": 2.89, "CR": 1.35, "AT": 1.43, "DH": 1.36, "ER": 1.14][m == "332" || m == "333" || m == "339" || m == "33N" ? "33" : m == "38M" ? "73" : String(m.prefix(2))] ?? 1.52 }
        return ["a33": 2.82, "b78": 2.89, "a32": 1.98, "b73": 1.88, "bcs": 1.76, "dh8": 1.36][String(m.prefix(3))] ?? 1.52
    }
    /// Where the cabin windows start and end from the crown down, and how far back the cockpit's reach from the tip of the nose, both in body heights.
    private static func glass(_ m: String) -> (top: Double, bottom: Double, cockpit: Double) {
        if let g = ["a33": (0.320, 0.370, 0.564), "b78": (0.321, 0.391, 0.55), "a32": (0.321, 0.390, 0.78), "b73": (0.333, 0.415, 0.80), "bcs": (0.263, 0.355, 0.83), "dh8": (0.363, 0.461, 1.27)][String(m.prefix(3))] { return g }
        guard small(m) else { return (0.265, 0.363, 0.96) }
        if let k = panes[m] { return k }
        // The plain plane has nothing dark on it but glass.
        guard let p = Plane.named(m, "blank"), let s = skin(p, width: 2000) else { return (0.32, 0.4, 0.8) }
        let tall = Double(s.belly - s.crown); func dark(_ x: Int, _ y: Int) -> Bool { let k = (y * s.w + x) * 4; return s.px[k + 3] > 0.9 && max(s.px[k], s.px[k + 1], s.px[k + 2]) < 0.45 }
        let rows = (s.crown..<s.belly).map { y in (y, (s.w * 25 / 100..<s.w * 70 / 100).count { dark($0, y) }) }.filter { Double($0.0 - s.crown) < tall * 0.62 }, most = rows.map(\.1).max() ?? 0, on = rows.filter { $0.1 * 3 > most }
        let front = (s.nose..<s.nose + Int(tall * 1.35)).filter { x in (s.crown + Int(tall * 0.06)..<s.crown + Int(tall * 0.46)).count { dark(x, $0) } > Int(tall * 0.05) }
        let end = zip(front, front.dropFirst()).first { $1 - $0 > Int(tall * 0.09) }?.0 ?? front.last
        let g = (Double((on.first?.0 ?? s.crown) - s.crown) / tall, Double((on.last?.0 ?? s.crown) - s.crown) / tall, Double((end ?? s.nose) - s.nose) / tall)
        print("glass", m, g); panes[m] = g; return g
    }
    private static var panes: [String: (Double, Double, Double)] = [:]
    private static func windows(_ m: String) -> (Double, Double) { let g = glass(m); return (g.top, g.bottom) }
    private static func cockpit(_ m: String) -> Double { glass(m).cockpit }
    /// The color an airline paints its engines, or nil when they're white: what's left of the picture once the plain plane's own shading is divided out.
    private static func cowl(_ p: Plane) -> SIMD3<Float>? {
        guard let b = Plane.named(p.model, "blank") ?? Plane.named(String(p.model.prefix(4)) + "g", "blank"), let c = drawRaw(p, .side, width: 700, parting: true), let d = drawRaw(b, .side, width: 700, parting: true), c.width == d.width, c.height == d.height, let s = skin(b, width: 2000) else { return nil }
        let k = Double(c.width) / Double(s.w), top = Int((Double(s.crown) + Double(s.belly - s.crown) * 0.62) * k), away = Double(half(p.model)) + 0.8; var seen: [SIMD3<Float>] = []
        for y in top..<c.height { for x in 0..<(c.width * 6 / 10) { let i = (y * c.width + x) * 4; guard d.color[i + 3] > 250, c.color[i + 3] > 250, d.parts[i] < 200, meters[Int(d.parts[i + 1])] > away, min(d.color[i], d.color[i + 1], d.color[i + 2]) > 150 else { continue }; seen.append(SIMD3((0..<3).map { min(1, Float(c.color[i + $0]) / Float(d.color[i + $0])) })) } }
        guard seen.count > 200 else { return nil }
        let m = SIMD3<Float>((0..<3).map { j in seen.map { $0[j] }.sorted()[seen.count / 2] }); return m.min() > 0.9 ? nil : m
    }
    /// The renderer writes how far out each point is on the sRGB curve.
    private static let meters = (0...255).map { b -> Double in let e = Double(b) / 255; return ((e <= 0.04045 ? e / 12.92 : pow((e + 0.055) / 1.055, 2.4)) - 17) * 12 + 200 }
    private static var skins: [String: Skin] = [:]

    private static func skin(_ p: Plane, width: Int) -> Skin? {
        if let k = skins[p.body] { return k }
        guard let r = drawRaw(p, .side, width: width, flat: true) else { return nil }
        let w = r.width, h = r.height, px = r.color.map { Float($0) / 255 }; var s = Skin(px: px, w: w, h: h)
        func solid(_ x: Int, _ y: Int) -> Bool { px[(y * w + x) * 4 + 3] > 0.97 }
        let cols = (0..<w).map { x -> (Int, Int) in let ys = (0..<h).filter { solid(x, $0) }; return (ys.first ?? h, ys.last ?? -1) }
        let front = (w * 16 / 100..<w * 24 / 100).map { cols[$0] }
        s.crown = front.map(\.0).sorted()[front.count / 2]; s.belly = front.map(\.1).sorted()[front.count / 2]
        s.nose = cols.firstIndex { $0.1 >= 0 } ?? 0; s.tail = cols.lastIndex { $0.1 >= s.crown } ?? w - 1; s.finTop = cols[(w * 3 / 4)...].map(\.0).min() ?? 0
        // Antennas and drain masts make the outline jump, so take the middle of the columns around each one.
        s.body = (0..<w).map { x in let near = stride(from: max(0, x - 24), through: min(w - 1, x + 24), by: 4).map { cols[$0] }, m = near.count / 2; return (max(near.map(\.0).sorted()[m], s.crown), min(near.map(\.1).sorted()[m], s.belly)) }
        // From the back edge forward to the first gap wider than a rudder hinge, so antennas and domes on the roof don't count.
        s.fin = (0..<max(1, s.crown)).map { y in guard let e = (w * 3 / 5..<w).last(where: { solid($0, y) }) else { return (w, -1) }; var a = e; while a > w / 2, let n = (1...16).first(where: { solid(a - $0, y) }) { a -= n }; return (a, e) }
        if s.crown > 12 { for y in (s.crown - 8)..<s.crown { s.fin[y].0 = max(s.fin[y].0, s.fin[s.crown - 9].0 - 30) } }
        let rows = (s.finTop + (s.crown - s.finTop) / 10)..<(s.finTop + (s.crown - s.finTop) * 6 / 10), mids = rows.filter { s.fin[$0].1 > s.fin[$0].0 }.map { (Double($0), Double(s.fin[$0].0 + s.fin[$0].1) / 2) }
        let my = mids.map(\.0).reduce(0, +) / Double(max(1, mids.count)), mx = mids.map(\.1).reduce(0, +) / Double(max(1, mids.count))
        s.lean = mids.map { ($0.0 - my) * ($0.1 - mx) }.reduce(0, +) / max(1, mids.map { ($0.0 - my) * ($0.0 - my) }.reduce(0, +)); s.foot = mx - s.lean * my
        skins[p.body] = s; return s
    }

    /// The paint alone: windows, doors and small print filled in with whatever is beside them.
    private static func paint(_ p: Plane, erase: [[Int]], width: Int) -> Skin? {
        guard var s = skin(p, width: width) else { return nil }
        let w = s.w, h = s.h, plain = Plane.named(p.model, "blank") ?? (p.model.hasPrefix("a332") ? Plane.named("a332r", "blank") : nil), base = plain.flatMap { skin($0, width: width) }
        let tall = Double(s.belly - s.crown); var hide = [Bool](repeating: false, count: w * h)
        // Words that belong to the first plane only, such as "Express", in thousandths of the width. A fifth number means the paint there is white.
        var blanked = [Bool](repeating: false, count: w * h)
        var erase = erase
        if p.model.hasPrefix("a33") { let u = { (v: Double) in Int(v * 1000 / Double(w)) }, y = Double(s.crown), x = Double(s.tail); erase.append([u(x - 1.26 * tall), u(y + 0.005 * tall), u(x - 0.68 * tall), u(y + 0.36 * tall)]) } // the bare plate the tailplane pivots in
        for b in erase { for y in min(h, b[1] * w / 1000)..<min(h, b[3] * w / 1000) { for x in min(w, b[0] * w / 1000)..<min(w, b[2] * w / 1000) { if b.count > 4 { for c in 0..<3 { s.px[(y * w + x) * 4 + c] = 1 }; blanked[y * w + x] = true } else { hide[y * w + x] = true } } } }
        for y in s.crown..<min(h, s.belly + 1) { for x in 0..<w {
            let i = y * w + x, k = i * 4
            if hide[i] || blanked[i] { continue }
            if s.px[k + 3] < 0.95 { hide[i] = y > s.body[x].0 + 2 && y < s.body[x].1 - 2; continue } // slits between panels
            if let b = base, b.w == w, b.h == h {
                // Shadows and seams are painted on the plain plane too, so dividing by it leaves the airline's paint.
                let d = min(b.px[k], b.px[k + 1], b.px[k + 2]); guard b.px[k + 3] > 0.9 else { continue }
                if d > 0.45 {
                    for c in 0..<3 { s.px[k + c] = min(1, s.px[k + c] / b.px[k + c]) }
                    // A seam or door frame drawn on top of a stripe would leave a white gap in it.
                    if d < 0.92, x > 9, x < w - 9, y > 9, y < h - 9, s.px[k] > 0.6, s.px[k + 1] > 0.6, s.px[k + 2] > 0.6 { hide[i] = [i - 9, i + 9, i - 9 * w, i + 9 * w].contains { b.px[$0 * 4 + 1] > d + 0.07 } }
                } else { hide[i] = min(s.px[k], s.px[k + 1], s.px[k + 2]) > d - 0.16 }
            }
            else { let v = Double(y - s.crown) / tall; hide[i] = v > 0.26 && v < 0.52 && max(s.px[k], s.px[k + 1], s.px[k + 2]) < 0.42 }
        } }
        var wide = hide; let r = 4
        for y in s.crown..<min(h - r, s.belly + 1) { for x in r..<(w - r) where hide[y * w + x] { for d in -r...r { for i in [(y + d) * w + x, y * w + x + d] where hide[i] || min(s.px[i * 4], s.px[i * 4 + 1], s.px[i * 4 + 2]) > 0.36 { wide[i] = true } } } }
        // Fill each gap from the nearest paint on all four sides, the closest counting most.
        let y0 = s.crown, y1 = min(h, s.belly + 1), rows = y1 - y0; var near = [Int32](repeating: -1, count: w * rows * 4)
        func good(_ x: Int, _ y: Int) -> Bool { let i = y * w + x; return !wide[i] && s.px[i * 4 + 3] > 0.95 }
        for y in y0..<y1 { var l: Int32 = -1; for x in 0..<w { if good(x, y) { l = Int32(y * w + x) }; near[((y - y0) * w + x) * 4] = l }; l = -1; for x in stride(from: w - 1, through: 0, by: -1) { if good(x, y) { l = Int32(y * w + x) }; near[((y - y0) * w + x) * 4 + 1] = l } }
        for x in 0..<w { var l: Int32 = -1; for y in y0..<y1 { if good(x, y) { l = Int32(y * w + x) }; near[((y - y0) * w + x) * 4 + 2] = l }; l = -1; for y in stride(from: y1 - 1, through: y0, by: -1) { if good(x, y) { l = Int32(y * w + x) }; near[((y - y0) * w + x) * 4 + 3] = l } }
        let raw = s.px
        for y in y0..<y1 { for x in 0..<w where wide[y * w + x] {
            var t = SIMD3<Float>(repeating: 0), n: Float = 0
            for d in 0..<4 { let i = Int(near[((y - y0) * w + x) * 4 + d]); guard i >= 0 else { continue }; let g = Float(abs(i % w - x) + abs(i / w - y)), f = 1 / (g * g * g); t += SIMD3(raw[i * 4], raw[i * 4 + 1], raw[i * 4 + 2]) * f; n += f }
            if n > 0 { for c in 0..<3 { s.px[(y * w + x) * 4 + c] = t[c] / n } }
        } }
        // Registrations and type names on the back half are thinner than anything that belongs to the design. Up front only faint marks go, so the airline's name stays crisp.
        let q = 8, m = max(3, Int((tall * 0.15 / Double(q)).rounded())), x0 = s.nose + (s.tail - s.nose) * 52 / 100
        let W = w / q, H = h / q; var small = [Float](repeating: 1, count: W * H * 3)
        for y in 0..<H { for x in 0..<W { for c in 0..<3 { var t: Float = 0; for j in 0..<q { for i in 0..<q { let k = ((y * q + j) * w + x * q + i) * 4; t += s.px[k + 3] > 0.9 ? s.px[k + c] : 1 } }; small[(y * W + x) * 3 + c] = t / Float(q * q) } } }
        var calm = small
        for y in max(m, s.crown / q)..<min(H - m, s.belly / q + 1) { for x in m..<(W - m) { for c in 0..<3 {
            var v: [Float] = []; v.reserveCapacity((2 * m + 1) * (2 * m + 1)); for j in max(-m, (s.crown + q) / q - y)...max(0, min(m, (s.belly - q) / q - y)) { for i in -m...m { let k = ((y + j) * q * w + (x + i) * q) * 4; if s.px[k + 3] > 0.9 { v.append(small[((y + j) * W + x + i) * 3 + c]) } }
            }; if !v.isEmpty { v.sort(); calm[(y * W + x) * 3 + c] = v[v.count / 2] }
        } } }
        // A long stripe is thin too, but follow it and its color holds. Lettering changes whichever way you go.
        var long = [Bool](repeating: false, count: W * H); let n = max(6, Int(tall * 0.62) / q), ways: [(Double, Double)] = [(1, 0), (0.94, 0.34), (0.94, -0.34), (0.77, 0.64), (0.77, -0.64), (0.5, 0.87), (0.5, -0.87)]
        for y in max(0, s.crown / q)..<min(H, s.belly / q + 1) { for x in (x0 / q)..<W {
            let here = SIMD3(small[(y * W + x) * 3], small[(y * W + x) * 3 + 1], small[(y * W + x) * 3 + 2]); if abs(here - SIMD3(calm[(y * W + x) * 3], calm[(y * W + x) * 3 + 1], calm[(y * W + x) * 3 + 2])).max() < 0.09 { continue }
            long[y * W + x] = ways.contains { a, b in
                var same = 0, all = 0
                for i in -n...n { let X = x + Int((Double(i) * a).rounded()), Y = y + Int((Double(i) * b).rounded()); guard X >= 0, X < W, Y >= s.crown / q, Y <= s.belly / q, Y < H, s.px[(Y * q * w + X * q) * 4 + 3] > 0.9 else { continue }; let k = (Y * W + X) * 3; all += 1; if abs(here - SIMD3(small[k], small[k + 1], small[k + 2])).max() < 0.08 { same += 1 } }
                return all > n && same * 100 > all * 72
            }
        } }
        for y in s.crown..<min(h - q, s.belly + 1) { for x in q..<(w - q) {
            let i = y * w + x, c = SIMD3(s.px[i * 4], s.px[i * 4 + 1], s.px[i * 4 + 2]), u = (Double(x) + 0.5) / Double(q) - 0.5, v = (Double(y) + 0.5) / Double(q) - 0.5, X = Int(u), Y = Int(v), fu = Float(u - Double(X)), fv = Float(v - Double(Y))
            func soft(_ X: Int, _ Y: Int) -> SIMD3<Float> { let k = (min(H - 1, Y) * W + min(W - 1, X)) * 3; return SIMD3(calm[k], calm[k + 1], calm[k + 2]) }
            let top: SIMD3<Float> = soft(X, Y) * (1 - fu) + soft(X + 1, Y) * fu
            let bot: SIMD3<Float> = soft(X, Y + 1) * (1 - fu) + soft(X + 1, Y + 1) * fu
            let b: SIMD3<Float> = top * (1 - fv) + bot * fv
            let off = abs(c - b).max()
            let low = Double(y - s.crown) > tall * 0.74
            if x >= x0 && !low ? off > 0.05 && !long[y / q * W + x / q] : off > 0.015 && (c.min() > 0.72 && b.min() > 0.93 || low && b.max() < 0.35 && c.min() > b.max()) { for j in 0..<3 { s.px[i * 4 + j] = b[j] } }
        } }
        // Bare metal along the fin's front edge belongs to the plane, not the paint.
        for y in s.finTop..<s.crown { var n = 0; while n < 70, s.fin[y].0 + n + 12 < s.fin[y].1 { let k = (y * w + s.fin[y].0 + n) * 4, a = max(s.px[k], s.px[k + 1], s.px[k + 2]), b = min(s.px[k], s.px[k + 1], s.px[k + 2]); guard a - b < 0.08, a > 0.28, a < 0.86 else { break }; n += 1 }; s.fin[y].0 += n }
        // An emblem that touches the edge on a few rows shouldn't run off it, so each row takes the middle color of the rows around it.
        func edge(_ y: Int, _ front: Bool) -> SIMD3<Float> { let e = s.fin[y]; return e.1 > e.0 + 24 ? s.at(Double(front ? e.0 + 8 : e.1 - 6), Double(y)) : SIMD3(repeating: -1) }
        let fronts = (0..<max(1, s.crown)).map { edge($0, true) }, backs = (0..<max(1, s.crown)).map { edge($0, false) }, reach = max(4, (s.crown - s.finTop) / 7)
        func middle(_ of: [SIMD3<Float>], _ y: Int) -> SIMD3<Float> {
            let lo = max(s.finTop, y - reach)
            let hi = min(s.crown - 1, y + reach)
            var near: [SIMD3<Float>] = []
            for row in stride(from: lo, through: hi, by: 3) {
                let sample = of[row]
                if sample.x >= 0 { near.append(sample) }
            }
            guard !near.isEmpty else { return SIMD3(repeating: 1) }
            let mid = near.count / 2
            let r = near.map { $0.x }.sorted()[mid]
            let g = near.map { $0.y }.sorted()[mid]
            let b = near.map { $0.z }.sorted()[mid]
            return SIMD3(r, g, b)
        }
        s.rim = (0..<max(1, s.crown)).map { $0 < s.finTop ? (SIMD3(repeating: 1), SIMD3(repeating: 1)) : (middle(fronts, $0), middle(backs, $0)) }
        return s
    }

    /// The airline's own design from a plane it is published for, laid over a plain plane of the type it flies.
    static func worn(_ p: Plane, width: Int) -> CGImage? {
        guard let from = p.from, let plain = Plane.named(p.model, "blank"), let source = Plane.named(from, p.airline), let s = paint(source, erase: p.erase, width: width), let t = skin(plain, width: width) else { return nil }
        let sb = Double(t.belly - t.crown) / Double(s.belly - s.crown), sf = Double(t.crown - t.finTop) / Double(s.crown - s.finTop)
        let footT = t.lean * Double(t.crown) + t.foot, footS = s.lean * Double(s.crown) + s.foot, long = Double(t.tail - t.nose)
        // The emblem sits about here on the fin. Lining the two fins up at that height keeps it round and centered.
        let mark = Double(s.finTop) + Double(s.crown - s.finTop) * 0.45
        let low = Double(s.crown) - Double(s.crown - s.finTop) * (source.model.hasPrefix("a33") ? 0.09 : 0.01) // the A330's fin stands on a grey fairing
        let cowl = cowl(source), shared = p.model == "b738" || small(p.model)
        return draw(plain, .side, width: width) { x, y, part, out in
            if part == 1 { return cowl.map { 0.06 + 0.94 * $0 } }
            guard part == 0, abs(out) < Double(half(p.model)) + 0.25 else { return shared && abs(out) > Double(half(p.model)) + 0.8 && y > t.crown + (t.belly - t.crown) * 6 / 10 && Double(x - t.nose) < long * 0.52 ? cowl.map { 0.06 + 0.94 * $0 } : nil }
            let X = Double(x), Y = Double(y)
            if y < t.crown - 4 { // the last few rows are the edge of the body
                guard x > t.fin[y].0 - 3, X > Double(t.nose) + long * 0.55 else { return nil }
                let v = min(low, max(Double(s.finTop + 4), Double(s.finTop) + (Y - Double(t.finTop)) / sf)), e = s.fin[Int(v)]
                let u = s.lean * mark + s.foot + (X - t.lean * (Double(t.finTop) + (mark - Double(s.finTop)) * sf) - t.foot) / sf
                guard e.1 > e.0 + 24 else { return s.rim[Int(v)].0 }
                return u < Double(e.0 + 8) ? s.rim[Int(v)].0 : u > Double(e.1 - 6) ? s.rim[Int(v)].1 : s.at(u, v)
            }
            let a = Double(s.nose) + cockpit(from) * Double(s.belly - s.crown) + (X - Double(t.nose) - cockpit(p.model) * Double(t.belly - t.crown)) / sb, b = footS + (X - footT) / sb, k = min(1, max(0, ((X - Double(t.nose)) / long - p.join) / 0.16))
            let u = min(Double(s.tail - 4), max(Double(s.nose + 24), a + (b - a) * k)), e = s.body[Int(u)]
            // Up front the lettering keeps its place above the windows. At the tail the design has to meet the fin, so there the crowns line up.
            let hs = Double(s.belly - s.crown), f = (Y - Double(t.crown)) / Double(t.belly - t.crown), shift = (windows(from).0 - windows(p.model).0) * (1 - k)
            let g = f + shift * min(1, max(0, (0.84 - f) / 0.12))
            guard e.1 > e.0 + 12 else { return nil }
            // Where the body tapers, stripes follow the taper of the plane they're on.
            let c = t.body[x], local = Double(e.0) + (Y - Double(c.0)) / Double(max(1, c.1 - c.0)) * Double(e.1 - e.0), flat = Double(s.crown) + g * hs
            return s.at(u, min(Double(e.1 - 5), max(Double(e.0 + 5), flat + (local - flat) * k)))
        }
    }

    private static func shader(_ v: View) -> String {
        let shade = switch v {
        case .side: """
            // Studio light on a white tube: a bright band high on the side with a crisp lower edge, clean white through the middle, and a belly that drops away fast.
            float s = 0.905 + 0.03 * (1.0 - smoothstep(-0.05, 0.38, n.y));
            s += 0.09 * smoothstep(0.37, 0.41, n.y) * (1.0 - smoothstep(0.41, 0.80, n.y));
            s -= 0.03 * smoothstep(0.78, 1.0, n.y);
            s *= mix(0.20, 1.0, smoothstep(-1.02, -0.36, n.y));
            s -= 0.05 * pow(1.0 - clamp(n.z, 0.0, 1.0), 4.0);
        """
        case .top: "float s = 0.70 + 0.28 * smoothstep(0.1, 0.95, n.z) - 0.10 * n.x;"
        case .fin: "float s = 1.0;"
        }
        return "float3 n = normalize(_surface.normal); if (n.z < 0.0) { n = -n; }\n\(shade)\n_output.color.rgb = _output.color.rgb * s;"
    }
    /// Second pass: which way each surface faces and how far off it is, for finding edges.
    private static let shape = "float3 n = normalize(_surface.normal); if (n.z < 0.0) { n = -n; }\n_output.color.rgb = float3(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, clamp((_surface.position.z + 260.0) / 120.0, 0.0, 1.0)); _output.color.a = 1.0;"

    /// Third pass, for borrowed paint: which part each point belongs to and how far out it is.
    private static func parts(_ m: SCNMaterial) -> String { "_output.color.rgb = float3(\(m.name == "0" ? "0.0" : m.name == "1" ? "0.5" : "1.0"), clamp(_surface.position.z / 12.0 + 17.0, 0.0, 1.0), 0.0); _output.color.a = 1.0;" }

    /// `flat` leaves out the shading, the wings and everything but the painted skin.
    private static func drawRaw(_ p: Plane, _ v: View, width: Int, flat: Bool = false, parting: Bool = false) -> (color: [UInt8], ink: [Float], parts: [UInt8], width: Int, height: Int)? {
        guard let node = p.node() else { return nil }
        let turn = SCNNode(); turn.addChildNode(node)
        if v == .top { node.eulerAngles = SCNVector3(0, -CGFloat.pi / 2, 0); turn.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0) }
        let s = SCNScene(); s.rootNode.addChildNode(turn); s.background.contents = NSColor.clear
        let (a, b) = node.boundingBox, L = b.x - a.x, T = b.y - a.y, W = b.z - a.z
        var cx: CGFloat = 0, cy: CGFloat = 0, w = L * 1.015, h = T * 1.04
        if v == .top { w = W * 1.06; h = L * 1.05 }
        if v == .fin { h = T * 0.58; w = h * 4 / 3; cx = b.x - h * 0.62; cy = b.y - h * 0.5 + T * 0.005 }
        let k = 2, W2 = width * k, H2 = Int((Double(W2) * Double(h / w)).rounded() / 2) * 2
        let cam = SCNNode(); cam.camera = SCNCamera(); cam.camera!.usesOrthographicProjection = true; cam.camera!.orthographicScale = Double(h) / 2
        cam.camera!.zNear = flat ? 200 - half(p.model) - 0.25 : 100; cam.camera!.zFar = 300; cam.camera!.wantsHDR = false; cam.position = SCNVector3(cx, cy, 200); s.rootNode.addChildNode(cam)
        var mats: [SCNMaterial] = []; node.enumerateHierarchy { n, _ in if flat, let m = n.geometry?.firstMaterial, m.name != "0" { n.isHidden = true }; mats += n.geometry?.materials ?? [] }
        func pass(_ code: (SCNMaterial) -> String) -> [UInt8]? {
            for m in mats { m.lightingModel = .constant; m.shaderModifiers = [.fragment: code(m)] }
            let r = SCNRenderer(device: nil, options: nil); r.scene = s; r.pointOfView = cam
            guard let c = r.snapshot(atTime: 0, with: CGSize(width: W2, height: H2), antialiasingMode: .multisampling4X).cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return pixels(c, W2, H2)
        }
        if flat { return pass { _ in "_output.color.rgb = _output.color.rgb;" }.map { ($0, [], [], W2, H2) } }
        guard let color = pass({ _ in shader(v) }), let geo = pass({ _ in shape }) else { return nil }
        // Pure geometric edges: outer outline, creases and steps between parts (no paint text bleeding into blueprints).
        var ink = [Float](repeating: 0, count: W2 * H2)
        let r = v == .top ? (width > 500 ? 3 : 2) : 1
        for y in r..<(H2 - r) { for x in r..<(W2 - r) {
            let l = (y * W2 + x - r) * 4, rr = (y * W2 + x + r) * 4, u = ((y - r) * W2 + x) * 4, d = ((y + r) * W2 + x) * 4
            func diff(_ a: [UInt8], _ c: Int) -> Float { hypotf(Float(a[rr + c]) - Float(a[l + c]), Float(a[d + c]) - Float(a[u + c])) / 255 }
            let alpha = diff(color, 3), bend = max(diff(geo, 0), diff(geo, 1)), step = diff(geo, 2)
            ink[y * W2 + x] = min(1, max(alpha, max((bend - 0.28) * 1.4, (step - 0.018) * 14)))
        } }
        return (color, ink, parting ? pass(parts) ?? [] : [], W2, H2)
    }

    /// The finished picture. `over` gives the paint for a point: x, y, part (0 skin, 1 engine) and meters out from the middle.
    static func draw(_ p: Plane, _ v: View, width: Int, over: ((Int, Int, Int, Double) -> SIMD3<Float>?)? = nil) -> CGImage? {
        guard let raw = drawRaw(p, v, width: width, parting: over != nil) else { return nil }
        let color = raw.color, ink = raw.ink, W2 = raw.width, H2 = raw.height
        var out = color
        let gain: Float = p.model == "b738" ? 1.11 : 1 // this model's white is painted grey
        let dark: Float = v == .fin ? 0 : v == .top ? 0.85 : 0.50, tint: (Float, Float, Float) = (22, 27, 36)
        for i in 0..<(W2 * H2) {
            let e = ink[i] * dark, ea = v == .top ? max(Float(color[i * 4 + 3]) / 255, ink[i]) : Float(color[i * 4 + 3]) / 255, top = ea * 255
            var c = (Float(color[i * 4]) * gain, Float(color[i * 4 + 1]) * gain, Float(color[i * 4 + 2]) * gain)
            if let over, ea > 0, raw.parts[i * 4] < 200, let k = over(i % W2, i / W2, raw.parts[i * 4] < 64 ? 0 : 1, meters[Int(raw.parts[i * 4 + 1])]) { c = (min(c.0, top) * k.x, min(c.1, top) * k.y, min(c.2, top) * k.z) }
            out[i * 4] = UInt8(min(top, c.0 * (1 - e) + tint.0 * e * ea)); out[i * 4 + 1] = UInt8(min(top, c.1 * (1 - e) + tint.1 * e * ea)); out[i * 4 + 2] = UInt8(min(top, c.2 * (1 - e) + tint.2 * e * ea)); out[i * 4 + 3] = UInt8(top)
        }
        return shrink(out, W2, H2, 2)
    }

    /// Drifts of cumulus, thickest along the bottom, from layered noise.
    private static func clouds(_ w: Int, _ h: Int) -> CGImage? {
        func hash(_ x: Int, _ y: Int) -> Float { var n = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263); n = (n ^ (n >> 13)) &* 1_274_126_177; return Float((n ^ (n >> 16)) & 0xFFFF) / 65535 }
        func noise(_ x: Float, _ y: Float) -> Float {
            let i = Int(floorf(x)), j = Int(floorf(y)), u = x - floorf(x), t = y - floorf(y), a = u * u * (3 - 2 * u), b = t * t * (3 - 2 * t)
            return (hash(i, j) * (1 - a) + hash(i + 1, j) * a) * (1 - b) + (hash(i, j + 1) * (1 - a) + hash(i + 1, j + 1) * a) * b
        }
        func layered(_ x: Float, _ y: Float) -> Float { var s: Float = 0, a: Float = 0.5, f: Float = 1; for k in 0..<7 { s += a * noise(x * f + Float(k) * 17, y * f + Float(k) * 9); a *= 0.52; f *= 2.07 }; return s }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let u = Float(x) / Float(h) * 2.6, v = Float(y) / Float(h), bend = layered(u * 0.9 + 4, v * 3) * 0.9
            let d = layered(u * 1.25 + bend, v * 4.6 + bend), floor = 0.80 - 0.52 * powf(v, 1.5)
            let a = min(1, max(0, (d - floor) * 4.2)), soft = a * a * (3 - 2 * a) * min(1, v * 3)
            let shade = min(1, max(0, 0.5 + 5 * (layered(u * 1.25 + bend, (v - 0.05) * 4.6 + bend) - d))), lit = 1 - 0.09 * shade * a, o = soft * 255, i = (y * w + x) * 4
            px[i] = UInt8(o * min(1, lit * 0.985)); px[i + 1] = UInt8(o * min(1, lit * 0.995)); px[i + 2] = UInt8(o); px[i + 3] = UInt8(o)
        } }
        return shrink(px, w, h, 1)
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static func pixels(_ c: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(c, in: CGRect(x: 0, y: 0, width: w, height: h)) }
        return px
    }
    private static func shrink(_ px: [UInt8], _ w: Int, _ h: Int, _ k: Int) -> CGImage? {
        guard let p = CGDataProvider(data: Data(px) as CFData), let big = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: .init(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let c = CGContext(data: nil, width: w / k, height: h / k, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high; c.draw(big, in: CGRect(x: 0, y: 0, width: w / k, height: h / k)); return c.makeImage()
    }
}
#endif
