import FlightCore
import SwiftUI

/// How airports are running: yours first, then the world's by how bad it is.
struct AirportsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let now: Date
    @State private var asking = false
    var body: some View {
        let ports = model.ports, mine = forYou, here = ports.all.values.filter { s in ports.region.map { HubList.region(s.airport) == $0 } ?? true }
        let sorted = here.filter { $0.level > .clear }.sorted { ($1.level, weight($1), $0.id) < ($0.level, weight($0), $1.id) }
        VStack(spacing: 0) {
            ScreenTitle(title: "Airports") {
                Button { Task { await model.checkAirports() } } label: { if ports.loading { ProgressView().controlSize(.small).frame(width: 35, height: 35).background(Ink.raised, in: .circle) } else { RoundIcon(name: "arrow.clockwise") } }.accessibilityLabel("Check again").disabled(ports.loading)
                Button { withAnimation(still ? nil : .swap) { model.watching = false } } label: { RoundIcon(name: "xmark") }.accessibilityLabel("Close").keyboardShortcut(model.airport == nil && model.selected == nil ? .cancelAction : nil)
            }.padding(.horizontal, 15).padding(.top, 14)
            Text(line).font(.system(size: 11.5)).foregroundStyle(Ink.soft).contentTransition(.opacity).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 15).padding(.bottom, 8)
            ScrollView(.horizontal) {
                HStack(spacing: 4) { Chip(text: "All", on: ports.region == nil) { pick(nil) }; ForEach(WorldRegion.allCases, id: \.self) { r in Chip(text: r.rawValue, on: ports.region == r) { pick(r) } } }.padding(.horizontal, 13)
            }.scrollIndicators(.hidden).padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if ports.region == nil, !mine.isEmpty { group("For You", mine) }
                    ForEach([AirportStatus.Level.major, .minor, .watch], id: \.self) { l in
                        let list = sorted.filter { $0.level == l }
                        if !list.isEmpty { group(l.word, list) }
                    }
                    if ports.checked == nil {
                        HStack(spacing: 9) { if ports.failed { Text("Couldn’t reach the FAA or the weather service.") } else { ProgressView().controlSize(.small); Text("Checking \(here.count) airports") } }.font(.system(size: 12)).foregroundStyle(Ink.soft).padding(.vertical, 10)
                    } else if sorted.isEmpty {
                        Text("Nothing Reported").font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity).padding(.vertical, 34)
                    }
                    sources
                }.padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 90)
            }.scrollIndicators(.hidden).id(ports.region).transition(.opacity)
        }
        .task { if ports.age(.now) > 240 { await model.checkAirports() } }
    }
    private func pick(_ r: WorldRegion?) { withAnimation(still ? nil : .swap) { model.ports.region = r }; model.frameMap() }
    private func weight(_ s: AirportStatus) -> Double { s.worst.map { $0.longest ?? $0.minutes ?? 60 } ?? (s.report?.trouble?.strength ?? 0) }
    private var line: String {
        guard let t = model.ports.checked else { return "Delays and weather" }
        let ago = now.timeIntervalSince(t); return ago < 60 ? "Updated just now" : "Updated \(Show.span(ago)) ago"
    }
    /// Where you're flying soon, where you fly most, and the ones you've starred.
    private var forYou: [AirportStatus] {
        let next = model.upcoming(now).filter { !$0.cancelled && $0.estimatedDeparture.timeIntervalSince(now) < 14 * 86_400 }.flatMap { [$0.origin.code, $0.destination.code] }
        let used = model.past(now).flatMap { [$0.origin.code, $0.destination.code] }, home = Dictionary(used.map { ($0, 1) }, uniquingKeysWith: +).max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        var seen = Set<String>()
        return (next + model.ports.starred.sorted() + [home].compactMap { $0 }).filter { seen.insert($0).inserted }.compactMap { c in model.ports.all[c] ?? Airports.find(c).map { AirportStatus(airport: $0) } }
    }
    private func group(_ name: String, _ list: [AirportStatus]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) { Text(name).font(.system(size: 14, weight: .bold)); if name != "For You" { Text("\(list.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.soft).monospacedDigit() } }.padding(.leading, 3).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { ForEach(list) { s in
                Button { model.show(s.airport) } label: { AirportRow(status: s) }.buttonStyle(Press()).glow()
                if s.id != list.last?.id { Hairline().padding(.leading, 40) }
            } }.card()
        }
    }
    private var sources: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.live.on, model.ports.region != .northAmerica {
                Button { asking = true; Task { await model.checkWorld(); asking = false } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "globe").font(.system(size: 14)).foregroundStyle(Ink.accent).frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) { Text(model.ports.worldAt == nil ? "Check Delays Outside the US" : "Checked with FlightAware").font(.system(size: 12.5, weight: .semibold)); Text(model.ports.worldAt.map { "\(Show.long(now.timeIntervalSince($0))) ago" } ?? "5 to 10¢ per check").font(.system(size: 11)).foregroundStyle(Ink.soft) }
                        Spacer(); if asking { ProgressView().controlSize(.small) }
                    }.padding(.horizontal, 12).frame(height: 50).contentShape(.rect)
                }.buttonStyle(Press()).disabled(asking).card()
            }
            Text("Delays: FAA, US only. Weather: NOAA.").font(.system(size: 10.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3)
        }
    }
}

