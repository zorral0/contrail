import Foundation

/// Something worth interrupting you for.
public struct News: Hashable, Sendable {
    public enum Kind: String, Sendable { case cancelled, delay, gate, plane, airport, landed, bags, connection }
    public let kind: Kind, title, body: String
    public init(_ kind: Kind, _ title: String, _ body: String) { self.kind = kind; self.title = title; self.body = body }

    static func clock(_ d: Date, _ z: TimeZone) -> String { var s = Date.FormatStyle.dateTime.hour().minute(); s.timeZone = z; return d.formatted(s) }
    public static func span(_ seconds: TimeInterval) -> String { let m = Int((abs(seconds) / 60).rounded()); return m < 60 ? "\(m)min" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)min" }

    /// What changed between two looks at a flight. `new` remembers which times you've been told, so small slips still add up to an alert.
    public static func changes(from old: Flight, to new: inout Flight, now: Date) -> [News] {
        let id = new.designator, phase = new.phase(at: now), before = old.phase(at: now)
        if new.cancelled { return old.cancelled ? [] : [.init(.cancelled, "\(id) is canceled", "\(new.origin.city) to \(new.destination.city) won’t operate.")] }
        var out: [News] = []
        if new.live?.diverted == true, old.live?.diverted != true {
            let body = new.originalDestination.map { "Diverted to \(new.destination.city) (\(new.destination.code)) instead of \($0.city)." }
                ?? "No longer landing in \(new.destination.city)."
            out.append(.init(.delay, "\(id) is diverting", body))
        }

        let told = old.live?.toldDeparture ?? old.estimatedDeparture, shift = new.estimatedDeparture.timeIntervalSince(told)
        if phase == .scheduled, abs(shift) >= 300 {
            let late = new.departureDelayMinutes
            let why = new.inbound.last.flatMap { ($0.arrivalDelay ?? $0.departureDelay) >= 15 ? "Your plane from \($0.origin.city) is late." : nil } ?? new.live?.originDelay?.reason.map { "\(new.origin.code): \($0)." }
            let when = "Now leaves at \(clock(new.estimatedDeparture, new.origin.timeZone))."
            out.append(.init(.delay, shift > 0 ? "\(id) is delayed \(span(late * 60))" : late < 5 ? "\(id) is back on time" : "\(id) is leaving earlier", [when, shift > 0 ? why : nil].compactMap { $0 }.joined(separator: " ")))
            new.live?.toldDeparture = new.estimatedDeparture
        } else { new.live?.toldDeparture = told }

        if phase == .scheduled, let g = new.gate, g != old.gate {
            out.append(.init(.gate, old.gate == nil ? "\(id) leaves from gate \(g)" : "Gate change: \(id) is now at \(g)", [new.terminal.map { "Terminal \($0)." }, "Departs \(clock(new.estimatedDeparture, new.origin.timeZone))."].compactMap { $0 }.joined(separator: " ")))
        }
        if new.reason != .crew {
            func lag(_ f: Flight) -> Double { f.inbound.last.map { $0.arrivalDelay ?? $0.departureDelay } ?? 0 }
            if phase == .scheduled, lag(new) >= 15, lag(old) < 15, new.departureDelayMinutes < 5, let l = new.inbound.last {
                out.append(.init(.plane, "Your plane is running late", "The flight from \(l.origin.city) is \(span(lag(new) * 60)) late."))
            }
            if phase == .scheduled, let d = new.live?.originDelay, d.minutes >= 30, (old.live?.originDelay?.minutes ?? 0) < 30 {
                out.append(.init(.airport, "Delays at \(new.origin.code)", "Departures are running \(span(d.minutes * 60)) late." + (d.reason.map { " \($0)." } ?? "")))
            }
            let down = phase == .taxiingIn || phase == .arrived, was = before == .taxiingIn || before == .arrived || old.live?.landed != nil
            if down, !was, now.timeIntervalSince(new.landing) < 3600 {
                let where_ = [new.arrivalGate.map { "Gate \($0)" }, new.baggage.map { "bags at \($0)" }].compactMap { $0 }.joined(separator: ", ")
                out.append(.init(.landed, "Welcome to \(new.destination.city)", where_.isEmpty ? "\(id) has landed." : where_ + "."))
            } else if down, let b = new.baggage, b != old.baggage { out.append(.init(.bags, "Bags at \(b)", "\(id) from \(new.origin.city).")) }
        }
        return out
    }

