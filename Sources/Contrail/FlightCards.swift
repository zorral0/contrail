import FlightCore
import SwiftUI

/// How likely a flight is to leave late, and what that rests on.
struct OutlookCard: View {
    let forecast: DelayModel.Forecast
    var body: some View {
        let x = forecast, late = Int((x.chanceOver15 * 20).rounded()) * 5, c = late < 25 ? Ink.good : late < 55 ? Ink.warn : Ink.bad
        let parts: [(String, Double, Color)] = [("On time", x.buckets[0] + x.buckets[1], Ink.good), ("15m+", x.buckets[2], Ink.warn.opacity(0.75)), ("30m+", x.buckets[3], Ink.warn), ("1h+", x.buckets[4] + x.buckets[5], Ink.bad)]
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) { Text("Delay Outlook").font(.system(size: 15.5, weight: .bold)); Spacer(); Text(late < 25 ? "Low Risk" : late < 55 ? "Medium Risk" : "High Risk").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c) }
                Text("\(late < 5 ? "Under 5" : late > 95 ? "Over 95" : "\(late)")% chance of a 15min+ delay").font(.system(size: 11.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            }
            GeometryReader { g in
                let shown = parts.filter { $0.1 >= 0.01 }, room = g.size.width - CGFloat(shown.count - 1) * 2, all = shown.reduce(0) { $0 + $1.1 }
                HStack(spacing: 2) { ForEach(shown, id: \.0) { p in RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(p.2).frame(width: max(2, room * p.1 / all)) } }
            }.frame(height: 9).animation(.smooth, value: x.chanceOver15).accessibilityHidden(true)
            HStack(spacing: 0) { ForEach(parts, id: \.0) { p in
                VStack(alignment: .leading, spacing: 1) { HStack(spacing: 4) { Circle().fill(p.2).frame(width: 5, height: 5); Text(p.0) }.font(.system(size: 10.5)).foregroundStyle(Ink.soft); Text(p.1 < 0.01 ? "–" : "\(Int((p.1 * 100).rounded()))%").font(.system(size: 13, weight: .semibold)).monospacedDigit().contentTransition(.numericText()) }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            } }
            let why = x.causes.filter { $0.minutes >= 3 }.sorted { $0.minutes > $1.minutes }
            if late >= 10, !why.isEmpty {
                Hairline()
                VStack(spacing: 8) { ForEach(why, id: \.kind) { w in
                    HStack(spacing: 9) { Image(systemName: w.kind.icon).font(.system(size: 12.5)).foregroundStyle(Ink.soft).frame(width: 18); Text(w.kind.words).font(.system(size: 12, weight: .medium)); Spacer(); Text("+\(Int(w.minutes.rounded()))min").font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Ink.soft) }.accessibilityElement(children: .combine)
                } }
            }
            Text("Contrail’s estimate, not from the airline").font(.system(size: 10.5)).foregroundStyle(Ink.soft)
        }.padding(12).card()
    }
}
extension DelayModel.Cause.Kind {
    var words: String { switch self { case .lateAircraft: "Late inbound plane"; case .airTraffic: "Air traffic"; case .weather: "Weather"; case .airline: "Airline" } }
    var icon: String { switch self { case .lateAircraft: "airplane.arrival"; case .airTraffic: "hand.raised.fill"; case .weather: "cloud.bolt.fill"; case .airline: "person.2.fill" } }
}