struct AirportRow: View {
    let status: AirportStatus
    var body: some View {
        let l = status.level, w = status.worst, t = status.report?.trouble
        HStack(spacing: 10) {
            ZStack {
                if w == nil, let t { Image(systemName: t.icon).font(.system(size: 13)).foregroundStyle(l.ink) }
                else { Circle().fill(l.ink.opacity(l > .clear ? 0.22 : 0)).frame(width: 18, height: 18); Circle().fill(l.ink).frame(width: 8, height: 8) }
            }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                (Text(status.id).fontWeight(.bold) + Text("  \(status.airport.city)").foregroundColor(Ink.soft)).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                if let note { Text(note).font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.9) }
            }
            Spacer(minLength: 4)
            if let w { Text(w.short).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(w.level.ink).monospacedDigit().fixedSize() }
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.idle)
        }.padding(.horizontal, 12).frame(height: 47).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private var note: String? {
        if let w = status.worst { return [w.brief, w.reason].compactMap { $0 }.joined(separator: " • ") }
        if let t = status.report?.trouble { return t.text }
        // Silence means something only where someone reports delays.
        return status.airport.country == "United States" ? "No delays" : nil
    }
}
extension AirportStatus.Issue {
    /// Its name, cut down to leave room for the reason.
    var brief: String {
        switch kind {
        case .groundStop: until.map { "Until \($0.replacingOccurrences(of: #" [A-Z]{3,4}$"#, with: "", options: .regularExpression))" } ?? title
        case .departures: "Departures"
        case .arrivals: "Arrivals"
        default: title
        }
    }
    /// A few characters for the end of a row.
    var short: String {
        if kind == .closed { return "Closed" }
        if kind == .groundStop { return "Stopped" }
        guard let m = minutes else { return "Delayed" }
        return kind != .groundDelay && longest != nil ? "\(Int(m))–\(Int(longest!))m" : Show.span(m * 60)
    }
}

