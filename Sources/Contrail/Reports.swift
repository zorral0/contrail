import FlightCore
import SwiftUI

/// The full report behind each Passport card: a poster first, then everything counted.
struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    let report: Report, close: () -> Void
    var body: some View {
        let shown = model.past(.now).filter { model.year == nil || $0.year == model.year }, r = Record(shown), title = model.year.map(String.init) ?? "All-Time", years = Set(model.past(.now).map(\.year)).sorted(by: >)
        let (name, back): (String, Color) = switch report { case .passport: ("Contrail Passport", Ink.violet); case .delays: ("Delay Report", Color(hex: 0x2A0E08)); case .aircraft: ("Aircraft Stats", Color(hex: 0xD9D6F5)) }
        let ink: Color = report == .aircraft ? Color(hex: 0x10204F) : .white
        VStack(spacing: 0) {
            ZStack {
                Text(name).font(.system(size: 14, weight: .semibold))
                HStack {
                    Button(action: close) { circle("xmark", ink) }.accessibilityLabel("Close").keyboardShortcut(.cancelAction); Spacer()
                    ShareLink(item: Snapshot { poster(report, r, title) }, preview: SharePreview("\(name), \(title)")) { circle("square.and.arrow.up", ink) }.accessibilityLabel("Share")
                }.buttonStyle(Press())
            }.padding(.horizontal, 14).frame(height: 58)
            HStack(spacing: 4) { year("ALL-TIME", nil, ink); ForEach(years.prefix(6), id: \.self) { year(String($0), $0, ink) } }.padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 0) {
                    poster(report, r, title)
                    VStack(spacing: 0) { switch report { case .passport: passport(r); case .delays: delays(r); case .aircraft: aircraft(r) } }.foregroundStyle(Ink.text).background(Ink.panel)
                }.padding(.bottom, Here.handheld ? 20 : 0).background(alignment: .bottom) { Ink.panel.frame(height: 400).offset(y: 380) }
            }.scrollIndicators(.hidden)
        }.foregroundStyle(ink).background(back).accessibilityAddTraits(.isModal)
    }
    @ViewBuilder private func poster(_ k: Report, _ r: Record, _ t: String) -> some View { switch k { case .passport: PassportHero(record: r, title: t, useMiles: model.useMiles); case .delays: DelayHero(record: r, title: t); case .aircraft: AircraftHero(record: r) } }
    private func circle(_ i: String, _ ink: Color) -> some View { Image(systemName: i).font(.system(size: 14, weight: .medium)).foregroundStyle(ink).frame(width: 34, height: 34).background(ink.opacity(0.1), in: .circle).overlay(Circle().strokeBorder(ink.opacity(0.16))).contentShape(.circle) }
    private func year(_ t: String, _ y: Int?, _ ink: Color) -> some View {
        let on = model.year == y
        return Button { withAnimation(.smooth(duration: 0.3)) { model.year = y }; model.frameMap() } label: { Text(verbatim: t).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(ink.opacity(on ? 1 : 0.6)).padding(.horizontal, 10).frame(height: 26).background(ink.opacity(on ? 0.15 : 0), in: .rect(cornerRadius: 8, style: .continuous)).contentShape(.rect) }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func openAirport(_ code: String) {
        if let a = Airports.find(code) { close(); model.show(a) }
    }
    private func filter(_ query: String) {
        close(); model.searchPast(query)
    }

    // MARK: Passport

    @ViewBuilder private func passport(_ r: Record) -> some View {
        let s = r.stats, n = max(1, s.flights), mins = r.seconds / 60
        StatPart(title: "Flights", big: "\(s.flights)", unit: s.flights == 1 ? "flight" : "flights") {
            Bars(rows: [
                .init(name: "Domestic", share: Double(r.domestic) / Double(n), value: "\(r.domestic)", color: Color(hex: 0x6B3BFF), action: { filter("domestic") }),
                .init(name: "International", share: Double(s.flights - r.domestic) / Double(n), value: "\(s.flights - r.domestic)", color: Color(hex: 0x6B3BFF), action: { filter("international") }),
                .init(name: "Long Haul", share: Double(r.longHaul) / Double(n), value: "\(r.longHaul)", color: Color(hex: 0x6B3BFF)),
            ])
        }
        monthStrip(s.byMonth)
        if let y = model.year { compare(r, y) }
        let why = TripReason.allCases.map { k in (k, r.flown.filter { $0.reason == k }.count) }, told = why.reduce(0) { $0 + $1.1 }
        if told > 0 { StatPart(title: "Why I Flew", big: nil, unit: "") { tiles(zip(why, [Color(hex: 0xF0933C), Color(hex: 0x2552C8), Color(hex: 0x4BA862)]).map { ($0.0.rawValue.capitalized, $0.1, $1) }, Double(told)) } }
        let miles = model.useMiles
        StatPart(title: "Flight Distance", big: Show.number(Show.distanceValue(s.km, miles: miles)), unit: Show.distanceUnit(miles: miles)) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 22) { small(miles ? "Kilometers" : "Miles", Show.distance(s.km, miles: !miles)); small("Average", Show.distance(s.km / Double(n), miles: miles)) }
                ForEach([("globe.americas.fill", "Around Earth", 40_075.0, Color(hex: 0x2F9BFF)), ("moon.fill", "To the Moon", 384_400, Color(hex: 0xB9BCC8)), ("sun.max.fill", "Around the Sun", 940_000_000, Color(hex: 0xFFB020))], id: \.1) { i, name, km, c in
                    let x = s.km / km
                    HStack(spacing: 10) {
                        Image(systemName: i).font(.system(size: 20)).foregroundStyle(c).frame(width: 26)
                        VStack(alignment: .leading, spacing: 5) {
                            (Text(x >= 10 ? Show.number(x) + "x " : String(format: x >= 0.01 ? "%.2fx " : x > 0 ? "%.5fx " : "0x ", x)).fontWeight(.bold) + Text(name).foregroundColor(Ink.soft)).font(.system(size: 12.5))
                            GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Ink.raised); Capsule().fill(c).frame(width: max(6, g.size.width * min(1, x < 1 ? x : x - x.rounded(.down)))) } }.frame(height: 6)
                        }
                    }.accessibilityElement(children: .combine)
                }
            }
        }
        StatPart(title: "Flight Time", big: "\(Int(mins) / 60)", unit: "h \(Int(mins) % 60)m") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), alignment: .leading, spacing: 16) {
                ForEach([("Days", mins / 1440), ("Weeks", mins / 10_080), ("Months", mins / 43_830), ("Years", mins / 525_960)], id: \.0) { small($0.0, String(format: $0.1 >= 10 ? "%.0f" : $0.1 >= 0.1 ? "%.1f" : "%.2f", $0.1)) }
            }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading) { small("Avg. Flight Time", Show.span(r.seconds / Double(n))); small("In Air", Show.hours(r.seconds - r.taxiing)); small("Taxiing", Show.hours(r.taxiing)) }.padding(.top, 16)
        }
        let ports = Record.tally(r.flown.flatMap { [$0.origin.code, $0.destination.code] }), top = Double(ports.first?.1 ?? 1)
        StatPart(title: "Top Visited Airports", big: "\(s.airports)", unit: "airports") {
            Bars(rows: ports.prefix(6).map { p in let a = Airports.find(p.0); return .init(name: a?.city ?? p.0, tag: p.0, flag: a?.country, share: Double(p.1) / top, value: "\(p.1)", color: Color(hex: 0x3E86F0), action: { openAirport(p.0) }) })
        }
        let lines = Record.tally(r.flown.map(\.airlineCode)), best = Double(lines.first?.1 ?? 1)
        StatPart(title: "Airlines", big: "\(s.airlines)", unit: "airlines") {
            Bars(rows: lines.prefix(7).map { l in let name = r.flown.first { $0.airlineCode == l.0 }?.airline ?? l.0; return .init(name: name, airline: l.0, share: Double(l.1) / best, value: "\(l.1)", color: Color(hex: 0x6B3BFF), action: { filter(name) }) })
        }
        RoutesPart(record: r, useMiles: model.useMiles) { filter($0) }
        let regions = Region.count(r.flown), visited = Set(r.flown.flatMap { [$0.origin.country, $0.destination.country] }), allCountries = visited.sorted()
        StatPart(title: "Countries and Territories", big: "\(visited.count)", unit: "visited") {
            HStack(spacing: -4) {
                ForEach(allCountries.prefix(14), id: \.self) { c in RoundFlag(country: c, size: 24).overlay { Circle().stroke(Ink.panel, lineWidth: 1.5) }.accessibilityLabel(c) }
                if allCountries.count > 14 {
                    Text("+\(allCountries.count - 14)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Ink.text)
                        .frame(width: 24, height: 24).background(Ink.raised, in: .circle).overlay { Circle().stroke(Ink.panel, lineWidth: 1.5) }
                        .accessibilityLabel("\(allCountries.count - 14) more countries")
                }
            }.padding(.bottom, 14)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(regions, id: \.name) { g in
                    VStack(alignment: .leading, spacing: 5) { Text(g.name).font(.system(size: 11.5, weight: .semibold)); HStack { Text("\(g.seen)").font(.figure(17, .bold)); Spacer(); Text("\(g.total == 0 ? 0 : Int((Double(g.seen) / Double(g.total) * 100).rounded()))%").font(.system(size: 11)).foregroundStyle(Ink.soft) } }
                        .padding(10).opacity(g.seen == 0 ? 0.5 : 1).overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(g.seen == 0 ? Ink.line : Color(hex: 0x6B3BFF), lineWidth: 1) }.accessibilityElement(children: .combine)
                }
            }
        }
    }
    /// This year beside the one before, up to the same day while the year is still going.
    @ViewBuilder private func compare(_ r: Record, _ y: Int) -> some View {
        let now = Date.now, going = y == Calendar.current.component(.year, from: now), cut = Calendar.current.date(byAdding: .year, value: -1, to: now)!
        let old = Record(model.past(now).filter { $0.year == y - 1 && (!going || $0.scheduledDeparture <= cut) })
        if old.stats.flights > 0 {
            StatPart(title: "\(y) vs. \(y - 1)", big: nil, unit: "") {
                VStack(spacing: 10) {
                    versus("Flights", Double(r.stats.flights), Double(old.stats.flights)) { "\(Int($0))" }
                    versus("Distance", r.stats.km, old.stats.km) { Show.distance($0, miles: model.useMiles) }
                    versus("Time", r.seconds, old.seconds) { Show.hours($0) }
                    if going { Text("Up to the same day last year").font(.system(size: 11)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
    }
    private func versus(_ n: String, _ a: Double, _ b: Double, _ f: (Double) -> String) -> some View {
        let p = b > 0 ? Int(((a - b) / b * 100).rounded()) : 0
        return HStack { Text(n).foregroundStyle(Ink.soft).frame(width: 64, alignment: .leading); Text(f(a)).fontWeight(.semibold); Text("from \(f(b))").foregroundStyle(Ink.soft); Spacer(); Text(p == 0 ? "Same" : p > 0 ? "+\(p)%" : "−\(-p)%").fontWeight(.semibold).foregroundStyle(p >= 0 ? Color(hex: 0x6B3BFF) : Ink.soft) }.font(.system(size: 12.5)).monospacedDigit().accessibilityElement(children: .combine)
    }
    private func small(_ n: String, _ v: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(n).font(.system(size: 11)).foregroundStyle(Ink.soft); Text(v).font(.figure(15)) }.accessibilityElement(children: .combine) }
    private func monthStrip(_ counts: [Int]) -> some View {
        let peak = max(1, counts.max() ?? 1)
        let letters = Calendar.current.veryShortMonthSymbols
        let names = Calendar.current.monthSymbols
        return StatPart(title: "Flights by Month", big: nil, unit: "") {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<12, id: \.self) { i in
                    let count = i < counts.count ? counts[i] : 0
                    let barHeight = count == 0 ? 4.0 : max(8.0, 68.0 * Double(count) / Double(peak))
                    let column = VStack(spacing: 4) {
                        Text(count > 0 ? "\(count)" : " ").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.soft)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(count > 0 ? Color(hex: 0x6B3BFF) : Ink.raised)
                            .frame(height: barHeight)
                        Text(letters[i]).font(.system(size: 10, weight: .semibold)).foregroundStyle(count > 0 ? Ink.text : Ink.soft)
                    }.frame(maxWidth: .infinity).contentShape(.rect)
                    if count > 0 {
                        Button { filter(names[i]) } label: { column }
                            .buttonStyle(Press())
                            .accessibilityLabel("\(names[i]): \(count) \(count == 1 ? "flight" : "flights")")
                            .accessibilityHint("Shows past flights in \(names[i])")
                    } else {
                        column.accessibilityLabel("\(names[i]): 0 flights")
                    }
                }
            }.frame(height: 104, alignment: .bottom)
        }
    }

    // MARK: Delays

    @ViewBuilder private func delays(_ r: Record) -> some View {
        let f = r.all, n = Double(max(1, f.count)), g = Color(hex: 0x4BA862), lite = Color(hex: 0x75D56F), red = Color(hex: 0xF05B4A)
        let m = r.flown.map(\.arrivalDelayMinutes), early = m.filter { $0 < -4 }.count, ok = m.filter { $0 >= -4 && $0 < 15 }.count, a = m.filter { $0 >= 15 && $0 < 30 }.count, b = m.filter { $0 >= 30 && $0 < 45 }.count, c = m.filter { $0 >= 45 }.count
        StatPart(title: "Arrival Performance", big: "\(Int((Double(early + ok) / Double(max(1, m.count)) * 100).rounded()))%", unit: "on time") {
            Bars(rows: [("Early", early, g), ("On Time", ok, lite), ("15m Late", a, Color(hex: 0xF2C545)), ("30m Late", b, Color(hex: 0xF08A3C)), ("45m+ Late", c, red), ("Canceled", f.count - r.flown.count, Ink.idle)].map { .init(name: $0.0, share: Double($0.1) / n, value: "\(Int((Double($0.1) / n * 100).rounded()))%", color: $0.2) })
        }
        let lines = share(r.flown) { [$0.airlineCode] } late: { $0.arrivalDelayMinutes >= 15 }
        StatPart(title: "Airline Performance", big: percent(lines), unit: "late arrivals") {
            Bars(rows: lines.prefix(7).map { x in let name = r.flown.first { $0.airlineCode == x.key }?.airline ?? x.key; return .init(name: name, airline: x.key, share: x.late, value: "\(Int((x.late * 100).rounded()))%", color: x.late >= 0.5 ? red : x.late > 0 ? Color(hex: 0xF2C545) : g, action: { filter(name) }) })
        }
        let ports = share(r.flown) { [$0.origin.code] } late: { $0.departureDelayMinutes >= 15 }
        StatPart(title: "Airport Performance", big: percent(ports), unit: "late departures") {
            Bars(rows: ports.prefix(7).map { x in let p = Airports.find(x.key); return .init(name: p?.city ?? x.key, tag: x.key, flag: p?.country, share: x.late, value: "\(Int((x.late * 100).rounded()))%", color: x.late >= 0.5 ? red : x.late > 0 ? Color(hex: 0xF2C545) : g, action: { openAirport(x.key) }) })
        }
    }
    private typealias Share = (key: String, count: Int, late: Double)
    private func share(_ f: [Flight], _ keys: (Flight) -> [String], late: (Flight) -> Bool) -> [Share] {
        Dictionary(grouping: f) { keys($0)[0] }.map { (key: $0.key, count: $0.value.count, late: Double($0.value.filter(late).count) / Double($0.value.count)) }.sorted { ($1.late, $1.count, $0.key) < ($0.late, $0.count, $1.key) }
    }
    private func percent(_ s: [Share]) -> String {
        let n = s.reduce(0) { $0 + $1.count }
        guard n > 0 else { return "0%" }
        let weighted = s.reduce(0.0) { $0 + $1.late * Double($1.count) }
        return "\(Int((weighted / Double(n) * 100).rounded()))%"
    }

    // MARK: Aircraft

    @ViewBuilder private func aircraft(_ r: Record) -> some View {
        AircraftPart(record: r, useMiles: model.useMiles) { filter($0) }
        let n = Double(max(1, r.flown.count)), cabins: [(SeatCabin, Color)] = [(.economy, Color(hex: 0x8CC4FF)), (.premium, Color(hex: 0x4A95F8)), (.business, Color(hex: 0x2552C8)), (.first, Color(hex: 0x15245E))]
        StatPart(title: "Class and Seat", big: nil, unit: "") {
            tiles(cabins.map { c, k in (c == .premium ? "Premium" : c.label, r.flown.filter { $0.knownCabin == c }.count, k) }, n)
            let seats = r.flown.compactMap(\.seatSide)
            tiles([("Window", seats.filter { $0 == "Window" }.count, Color(hex: 0x3E86F0)), ("Middle", seats.filter { $0 == "Middle" }.count, Color(hex: 0xF0933C)), ("Aisle", seats.filter { $0 == "Aisle" }.count, Color(hex: 0x4BA862))], Double(max(1, seats.count))).padding(.top, 8)
        }
        let tails = Record.tally(r.flown.map(\.tail).filter { !$0.isEmpty })
        if !tails.isEmpty {
            StatPart(title: "Most Frequent Tails", big: "\(tails.count)", unit: tails.count == 1 ? "aircraft" : "different aircraft") {
                VStack(spacing: 0) { ForEach(tails.prefix(5), id: \.0) { t in let f = r.flown.first { $0.tail == t.0 }
                    Button { filter(t.0) } label: {
                        HStack(spacing: 10) {
                            AirlineMark(code: f?.airlineCode ?? "", size: 18, column: 26)
                            VStack(alignment: .leading, spacing: 1) { Text(t.0).font(.system(size: 12.5, weight: .semibold)); Text(f?.aircraft ?? "").font(.system(size: 11)).foregroundStyle(Ink.soft) }
                            Spacer()
                            Text("\(t.1)").font(.figure(13))
                            Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Ink.idle).frame(width: 8)
                        }.frame(height: 42).contentShape(.rect)
                    }.buttonStyle(Press()).overlay(alignment: .bottom) { Hairline() }.accessibilityElement(children: .combine).accessibilityHint("Filters past flights by \(t.0)") } }
            }
        }
    }
    private func tiles(_ t: [(String, Int, Color)], _ n: Double) -> some View {
        HStack(spacing: 8) { ForEach(t, id: \.0) { x in
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(x.2.gradient).frame(height: 46).opacity(x.1 == 0 ? 0.35 : 1).overlay { Text("\(x.1)").font(.sign(20)).foregroundStyle(.white) }
                Text(x.0).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8); Text("\(Int((Double(x.1) / n * 100).rounded()))%").font(.system(size: 11)).foregroundStyle(Ink.soft)
            }.accessibilityElement(children: .combine)
        } }
    }
}

