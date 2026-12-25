import FlightCore
import SwiftUI

/// The next day at an airport: how busy each hour usually is, colored by the weather its forecasters expect.
struct AirportAhead: View {
    let airport: Airport, now: Date
    @State private var sky: [SkyHour] = []
    @State private var over: Int?
    @MainActor private static var kept: [String: (Date, [SkyHour])] = [:]
    var body: some View {
        if let d = Schedules.shared.day(airport.code) {
            var c = Calendar(identifier: .gregorian); let _ = c.timeZone = airport.timeZone
            let first = c.component(.hour, from: now), busy = (0..<24).map { let h = (first + $0) % 24; return d.leaving[h] + d.landing[h] }, top = max(1, busy.max() ?? 1)
            let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Next 24 Hours").font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text(caption(d, start: start, busy: busy)).font(.system(size: 11.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                }
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<24, id: \.self) { i in
                        let s = strength(start.addingTimeInterval(Double(i) * 3600))
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(s >= 0.6 ? Ink.bad : s >= 0.3 ? Ink.warn : Ink.accent).opacity(over == nil || over == i ? (i == 0 || over == i ? 1 : 0.72) : 0.35)
                            .frame(height: 4 + 54 * busy[i] / top).frame(maxWidth: .infinity, maxHeight: 58, alignment: .bottom).contentShape(.rect)
                            .onHover { on in withAnimation(.easeOut(duration: 0.12)) { over = on ? i : over == i ? nil : over } }
                    }
                }
                #if os(iOS)
                .overlay { GeometryReader { g in Color.clear.contentShape(.rect).gesture(DragGesture(minimumDistance: 0).onChanged { over = min(23, max(0, Int($0.location.x / g.size.width * 24))) }.onEnded { _ in withAnimation(.easeOut(duration: 0.2)) { over = nil } }) } }.tick(over)
                #endif
                HStack(spacing: 0) { ForEach([0, 6, 12, 18], id: \.self) { i in Text(i == 0 ? "Now" : hour(start.addingTimeInterval(Double(i) * 3600))).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, alignment: .leading) } }.padding(.top, -4)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Next 24 hours. \(caption(d, start: start, busy: busy))")
            .task(id: airport.code) {
                if let k = Self.kept[airport.code], k.0.timeIntervalSinceNow > -1800 { sky = k.1; return }
                guard case .real = Settings.free, let code = HubList.icao(airport), let (data, _) = try? await URLSession.shared.data(from: SkyOutlook.url(code)) else { return }
                let h = SkyOutlook.hours(data, from: .now); Self.kept[airport.code] = (.now, h); withAnimation(.swap) { sky = h }
            }
        } else { Color.clear.frame(height: 0).onAppear { Schedules.shared.load() } }
    }
    private func strength(_ t: Date) -> Double { sky.first { $0.at == t }?.strength ?? 0 }
    private func hour(_ t: Date) -> String { var s = Date.FormatStyle.dateTime.hour(); s.timeZone = airport.timeZone; return t.formatted(s) }
    private func caption(_ d: AirportDay, start: Date, busy: [Double]) -> String {
        if let i = over { let t = start.addingTimeInterval(Double(i) * 3600), s = sky.first { $0.at == t }; return "\(hour(t)): \(Int(busy[i].rounded())) flights" + (s?.text.map { s!.strength >= 0.3 ? ", \($0.lowercased())\(s!.certain ? "" : " possible")" : "" } ?? "") }
        return SkyOutlook.summary(sky, time: hour) ?? "Flights per hour"
    }
}

