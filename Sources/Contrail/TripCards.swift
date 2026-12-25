import FlightCore
import SwiftUI

/// Help for when a flight goes wrong, and for the first days abroad. None of this needs an account.

private struct CardHead: View {
    let title: String, trailing: String
    var body: some View { HStack(alignment: .firstTextBaseline) { Text(title).font(.system(size: 15.5, weight: .bold)).accessibilityAddTraits(.isHeader); Spacer(minLength: 6); Text(trailing).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.soft) } }
}

/// A plain link to the official rules when a flight was canceled or got in very late. It never says money is owed, because only the airline knows the cause.
struct RightsRow: View {
    let rights: PassengerRights
    var body: some View {
        Link(destination: rights.link) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text").font(.system(size: 14)).foregroundStyle(Ink.text).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) { Text("Passenger Rights").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.text); Text(rights.source).font(.system(size: 11)).foregroundStyle(Ink.soft) }
                Spacer(minLength: 0); Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft)
            }.padding(.horizontal, 12).frame(height: 50).contentShape(.rect)
        }.buttonStyle(Press()).card()
    }
}

/// Later flights that usually make the same trip. Opened from the ⋯ menu, or from the page itself when a flight is canceled or very late.
struct OtherWaysView: View {
    let flight: Flight, ways: [OtherWay]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHead(title: "Flights to \(flight.destination.city)")
            VStack(spacing: 0) { ForEach(ways) { w in row(w); if w.id != ways.last?.id { Hairline() } } }.padding(.horizontal, 12).card()
            Text("From recent schedules. Check seats with the airline.").font(.system(size: 11)).foregroundStyle(Ink.soft)
        }.padding(20).foregroundStyle(Ink.text).background(Ink.panel)
        #if os(macOS)
        .frame(width: 400)
        #endif
    }
    /// The next few after yours was due out, leaving out your own.
    static func look(for f: Flight, now: Date) async -> [OtherWay] {
        Schedules.shared.load(); let t = Schedules.shared.table; guard t.days > 0 else { return [] }
        let start = max(now, f.scheduledDeparture).addingTimeInterval(20 * 60)
        return await Task.detached(priority: .utility) { OtherWay.find(from: f.origin, to: f.destination, after: start, airline: f.airlineCode, in: t).filter { $0.hops[0].leg.airline != f.airlineCode || $0.hops[0].leg.number != f.number } }.value
    }
    private func row(_ w: OtherWay) -> some View {
        let first = w.hops[0].leg, late = w.arrives.timeIntervalSince(flight.cancelled ? flight.scheduledArrival : flight.estimatedArrival) / 60, sooner = late <= -5, z = flight.origin.timeZone
        var c = Calendar.current; c.timeZone = z
        let day = c.isDate(w.departs, inSameDayAs: flight.scheduledDeparture) ? nil : Show.day(w.departs, z)
        return HStack(spacing: 10) {
            AirlineMark(code: first.airline, size: 17, column: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(w.hops.map { "\($0.leg.airline) \($0.leg.number ?? "")" }.joined(separator: ", ")).font(.system(size: 12.5, weight: .semibold))
                Text([day, w.via.map { "Via \(Airports.find($0)?.city ?? $0)" } ?? "Nonstop"].compactMap { $0 }.joined(separator: " • ")).font(.system(size: 10.5)).foregroundStyle(Ink.soft)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Show.time(w.departs, z)) – \(Show.time(w.arrives, flight.destination.timeZone))").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                // Next to when yours gets in now, so a late flight shows which ones beat it.
                if abs(late) >= 5 { Text("\(Show.long(abs(late) * 60)) \(sooner ? "sooner" : "later")").font(.system(size: 10.5, weight: sooner ? .semibold : .regular)).foregroundStyle(sooner ? Ink.good : Ink.soft) }
            }
        }.lineLimit(1).frame(height: 48).accessibilityElement(children: .combine)
    }
}

