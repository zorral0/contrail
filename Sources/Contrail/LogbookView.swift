import FlightCore
import SwiftUI

/// Every flight you've taken, at the foot of the Passport tab.
struct PastFlights: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let flights: [Flight], now: Date
    @State private var toDelete: Flight?
    @State private var sort = Sort.date
    @State private var backwards = false
    @AppStorage("compactLogbook") private var compact = false
    @AppStorage("groupPastTrips") private var groupTrips = false
    @FocusState private var typing: Bool
    private enum Sort: String, CaseIterable { case date = "Date", from = "From", to = "To", airline = "Airline", aircraft = "Aircraft" }

    var body: some View {
        @Bindable var model = model
        let query = model.pastQuery, searching = model.searchingPast || !query.isEmpty
        let q = FlightQuery(query, now: now, flights: flights), hits = query.isEmpty ? flights : q.run(on: flights)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Past Flights").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader); Spacer()
                if sort == .date, query.isEmpty {
                    Button { withAnimation(still ? nil : .swap) { groupTrips.toggle() } } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.branch").font(.system(size: 10, weight: .bold))
                            Text("Trips").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(groupTrips ? Ink.accent : Ink.soft)
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(groupTrips ? Ink.accent.opacity(0.14) : Ink.raised, in: .capsule)
                        .overlay { if groupTrips { Capsule().strokeBorder(Ink.accent.opacity(0.35)) } }
                        .contentShape(.capsule)
                    }.buttonStyle(Press()).accessibilityLabel("Group trips").accessibilityAddTraits(groupTrips ? .isSelected : [])
                }
                HStack(spacing: 0) { mode("equal", "Full rows", false); mode("line.3.horizontal", "Short rows", true) }.padding(2).background(Ink.raised, in: .capsule)
            }.padding(.horizontal, 15).padding(.top, 22)
            if searching {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.soft)
                    TextField("“longest 3” or “delayed last year”", text: $model.pastQuery).textFieldStyle(.plain).autocorrectionDisabled().codes().focused($typing)
                    Button { withAnimation(still ? nil : .swap) { model.pastQuery = ""; model.searchingPast = false } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.soft).frame(width: 24, height: 24).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Close search")
                }.font(.system(size: 12.5)).padding(.leading, 10).padding(.trailing, 5).frame(height: 32).background(Ink.raised, in: .rect(cornerRadius: 10, style: .continuous)).padding(.horizontal, 12).padding(.top, 10)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        Button { withAnimation(still ? nil : .swap) { model.searchingPast = true }; typing = true } label: { Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28).overlay(Circle().strokeBorder(Ink.line)).contentShape(.circle) }.buttonStyle(Press()).accessibilityLabel("Search past flights").padding(.trailing, 2)
                        // Tapping the chosen one again reverses it.
                        ForEach(Sort.allCases, id: \.self) { k in
                            Chip(text: k.rawValue, on: sort == k, icon: sort == k ? ((k == .date) != backwards ? "arrow.down" : "arrow.up") : nil) { withAnimation(still ? nil : .swap) { if sort == k { backwards.toggle() } else { sort = k; backwards = false } } }
                        }
                    }.padding(.horizontal, 13)
                }.scrollIndicators(.hidden).padding(.top, 10)
            }
            if hits.isEmpty { Text(q.unknown.isEmpty ? "No flights match." : "No flights match “\(q.unknown.joined(separator: " "))”.").font(.system(size: 12.5)).foregroundStyle(Ink.soft).padding(15) }
            if query.isEmpty {
                ForEach(grouped(hits), id: \.name) { g in
                    let s = TravelStats(g.flights)
                    HStack(alignment: .firstTextBaseline) { Text(g.name).font(.system(size: 13, weight: .bold)).lineLimit(1); Spacer(); Text("\(s.flights) \(s.flights == 1 ? "flight" : "flights") • \(Show.distance(s.km, miles: model.useMiles))").font(.system(size: 11)).foregroundStyle(Ink.soft) }
                        .padding(.horizontal, 15).padding(.top, 16).padding(.bottom, 5)
                    if sort == .date && groupTrips {
                        let trips = backwards ? Trips.group(g.flights) : Trips.group(g.flights).reversed()
                        ForEach(Array(trips.enumerated()), id: \.element[0].id) { i, t in
                            if t.count == 1 {
                                if i > 0, trips[i - 1].count == 1 { Hairline().padding(.leading, compact ? 15 : 78) }
                                singleRow(t[0])
                            } else {
                                tripCard(t).padding(.horizontal, 8).padding(.vertical, 6)
                            }
                        }
                    } else {
                        rows(g.flights)
                    }
                }
            } else { rows(hits).padding(.top, 8) }
        }
        .onChange(of: model.focusPastSearch) {
            Task { try? await Task.sleep(for: .milliseconds(80)); typing = true }
        }
        .asks("Delete \(toDelete?.designator ?? "this flight")?", .init(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
            Button("Delete Flight", role: .destructive) { if let f = toDelete { model.delete(f) } }
        }
    }
    private func mode(_ icon: String, _ label: String, _ short: Bool) -> some View {
        Button { withAnimation(still ? nil : .swap) { compact = short } } label: { Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(compact == short ? Ink.text : Ink.soft).frame(width: 32, height: 22).background(compact == short ? Ink.idle.opacity(0.55) : .clear, in: .capsule).contentShape(.capsule) }
            .buttonStyle(Press()).accessibilityLabel(label).accessibilityAddTraits(compact == short ? .isSelected : [])
    }
    private func grouped(_ f: [Flight]) -> [(name: String, flights: [Flight])] {
        let d = Dictionary(grouping: f) { x -> String in
            switch sort {
            case .date: String(Calendar.current.component(.year, from: x.scheduledDeparture))
            case .from: x.origin.city
            case .to: x.destination.city
            case .airline: x.airline
            case .aircraft: x.aircraft.isEmpty ? "Aircraft not recorded" : x.aircraft
            }
        }
        let names = d.keys.sorted { (sort == .date) != backwards ? $0 > $1 : $0.localizedCompare($1) == .orderedAscending }
        return names.map { n in (n, sort == .date && backwards ? d[n]!.reversed() : d[n]!) }
    }

    private func singleRow(_ x: Flight) -> some View {
        Button { model.open(x) } label: { if compact { ShortRow(flight: x, year: sort != .date || !model.pastQuery.isEmpty) } else { FlightRow(flight: x, now: now, past: true) } }.buttonStyle(Press())
            .contextMenu { Button("Edit", systemImage: "pencil") { model.editing = x }; Button("Delete", systemImage: "trash", role: .destructive) { toDelete = x } }.slides(x.id) { toDelete = x }
    }
    private func rows(_ f: [Flight]) -> some View {
        ForEach(f) { x in
            singleRow(x)
            if x.id != f.last?.id { Hairline().padding(.leading, compact ? 15 : 78) }
        }
    }
    private func tripCard(_ t: [Flight]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("\(t[0].origin.city) to \(t.last!.destination.city)").fontWeight(.bold).lineLimit(1); Spacer(minLength: 6)
                Text("\(t.count - 1) \(t.count == 2 ? "stop" : "stops")").fontWeight(.medium).foregroundStyle(Ink.soft)
            }.font(.system(size: 12)).padding(.horizontal, 12).frame(height: 34)
            Hairline()
            ForEach(Array(t.enumerated()), id: \.element.id) { i, f in
                if i > 0, let c = Connection(from: t[i - 1], to: f) {
                    HStack(spacing: 6) {
                        Circle().stroke(Ink.idle, lineWidth: 1.5).frame(width: 6, height: 6)
                        Text("Change in \(f.origin.city) • \(Show.long(max(0, c.minutes) * 60))").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft)
                        Spacer()
                    }.padding(.horizontal, compact ? 12 : 28).frame(height: 24).background(Ink.raised.opacity(0.45))
                }
                singleRow(f).padding(.horizontal, compact ? -3 : -8)
            }
        }
        .background(Ink.band, in: .rect(cornerRadius: 16, style: .continuous))
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line) }
    }
}

/// One past flight on one line.
struct ShortRow: View {
    let flight: Flight
    var year = false
    var body: some View {
        let p = flight.punctuality(departure: false)
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated); if year { style = style.year(.twoDigits) }
        style.timeZone = flight.origin.timeZone
        return HStack(spacing: 6) {
            AirlineMark(code: flight.airlineCode, size: 12, column: 17); Text(flight.designator).foregroundStyle(Ink.soft).frame(width: 54, alignment: .leading)
            Text(flight.origin.code).fontWeight(.semibold); Image(systemName: "arrow.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Ink.soft); Text(flight.destination.code).fontWeight(.semibold)
            Spacer()
            Text(flight.scheduledDeparture.formatted(style)).foregroundStyle(Ink.soft).monospacedDigit()
            Circle().fill(p.color).frame(width: 6, height: 6).accessibilityLabel(p.text)
        }.font(.system(size: 12)).lineLimit(1).padding(.horizontal, 15).frame(height: 34).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
