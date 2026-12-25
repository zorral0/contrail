// Trims the empty edges off each airline logo and draws it at one size. Usage: swift logos.swift <logos> <out>
import AppKit

func draw(_ image: NSImage, _ w: Int, _ h: Int, _ rect: NSRect) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
    image.draw(in: rect); return r
}
/// Logos in one dark color turn white for dark mode; in the mixed ones only the dark parts do.
let mono: Set = ["LH", "KE", "LO", "AM", "MS", "NZ", "FJ", "AY", "LY", "FI", "MH", "B6", "AS", "BT", "NK", "VY", "SK", "6E", "GA", "CX", "QR", "AZ", "SV"], mixed: Set = ["CI", "MU", "NH"]
func whitened(_ r: NSBitmapImageRep, all: Bool) -> NSBitmapImageRep {
    for y in 0..<r.pixelsHigh { for x in 0..<r.pixelsWide {
        let c = r.colorAt(x: x, y: y)!; guard c.alphaComponent > 0 else { continue }
        let light = 0.3 * c.redComponent + 0.59 * c.greenComponent + 0.11 * c.blueComponent
        if all { r.setColor(NSColor(deviceRed: 1, green: 1, blue: 1, alpha: c.alphaComponent * min(1, (1 - light) * 1.7)), atX: x, y: y) }
        else if light < 0.3, c.redComponent < 0.4 { r.setColor(NSColor(deviceRed: 1, green: 1, blue: 1, alpha: c.alphaComponent), atX: x, y: y) }
    } }
    return r
}
func save(_ r: NSBitmapImageRep, _ name: String) throws { try r.representation(using: .png, properties: [:])!.write(to: to.appending(path: name + ".png")) }
let from = URL(fileURLWithPath: CommandLine.arguments[1]), to = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
for f in try FileManager.default.contentsOfDirectory(at: from, includingPropertiesForKeys: nil) where ["svg", "png"].contains(f.pathExtension) {
    guard let image = NSImage(contentsOf: f) else { print("Could not read \(f.lastPathComponent)"); exit(1) }
    let k = 400 / max(image.size.width, image.size.height), w = Int(image.size.width * k), h = Int(image.size.height * k)
    let probe = draw(image, w, h, NSRect(x: 0, y: 0, width: w, height: h))
    var x0 = w, x1 = 0, y0 = h, y1 = 0
    for y in 0..<h { for x in 0..<w where probe.colorAt(x: x, y: y)!.alphaComponent > 0.05 { x0 = min(x0, x); x1 = max(x1, x + 1); y0 = min(y0, y); y1 = max(y1, y + 1) } }
    // Every logo is as tall as the next, except long ones, which sit centered in a frame 1.45 times as wide as it is tall.
    let bw = Double(x1 - x0), bh = Double(y1 - y0), H = 128.0, s = min(H / bh, H * 1.45 / bw), W = bw * s
    let rect = NSRect(x: -Double(x0) * s, y: -Double(h - y1) * s + (H - bh * s) / 2, width: Double(w) * s, height: Double(h) * s)
    let name = f.deletingPathExtension().lastPathComponent, make = { draw(image, max(1, Int(W.rounded())), Int(H), rect) }
    try save(make(), name)
    if mono.contains(name) || mixed.contains(name) { try save(whitened(make(), all: mono.contains(name)), name + "-dark") }
}
