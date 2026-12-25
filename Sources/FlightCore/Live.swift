import Foundation

/// What the airline and the radar last said about a flight. Dropped a month after landing; the times stay in the logbook.
public struct LiveStatus: Codable, Hashable, Sendable {
    public struct Position: Codable, Hashable, Sendable {
        public var point: GeoPoint, heading: Double?, altitudeFeet, speedKmh: Double, at: Date
        public init(point: GeoPoint, heading: Double?, altitudeFeet: Double, speedKmh: Double, at: Date) { self.point = point; self.heading = heading; self.altitudeFeet = altitudeFeet; self.speedKmh = speedKmh; self.at = at }
    }
    public struct Delay: Codable, Hashable, Sendable {
        public var minutes: Double, reason: String?
        public init(minutes: Double, reason: String?) { self.minutes = minutes; self.reason = reason }
    }
    public var id: String, checked: Date
    public var inboundID: String?
    /// Actual times, once each has happened: left the gate, took off, landed, reached the gate.
    public var leftGate, tookOff, landed, reachedGate: Date?
    public var scheduledTakeoff, scheduledLanding, estimatedTakeoff, estimatedLanding: Date?
    public var diverted = false
    public var position: Position?
    public var originDelay, destinationDelay: Delay?
    /// The departure time you were last alerted to.
    public var toldDeparture: Date?
    public var positionChecked, delaysChecked, inboundChecked: Date?
    public init(id: String, checked: Date) { self.id = id; self.checked = checked }

    func phase(at now: Date) -> FlightPhase? {
        guard now.timeIntervalSince(checked) < 3600 else { return nil }
        if reachedGate != nil { return .arrived }
        if let l = landed { return now.timeIntervalSince(l) > 2400 ? .arrived : .taxiingIn }
        return tookOff != nil ? .airborne : leftGate != nil ? .taxiingOut : .scheduled
    }
}

extension Flight {
    public var takeoff: Date { live?.tookOff ?? track?.tookOff ?? live?.estimatedTakeoff ?? estimatedDeparture + PositionEstimator.taxi(for: estimatedArrival.timeIntervalSince(estimatedDeparture)).out }
    public var landing: Date { live?.landed ?? track?.landed ?? live?.estimatedLanding ?? estimatedArrival - PositionEstimator.taxi(for: estimatedArrival.timeIntervalSince(estimatedDeparture)).in }
    public var scheduledTakeoff: Date { live?.scheduledTakeoff ?? scheduledDeparture + PositionEstimator.taxi(for: blockMinutes * 60).out }
    public var scheduledLanding: Date { live?.scheduledLanding ?? scheduledArrival - PositionEstimator.taxi(for: blockMinutes * 60).in }

    /// Seconds to wait between checks, or nil when there's nothing left to learn. Often around departure and landing, rarely before or in between.
    public func checkInterval(at now: Date) -> TimeInterval? {
        guard isSample != true else { return nil }
        let wait = estimatedDeparture.timeIntervalSince(now), since = now.timeIntervalSince(estimatedArrival)
        if cancelled { return scheduledDeparture > now ? 10_800 : nil }
        if wait > 47 * 3600 { return nil }
        if wait > 86_400 { return 43_200 }
        if wait > 6 * 3600 { return 10_800 }
        if wait > 2 * 3600 { return 1800 }
        if wait > 3600 { return 1200 }
        // Little changes in cruise, and the position is carried forward between checks.
        if let off = live?.tookOff, now.timeIntervalSince(off) > 1200, landing.timeIntervalSince(now) > 4200 { return 2400 }
        if since < 0 { return 600 }
        // Keep going until it has really arrived and the bags have a belt, within reason.
        if live?.reachedGate == nil { return since < 4 * 3600 ? 600 : nil }
        return baggage == nil && since < 1800 ? 600 : nil
    }
    // What else to ask for during a check, each of which costs extra.
    /// The free radar covers most land, so FlightAware is only paid for a position where it can't see.
    func wantsPosition(at now: Date) -> Bool { phase(at: now) == .airborne && Self.due(live?.positionChecked, 540, now) && Self.due(track?.position?.at, 900, now) }
    func wantsInbound(at now: Date) -> Bool {
        let wait = estimatedDeparture.timeIntervalSince(now)
        return phase(at: now) == .scheduled && wait < 12 * 3600 && live?.inboundID != nil && Self.due(live?.inboundChecked, wait < 2 * 3600 ? 1140 : 3600, now)
    }
    /// Airport delays matter before you leave, and again as you get close.
    func wantsDelays(at now: Date) -> Bool {
        guard Self.due(live?.delaysChecked, 3540, now) else { return false }
        let p = phase(at: now)
        if p == .scheduled { return estimatedDeparture.timeIntervalSince(now) < 3 * 3600 }
        return [.taxiingOut, .airborne, .taxiingIn].contains(p) && estimatedArrival > now && landing.timeIntervalSince(now) < 2 * 3600
    }
    private static func due(_ last: Date?, _ every: TimeInterval, _ now: Date) -> Bool { now.timeIntervalSince(last ?? .distantPast) >= every }
    public func needsCheck(at now: Date) -> Bool { checkInterval(at: now).map { now.timeIntervalSince(live?.checked ?? .distantPast) >= $0 } ?? false }