extension Show { static func hours(_ s: Double) -> String { let m = Int(s / 60); return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m" } }
extension Flight {
    /// Where a seat letter sits in a row. Wide aircraft have two aisles.
    var seatSide: String? {
        guard let l = seat?.last?.uppercased(), l >= "A", l <= "L" else { return nil }
        let wide = ["777", "787", "747", "767", "A330", "A340", "A350", "A380"].contains { aircraft.contains($0) }
        if wide { return ["A", "K", "L"].contains(l) ? "Window" : ["B", "E", "J"].contains(l) ? "Middle" : "Aisle" }
        if aircraft.contains("E19") || aircraft.contains("E17") { return ["A", "D", "F"].contains(l) ? "Window" : "Aisle" }
        return ["A", "F"].contains(l) ? "Window" : ["B", "E"].contains(l) ? "Middle" : "Aisle"
    }
}

/// How many countries of each part of the world you've been to.
enum Region {
    private static let names = ["Africa", "Asia", "C. America", "Caribbean", "Europe", "Middle East", "N. America", "Oceania", "S. America"]
    private static let east: Set = ["AE", "BH", "CY", "EG", "IL", "IQ", "IR", "JO", "KW", "LB", "OM", "PS", "QA", "SA", "SY", "TR", "YE"]
    private static func of(_ c: String) -> String? {
        if east.contains(c) { return "Middle East" }
        if c == "MX" { return "N. America" }
        let r = Locale.Region(c)
        switch r.containingRegion?.identifier { case "021": return "N. America"; case "013": return "C. America"; case "029": return "Caribbean"; case "005": return "S. America"; default: break }
        switch r.continent?.identifier { case "002": return "Africa"; case "142": return "Asia"; case "150": return "Europe"; case "009": return "Oceania"; default: return nil }
    }
    private static let totals = Dictionary(Locale.Region.isoRegions.filter { $0.identifier.count == 2 }.compactMap { of($0.identifier) }.map { ($0, 1) }, uniquingKeysWith: +)
    static func count(_ f: [Flight]) -> [(name: String, seen: Int, total: Int)] {
        let seen = Dictionary(Set(f.flatMap { [$0.origin.country, $0.destination.country] }).compactMap { Flag.code($0).flatMap(of) }.map { ($0, 1) }, uniquingKeysWith: +)
        return names.map { ($0, seen[$0] ?? 0, totals[$0] ?? 0) }
    }
}

// MARK: Building blocks

/// One section of a report, with its own Share button.
struct StatPart<C: View>: View {
    let title: String, big: String?, unit: String
    @ViewBuilder let content: C
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        page(true).overlay(alignment: .bottom) { Hairline() }
    }
    private func page(_ share: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: 14, weight: .bold)).accessibilityAddTraits(.isHeader); Spacer()
                if share { ShareLink(item: Snapshot(dark: scheme == .dark) { page(false).foregroundStyle(Ink.text).background(Ink.panel) }, preview: SharePreview(title)) { HStack(spacing: 4) { Image(systemName: "square.and.arrow.up"); Text("Share") }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.soft).padding(.horizontal, 10).frame(height: 25).overlay(Capsule().strokeBorder(Ink.line)).contentShape(.capsule) }.buttonStyle(Press()).accessibilityLabel("Share \(title)") }
            }.frame(height: 26)
            if let big { (Text(big).font(.system(size: 38, weight: .bold)).foregroundColor(Ink.text) + Text(unit.hasPrefix("h ") ? unit : " " + unit).font(.system(size: 30, weight: .light)).foregroundColor(Ink.soft)).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText()).padding(.top, 2) }
            content.padding(.top, 14)
        }.padding(.horizontal, 20).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Bars: View {
    struct Row { let name: String; var tag: String? = nil; var flag: String? = nil; var airline: String? = nil; let share: Double, value: String, color: Color; var action: (() -> Void)? = nil }
    let rows: [Row]
    var body: some View {
        VStack(spacing: 9) {
            ForEach(Array(rows.enumerated()), id: \.element.name) { _, r in
                let line = HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        if let f = r.flag { RoundFlag(country: f, size: 14) }; if let a = r.airline { AirlineMark(code: a, size: 12, column: 17) }
                        if let t = r.tag { Text(t).fontWeight(.semibold) }; Text(r.name).foregroundStyle(r.tag == nil ? Ink.text : Ink.soft).lineLimit(1)
                    }.frame(width: 128, alignment: .leading)
                    GeometryReader { g in ZStack(alignment: .leading) { RoundedRectangle(cornerRadius: 3).fill(Ink.raised); if r.share > 0 { RoundedRectangle(cornerRadius: 3).fill(r.color).frame(width: max(6, g.size.width * min(1, r.share))) } } }.frame(height: 13)
                    Text(r.value).monospacedDigit().fixedSize().frame(width: 38, alignment: .trailing)
                    if r.action != nil {
                        Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Ink.idle).frame(width: 8)
                    }
                }.font(.system(size: 12, weight: .medium)).contentShape(.rect).accessibilityElement(children: .combine)
                if let action = r.action {
                    Button(action: action) { line }.buttonStyle(Press())
                } else {
                    line
                }
            }
        }
    }
}

