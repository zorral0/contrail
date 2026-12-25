// Paints liveries nobody has published for a model we do have, using the airline's own lettering and pattern from a published one.
//     swift tools/paint_liveries.swift <folder holding the downloaded projects>
// Writes to <folder>/painted, which make_planes.py reads.
import AppKit

let root = CommandLine.arguments[1], out = root + "/painted"
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func load(_ p: String) -> CGImage { NSImage(contentsOfFile: root + "/" + p)!.cgImage(forProposedRect: nil, context: nil, hints: nil)! }
func canvas(_ w: Int, _ h: Int) -> CGContext { let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.interpolationQuality = .high; return c }
func save(_ c: CGContext, _ n: String) { try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }

/// Dark lettering cut out of a light picture and redrawn large with clean edges, so it stays sharp wherever it goes.
func letters(_ img: CGImage, _ r: CGRect, scale k: Int, tilt: CGFloat = 0) -> CGImage {
    let c = img.cropping(to: r)!, w = Int(r.width) * k, h = Int(r.height) * k, x = canvas(w, h)
    x.setFillColor(.white); x.fill(CGRect(x: 0, y: 0, width: w, height: h))
    x.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2); x.rotate(by: tilt); x.draw(c, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    let p = x.data!.assumingMemoryBound(to: UInt8.self); var a = [Float](repeating: 0, count: w * h)
    for i in 0..<(w * h) { a[i] = 1 - (Float(p[i * 4]) * 0.8 + Float(p[i * 4 + 1]) * 0.2) / 255 }
    // Two box blurs round off the pixel steps before the edge is cut again.
    let q = max(1, k / 2)
    for _ in 0..<2 {
        for y in 0..<h { let row = Array(a[(y * w)..<((y + 1) * w)]); for i in 0..<w { let l = max(0, i - q), u = min(w - 1, i + q); a[y * w + i] = row[l...u].reduce(0, +) / Float(u - l + 1) } }
        for i in 0..<w { let col = (0..<h).map { a[$0 * w + i] }; for y in 0..<h { let l = max(0, y - q), u = min(h - 1, y + q); a[y * w + i] = col[l...u].reduce(0, +) / Float(u - l + 1) } }
    }
    let m = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!, o = m.data!.assumingMemoryBound(to: UInt8.self)
    var box = (w, h, 0, 0)
    for y in 0..<h { for i in 0..<w {
        let t = min(1, max(0, (a[y * w + i] - 0.36) / 0.14)), v = UInt8(t * t * (3 - 2 * t) * 255); o[(y * w + i) * 4 + 3] = v
        if v > 128 { box = (min(box.0, i), min(box.1, y), max(box.2, i), max(box.3, y)) }
    } }
    return m.makeImage()!.cropping(to: CGRect(x: box.0, y: box.1, width: box.2 - box.0 + 1, height: box.3 - box.1 + 1))!
}
/// The lettering in one color, upright, with its left end and top at (x, y) from the top left.
func put(_ m: CGImage, _ c: CGContext, _ r: CGRect, _ color: CGColor) { c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); let b = CGRect(x: 0, y: 0, width: r.width, height: r.height); c.clip(to: b, mask: alpha(m)); c.setFillColor(color); c.fill(b); c.restoreGState() }
/// A gray picture of the transparency, which is what clipping wants.
func alpha(_ m: CGImage) -> CGImage {
    let c = CGContext(data: nil, width: m.width, height: m.height, bitsPerComponent: 8, bytesPerRow: m.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: m.width, height: m.height))
    c.saveGState(); let r = CGRect(x: 0, y: 0, width: m.width, height: m.height); c.clip(to: r, mask: { let g = canvas(m.width, m.height); g.draw(m, in: r); let p = g.data!.assumingMemoryBound(to: UInt8.self); let k = CGContext(data: nil, width: m.width, height: m.height, bitsPerComponent: 8, bytesPerRow: m.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!, q = k.data!.assumingMemoryBound(to: UInt8.self); for y in 0..<m.height { for x in 0..<m.width { q[y * k.bytesPerRow + x] = p[(y * m.width + x) * 4 + 3] } }; return k.makeImage()! }())
    c.setFillColor(gray: 1, alpha: 1); c.fill(r); c.restoreGState(); return c.makeImage()!
}
func flag(_ c: CGContext, _ r: CGRect) {
    c.setFillColor(.white); c.fill(r); c.setFillColor(rgb(0xD80621)); c.fill(CGRect(x: r.minX, y: r.minY, width: r.width / 4, height: r.height)); c.fill(CGRect(x: r.maxX - r.width / 4, y: r.minY, width: r.width / 4, height: r.height))
    let pts: [(CGFloat, CGFloat)] = [(0, -0.42), (0.10, -0.2), (0.24, -0.26), (0.2, -0.02), (0.36, -0.1), (0.4, 0.02), (0.22, 0.18), (0.04, 0.16), (0.03, 0.4), (-0.03, 0.4), (-0.04, 0.16), (-0.22, 0.18), (-0.4, 0.02), (-0.36, -0.1), (-0.2, -0.02), (-0.24, -0.26), (-0.10, -0.2)]
    c.addLines(between: pts.map { CGPoint(x: r.midX + $0.0 * r.height, y: r.midY + $0.1 * r.height) }); c.fillPath()
}