    /// Merges live/schedule updates from `updated` onto `self` without clobbering concurrent user edits
    /// (notes, seat, cabin, bookingCode, reason, or manually edited fields untouched by the live response).
    /// Returns `false` if the user changed the flight's identity or route mid-fetch.
    public mutating func mergeLive(from updated: Flight, fetchedFrom base: Flight) -> Bool {
        guard sameness == base.sameness, destination == base.destination else { return false }
        scheduledDeparture = updated.scheduledDeparture
        scheduledArrival = updated.scheduledArrival
        estimatedDeparture = updated.estimatedDeparture
        estimatedArrival = updated.estimatedArrival
        cancelled = updated.cancelled
        inbound = updated.inbound
        airTrafficDelay = updated.airTrafficDelay
        live = updated.live
        if updated.destination != base.destination { destination = updated.destination }
        if updated.originalDestination != base.originalDestination { originalDestination = updated.originalDestination }
        if updated.aircraft != base.aircraft { aircraft = updated.aircraft }
        if updated.tail != base.tail { tail = updated.tail }
        if updated.gate != base.gate { gate = updated.gate }
        if updated.terminal != base.terminal { terminal = updated.terminal }
        if updated.arrivalGate != base.arrivalGate { arrivalGate = updated.arrivalGate }
        if updated.arrivalTerminal != base.arrivalTerminal { arrivalTerminal = updated.arrivalTerminal }
        if updated.baggage != base.baggage { baggage = updated.baggage }
        return true
    }
}

/// Flights in travel order, with ones you change between kept together.
public enum Trips {
    public static func group(_ flights: [Flight]) -> [[Flight]] {
        var out: [[Flight]] = []
        for f in flights.sorted(by: { $0.scheduledDeparture < $1.scheduledDeparture }) {
            let i = out.indices.last { i in
                guard let c = Connection(from: out[i].last!, to: f) else { return false }
                // Back where you started after a few hours away is a day trip, not a connection.
                return !(out[i].contains { $0.origin == f.destination } && c.minutes > 180)
            }
            if let i { out[i].append(f) } else { out.append([f]) }
        }
        return out
    }
}

/// Keeps a month's use of a paid service under a limit.
public struct Budget: Codable, Sendable, Equatable {
    public static let limit = 4.5
    public private(set) var month = "", spent = 0.0
    public init() {}
    static func name(_ d: Date) -> String { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; let p = c.dateComponents([.year, .month], from: d); return "\(p.year!)-\(p.month!)" }
    public static func start(_ d: Date) -> Date { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c.dateInterval(of: .month, for: d)!.start }
    private mutating func roll(_ now: Date) { if month != Self.name(now) { month = Self.name(now); spent = 0 } }
    public func left(_ now: Date) -> Double { month == Self.name(now) ? max(0, Self.limit - spent) : Self.limit }
    public mutating func add(_ cost: Double, _ now: Date) { roll(now); spent += cost }
    /// FlightAware's own count, which can run a few minutes behind ours.
    public mutating func learn(_ total: Double, _ now: Date) { roll(now); spent = max(spent, total) }
}