struct Segments<T: Hashable>: View {
    let all: [(T, String)]; @Binding var pick: T
    var body: some View {
        HStack(spacing: 0) { ForEach(all, id: \.0) { k, t in
            Button { withAnimation(.swap) { pick = k } } label: { Text(t).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(pick == k ? Ink.text : Ink.soft).frame(maxWidth: .infinity).frame(height: 26).background(pick == k ? Ink.idle.opacity(0.45) : .clear, in: .rect(cornerRadius: 7, style: .continuous)).contentShape(.rect) }.buttonStyle(Press()).accessibilityAddTraits(pick == k ? .isSelected : [])
        } }.padding(2).background(Ink.raised, in: .rect(cornerRadius: 9, style: .continuous)).padding(.bottom, 14)
    }
}
private struct RoutesPart: View {
    let record: Record
    var useMiles: Bool = Show.useMiles
    var onSelect: (String) -> Void = { _ in }
    @State private var far = false
    var body: some View {
        let g = Dictionary(grouping: record.flown) { [$0.origin.code, $0.destination.code].sorted().joined(separator: " – ") }
        let rows = g.map { (name: $0.key, n: Double($0.value.count), km: $0.value.reduce(0) { $0 + $1.distanceKm }) }.sorted { far ? ($1.km, $0.name) < ($0.km, $1.name) : ($1.n, $1.km) < ($0.n, $0.km) }
        let top = rows.first.map { far ? $0.km : $0.n } ?? 1
        StatPart(title: "Top Routes", big: "\(g.count)", unit: "total routes") {
            Segments(all: [(false, "Flights"), (true, "Distance")], pick: $far)
            Bars(rows: rows.prefix(6).map { row in .init(name: row.name, share: (far ? row.km : row.n) / top, value: far ? Show.distanceCompact(row.km, miles: useMiles) : "\(Int(row.n))", color: Color(hex: 0x6B3BFF), action: { onSelect(row.name) }) })
        }
    }
}
private struct AircraftPart: View {
    let record: Record
    var useMiles: Bool = Show.useMiles
    var onSelect: (String) -> Void = { _ in }
    @State private var by = 0
    var body: some View {
        let g = Dictionary(grouping: record.flown.filter { !$0.aircraft.isEmpty }, by: \.aircraft)
        let rows = g.map { k, v -> (String, Double) in (k, by == 0 ? Double(v.count) : by == 1 ? Record(v).seconds / 3600 : v.reduce(0) { $0 + $1.distanceKm }) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }, top = rows.first?.1 ?? 1
        StatPart(title: "Aircraft Types", big: "\(g.count)", unit: "total aircraft") {
            Segments(all: [(0, "Flights"), (1, "Time"), (2, "Distance")], pick: $by)
            Bars(rows: rows.prefix(8).map { row in .init(name: row.0, share: row.1 / top, value: by == 0 ? "\(Int(row.1))" : by == 1 ? "\(Int(row.1.rounded()))h" : Show.distanceCompact(row.1, miles: useMiles), color: Color(hex: 0x4A95F8), action: { onSelect(row.0) }) })
        }
    }
}