// Porter on the Embraer 195. Places are in the 1200-wide drawing of the model's own blank sheet; the lower plane faces left, the upper one right.
let blank = load("YV3399_E-jet-family-YV/Models/blank195.png"), poe = load("toczler_fg-aircraft-dhc8/DHC-8/Models/Liveries/dhc-8-400-jsb/poe.png")
let word = letters(poe, CGRect(x: 384, y: 300, width: 164, height: 66), scale: 10, tilt: -0.021)
let W = 4096, H = 2048, u = CGFloat(W) / 1200, navy = rgb(0x002B54), sky = rgb(0x86A8C4)
func sheet() -> CGContext { let c = canvas(W, H); c.draw(blank, in: CGRect(x: 0, y: 0, width: W, height: H)); c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: u, y: -u); return c }
do {
    let c = sheet(), ratio = CGFloat(word.height) / CGFloat(word.width), tall: CGFloat = 31.8 / 28, long: CGFloat = 1.186 // the sheet is drawn 14% short, and the E2's cabin is stretched
    let fins: [[(CGFloat, CGFloat)]] = [[(900, 458.5), (978, 430), (1108, 276), (1180, 270), (1172, 474), (1122, 473.4), (980, 467), (930, 463.5)], [(276, 214), (200, 188), (74, 32), (4, 32), (8, 229), (54, 229.6), (200, 222.5), (250, 219)]]
    for f in fins {
        c.saveGState(); c.addLines(between: f.map { CGPoint(x: $0.0, y: $0.1) }); c.closePath(); c.clip(); c.setBlendMode(.multiply)
        c.setFillColor(navy); c.fill(CGRect(x: 0, y: 0, width: 1200, height: 600)); c.setBlendMode(.normal)
        // Rows run down to the right, every other one paler and shifted by half a word.
        let b = f.map(\.0), mid = CGPoint(x: (b.min()! + b.max()!) / 2, y: (f.map(\.1).min()! + f.map(\.1).max()!) / 2); c.translateBy(x: mid.x, y: mid.y); c.scaleBy(x: 1, y: tall); c.rotate(by: 0.63)
        let w: CGFloat = 40, h = w * ratio, step = w * 1.27, line = h * 1.12
        for r in -14...14 { for k in -7...7 { put(word, c, CGRect(x: CGFloat(k) * step + (r % 2 == 0 ? 0 : step / 2) + CGFloat(r) * 3, y: CGFloat(r) * line, width: w, height: h), r % 2 == 0 ? rgb(0xF4F7FA) : sky) } }
        c.restoreGState()
    }
    let w: CGFloat = 78, h = w * ratio * tall * long
    put(word, c, CGRect(x: 304, y: 517, width: w, height: h), navy); put(word, c, CGRect(x: 1200 - 304 - w - 22, y: 273, width: w, height: h), navy)
    flag(c, CGRect(x: 975, y: 490, width: 15, height: 7.5)); flag(c, CGRect(x: 186, y: 247, width: 15, height: 7.5))
    save(c, "e195-POE")
}
// The E2's engine from the side, nose at the left: bright lip, white cowl, seams and a latch line.
do {
    let c = canvas(1024, 768); c.translateBy(x: 0, y: 768); c.scaleBy(x: 1, y: -1); c.setFillColor(rgb(0xF6F7F9)); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 768))
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [rgb(0xA9AEB6), rgb(0xF2F4F7), rgb(0xB4B9C1)] as CFArray, locations: [0, 0.45, 1])!, start: .zero, end: CGPoint(x: 74, y: 0), options: [])
    c.setFillColor(rgb(0xD3D7DD)); c.fill(CGRect(x: 640, y: 0, width: 384, height: 768)); c.setFillColor(rgb(0xF6F7F9)); c.fill(CGRect(x: 640, y: 0, width: 250, height: 768))
    c.setFillColor(rgb(0x5B626C)); for x in [74, 640, 890] { c.fill(CGRect(x: x, y: 0, width: 4, height: 768)) }
    c.setFillColor(rgb(0x9AA1AB)); c.fill(CGRect(x: 78, y: 560, width: 562, height: 3)); c.setStrokeColor(rgb(0x8F96A0)); c.setLineWidth(3); c.stroke(CGRect(x: 330, y: 330, width: 104, height: 78)); c.strokeEllipse(in: CGRect(x: 520, y: 300, width: 34, height: 34))
    save(c, "E2-engine")
}

