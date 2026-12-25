import FlightCore
import SwiftUI

extension Font {
    /// Figures in the lettering of road and airport signs.
    static func sign(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", fixedSize: size) }
}

/// Every route you've flown on a flat map of the world.
struct WorldMap: View {
    let flights: [Flight]
    private static let land: Path = {
        var p = Path()
        for ring in Coastline.rings {
            let pts = ring.map { v in at(asin(max(-1, min(1, v.y))) * 180 / .pi, atan2(v.x, v.z) * 180 / .pi) }
            guard let first = pts.first else { continue }
            p.move(to: first); var last = first
            for q in pts.dropFirst() { if abs(q.x - last.x) < 0.5 { p.addLine(to: q) } else { p.move(to: q) }; last = q }
            p.closeSubpath()
        }
        return p
    }()
    /// Unit square, cut off above the Arctic coast and below Cape Horn.
    private static func at(_ lat: Double, _ lon: Double) -> CGPoint { CGPoint(x: (lon + 180) / 360, y: (84 - lat) / 142) }
    var body: some View {
        Canvas { ctx, s in
            let fit = CGAffineTransform(scaleX: s.width, y: s.height)
            func pt(_ c: GeoPoint) -> CGPoint { Self.at(c.latitude, c.longitude).applying(fit) }
            ctx.clip(to: Path(CGRect(origin: .zero, size: s)))
            ctx.fill(Self.land.applying(fit), with: .linearGradient(Gradient(colors: [Color(hex: 0x5514FF), Color(hex: 0x470AF0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
            var seen: [String: Int] = [:]
            for f in flights { seen[[f.origin.code, f.destination.code].sorted().joined(), default: 0] += 1 }
            var drawn = Set<String>()
            for f in flights where drawn.insert([f.origin.code, f.destination.code].sorted().joined()).inserted {
                let a = pt(f.origin.coordinate), n = seen[[f.origin.code, f.destination.code].sorted().joined()]!
                func arc(_ a: CGPoint, _ b: CGPoint) {
                    let d = hypot(b.x - a.x, b.y - a.y)
                    ctx.stroke(Path { $0.move(to: a); $0.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2, y: min(a.y, b.y) - d * 0.22)) }, with: .color(.white.opacity(0.9)), lineWidth: min(2.2, 0.8 + 0.4 * CGFloat(n)))
                }
                let b = pt(f.destination.coordinate)
                if abs(a.x - b.x) > s.width / 2 { let k: CGFloat = a.x > b.x ? s.width : -s.width; arc(a, CGPoint(x: b.x + k, y: b.y)); arc(CGPoint(x: a.x - k, y: a.y), b) } else { arc(a, b) }
            }
            for a in Set(flights.flatMap { [$0.origin, $0.destination] }) {
                let p = pt(a.coordinate); ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.6, y: p.y - 2.6, width: 5.2, height: 5.2)), with: .color(Color(hex: 0xFFC9A3)))
            }
        }.aspectRatio(360 / 142 * 0.86, contentMode: .fit).accessibilityLabel("Map of the routes you've flown")
    }
}

/// The first page, and what gets shared.
struct PassportPage: View {
    let flights: [Flight]
    var useMiles: Bool = Show.useMiles
    var body: some View {
        let s = TravelStats(flights), flown = flights.filter { !$0.cancelled }, stops = flown.flatMap { [$0.origin, $0.destination] }
        let home: String? = Dictionary(stops.map { ($0.code, 1) }, uniquingKeysWith: +).max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        var seen = Set<String>(); let lands = stops.map(\.country).filter { seen.insert($0).inserted }
        let mins = Int((s.hours * 60).rounded())
        VStack(alignment: .leading, spacing: 0) {
            ticker(home).padding(.horizontal, -18)
            WorldMap(flights: flown).padding(.horizontal, -8).padding(.top, 14)
            HStack(spacing: -3) {
                ForEach(lands.prefix(14), id: \.self) { c in RoundFlag(country: c, size: 21).overlay { Circle().stroke(Ink.violet, lineWidth: 1.5) }.accessibilityLabel(c) }
                if lands.count > 14 {
                    Text("+\(lands.count - 14)").font(.system(size: 9.5, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        .frame(width: 21, height: 21).background(Color(hex: 0x4E28C8), in: .circle).overlay { Circle().stroke(Ink.violet, lineWidth: 1.5) }
                        .accessibilityLabel("\(lands.count - 14) more countries")
                }
            }.frame(maxWidth: .infinity).padding(.top, 10)
            Line().stroke(.white.opacity(0.28), style: .init(lineWidth: 1, dash: [3, 4])).frame(height: 1).padding(.horizontal, -18).padding(.vertical, 18)
            Text("MY CONTRAIL PASSPORT").font(.system(size: 17.5, weight: .medium)).fontWidth(.condensed).tracking(0.8)
            Text("PASSPORT • PASS • PASAPORTE").font(.system(size: 9.5, weight: .semibold)).fontWidth(.condensed).tracking(0.9).opacity(0.7).padding(.top, 2)
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 13) {
                GridRow { stat("FLIGHTS", [("\(s.flights)", "")], 34); stat("FLIGHT DISTANCE", [(Show.number(Show.distanceValue(s.km, miles: useMiles)), " \(Show.distanceUnit(miles: useMiles))")], 34).gridCellColumns(2) }
                GridRow { stat("FLIGHT TIME", [("\(mins / 60)", "h "), ("\(mins % 60)", "m")], 23); stat("AIRPORTS", [("\(s.airports)", "")], 23); stat("AIRLINES", [("\(s.airlines)", "")], 23) }
            }.padding(.top, 22)
            Runway().frame(height: 22).padding(.horizontal, -18).padding(.top, 24)
            let first = flown.last?.scheduledDeparture.formatted(.dateTime.day(.twoDigits).month(.abbreviated).year(.twoDigits).locale(Locale(identifier: "en_US"))).uppercased().filter { $0.isLetter || $0.isNumber } ?? ""
            VStack(alignment: .leading, spacing: 2) { code("P<CONTRAIL<<\(s.flights)FLIGHTS<<\(s.airports)AIRPORTS"); code("SINCE\(first)<<\(home ?? "<<<")<<\(Int(Show.distanceValue(s.km, miles: useMiles).rounded()))\(Show.distanceUnit(miles: useMiles).uppercased())") }.padding(.top, 16).accessibilityHidden(true)
        }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
    }
    private struct Line: Shape { func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } } }
    private func code(_ t: String) -> some View { Color.clear.frame(height: 18).overlay(alignment: .leading) { Text(t.padding(toLength: 90, withPad: "<", startingAt: 0)).font(.system(size: 11, weight: .medium, design: .monospaced)).lineLimit(1).fixedSize() }.clipped().opacity(0.8) }
    private func ticker(_ home: String?) -> some View {
        Color.clear.frame(height: 22).overlay(alignment: .leading) { HStack(spacing: 13) { ForEach(0..<3, id: \.self) { _ in
            ForEach(0..<7, id: \.self) { _ in Image(systemName: "airplane").font(.system(size: 10.5)) }
            if let home { Image(systemName: "airplane.circle.fill").font(.system(size: 12)); Text(home).font(.system(size: 13.5, weight: .medium)).fontWidth(.condensed) }
            else { Image(systemName: "globe").font(.system(size: 12)) }
        } }.fixedSize().foregroundStyle(LinearGradient(colors: [Color(hex: 0xF08A8A), Color(hex: 0xB45CF0), Color(hex: 0x58D6E8), Color(hex: 0x7C6BFF)], startPoint: .leading, endPoint: .trailing)) }.clipped().accessibilityHidden(true)
    }
    private func stat(_ name: String, _ v: [(String, String)], _ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 11, weight: .medium)).fontWidth(.condensed).tracking(0.7).opacity(0.65)
            v.reduce(Text("")) { $0 + Text($1.0).font(.sign(size)) + Text($1.1).font(.system(size: size * 0.86, weight: .thin)).foregroundColor(.white.opacity(0.75)) }.lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Runway markings, threshold to threshold.
