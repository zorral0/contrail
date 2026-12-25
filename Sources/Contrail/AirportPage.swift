import FlightCore
import SwiftUI

/// An airport up close: the map drops onto its runways, and the panel shows your own history there.
struct AirportPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let airport: Airport, now: Date
    @State private var weather: Forecast?
    var body: some View {
        let mine = model.past(now).filter { !$0.cancelled && ($0.origin == airport || $0.destination == airport) }
        let out = mine.filter { $0.origin == airport }, into = mine.filter { $0.destination == airport }
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(airport.name).font(.system(size: 17, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                    HStack(spacing: 5) { RoundFlag(country: airport.country, size: 12); Text("\(airport.city), \(airport.country)".uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.85) }
                }
                Spacer(minLength: 6)
                let star = model.ports.starred.contains(airport.code)
                Button { withAnimation(.swap) { model.ports.star(airport) } } label: { Image(systemName: star ? "star.fill" : "star").font(.system(size: 14, weight: .medium)).foregroundStyle(star ? Ink.sign : Ink.text).contentTransition(.symbolEffect(.replace)).frame(width: 35, height: 35).background(Ink.raised, in: .circle).contentShape(.circle) }.buttonStyle(Press()).accessibilityLabel(star ? "Stop watching \(airport.code)" : "Watch \(airport.code)").help(star ? "Remove from your airports" : "Keep in your airports")
                Button { if let u = URL(string: "https://maps.apple.com/?daddr=\(airport.latitude),\(airport.longitude)") { openURL(u) } } label: { RoundIcon(name: "arrow.triangle.turn.up.right.diamond") }.buttonStyle(Press()).accessibilityLabel("Directions in Maps").help("Directions in Maps")
                Button { model.show(nil) } label: { RoundIcon(name: "xmark") }.buttonStyle(Press()).accessibilityLabel("Close").keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 15).padding(.top, 14)
            // Its own line, so the buttons never squeeze it.
            HStack(spacing: 4) {
                badge(airport.code)
                badge("\(Show.time(now, airport.timeZone)) \((airport.timeZone.abbreviation(for: now) ?? "").replacingOccurrences(of: "GMT+0", with: "GMT"))")
                Spacer(minLength: 0)
            }.lineLimit(1).padding(.horizontal, 15).padding(.top, 5).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    AirportNow(airport: airport, now: now, forecast: weather)
                    AirportAhead(airport: airport, now: now)
                    if model.live.on { AirportBoard(airport: airport, now: now) }
                    if !mine.isEmpty { VStack(alignment: .leading, spacing: 10) {
                        head("My Stats")
                        HStack(spacing: 0) { figure("Departures", "\(out.count)", Ink.good); figure("Arrivals", "\(into.count)", Ink.accent); figure("Places", "\(Set(mine.flatMap { [$0.origin.code, $0.destination.code] }).count - 1)", Ink.sign) }
                    } }
                    if !out.isEmpty {
                        let late = out.filter { $0.departureDelayMinutes >= 15 }.count, good = out.count - late
                        VStack(alignment: .leading, spacing: 10) {
                            head("My Departures")
                            HStack(spacing: 0) { figure("On Time", "\(good * 100 / out.count)%", Ink.good); figure("Delayed 15m+", "\(100 - good * 100 / out.count)%", Ink.bad) }
                            GeometryReader { g in HStack(spacing: 2) { if good > 0 { Capsule().fill(Ink.good).frame(width: (g.size.width - 2) * CGFloat(good) / CGFloat(out.count)) }; if late > 0 { Capsule().fill(Ink.bad) } } }.frame(height: 4).accessibilityHidden(true)
                        }
                    }
                    AirportFacts(airport: airport, now: now)
                    if !mine.isEmpty { VStack(alignment: .leading, spacing: 4) { head("My Flights"); ForEach(mine.prefix(12)) { f in Button { model.open(f) } label: { ShortRow(flight: f, year: true).padding(.horizontal, -15) }.buttonStyle(Press()) } } }
                }.padding(.horizontal, 15).padding(.bottom, 24)
            }.scrollIndicators(.hidden)
        }.task { let w = await Forecast.fetch(airport, at: now); withAnimation(.swap) { weather = w } }
    }
    private func badge(_ t: String) -> some View { Text(t).font(.system(size: 8.5, weight: .semibold, design: .monospaced)).foregroundStyle(Ink.soft).padding(.horizontal, 4).frame(height: 14).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Ink.line)) }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader) }
    private func figure(_ t: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) { HStack(spacing: 3) { Rectangle().fill(c).frame(width: 1.5, height: 9); Text(t).font(.system(size: 10.5, weight: .medium)) }; Text(v).font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.soft) }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// The next flights in or out, fetched only when you ask because each look is paid for.