// MARK: Posters

struct PassportHero: View {
    let record: Record, title: String
    var useMiles: Bool = Show.useMiles
    var body: some View {
        PassportPage(flights: record.all, useMiles: useMiles).padding(.horizontal, 18).padding(.vertical, 18).clipShape(.rect(cornerRadius: 18, style: .continuous))
            .background(LinearGradient(colors: [Color(hex: 0x2A0A7A), Color(hex: 0x1F0368)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 18, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)) }
            .shadow(color: .black.opacity(0.35), radius: 16, y: 8).frame(width: 340).padding(.top, 10).padding(.bottom, 34).frame(maxWidth: .infinity).background(Ink.violet)
    }
}

/// A delay poster lettered like the boards in a terminal.
struct DelayHero: View {
    let record: Record, title: String
    var body: some View {
        let n = record.flown.count, late = record.late.count, yellow = Color(hex: 0xF7C325)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "airplane.arrival").font(.system(size: 17, weight: .bold)).foregroundStyle(.black).frame(width: 34, height: 34).background(yellow, in: .rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 0) { Text("Contrail").font(.system(size: 12, weight: .bold)); Text("\(title) Delay Report").font(.system(size: 16, weight: .bold)).foregroundStyle(yellow) }
            }
            Rectangle().fill(yellow).frame(height: 2).padding(.top, 10)
            Text("\(n == 0 ? 0 : Int((Double(late) / Double(n) * 100).rounded()))%").font(.sign(76)).padding(.top, 18).contentTransition(.numericText())
            Text("My flights delayed").font(.system(size: 18, weight: .bold)); Text("\(late) of my \(n) flights arrived 15 minutes late or more").font(.system(size: 12.5)).opacity(0.75).padding(.top, 2)
            flaps(Int(record.lost.rounded())).padding(.top, 26)
            Text("Lost to Delays").font(.system(size: 14, weight: .bold)).padding(.top, 8)
            if let w = record.worst {
                Text("Worst Delay").font(.system(size: 14, weight: .bold)).padding(.top, 24)
                DotBoard(text: "\(w.designator)  \(w.origin.code)-\(w.destination.code)  \(Show.span(w.arrivalDelayMinutes * 60)) LATE".uppercased()).padding(.top, 6)
            }
        }.foregroundStyle(.white).padding(.horizontal, 26).padding(.top, 14).padding(.bottom, 34).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(stops: [.init(color: Color(hex: 0x2A0E08), location: 0), .init(color: Color(hex: 0x2A0E08), location: 0.3), .init(color: Color(hex: 0xC92A14), location: 0.62), .init(color: Color(hex: 0x5A130A), location: 0.8), .init(color: Color(hex: 0x1C0704), location: 1)], startPoint: .top, endPoint: .bottom))
    }
    private func flaps(_ v: Int) -> some View {
        let s = String(v), pad = Array(String(repeating: " ", count: max(0, 5 - s.count)) + s)
        return HStack(spacing: 4) {
            ForEach(Array(pad.enumerated()), id: \.offset) { _, c in flap(String(c), 52) }
            flap("MIN", 74).padding(.leading, 6)
        }.accessibilityElement().accessibilityLabel("\(v) minutes")
    }
    /// One split-flap tile: a seam across the middle and a hinge at each side.
    private func flap(_ t: String, _ w: CGFloat) -> some View {
        Text(t).font(.system(size: t.count > 1 ? 27 : 46, weight: .semibold)).fontWidth(.condensed).foregroundStyle(Color(hex: 0xF4F1E8)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: w).frame(height: 66)
            .background(LinearGradient(stops: [.init(color: Color(hex: 0x2B2B2D), location: 0), .init(color: Color(hex: 0x1D1D1F), location: 0.49), .init(color: Color(hex: 0x141415), location: 0.5), .init(color: Color(hex: 0x1A1A1C), location: 1)], startPoint: .top, endPoint: .bottom))
            .overlay { Rectangle().fill(.black).frame(height: 1.5) }.overlay { HStack { hinge; Spacer(); hinge } }.clipShape(.rect(cornerRadius: 5)).shadow(color: .black.opacity(0.5), radius: 3, y: 2)
    }
    private var hinge: some View { RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x48484C)).frame(width: 3, height: 11) }
}