struct Runway: View {
    var body: some View {
        Canvas { ctx, s in
            let ink = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(hex: 0x2C63D8).opacity(0.5), Color(hex: 0x7A3BFF), Color(hex: 0xD24BE0), Color(hex: 0x46D3E6)]), startPoint: .zero, endPoint: CGPoint(x: s.width, y: 0)), m = s.height / 2
            for y in [0.5, s.height - 0.5] { ctx.stroke(Path { $0.move(to: CGPoint(x: 18, y: y)); $0.addLine(to: CGPoint(x: s.width - 18, y: y)) }, with: ink, lineWidth: 1) }
            for side in [0, 1] { for i in 0..<4 { for k in 0..<2 {
                let w: CGFloat = 17, x: CGFloat = 46, y = CGFloat(i) * 2.3 + (k == 0 ? 2.2 : m + 1.4)
                ctx.fill(Path(CGRect(x: side == 0 ? x : s.width - x - w, y: y, width: w, height: 1.3)), with: ink)
            } } }
            for x in stride(from: 104.0, to: s.width - 100, by: 19) { ctx.fill(Path(CGRect(x: x, y: m - 0.7, width: 11, height: 1.4)), with: ink) }
            for i in 0..<4 { for side in [CGFloat(1), -1] { let x = side == 1 ? s.width - 18 - CGFloat(i) * 6 : 18 + CGFloat(i) * 6
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 2)); $0.addLine(to: CGPoint(x: x - side * 8, y: m)); $0.addLine(to: CGPoint(x: x, y: s.height - 2)) }, with: ink, lineWidth: 1.2) } }
        }.accessibilityHidden(true)
    }
}