private struct AirportBoard: View {
    @Environment(AppModel.self) private var model
    let airport: Airport, now: Date
    @State private var departures: Bool?
    @State private var lists: [Bool: (at: Date, flights: [BoardFlight])] = [:]
    @State private var delay: LiveStatus.Delay?
    @State private var asked = false
    @State private var wrong: String?
    @State private var loading = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) { Text("Airport Board").font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader); Text(departures == nil ? "About 1¢ per check" : "FlightAware").font(.system(size: 11)).foregroundStyle(Ink.soft) }
            HStack(spacing: 4) { Chip(text: "Departures", on: departures == true, icon: nil) { load(true) }; Chip(text: "Arrivals", on: departures == false, icon: nil) { load(false) }; if loading { ProgressView().controlSize(.small).padding(.leading, 6) } }
            if asked, let d = delay {
                let c = d.minutes < 10 ? Ink.good : d.minutes < 60 ? Ink.warn : Ink.bad
                HStack(spacing: 7) { Circle().fill(c).frame(width: 7, height: 7); Text(d.minutes < 10 ? "Normal operations" : "Flights running \(Show.long(d.minutes * 60)) late" + (d.reason.map { " • \($0)" } ?? "")).font(.system(size: 12, weight: .medium)) }
            }
            if let wrong { Text(wrong).font(.system(size: 12)).foregroundStyle(Ink.bad) }
            if let k = departures, let l = lists[k] {
                if l.flights.isEmpty { Text("No flights").font(.system(size: 12)).foregroundStyle(Ink.soft) }
                VStack(spacing: 0) { ForEach(l.flights) { f in
                    let late = f.time.timeIntervalSince(f.planned) / 60
                    HStack(spacing: 8) {
                        Text(Show.time(f.time, airport.timeZone)).monospacedDigit().fontWeight(.semibold).foregroundStyle(f.cancelled || late >= 15 ? Ink.bad : late >= 5 ? Ink.warn : Ink.text).strikethrough(f.cancelled).frame(width: 66, alignment: .leading)
                        AirlineMark(code: f.airline, size: 13, column: 17); VStack(alignment: .leading, spacing: 1) { Text(f.place.city).fontWeight(.semibold); Text("\(f.airline) \(f.number)" + (f.cancelled ? " • Canceled" : late >= 5 ? " • \(Show.long(late * 60)) late" : "")).font(.system(size: 10.5)).foregroundStyle(Ink.soft) }
                        Spacer(minLength: 4); if let g = f.gate { GateSign(gate: g, icon: k ? "arrow.up.right" : "arrow.down.right").scaleEffect(0.8, anchor: .trailing) }
                    }.font(.system(size: 12)).lineLimit(1).frame(height: 40).accessibilityElement(children: .combine)
                    if f.id != l.flights.last?.id { Hairline() }
                } }
            }
        }
    }
    private func load(_ d: Bool) {
        withAnimation(.swap) { departures = d; wrong = nil }
        if let l = lists[d], now.timeIntervalSince(l.at) < 300 { return }
        guard !loading else { return }
        loading = true
        Task {
            do {
                let f = try await model.live.board(airport, departures: d); withAnimation(.swap) { lists[d] = (.now, f) }
                if !asked { let x = try? await model.live.delay(at: airport); withAnimation(.swap) { delay = x ?? nil; asked = true } }
            } catch { wrong = error.localizedDescription }
            loading = false
        }
    }
}