/// Text on a lamp board. Long lines crawl past.
struct DotBoard: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var still
    private static let high = 13
    var body: some View {
        let map = Self.dots(text)
        TimelineView(.animation(minimumInterval: 1.0 / 14, paused: still)) { t in
            Canvas { ctx, s in
                let d = s.height / CGFloat(Self.high), cols = Int(s.width / d), span = map.count + 10, go = map.count > cols - 2, shift = go && !still ? Int(t.date.timeIntervalSinceReferenceDate * 12) % span : 0
                var lit = Path(), dark = Path()
                for x in 0..<cols { let i = go ? (x + shift) % span : x - (cols - map.count) / 2
                    for y in 0..<Self.high { let r = CGRect(x: CGFloat(x) * d + d * 0.12, y: CGFloat(y) * d + d * 0.12, width: d * 0.76, height: d * 0.76)
                        if map.indices.contains(i), map[i][y] { lit.addEllipse(in: r) } else { dark.addEllipse(in: r) } } }
                ctx.fill(dark, with: .color(.white.opacity(0.06))); ctx.fill(lit, with: .color(Color(hex: 0xFFB52E)))
            }
        }.frame(height: 40).padding(.vertical, 5).padding(.horizontal, 6).background(.black, in: .rect(cornerRadius: 4)).accessibilityElement().accessibilityLabel(text)
    }
    /// Columns of lamps for a line of text, read off a tiny unsmoothed drawing of it.
    private static func dots(_ t: String) -> [[Bool]] {
        let a = NSAttributedString(string: t, attributes: [kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Monaco" as CFString, 12, nil), kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 1, alpha: 1)])
        let line = CTLineCreateWithAttributedString(a), w = Int(CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up)) + 1
        guard let c = CGContext(data: nil, width: w, height: high, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        c.setShouldAntialias(false); c.textPosition = CGPoint(x: 0, y: 2); CTLineDraw(line, c)
        guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        return (0..<w).map { x in (0..<high).map { y in p[y * w + x] > 110 } }
    }
}

/// The aircraft you fly most, as a drawing on blue graph paper.
struct AircraftHero: View {
    let record: Record
    var body: some View {
        if let t = record.topAircraft {
            VStack(spacing: 0) {
                Text("Most flown aircraft").font(.system(size: 14, weight: .semibold))
                Text(Record.short(t.name)).font(.system(size: 62, weight: .light)).fontWidth(.condensed).lineLimit(1).minimumScaleFactor(0.5)
                Text("\(t.count) \(t.count == 1 ? "flight" : "flights") • \(Show.number(t.hours)) hours").font(.system(size: 13, weight: .medium)).opacity(0.75)
                Color.clear.frame(height: 250).overlay(alignment: .leading) { if let p = t.plane { PlaneSide(plane: p).frame(width: 820).offset(x: 26, y: 4).shadow(color: Color(hex: 0x0C2A5C).opacity(0.35), radius: 14, y: 16) } }.clipped()
                let notes = [t.plane?.standIn.map { "Shown as \($0)" }, t.tail.map { "Last flown as \($0)" }].compactMap { $0 }
                if !notes.isEmpty { Text(notes.joined(separator: " • ")).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85)) }
            }.foregroundStyle(Color(hex: 0x10204F)).padding(.top, 14).padding(.bottom, 26).frame(maxWidth: .infinity)
                .background { ZStack {
                    LinearGradient(stops: [.init(color: Color(hex: 0xD9D6F5), location: 0), .init(color: Color(hex: 0xA5C6F0), location: 0.42), .init(color: Color(hex: 0x3F79C6), location: 0.7), .init(color: Color(hex: 0x2E6BBB), location: 1)], startPoint: .top, endPoint: .bottom)
                    Canvas { ctx, s in
                        for (gap, o) in [(13.0, 0.10), (65.0, 0.2)] { ctx.stroke(Path { p in for x in stride(from: 0, through: s.width, by: gap) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: s.height)) }; for y in stride(from: s.height, through: 0, by: -gap) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: s.width, y: y)) } }, with: .color(.white.opacity(o)), lineWidth: 1) }
                    }.mask(LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .black, location: 0.6)], startPoint: .top, endPoint: .bottom))
                } }
        }
    }
}