/// Everything the Passport tab and its reports say about a set of flights.
struct Record {
    let flown: [Flight], stats: TravelStats
    init(_ f: [Flight]) { flown = f.filter { !$0.cancelled }; all = f; stats = TravelStats(f) }
    let all: [Flight]
    var domestic: Int { flown.filter { $0.origin.country == $0.destination.country }.count }
    var longHaul: Int { flown.filter { $0.blockMinutes >= 360 }.count }
    var seconds: Double { flown.reduce(0) { $0 + $1.estimatedArrival.timeIntervalSince($1.estimatedDeparture) } }
    var taxiing: Double { flown.reduce(0) { let t = PositionEstimator.taxi(for: $1.estimatedArrival.timeIntervalSince($1.estimatedDeparture)); return $0 + t.out + t.in } }
    /// Fifteen minutes is where airlines and regulators start counting a flight as late.
    var late: [Flight] { flown.filter { $0.arrivalDelayMinutes >= 15 } }
    var lost: Double { late.reduce(0) { $0 + $1.arrivalDelayMinutes } }
    var worst: Flight? { late.max { $0.arrivalDelayMinutes < $1.arrivalDelayMinutes } }
    static func tally(_ names: [String]) -> [(String, Int)] { Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +).map { ($0.key, $0.value) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) } }
    var topAircraft: (name: String, count: Int, hours: Double, plane: Plane?, tail: String?)? {
        guard let top = Self.tally(flown.map(\.aircraft).filter { !$0.isEmpty }).first else { return nil }
        let one = flown.filter { $0.aircraft == top.0 }, code = Self.tally(one.map(\.airlineCode)).first?.0 ?? ""
        return (top.0, top.1, Record(one).seconds / 3600, Plane.pick(aircraft: top.0, airline: code), Self.tally(one.map(\.tail).filter { !$0.isEmpty }).first?.0)
    }
    static func short(_ t: String) -> String { ["Airbus ", "Boeing ", "Embraer ", "Bombardier "].reduce(t) { $0.hasPrefix($1) ? String($0.dropFirst($1.count)) : $0 } }
}

/// A picture of any view, drawn only when it's shared.
struct Snapshot: Transferable {
    let draw: @MainActor @Sendable () -> Data
    @MainActor init(width: CGFloat = 440, dark: Bool = true, _ v: @escaping @MainActor @Sendable () -> some View) {
        draw = {
            let r = ImageRenderer(content: v().frame(width: width).fontDesign(.rounded).environment(\.colorScheme, dark ? .dark : .light)); r.scale = 3
            #if os(macOS)
            return r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) } ?? Data()
            #else
            return r.uiImage?.pngData() ?? Data()
            #endif
        }
    }
    static var transferRepresentation: some TransferRepresentation { DataRepresentation(exportedContentType: .png) { s in await s.draw() }.suggestedFileName("Contrail.png") }
}