/// When to get light and when to sleep on one day, somewhere several hours away.
struct JetLagCard: View {
    let flight: Flight, plan: JetLagPlan, now: Date
    var body: some View {
        if let d = plan.today(at: now, landing: flight.estimatedArrival, in: flight.destination.timeZone) {
            VStack(alignment: .leading, spacing: 11) {
                CardHead(title: "Jet Lag", trailing: Show.day(d.date, flight.destination.timeZone))
                if let r = d.bright { row("sun.max.fill", "Get bright light", span(r)) }
                if let r = d.dim, r.upperBound - r.lowerBound >= 1.5 { row("sunglasses.fill", "Avoid bright light", span(r)) }
                row("bed.double.fill", plan.earlier ? "Go to bed by" : "Stay up until", clock(plan.earlier ? 23 : 22))
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }
    private func row(_ i: String, _ t: String, _ v: String) -> some View {
        HStack(spacing: 10) { Image(systemName: i).font(.system(size: 12.5)).foregroundStyle(Ink.soft).frame(width: 20); Text(t).font(.system(size: 12.5, weight: .medium)); Spacer(minLength: 6); Text(v).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().fixedSize() }.lineLimit(1).accessibilityElement(children: .combine)
    }
    private func span(_ r: ClosedRange<Double>) -> String { "\(clock(r.lowerBound)) – \(clock(r.upperBound))" }
    private func clock(_ h: Double) -> String { let t = Date(timeIntervalSinceReferenceDate: (h * 2).rounded() * 1800); guard (h * 2).rounded().truncatingRemainder(dividingBy: 2) == 0 else { return Show.time(t, .gmt) }; var s = Date.FormatStyle.dateTime.hour(); s.timeZone = .gmt; return t.formatted(s) }
}

/// Money, plugs and the number to call in another country.
struct GroundCard: View {
    let flight: Flight, guide: CountryGuide
    @State private var rate: Double?
    var body: some View {
        let home = CountryGuide.find(flight.origin.country), money = Locale(identifier: "en_US").localizedString(forCurrencyCode: guide.currency) ?? guide.currency
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) { RoundFlag(country: flight.destination.country, size: 16); Text(flight.destination.country).font(.system(size: 15.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader) }
            VStack(alignment: .leading, spacing: 9) {
                if home?.currency != guide.currency { row("banknote", money, rate.map { r in "1 \(home!.currency) ≈ \(Self.short(r)) \(guide.currency)" }) }
                row("powerplug", guide.plugNote(from: home), nil)
                row("phone", "Emergency: \(guide.emergency)", nil)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
        .task { if let h = home?.currency, h != guide.currency { let r = await Rates.shared.rate(h, guide.currency); withAnimation(.swap) { rate = r } } }
    }
    static func short(_ r: Double) -> String { r >= 100 ? Show.number(r.rounded()) : String(format: r >= 10 ? "%.1f" : r >= 0.1 ? "%.2f" : "%.3f", r) }
    private func row(_ i: String, _ t: String, _ n: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) { Image(systemName: i).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.soft).frame(width: 17); VStack(alignment: .leading, spacing: 1) { Text(t).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true); if let n { Text(n).font(.system(size: 11)).foregroundStyle(Ink.soft).transition(.opacity) } } }.accessibilityElement(children: .combine)
    }
}
/// The European Central Bank's daily rates, through the free Frankfurter service. Only the home currency is sent.
actor Rates {
    static let shared = Rates()
    private var kept: [String: (Date, [String: Double])] = [:]
    func rate(_ a: String, _ b: String) async -> Double? {
        if let k = kept[a], k.0.timeIntervalSinceNow > -43_200 { return k.1[b] }
        guard case .real = Settings.free, let u = URL(string: "https://api.frankfurter.dev/v1/latest?base=\(a)"), let (d, _) = try? await URLSession.shared.data(from: u) else { return nil }
        struct Reply: Decodable { let rates: [String: Double] }
        guard let r = try? JSONDecoder().decode(Reply.self, from: d) else { return nil }
        kept[a] = (.now, r.rates); return r.rates[b]
    }
}