/// Height and speed over the whole flight, from radar. Point at any moment to read it.
struct ProfileCard: View {
    let flight: Flight, track: Track, now: Date, miles: Bool
    @State private var at: Double?
    var body: some View {
        let p = track.points, start = p[0].at, end = max(p[p.count - 1].at, flight.phase(at: now) == .airborne ? flight.landing : .distantPast), span = max(60, end.timeIntervalSince(start))
        let top = max(10_000, p.map(\.feet).max()!), fast = max(300, p.map(\.kmh).max()!), flown = zip(p, p.dropFirst()).reduce(0) { $0 + Geo.distanceKm($1.0.place, $1.1.place) }
        let pick = at.flatMap { x in p.min { abs($0.at.timeIntervalSince(start) / span - x) < abs($1.at.timeIntervalSince(start) / span - x) } }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) { Text("Flight Path").font(.system(size: 15.5, weight: .bold)); Text(pick.map { "\(Show.time($0.at, flight.origin.timeZone)) in \(flight.origin.city)" } ?? "Altitude and Speed").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft).monospacedDigit() }
                Spacer()
                if let k = pick { VStack(alignment: .trailing, spacing: 2) { Text("\(Show.number((k.feet / 100).rounded() * 100)) ft").foregroundStyle(Ink.accent); Text(Show.speed(k.kmh, miles: miles)).foregroundStyle(Ink.warn) }.font(.system(size: 11.5, weight: .semibold)).monospacedDigit() }
            }
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                let x: (Date) -> CGFloat = { w * $0.timeIntervalSince(start) / span }, y: (Double, Double) -> CGFloat = { h - (h - 6) * $0 / $1 }
                ZStack(alignment: .topLeading) {
                    ForEach([0.0, 0.5, 1.0], id: \.self) { k in Rectangle().fill(Ink.line.opacity(k == 0 ? 1 : 0.6)).frame(height: 1).offset(y: h - (h - 6) * k) }
                    ForEach(Array(track.stretches.enumerated()), id: \.offset) { _, run in
                        Path { q in q.move(to: CGPoint(x: x(run[0].at), y: h)); for k in run { q.addLine(to: CGPoint(x: x(k.at), y: y(k.feet, top))) }; q.addLine(to: CGPoint(x: x(run.last!.at), y: h)) }.fill(LinearGradient(colors: [Ink.accent.opacity(0.32), Ink.accent.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                        Path { q in q.addLines(run.map { CGPoint(x: x($0.at), y: y($0.kmh, fast)) }) }.stroke(Ink.warn.opacity(0.85), style: .init(lineWidth: 1.2, lineJoin: .round))
                        Path { q in q.addLines(run.map { CGPoint(x: x($0.at), y: y($0.feet, top)) }) }.stroke(Ink.accent, style: .init(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    }
                    if let k = pick {
                        Rectangle().fill(Ink.soft.opacity(0.6)).frame(width: 1, height: h).offset(x: x(k.at))
                        Circle().fill(Ink.accent).stroke(Ink.panel, lineWidth: 1.5).frame(width: 7, height: 7).position(x: x(k.at), y: y(k.feet, top)); Circle().fill(Ink.warn).stroke(Ink.panel, lineWidth: 1.5).frame(width: 6, height: 6).position(x: x(k.at), y: y(k.kmh, fast))
                    }
                }.contentShape(.rect).onContinuousHover { s in if case .active(let q) = s { at = min(1, max(0, q.x / w)) } else { at = nil } }
                    .gesture(DragGesture(minimumDistance: 0).onChanged { at = min(1, max(0, $0.location.x / w)) }.onEnded { _ in at = nil })
            }.frame(height: 84).accessibilityElement().accessibilityLabel("Height and speed over time. Highest \(Show.number(top)) feet, fastest \(Show.speed(fast, miles: miles)).")
            HStack(spacing: 0) { figure("Highest", "\(Show.number((top / 100).rounded() * 100)) ft", Ink.accent); figure("Fastest", Show.speed(fast, miles: miles), Ink.warn); figure(track.landed != nil ? "Flown" : "So Far", Show.distance(flown, miles: miles), nil) }
            Link(destination: URL(string: "https://www.adsb.lol")!) { Text(flight.isSample == true ? "Example data" : "© adsb.lol contributors, ODbL").font(.system(size: 10)).foregroundStyle(Ink.soft) }.buttonStyle(Press())
        }.padding(12).card()
    }
    private func figure(_ t: String, _ v: String, _ c: Color?) -> some View { VStack(alignment: .leading, spacing: 2) { HStack(spacing: 4) { if let c { Capsule().fill(c).frame(width: 8, height: 2.5) }; Text(t) }.font(.system(size: 10.5)).foregroundStyle(Ink.soft); Text(v).font(.system(size: 12.5, weight: .semibold)).monospacedDigit() }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine) }
}

/// What a friend sees when you share a flight: the flight and nothing else. No booking code, seat, notes or paid-for data.
struct ShareCard: View {
    let flight: Flight
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) { AirlineMark(code: flight.airlineCode, size: 24); VStack(alignment: .leading, spacing: 1) { Text(flight.designator).font(.system(size: 15, weight: .bold)); Text(flight.airline).font(.system(size: 11.5, weight: .medium)).opacity(0.75) }; Spacer(); Text(Show.day(flight.scheduledDeparture, flight.origin.timeZone, year: true)).font(.system(size: 12.5, weight: .semibold)).opacity(0.9) }
            if let p = flight.plane { PlaneSide(plane: p).padding(.top, 20).padding(.horizontal, -4) }
            HStack(alignment: .top) { end(flight.origin, flight.scheduledDeparture, .leading); Spacer(); Image(systemName: "airplane").font(.system(size: 17, weight: .semibold)).opacity(0.7).padding(.top, 13); Spacer(); end(flight.destination, flight.scheduledArrival, .trailing) }.padding(.top, 20)
            HStack { Text("\(Show.long(flight.blockMinutes * 60)) • \(Show.distance(flight.distanceKm))"); Spacer(); Text("Contrail").fontWeight(.bold) }.font(.system(size: 11.5, weight: .medium)).opacity(0.7).padding(.top, 18)
        }.foregroundStyle(.white).padding(20).background(LinearGradient(colors: [Color(hex: 0x0A2A5E), Color(hex: 0x1C66A6), Color(hex: 0x4E96D2)], startPoint: .top, endPoint: .bottom))
    }
    private func end(_ a: Airport, _ d: Date, _ side: HorizontalAlignment) -> some View {
        let late = side == .trailing && flight.nights != 0 ? (flight.nights > 0 ? " +\(flight.nights)" : " −\(-flight.nights)") : ""
        return VStack(alignment: side, spacing: 1) { Text(a.code).font(.system(size: 38, weight: .bold)); Text(a.city).font(.system(size: 13, weight: .medium)).opacity(0.85); (Text(Show.time(d, a.timeZone)) + Text(late).font(.system(size: 11, weight: .semibold)).baselineOffset(6)).font(.system(size: 17, weight: .semibold)).monospacedDigit().padding(.top, 5) } }
}