struct PassportView: View {
    @Environment(AppModel.self) private var model
    let now: Date
    @AppStorage("hiddenYearCard") private var hidden = 0
    var body: some View {
        let past = model.past(now), years = Set(past.map(\.year)).sorted(by: >), shown = past.filter { model.year == nil || $0.year == model.year }, r = Record(shown), this = Calendar.current.component(.year, from: now)
        VStack(spacing: 0) {
            ScreenTitle(title: "Passport") {
                if !past.isEmpty { ShareLink(item: Snapshot { PassportHero(record: r, title: label, useMiles: model.useMiles) }, preview: SharePreview("My Contrail Passport, \(label)")) { RoundIcon(name: "square.and.arrow.up") }.buttonStyle(.plain).accessibilityLabel("Share my passport") }
                MoveButton(); MoreMenu()
            }.padding(.horizontal, 15).padding(.top, 14).padding(.bottom, 8)
            if past.isEmpty {
                VStack(spacing: 5) { Text("No Stamps Yet").font(.system(size: 14, weight: .semibold)); Text("Import past flights from the menu above.").font(.system(size: 12)).multilineTextAlignment(.center) }
                    .foregroundStyle(Ink.soft).padding(.horizontal, 40).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
            } else {
                ScrollView(.horizontal) { HStack(spacing: 4) { Chip(text: "All-Time", on: model.year == nil) { pick(nil) }; ForEach(years, id: \.self) { y in Chip(text: String(y), on: model.year == y) { pick(y) } } }.padding(.horizontal, 13) }.scrollIndicators(.hidden).padding(.bottom, 10)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 8) {
                            if model.year == nil, hidden != this, years.contains(this) { YearCard(year: this, open: { pick(this); model.report = .passport }, hide: { withAnimation(.swap) { hidden = this } }) }
                            Button { model.report = .passport } label: { PassportCard(record: r, title: label, useMiles: model.useMiles) }.buttonStyle(Press())
                            Button { model.report = .delays } label: { DelayCard(record: r) }.buttonStyle(Press())
                            if r.topAircraft != nil { Button { model.report = .aircraft } label: { AircraftCard(record: r) }.buttonStyle(Press()) }
                        }.padding(.horizontal, 12)
                        LazyVStack(spacing: 0) { PastFlights(flights: shown, now: now).id("pastFlights") }.padding(.bottom, 84)
                    }.scrollIndicators(.hidden)
                    .onChange(of: model.focusPastSearch) {
                        withAnimation(.panel) { proxy.scrollTo("pastFlights", anchor: .top) }
                    }
                }
            }
        }
    }
    private var label: String { model.year.map(String.init) ?? "All-Time" }
    private func pick(_ y: Int?) { withAnimation(.smooth(duration: 0.3)) { model.year = y }; model.frameMap() }
}
extension Flight { var year: Int { Calendar.current.component(.year, from: scheduledDeparture) } }

private struct YearCard: View {
    let year: Int, open: () -> Void, hide: () -> Void
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                Text("NEW").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.soft).padding(.horizontal, 5).frame(height: 15).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.idle)).padding(.bottom, 3)
                Text(verbatim: "Your \(year) Passport").font(.system(size: 13, weight: .semibold))
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 88).overlay(alignment: .bottomTrailing) { Booklet().rotationEffect(.degrees(7)).offset(x: -26, y: 18) }.background(Ink.raised, in: .rect(cornerRadius: 14, style: .continuous)).clipShape(.rect(cornerRadius: 14, style: .continuous)).contentShape(.rect)
        }.buttonStyle(Press()).overlay(alignment: .topTrailing) { Button(action: hide) { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.soft).frame(width: 26, height: 26).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Hide") }
    }
}
/// A closed passport with a plane in a compass ring on the cover.
private struct Booklet: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0xE9E4DA)).offset(x: 2.5, y: 2)
            RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [Color(hex: 0x3B1AA8), Color(hex: 0x22086B)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 7) {
                Text("PASSPORT").font(.system(size: 8, weight: .semibold)).tracking(0.8)
                ZStack { Circle().stroke(lineWidth: 1); Circle().stroke(lineWidth: 0.6).padding(4); ForEach(0..<12, id: \.self) { i in Rectangle().frame(width: 0.7, height: 3).offset(y: -15).rotationEffect(.degrees(Double(i) * 30)) }; Image(systemName: "airplane").font(.system(size: 14)).rotationEffect(.degrees(-45)) }.frame(width: 33, height: 33)
            }.foregroundStyle(Color(hex: 0xF0CE8A)).padding(.bottom, 10)
        }.frame(width: 62, height: 86).shadow(color: .black.opacity(0.3), radius: 5, y: 2).accessibilityHidden(true)
    }
}

// MARK: The three cards

private struct CardShell<C: View>: View {
    let button: String, ink: Color
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
            HStack { Text(button).font(.system(size: 12, weight: .semibold)); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)) }.padding(.horizontal, 12).frame(height: 34).background(ink.opacity(0.13), in: .rect(cornerRadius: 9, style: .continuous))
        }.foregroundStyle(ink).padding(12).frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct Stat: View {
    let name: String, parts: [(String, String)], size: CGFloat
    var note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 10.5, weight: .semibold)).fontWidth(.condensed).tracking(0.6).opacity(0.7)
            parts.reduce(Text("")) { $0 + Text($1.0).font(.sign(size)) + Text($1.1).font(.system(size: size * 0.84, weight: .thin)) }.lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            if let note { Text(note).font(.system(size: 10.5, weight: .medium)).opacity(0.7) }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
