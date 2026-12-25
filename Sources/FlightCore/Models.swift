import Foundation

public struct Airport: Codable, Hashable, Sendable, Identifiable {
    public var id: String { code }
    /// Same code, same airport, even if a saved copy has an older name.
    public static func == (a: Airport, b: Airport) -> Bool { a.code == b.code }
    public func hash(into h: inout Hasher) { h.combine(code) }
    public let code, name, city, country: String
    public let latitude, longitude: Double
    public let timeZoneID: String
    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .gmt }
    public var coordinate: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }
}

public enum FlightPhase: String, Codable, Sendable {
    case scheduled, taxiingOut, airborne, taxiingIn, arrived, cancelled
}

public enum SeatCabin: String, Codable, CaseIterable, Sendable {
    case economy, premium, business, first
}

/// Why you flew. Crew get only the alerts that matter for work.
public enum TripReason: String, Codable, CaseIterable, Sendable { case personal, business, crew }

/// One flight by one aircraft. Times are absolute; display uses each airport's time zone.
public struct Flight: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var airline, airlineCode, number: String
    public var origin, destination: Airport
    public var scheduledDeparture, scheduledArrival: Date
    /// Best currently published times. Equal to the schedule until something changes.
    public var estimatedDeparture, estimatedArrival: Date
    public var aircraft, tail: String
    public var gate, terminal, arrivalGate, arrivalTerminal, baggage, seat: String?
    public var cabin: SeatCabin
    /// True once somebody has said which cabin. Without it, `cabin` is only a default and shouldn't be shown.
    public var cabinSet: Bool?
    public var cancelled: Bool
    public var notes: String?
    public var bookingCode: String?
    public var reason: TripReason?
    /// Set when a flight diverts to a different airport than originally scheduled.
    public var originalDestination: Airport?
    /// True for made-up example flights, so they can be removed in one step.
    public var isSample: Bool?
    /// Earlier flights by the same aircraft, oldest first.
    public var inbound: [InboundLeg]
    /// Average departure hold published for the origin, in minutes.
    public var airTrafficDelay: Double
    /// Nil for flights typed in by hand and not yet matched to a real one.
    public var live: LiveStatus?
    /// Where radar has seen this flight.
    public var track: Track?
    /// What the delay forecast said a few hours ahead, kept to see later how good it was.
    public var outlook: Outlook?

    public init(id: UUID = UUID(), airline: String, airlineCode: String, number: String,
                origin: Airport, destination: Airport, scheduledDeparture: Date, scheduledArrival: Date,
                departureDelay: Double = 0, arrivalDelay: Double? = nil, aircraft: String = "", tail: String = "",
                gate: String? = nil, terminal: String? = nil, arrivalTerminal: String? = nil,
                baggage: String? = nil, seat: String? = nil, cabin: SeatCabin? = nil,
                cancelled: Bool = false, inbound: [InboundLeg] = [], airTrafficDelay: Double = 0) {
        self.id = id; self.airline = airline; self.airlineCode = airlineCode; self.number = number
        self.origin = origin; self.destination = destination
        self.scheduledDeparture = scheduledDeparture; self.scheduledArrival = scheduledArrival
        estimatedDeparture = scheduledDeparture.addingTimeInterval(departureDelay * 60)
        estimatedArrival = scheduledArrival.addingTimeInterval((arrivalDelay ?? departureDelay) * 60)
        self.aircraft = aircraft; self.tail = tail; self.gate = gate; self.terminal = terminal
        self.arrivalTerminal = arrivalTerminal; self.baggage = baggage; self.seat = seat; self.cabin = cabin ?? .economy; cabinSet = cabin == nil ? nil : true
        self.cancelled = cancelled; self.inbound = inbound; self.airTrafficDelay = airTrafficDelay
    }

    /// The cabin, if anyone has said. Flights saved before `cabinSet` count when it isn't the old default.
    public var knownCabin: SeatCabin? {
        get { cabinSet == true || cabin != .economy ? cabin : nil }
        set { cabin = newValue ?? .economy; cabinSet = newValue == nil ? nil : true }
    }
    public var designator: String { "\(airlineCode) \(number)" }
    public var blockMinutes: Double { scheduledArrival.timeIntervalSince(scheduledDeparture) / 60 }
    public var distanceKm: Double { Geo.distanceKm(origin.coordinate, destination.coordinate) }
    public var departureDelayMinutes: Double { estimatedDeparture.timeIntervalSince(scheduledDeparture) / 60 }
    public var arrivalDelayMinutes: Double { estimatedArrival.timeIntervalSince(scheduledArrival) / 60 }

    public func phase(at now: Date) -> FlightPhase {
        if cancelled { return .cancelled }
        if let p = live?.phase(at: now) {
            // Radar often sees a takeoff or landing minutes before the airline reports it.
            if let seen = track?.phase(at: now) {
                if seen == .airborne, p == .scheduled || p == .taxiingOut { return .airborne }
                if p == .airborne, let l = track?.landed, now >= l { return .taxiingIn }
            }
            return p
        }
        if let p = track?.phase(at: now) { return p }
        if now < estimatedDeparture { return .scheduled }
        if now >= estimatedArrival { return .arrived }
        let t = PositionEstimator.taxi(for: estimatedArrival.timeIntervalSince(estimatedDeparture))
        if now < estimatedDeparture.addingTimeInterval(t.out) { return .taxiingOut }
        if now > estimatedArrival.addingTimeInterval(-t.in) { return .taxiingIn }
        return .airborne
    }
}

public struct InboundLeg: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(designator)-\(scheduledDeparture.timeIntervalSince1970)" }
    public var designator: String
    public var origin, destination: Airport
    public var scheduledDeparture, scheduledArrival: Date
    public var departureDelay: Double
    /// Nil while the published arrival estimate just follows the departure delay.
    public var arrivalDelay: Double?
    public init(designator: String, origin: Airport, destination: Airport, scheduledDeparture: Date,
                scheduledArrival: Date, departureDelay: Double = 0, arrivalDelay: Double? = nil) {
        self.designator = designator; self.origin = origin; self.destination = destination
        self.scheduledDeparture = scheduledDeparture; self.scheduledArrival = scheduledArrival
        self.departureDelay = departureDelay; self.arrivalDelay = arrivalDelay
    }
    public var estimatedDeparture: Date { scheduledDeparture.addingTimeInterval(departureDelay * 60) }
    public var estimatedArrival: Date { scheduledArrival.addingTimeInterval((arrivalDelay ?? departureDelay) * 60) }
}