// Plain white bases, cleaned up from painted sheets already converted into Planes: `paint_liveries <projects> <Planes folder>`.
if CommandLine.arguments.count > 2 {
    let planes = CommandLine.arguments[2]
    struct Sheet { var px: [UInt8], w: Int, h: Int }
    func open(_ n: String) -> Sheet { let i = NSImage(contentsOfFile: "\(planes)/\(n).heic")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!, c = canvas(i.width, i.height); c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); let p = c.data!.assumingMemoryBound(to: UInt8.self); return Sheet(px: Array(UnsafeBufferPointer(start: p, count: i.width * i.height * 4)), w: i.width, h: i.height) }
    func write(_ s: Sheet, _ n: String) {
        let c = canvas(s.w, s.h); s.px.withUnsafeBytes { c.data!.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(planes)/\(n).heic") as CFURL, "public.heic" as CFString, 1, nil)!; CGImageDestinationAddImage(d, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary); CGImageDestinationFinalize(d); print(n)
    }
    /// Boxes are in a drawing of the sheet `scale` wide.
    func fill(_ s: inout Sheet, _ scale: Double, _ v: UInt8, _ boxes: [(Double, Double, Double, Double)]) {
        let k = Double(s.w) / scale
        for (a, b, c, d) in boxes { for y in max(0, Int(b * k))..<min(s.h, Int(d * k)) { for x in max(0, Int(a * k))..<min(s.w, Int(c * k)) { for j in 0..<3 { s.px[(y * s.w + x) * 4 + j] = v } } } }
    }
    func each(_ s: inout Sheet, _ f: (inout (Float, Float, Float), Double, Double) -> Void) { for i in 0..<(s.w * s.h) { var c = (Float(s.px[i * 4]), Float(s.px[i * 4 + 1]), Float(s.px[i * 4 + 2])); f(&c, Double(i % s.w) / Double(s.w), Double(i / s.w) / Double(s.w)); s.px[i * 4] = UInt8(min(255, max(0, c.0))); s.px[i * 4 + 1] = UInt8(min(255, max(0, c.1))); s.px[i * 4 + 2] = UInt8(min(255, max(0, c.2))) } }

    // A220: airBaltic's sheet without its name, its lime, or the red exit marks.
    do {
        var s = open("bcs3-BTI")
        each(&s) { c, x, y in
            let lime = min(1, max(0, (c.1 - c.2) / 180)); if lime > 0.04 { let k = 240 / 200 as Float; c = (max(c.0, 240 * lime + c.0 * (1 - lime) * k), max(c.1, 240), max(c.2, 240)) }
            if c.0 - c.1 > 25 { let v = 0.45 * c.0 + 110; c = (v, v, v) }
        }
        fill(&s, 1400, 240, [(222, 20, 416, 56), (936, 200, 1165, 236), (498, 42, 546, 90), (771, 42, 820, 90), (943, 42, 994, 90), (406, 224, 455, 270), (580, 224, 628, 270), (853, 226, 900, 270), (215, 1185, 505, 1292), (925, 1183, 1210, 1292)])
        each(&s) { c, _, _ in c = (c.0 * 1.045, c.1 * 1.045, c.2 * 1.045) }
        write(s, "bcs3-blank")
    }
    // 787: Lufthansa's sheet without the name, the crane or the navy.
    do {
        var s = open("b789g-DLH")
        each(&s) { c, x, y in
            guard y < 0.31, x > 0.7 || (x < 0.26 && y < 0.071) else { return }
            let navy = min(1, max(0, (c.2 - c.0) / 70)); if navy > 0.05 { c = (c.0 + navy * (253 - c.0), c.1 + navy * (253 - c.1), c.2 + navy * (253 - c.2)) }
        }
        fill(&s, 1400, 253, [(234, 108, 424, 229), (978, 0, 1168, 28), (234, 250, 288, 265), (1118, 49, 1168, 65), (986, 249, 1056, 264), (346, 49, 414, 64), (125, 243, 151, 269), (1250, 43, 1278, 69), (153, 225, 173, 244), (1229, 25, 1249, 45), (214, 229, 224, 243), (471, 229, 482, 243), (1100, 432, 1384, 655)])
        write(s, "b789g-blank")
    }
    // 737: take off the type's name, which is wrong on the 737s it stands in for, and the last of another airline's colors around the fin.
    do {
        var s = open("b738-blank"); fill(&s, 1400, 229, [(942, 245, 1052, 258), (355, 89, 465, 102)])
        each(&s) { c, _, y in if y > 0.77, max(c.0, c.1, c.2) - min(c.0, c.1, c.2) > 14, !(y > 0.85 && c.2 < 160 && c.0 < 160 && abs(c.0 - c.2) < 60) { c = (229, 229, 229) } }
        write(s, "b738-blank")
    }
    // A320: Lufthansa's sheet, the same way.
    do {
        var s = open("a320pw-DLH")
        each(&s) { c, _, _ in let navy = min(1, max(0, (c.2 - c.0) / 62)); if navy > 0.05 { c = (c.0 + navy * (253 - c.0), c.1 + navy * (253 - c.1), c.2 + navy * (253 - c.2)) } }
        fill(&s, 1400, 253, [(1325, 0, 1400, 14), (221, 87, 457, 129.5), (221, 476.4, 457, 516), (219, 152, 318, 174), (219, 431, 318, 450), (103, 154, 133, 183), (103, 423, 133, 452), (142, 122, 166, 139), (142, 466, 167, 483), (210, 129, 221.5, 143), (903, 149, 990, 165), (903, 441, 990, 457), (1118, 625, 1236, 736), (1210, 764, 1326, 871), (154, 979, 187, 1011), (1123, 979, 1156, 1011)])
        write(s, "a320neo-blank"); write(s, "a320-blank")
    }
}
