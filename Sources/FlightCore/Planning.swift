import Foundation

public struct LeavePlan: Sendable {
    public let leaveAt, arriveAtAirport, atGateBy: Date
    /// Gate closing is taken as 15 minutes before departure. Uses the published time, never the
    /// forecast, because a predicted delay can disappear.
    public init(flight: Flight, travelMinutes: Double, airportMinutes: Double, cushionMinutes: Double) {
        atGateBy = flight.estimatedDeparture.addingTimeInterval(-(15 + cushionMinutes) * 60)
        arriveAtAirport = atGateBy.addingTimeInterval(-airportMinutes * 60)
        leaveAt = arriveAtAirport.addingTimeInterval(-travelMinutes * 60)
    }
}

public enum ConnectionRisk: String, Sendable { case comfortable, tight, missed }

public struct Connection: Sendable {
    public let minutes: Double
    public let risk: ConnectionRisk
    public init?(from a: Flight, to b: Flight) {
        guard a.destination.code == b.origin.code, !a.cancelled, !b.cancelled else { return nil }
        let planned = b.scheduledDeparture.timeIntervalSince(a.scheduledArrival) / 60
        guard planned > 0, planned < 24 * 60 else { return nil }
        minutes = b.estimatedDeparture.timeIntervalSince(a.estimatedArrival) / 60
        let needed = ConnectionGuide(from: a, to: b).minutes
        // Less time than the steps usually take is a real risk, whatever the size of the gap.
        risk = minutes < needed ? .missed : minutes < needed * 1.25 ? .tight : .comfortable
    }
}

public struct TravelStats: Sendable {
    public let flights, airports, countries, airlines: Int
    public let km, hours, delayHours: Double
    public let topRoutes: [(route: String, count: Int)]
    public let byMonth: [Int]
    public init(_ all: [Flight], calendar: Calendar = .current) {
        let f = all.filter { !$0.cancelled }
        flights = f.count
        airports = Set(f.flatMap { [$0.origin.code, $0.destination.code] }).count
        countries = Set(f.flatMap { [$0.origin.country, $0.destination.country] }).count
        airlines = Set(f.map(\.airlineCode)).count
        km = f.reduce(0) { $0 + $1.distanceKm }
        hours = f.reduce(0) { $0 + $1.blockMinutes / 60 }
        delayHours = f.reduce(0) { $0 + max(0, $1.arrivalDelayMinutes) / 60 }
        let routes = Dictionary(grouping: f) { [$0.origin.code, $0.destination.code].sorted().joined(separator: " – ") }
        topRoutes = routes.map { ($0.key, $0.value.count) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(3).map { $0 }
        var m = [Int](repeating: 0, count: 12)
        for x in f { m[calendar.component(.month, from: x.scheduledDeparture) - 1] += 1 }
        byMonth = m
    }
}

/// Plain-language search over your own flights, parsed on the device.
public struct FlightQuery: Sendable {
    enum Sort { case longest, shortest, delayed, latest, oldest }
    var from: [String] = [], to: [String] = [], any: [[String]] = []
    var year: Int?, month: Int?, minDelay: Double?, sort: Sort?, limit: Int?
    var cancelled = false, onTime = false
    var cabin: SeatCabin?
    var international: Bool?
    public private(set) var unknown: [String] = []