struct PassportCard: View {
    let record: Record, title: String
    var useMiles: Bool = Show.useMiles
    var body: some View {
        let s = record.stats, mins = Int(record.seconds / 60)
        CardShell(button: "All Flight Stats", ink: .white) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title) Contrail Passport".uppercased()).font(.system(size: 15, weight: .medium)).fontWidth(.condensed).tracking(0.7)
                HStack(spacing: 4) { Image(systemName: "globe").font(.system(size: 8.5, weight: .semibold)); Text("PASSPORT • PASS • PASAPORTE").font(.system(size: 9, weight: .semibold)).tracking(0.5) }.opacity(0.75)
            }
            Grid(alignment: .topLeading, horizontalSpacing: 6, verticalSpacing: 12) {
                GridRow { Stat(name: "FLIGHTS", parts: [("\(s.flights)", "")], size: 30, note: "\(record.longHaul) Long Haul"); Stat(name: "DISTANCE", parts: [(Show.number(Show.distanceValue(s.km, miles: useMiles)), " \(Show.distanceUnit(miles: useMiles))")], size: 30, note: String(format: "%.1fx around the world", s.km / 40_075)).gridCellColumns(2) }
                GridRow { Stat(name: "FLIGHT TIME", parts: [("\(mins / 60)", "h "), ("\(mins % 60)", "m")], size: 20); Stat(name: "AIRPORTS", parts: [("\(s.airports)", "")], size: 20); Stat(name: "AIRLINES", parts: [("\(s.airlines)", "")], size: 20) }
            }
        }.background {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1B0052), Color(hex: 0x1C2FB0)], startPoint: .topTrailing, endPoint: .bottomLeading)
                RadialGradient(colors: [Color(hex: 0x6F8BC8).opacity(0.75), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 190)
                RadialGradient(colors: [Color(hex: 0x2249F5).opacity(0.8), .clear], center: .bottomLeading, startRadius: 0, endRadius: 170)
            }
        }.clipShape(.rect(cornerRadius: 14, style: .continuous))
    }
}
struct DelayCard: View {
    let record: Record
    var body: some View {
        let lost = Int(record.lost.rounded()), n = record.late.count
        CardShell(button: "All Delay Stats", ink: .white) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(lost)").font(.sign(50)).contentTransition(.numericText())
                Text("minutes lost from delays").font(.system(size: 13, weight: .semibold))
                Text(n == 0 ? "No late arrivals" : "Delayed flights averaged \(Show.span(record.lost / Double(n) * 60)) late").font(.system(size: 11, weight: .medium)).foregroundStyle(Color(hex: 0xFFB4A8))
            }
        }.background { ZStack { LinearGradient(colors: [Color(hex: 0xF03A20), Color(hex: 0x6E0D08), Color(hex: 0x240302)], startPoint: .topLeading, endPoint: .bottomTrailing) } }.clipShape(.rect(cornerRadius: 14, style: .continuous))
    }
}
struct AircraftCard: View {
    let record: Record
    var body: some View {
        if let t = record.topAircraft {
            CardShell(button: "All Aircraft Stats", ink: Color(hex: 0x10204F)) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Most flown aircraft").font(.system(size: 12, weight: .semibold))
                    Text(Record.short(t.name)).font(.system(size: 34, weight: .light)).fontWidth(.condensed).lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(t.count) \(t.count == 1 ? "flight" : "flights") • \(Show.number(t.hours)) hours").font(.system(size: 11, weight: .medium)).opacity(0.75)
                    if let n = t.plane?.standIn { Text("Shown as \(n)").font(.system(size: 10.5, weight: .medium)).opacity(0.6).padding(.top, 1) }
                    if let p = t.plane { PlaneSide(plane: p).padding(.top, 10).padding(.bottom, 2).shadow(color: Color(hex: 0x1D3F7A).opacity(0.28), radius: 7, y: 7) }
                }
            }.background(LinearGradient(colors: [Color(hex: 0xD3CBF3), Color(hex: 0xA9C9F2), Color(hex: 0x8DB9EE)], startPoint: .topLeading, endPoint: .bottomTrailing)).clipShape(.rect(cornerRadius: 14, style: .continuous))
        }
    }
}