    /// Speaks up when a connection gets worse, and when it recovers.
    public static func connection(was: (Flight, Flight), now new: (Flight, Flight)) -> News? {
        guard let a = Connection(from: was.0, to: was.1), let b = Connection(from: new.0, to: new.1), a.risk != b.risk else { return nil }
        let city = new.1.origin.city
        switch b.risk {
        case .missed: return .init(.connection, "Your connection in \(city) is at risk", b.minutes > 0 ? "You’d have \(span(b.minutes * 60)) to reach \(new.1.designator)." : "\(new.0.designator) lands after \(new.1.designator) leaves.")
        case .tight where a.risk == .comfortable: return .init(.connection, "Your connection in \(city) is tight", "You’d have \(span(b.minutes * 60)) to reach \(new.1.designator).")
        default: return .init(.connection, "Your connection in \(city) looks better", "You now have \(span(b.minutes * 60)) to reach \(new.1.designator).")
        }
    }
}

/// A nudge set ahead of time.
public struct Reminder: Hashable, Sendable {
    public let id: String, flight: UUID, at: Date, title, body: String

    /// Check-in a day ahead, a look at the day in the morning, and when to set off. Later flights of a trip need none of these.
    public static func plan(_ flights: [Flight], travel: Double, airport: Double, now: Date) -> [Reminder] {
        Trips.group(flights.filter { !$0.cancelled && $0.estimatedDeparture > now && $0.estimatedDeparture.timeIntervalSince(now) < 14 * 86_400 }).flatMap { trip -> [Reminder] in
            let f = trip[0], z = f.origin.timeZone, leave = LeavePlan(flight: f, travelMinutes: travel, airportMinutes: airport, cushionMinutes: 15).leaveAt
            let to = trip.last!.destination.city, time = News.clock(f.estimatedDeparture, z)
            var out: [Reminder] = []
            if f.reason != .crew { out.append(.init(id: "checkin-\(f.id)", flight: f.id, at: f.scheduledDeparture - 86_400, title: "Check in for \(f.designator)", body: "\(f.origin.city) to \(to) leaves at \(News.clock(f.scheduledDeparture, z)) tomorrow." + (f.bookingCode.map { " Your booking code is \($0)." } ?? ""))) }
            var c = Calendar(identifier: .gregorian); c.timeZone = z
            // Early flights skip the morning note: you'd be on your way already.
            if f.reason != .crew, let seven = c.date(bySettingHour: 7, minute: 0, second: 0, of: f.estimatedDeparture), leave.timeIntervalSince(seven) > 3600 {
                out.append(.init(id: "morning-\(f.id)", flight: f.id, at: seven, title: "Flying to \(to) today", body: ["\(f.designator) leaves at \(time)", f.terminal.map { "from terminal \($0)" }, f.departureDelayMinutes >= 5 ? "running \(News.span(f.departureDelayMinutes * 60)) late" : nil].compactMap { $0 }.joined(separator: ", ") + ". Set off by \(News.clock(leave, z))."))
            }
            out.append(.init(id: "leave-\(f.id)", flight: f.id, at: leave, title: "Time to leave for \(f.origin.code)", body: "\(News.span(travel * 60)) to get there. \(f.designator) leaves at \(time)" + (f.gate.map { " from gate \($0)" } ?? "") + "."))
            return out.filter { $0.at > now }
        }
    }
}