/// The state of one airport, on its own page.
struct AirportNow: View {
    @Environment(AppModel.self) private var model
    let airport: Airport, now: Date, forecast: Forecast?
    var body: some View {
        let s = model.ports.all[airport.code] ?? AirportStatus(airport: airport), l = s.level, us = airport.country == "United States"
        // Elsewhere nobody reports delays, so when all is well the weather speaks for itself.
        let quiet = l == .clear && !us && forecast != nil
        VStack(alignment: .leading, spacing: 0) {
            if !quiet { HStack(spacing: 8) {
                Circle().fill(l.ink).frame(width: 7, height: 7).background(Circle().fill(l.ink.opacity(0.25)).frame(width: 15, height: 15)).frame(width: 18)
                Text(l == .clear && us ? "No Delays" : l.word).font(.system(size: 13, weight: .semibold)).foregroundStyle(l == .clear ? Ink.text : l.ink); Spacer()
                if let t = model.ports.checked { Text(now.timeIntervalSince(t) < 60 ? "Now" : "\(Show.span(now.timeIntervalSince(t))) ago").font(.system(size: 10.5)).foregroundStyle(Ink.soft).monospacedDigit() } else if model.ports.loading { ProgressView().controlSize(.mini) }
            }.padding(.horizontal, 12).frame(height: 38) }
            ForEach(s.issues, id: \.self) { i in
                Hairline()
                fact(i.kind == .closed ? "xmark.octagon.fill" : i.kind == .arrivals || i.kind == .groundDelay ? "airplane.arrival" : i.kind == .groundStop ? "hand.raised.fill" : "airplane.departure",
                     [i.title, i.kind == .closed || i.kind == .groundStop ? nil : i.short].compactMap { $0 }.joined(separator: " • "), [i.meaning, i.reason].compactMap { $0 }.joined(separator: ". ") + (i.trend.map { [i.meaning, i.reason].contains { $0 != nil } ? ". \($0)" : $0 } ?? ""), i.level.ink)
            }
            if s.deicing { Hairline(); fact("snowflake", "Deicing", "Adds time before takeoff", Ink.accent) }
            // One row for the sky: what the airport's own station reports wins over the forecast.
            if let t = s.report?.trouble { Hairline(); fact(t.icon, forecast.map { "\($0.temperature) and \(t.text.lowercased())" } ?? t.text, details(s.report!), s.issues.isEmpty ? l.ink : Ink.soft) }
            else if let w = forecast { if !quiet { Hairline() }; fact(w.icon, "\(w.temperature) and \(w.text.lowercased())", s.report.map(details) ?? "", Ink.soft) }
            if let r = s.runways {
                Hairline()
                HStack(spacing: 0) { runways("Landing", r.landing); if !r.leaving.isEmpty { runways("Takeoff", r.leaving) } }.padding(12)
            }
        }.background(Ink.raised.opacity(0.45)).card().task { if model.ports.age(.now) > 300 || model.ports.all[airport.code]?.report == nil { await model.checkAirports() } }
    }
    private func details(_ r: FieldReport) -> String {
        [(r.gustKmh ?? r.windKmh).map { $0 < 6 ? "Calm" : "Wind \(Show.speed($0, miles: model.useMiles))" }, r.visibilityMeters.flatMap { $0 >= 9_600 ? nil : "visibility " + (model.useMiles ? "\((($0 / 1609.34) * 10).rounded() / 10) mi" : $0 < 1000 ? "\(Int(($0 / 50).rounded() * 50)) m" : "\(($0 / 100).rounded() / 10) km") }].compactMap { $0 }.joined(separator: ", ")
    }
    private func fact(_ icon: String, _ t: String, _ n: String, _ c: Color) -> some View {
        HStack(spacing: 10) {
            Group { if ["cloud", "sun", "moon"].contains(where: icon.hasPrefix), icon != "sun.dust.fill" { WeatherIcon(name: icon, size: 15) } else { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(c) } }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 12.5, weight: .semibold)); if !n.isEmpty { Text(n).font(.system(size: 11)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) } }; Spacer(minLength: 0)
        }.padding(.horizontal, 12).padding(.vertical, 9).accessibilityElement(children: .combine)
    }
    private func runways(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft)
            HStack(spacing: 3) { ForEach(v.split(whereSeparator: { "/,_ ".contains($0) }).prefix(4).map { $0.hasPrefix("0") ? String($0.dropFirst()) : String($0) }, id: \.self) { Text($0).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 5).frame(height: 17).background(Color(hex: 0x14181D), in: .rect(cornerRadius: 4, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.7)) } }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