/// What the airport is like on a normal day: who flies there, where to, and on what.
struct AirportFacts: View {
    @Environment(AppModel.self) private var model
    let airport: Airport, now: Date
    @State private var leaving = true
    @State private var allRoutes = false
    var body: some View {
        if let d = Schedules.shared.day(airport.code) {
            if !d.board.isEmpty || !d.boardIn.isEmpty { board(d) }
            VStack(alignment: .leading, spacing: 12) {
                head("Average Day")
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 12) {
                    GridRow { figure("Flights", "\(Int((d.departures + d.arrivals).rounded()))"); figure("Destinations", "\(d.routes.count)"); figure("Countries", "\(d.countries)") }
                    GridRow { figure("Gate to Takeoff", d.taxiOut.map { "\($0)m" } ?? "–"); figure("Landing to Gate", d.taxiIn.map { "\($0)m" } ?? "–"); figure("Farthest", d.farthest?.code ?? "–") }
                }
            }
            let named = d.airlines.filter { !["OO", "YX"].contains($0.code) }
            if !named.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    head("Airlines")
                    ForEach(named.prefix(5)) { a in
                        let part = a.perDay / max(1, d.known)
                        HStack(spacing: 8) {
                            AirlineMark(code: a.code, size: 15, column: 20)
                            Text(Airlines.find(a.code)?.name ?? a.code).font(.system(size: 12, weight: .medium)).lineLimit(1).frame(width: 112, alignment: .leading)
                            GeometryReader { g in Capsule().fill(Ink.line).overlay(alignment: .leading) { Capsule().fill(Ink.accent).frame(width: max(4, g.size.width * a.perDay / max(1, named[0].perDay))) } }.frame(height: 4)
                            Text(part < 0.01 ? "<1%" : "\(Int((part * 100).rounded()))%").font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.soft).frame(width: 34, alignment: .trailing)
                        }.accessibilityElement(children: .combine)
                    }
                }
            }
            if !d.routes.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    head("Top Destinations").padding(.bottom, 4)
                    ForEach(d.routes.prefix(allRoutes ? 30 : 6)) { r in
                        if let a = Airports.find(r.code) {
                            Button { model.show(a) } label: {
                                HStack(spacing: 9) {
                                    RoundFlag(country: a.country, size: 16)
                                    VStack(alignment: .leading, spacing: 1) { Text(a.city).font(.system(size: 12.5, weight: .semibold)); Text("\(a.code) • \(Show.span(Double(r.minutes) * 60))").font(.system(size: 10.5)).foregroundStyle(Ink.soft) }.lineLimit(1)
                                    Spacer(minLength: 4)
                                    HStack(spacing: -4) { ForEach(r.airlines.filter { !["OO", "YX"].contains($0) }.prefix(3), id: \.self) { AirlineMark(code: $0, size: 13, column: 17) } }
                                    Text(r.perDay >= 1 ? "\(Int(r.perDay.rounded()))/day" : "Some days").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Ink.soft).frame(width: 62, alignment: .trailing)
                                }.frame(height: 38).contentShape(.rect)
                            }.buttonStyle(Press()).accessibilityHint("Opens this airport")
                        }
                    }
                    if d.routes.count > 6 { Button { withAnimation(.swap) { allRoutes.toggle() } } label: { Text(allRoutes ? "Show Fewer" : "Show More").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.accent).frame(height: 26).contentShape(.rect) }.buttonStyle(Press()) }
                }
            }
            planes(d)
            Text("Averages from \(Schedules.shared.table.days) days of adsb.lol data").font(.system(size: 10.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The flights usually leaving or landing about now.
    private func board(_ d: AirportDay) -> some View {
        var c = Calendar(identifier: .gregorian); c.timeZone = airport.timeZone
        let m = c.component(.hour, from: now) * 60 + c.component(.minute, from: now), l = (leaving ? d.board : d.boardIn).filter { $0.number != nil && $0.days * 2 > Schedules.shared.table.days }
        let next = l.map { (leg: $0, wait: ((leaving ? $0.departs : $0.arrives) - m + 1440) % 1440) }.sorted { $0.wait < $1.wait }.prefix(6)
        return VStack(alignment: .leading, spacing: 8) {
            head("Typical Schedule")
            HStack(spacing: 4) { Chip(text: "Departures", on: leaving, icon: nil) { withAnimation(.swap) { leaving = true } }; Chip(text: "Arrivals", on: !leaving, icon: nil) { withAnimation(.swap) { leaving = false } } }
            VStack(spacing: 0) {
                ForEach(next, id: \.leg.id) { x in
                    let t = leaving ? x.leg.departs : x.leg.arrives, place = Airports.find(leaving ? x.leg.to : x.leg.from)
                    HStack(spacing: 8) {
                        Text(Show.time(Date(timeIntervalSinceReferenceDate: Double(t) * 60), .gmt)).monospacedDigit().fontWeight(.semibold).frame(width: 62, alignment: .leading)
                        AirlineMark(code: x.leg.airline, size: 13, column: 17)
                        VStack(alignment: .leading, spacing: 1) { Text(place?.city ?? "").fontWeight(.semibold); Text("\(["OO": "SkyWest", "YX": "Republic"][x.leg.airline] ?? x.leg.airline) \(x.leg.number ?? "") • \(x.leg.aircraft)").font(.system(size: 10.5)).foregroundStyle(Ink.soft) }
                        Spacer(minLength: 0)
                    }.font(.system(size: 12)).lineLimit(1).frame(height: 40).accessibilityElement(children: .combine)
                    if x.leg.id != next.last?.leg.id { Hairline() }
                }
            }
        }
    }
    /// The three types seen most, in the paint of whoever flies them here.
    @ViewBuilder private func planes(_ d: AirportDay) -> some View {
        let top = Array(d.types.prefix(3)), all = max(1, d.known)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                head("Common Aircraft")
                ForEach(top) { t in
                    let name = AircraftTypes.name(t.code), who = mostSeen(t.code, d)
                    HStack(spacing: 12) {
                        if let p = Plane.pick(aircraft: name, airline: who) { PlaneSide(plane: p).frame(width: 118) }
                        VStack(alignment: .leading, spacing: 1) { Text(name.replacingOccurrences(of: "Bombardier ", with: "")).font(.system(size: 12, weight: .semibold)); Text("\(Int((t.perDay / all * 100).rounded()))% of flights").font(.system(size: 10.5)).foregroundStyle(Ink.soft) }.lineLimit(1)
                        Spacer(minLength: 0)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
    /// The airline that flies a type here the most.
    private func mostSeen(_ type: String, _ d: AirportDay) -> String {
        var seen: [String: Int] = [:]
        for l in d.board where l.type == type && l.airline != "OO" && l.airline != "YX" { seen[l.airline, default: 0] += l.days }
        return seen.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.first?.key ?? ""
    }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader) }
    private func figure(_ t: String, _ v: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.8); Text(v).font(.system(size: 16, weight: .semibold)).monospacedDigit() }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine) }
}
