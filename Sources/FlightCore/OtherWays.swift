import Foundation

/// Getting there another way, from the flights that usually run: the next nonstops, and one-stop trips when those are few.
public struct OtherWay: Hashable, Sendable, Identifiable {
    public struct Hop: Hashable, Sendable { public let leg: Timetable.Leg; public let departs, arrives: Date }
    public let hops: [Hop]
    public var id: String { hops.map { $0.leg.id }.joined(separator: "+") }
    public var departs: Date { hops[0].departs }
    public var arrives: Date { hops[hops.count - 1].arrives }
    public var via: String? { hops.count > 1 ? hops[0].leg.to : nil }

    /// The next time a leg leaves at or after `t`, if it usually runs often enough to count on.
    private static func next(_ l: Timetable.Leg, after t: Date) -> Hop? {
        guard let a = Airports.find(l.from), let b = Airports.find(l.to), l.departs >= 0 else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = a.timeZone
        guard var d = c.date(bySettingHour: l.departs / 60, minute: l.departs % 60, second: 0, of: t) else { return nil }
        if d < t { guard let n = c.date(byAdding: .day, value: 1, to: d) else { return nil }; d = n }
        var z = Calendar(identifier: .gregorian); z.timeZone = b.timeZone
        // The arrival is the first time that clock comes round after a sensible time in the air.
        let least = d.addingTimeInterval(FlightTimes.typicalBlockMinutes(a, b) * 0.6 * 60)
        guard var e = z.date(bySettingHour: l.arrives / 60, minute: l.arrives % 60, second: 0, of: least) else { return nil }
        if e < least { guard let n = z.date(byAdding: .day, value: 1, to: e) else { return nil }; e = n }
        return Hop(leg: l, departs: d, arrives: e)
    }

    public static func find(from o: Airport, to d: Airport, after t: Date, airline: String?, in table: Timetable, count: Int = 5) -> [OtherWay] {
        let often = max(2, table.days / 2)
        func good(_ l: Timetable.Leg) -> Bool { l.number != nil && l.days >= often }
        let end = t.addingTimeInterval(30 * 3600)
        var out = table.legs(from: o.code, to: d.code).filter(good).compactMap { next($0, after: t) }.filter { $0.departs < end }.map { OtherWay(hops: [$0]) }
        if out.count < 3 {
            // Same airline both ways, so it can be one ticket. An hour and a quarter to change, never more than five.
            var into: [String: [Timetable.Leg]] = [:]
            for l in table.legs where l.to == d.code && l.from != o.code && good(l) { into[l.from, default: []].append(l) }
            let direct = Geo.distanceKm(o.coordinate, d.coordinate); var best: [String: OtherWay] = [:]
            for l in table.legs where l.from == o.code && l.to != d.code && good(l) {
                guard let second = into[l.to]?.filter({ $0.airline == l.airline }), !second.isEmpty, let m = Airports.find(l.to),
                      Geo.distanceKm(o.coordinate, m.coordinate) + Geo.distanceKm(m.coordinate, d.coordinate) < direct * 1.5 + 500, let a = next(l, after: t), a.departs < end else { continue }
                for s in second {
                    guard let b = next(s, after: a.arrives.addingTimeInterval(75 * 60)), b.departs.timeIntervalSince(a.arrives) < 5 * 3600 else { continue }
                    let w = OtherWay(hops: [a, b]), k = l.airline + l.to
                    if best[k].map({ w.arrives < $0.arrives }) ?? true { best[k] = w }
                }
            }
            out += best.values
        }
        // Your own airline can move you for free, so its flights come first when they're close.
        return Array(out.sorted { let x = $0.arrives.addingTimeInterval($0.hops[0].leg.airline == airline ? -5400 : 0), y = $1.arrives.addingTimeInterval($1.hops[0].leg.airline == airline ? -5400 : 0); return (x, $0.id) < (y, $1.id) }.prefix(count))
    }
}