    /// `flights` lets airline names win over towns that share them, such as Delta.
    public init(_ text: String, now: Date, flights: [Flight] = [], calendar: Calendar = .current) {
        let airlines = Set(flights.flatMap { $0.airline.lowercased().split(separator: " ").map(String.init) + [$0.airlineCode.lowercased()] })
        let aircraftWords = Set(flights.flatMap { $0.aircraft.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
        let tails = Set(flights.compactMap { $0.tail.isEmpty ? nil : $0.tail.lowercased() })
        let filler: Set<String> = ["show", "me", "my", "all", "flights", "flight", "the", "a", "an", "in", "on", "with", "please", "find", "i", "took", "and", "over", "by", "of", "via", "through", "were", "was", "that", "than", "more"]
        let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        let thisYear = calendar.component(.year, from: now)
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "-" }.flatMap { token -> [String] in
            let s = String(token)
            return tails.contains(s) ? [s] : s.split(separator: "-").map(String.init)
        }
        var i = 0
        /// Longest known place starting at `start`, trying two words first.
        func place(_ start: Int) -> (codes: [String], used: Int)? {
            for n in [3, 2, 1] where start + n <= words.count {
                let s = words[start..<(start + n)].joined(separator: " ")
                if let hits = Airports.codes(named: s) { return (hits, n) }
            }
            return nil
        }
        while i < words.count {
            let w = words[i], next = i + 1 < words.count ? words[i + 1] : ""
            if w == "from", let p = place(i + 1) { from = p.codes; i += p.used + 1; continue }
            if w == "to", let p = place(i + 1) { to = p.codes; i += p.used + 1; continue }
            if (w == "this" || w == "last"), next == "year" { year = thisYear - (w == "last" ? 1 : 0); i += 2; continue }
            if w == "on", next == "time" { onTime = true; i += 2; continue }
            if filler.contains(w) { i += 1; continue }
            switch w {
            case "longest": sort = .longest
            case "shortest": sort = .shortest
            case "latest", "recent": sort = .latest
            case "oldest": sort = .oldest
            case "most" where next == "delayed": sort = .delayed; i += 1
            case "delayed", "late": minDelay = minDelay ?? 15
            case "cancelled", "canceled": cancelled = true
            case "international": international = true
            case "domestic": international = false
            default:
                if let c = SeatCabin(rawValue: w) { cabin = c; if next == "class" { i += 1 } }
                else if let m = months.firstIndex(where: { $0 == w || ($0.prefix(3) == w) }) { month = m + 1 }
                else if let n = Int(w) {
                    if (1950...2100).contains(n) { year = n }
                    else if next.hasPrefix("min") { minDelay = Double(n); i += 1 }
                    else if next.hasPrefix("hour") { minDelay = Double(n * 60); i += 1 }
                    else if sort != nil || ["longest", "shortest", "latest", "oldest"].contains(next) { limit = n }
                    else { any.append([w]) }
                }
                else if tails.contains(w) { any.append([w]) }
                else if (airlines.contains(w) || aircraftWords.contains(w)), (place(i)?.used ?? 1) == 1 { any.append([w]) }
                else if let p = place(i) { if next == "to" { from = p.codes } else { any.append(p.codes) }; i += p.used - 1 }
                else { any.append([w]); unknown.append(w) }
            }
            i += 1
        }
    }

    public func run(on flights: [Flight], calendar: Calendar = .current) -> [Flight] {
        var r = flights.filter { f in
            if !from.isEmpty && !from.contains(f.origin.code) { return false }
            if !to.isEmpty && !to.contains(f.destination.code) { return false }
            for group in any where !group.contains(where: { t in
                t == f.origin.code || t == f.destination.code || f.airline.lowercased().contains(t.lowercased())
                    || f.airlineCode.lowercased() == t.lowercased() || f.number == t
                    || f.aircraft.lowercased().contains(t.lowercased()) || f.tail.lowercased() == t.lowercased()
            }) { return false }
            let c = calendar.dateComponents([.year, .month], from: f.scheduledDeparture)
            if let year, c.year != year { return false }
            if let month, c.month != month { return false }
            if let minDelay, f.cancelled || f.arrivalDelayMinutes < minDelay { return false }
            if onTime && (f.cancelled || f.arrivalDelayMinutes >= 15) { return false }
            if cancelled && !f.cancelled { return false }
            if let cabin, f.knownCabin != cabin { return false }
            if let international, (f.origin.country != f.destination.country) != international { return false }
            return true
        }
        switch sort {
        case .longest: r.sort { $0.distanceKm > $1.distanceKm }
        case .shortest: r.sort { $0.distanceKm < $1.distanceKm }
        case .delayed: r.sort { $0.arrivalDelayMinutes > $1.arrivalDelayMinutes }
        case .oldest: r.sort { $0.scheduledDeparture < $1.scheduledDeparture }
        default: r.sort { $0.scheduledDeparture > $1.scheduledDeparture }
        }
        return limit.map { Array(r.prefix($0)) } ?? r
    }
}
