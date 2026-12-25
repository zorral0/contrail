import Foundation

/// Flight status from FlightAware, using your own key. Answers are read into the logbook and never kept in their original form.
public actor AeroAPI {
    private struct Count: Decodable { let numPages: Int? }
    public enum Failure: Error, Equatable, LocalizedError {
        case badKey, busy, notFound, spent, offline, server(Int)
        public var errorDescription: String? {
            switch self {
            case .badKey: "FlightAware didn’t accept that key."
            case .busy: "FlightAware is busy. Try again in a minute."
            case .notFound: "FlightAware doesn’t know that flight."
            case .spent: "Live updates are paused until next month, so you stay inside the free allowance."
            case .offline: "Couldn’t reach FlightAware. Check your connection."
            case .server(let c): "FlightAware had a problem (\(c)). Try again later."
            }
        }
    }
    private let key: String, base: URL, session: URLSession
    private let left: @Sendable () async -> Double, paid: @Sendable (Double) async -> Void
    private var sent: [Date] = []
    private var airports: [String: (at: Date, delay: LiveStatus.Delay?)] = [:]

    public init(key: String, base: URL = URL(string: "https://aeroapi.flightaware.com/aeroapi/")!, session: URLSession = .shared,
                left: @escaping @Sendable () async -> Double, paid: @escaping @Sendable (Double) async -> Void) {
        self.key = key; self.base = base; self.session = session; self.left = left; self.paid = paid
    }

    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; d.keyDecodingStrategy = .convertFromSnakeCase; return d }()
    static func stamp(_ d: Date) -> String { d.formatted(.iso8601) }

    /// `cost` is the price in dollars of one page of answers.
    func get<T: Decodable>(_ path: [String], _ query: [String: String] = [:], cost: Double, pages: Int = 1) async throws -> T {
        if cost > 0, await left() < cost * Double(pages) { throw Failure.spent }
        // The personal plan allows ten pages a minute.
        while true {
            let now = Date.now; sent.removeAll { now.timeIntervalSince($0) > 61 }
            if sent.count + pages <= 10 { break }
            try await Task.sleep(for: .seconds(max(0.5, 61 - now.timeIntervalSince(sent[0]))))
        }
        sent += Array(repeating: .now, count: pages)
        var u = URLComponents(url: path.reduce(base) { $0.appendingPathComponent($1) }, resolvingAgainstBaseURL: false)!
        if !query.isEmpty { u.queryItems = query.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: u.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        r.setValue(key, forHTTPHeaderField: "x-apikey"); r.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data, reply: URLResponse
        do { (data, reply) = try await session.data(for: r) } catch is CancellationError { throw CancellationError() } catch { if Task.isCancelled { throw CancellationError() }; throw Failure.offline }
        switch (reply as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            await paid(cost * Double(max(1, (try? Self.decoder.decode(Count.self, from: data))?.numPages ?? 1)))
            do { return try Self.decoder.decode(T.self, from: data) } catch { throw Failure.server(200) }
        case 401, 403: throw Failure.badKey
        case 429: throw Failure.busy
        case 400, 404: throw Failure.notFound
        case let c: throw Failure.server(c)
        }
    }

    /// This month's bill so far. Asking is free, so it also serves to check a key.
    public func usage(since: Date) async throws -> Double {
        struct Usage: Decodable { let totalCost: Double? }
        let u: Usage = try await get(["account", "usage"], ["start": Self.stamp(since)], cost: 0); return u.totalCost ?? 0
    }
    public func flight(id: String) async throws -> AeroFlight {
        let l: AeroFlight.List = try await get(["flights", id], ["ident_type": "fa_flight_id"], cost: 0.005)
        guard var f = l.flights.first(where: { $0.diverted == true }) ?? l.flights.first else { throw Failure.notFound }
        f.diverted = l.flights.contains { $0.diverted == true }; return f
    }
    public func flights(airline: String, number: String, from a: Date, to b: Date) async throws -> [AeroFlight] {
        let code = Airlines.find(airline).map(\.icao).flatMap { $0.isEmpty ? nil : $0 } ?? airline
        let l: AeroFlight.List = try await get(["flights", code + number], ["ident_type": "designator", "start": Self.stamp(a), "end": Self.stamp(b)], cost: 0.005)
        return l.flights
    }
    private func schedule(_ a: Date, _ b: Date, _ q: [String: String], pages: Int) async throws -> [AeroSchedule] {
        var q = q; q["max_pages"] = String(pages); q["include_codeshares"] = "false"
        let first: AeroSchedule.List = try await get(["schedules", Self.stamp(a), Self.stamp(b)], q, cost: 0.02, pages: pages)
        if !first.scheduled.isEmpty { return first.scheduled }
        q["include_codeshares"] = "true"
        let retry: AeroSchedule.List = try await get(["schedules", Self.stamp(a), Self.stamp(b)], q, cost: 0.02, pages: pages)
        return retry.scheduled
    }
    public func position(id: String) async throws -> LiveStatus.Position? {
        struct Reply: Decodable { struct P: Decodable { let latitude, longitude: Double; let altitude, groundspeed, heading: Double?; let timestamp: Date }; let lastPosition: P? }
        let r: Reply = try await get(["flights", id, "position"], cost: 0.01)
        // Altitude comes in hundreds of feet and speed in knots.
        return r.lastPosition.map { .init(point: .init(latitude: $0.latitude, longitude: $0.longitude), heading: $0.heading, altitudeFeet: ($0.altitude ?? 0) * 100, speedKmh: ($0.groundspeed ?? 0) * 1.852, at: $0.timestamp) }
    }
    /// Nil when FlightAware has nothing to say about the airport.
    public func delay(at airport: Airport) async throws -> LiveStatus.Delay? {
        struct Reply: Decodable { struct Why: Decodable { let reason: String? }; let delaySecs: Double?; let reasons: [Why]? }
        // Flights that meet at an airport share one answer.
        if let a = airports[airport.code], Date.now.timeIntervalSince(a.at) < 2400 { return a.delay }
        var d: LiveStatus.Delay?
        do { let r: Reply = try await get(["airports", airport.code, "delays"], cost: 0.01); d = .init(minutes: (r.delaySecs ?? 0) / 60, reason: r.reasons?.compactMap(\.reason).first { !$0.isEmpty }.map { $0.prefix(1).uppercased() + $0.dropFirst() }) } catch Failure.notFound {}
        airports[airport.code] = (.now, d); return d
    }

    /// The next flights on an airport's departures or arrivals board.
    public func board(_ a: Airport, departures: Bool) async throws -> [BoardFlight] {
        struct Reply: Decodable { let scheduledDepartures, scheduledArrivals: [AeroFlight]? }
        let r: Reply = try await get(["airports", a.code, "flights", departures ? "scheduled_departures" : "scheduled_arrivals"], ["type": "Airline"], cost: 0.005)
        var seen = Set<String>()
        return ((departures ? r.scheduledDepartures : r.scheduledArrivals) ?? []).compactMap { $0.row(departures: departures) }.filter { seen.insert($0.id).inserted }.sorted { $0.time < $1.time }
    }

    // MARK: Finding a flight to add

    /// Flights by number on a day, local to where they leave from. Days further off come from published schedules, up to a year ahead.
    public func find(airline: Airline, number: String, day: Date, calendar: Calendar = .current, now: Date = .now) async throws -> [Flight] {
        let (a, b) = Self.window(day, calendar), digits = number.filter(\.isNumber)
        var out: [Flight]
        if a > now.addingTimeInterval(-9.5 * 86_400), calendar.startOfDay(for: day).addingTimeInterval(86_400) < now.addingTimeInterval(47 * 3600) {
            out = try await flights(airline: airline.code, number: number, from: a, to: min(b, now.addingTimeInterval(47.5 * 3600))).compactMap { $0.flight(as: airline, number: number, now: now) }
        } else {
            out = try await schedule(a, b, ["airline": airline.icao.isEmpty ? airline.code : airline.icao, "flight_number": digits], pages: 1).compactMap { $0.flight(as: (airline, number)) }
        }
        out = out.filter { Self.sameDay($0, day, calendar) }
        return Self.tidy(out)
    }
    public func find(from o: Airport, to d: Airport, day: Date, calendar: Calendar = .current) async throws -> [Flight] {
        // The departure city is known, so only its own day is asked for.
        var c = Calendar(identifier: .gregorian); c.timeZone = o.timeZone
        let start = c.date(from: calendar.dateComponents([.year, .month, .day], from: day))!
        return Self.tidy(try await schedule(start, start.addingTimeInterval(86_400), ["origin": o.code, "destination": d.code], pages: 3).compactMap { $0.flight() })
    }
    static func window(_ day: Date, _ calendar: Calendar) -> (Date, Date) {
        var g = Calendar(identifier: .gregorian); g.timeZone = .gmt
        let d = g.date(from: calendar.dateComponents([.year, .month, .day], from: day))!
        return (d.addingTimeInterval(-14 * 3600), d.addingTimeInterval(36 * 3600))
    }
    static func sameDay(_ f: Flight, _ day: Date, _ calendar: Calendar) -> Bool {
        var c = Calendar(identifier: .gregorian); c.timeZone = f.origin.timeZone
        return c.dateComponents([.year, .month, .day], from: f.scheduledDeparture) == calendar.dateComponents([.year, .month, .day], from: day)
    }
    static func tidy(_ f: [Flight]) -> [Flight] {
        var seen = Set<String>()
        return f.sorted { $0.scheduledDeparture < $1.scheduledDeparture }.filter { seen.insert("\($0.designator)\($0.origin.code)\($0.scheduledDeparture)").inserted }
    }

    // MARK: Keeping one up to date

    /// Asks only for what's due, and returns the flight with whatever came back. Throws only if the main answer failed.
    public func refresh(_ old: Flight, now: Date = .now) async throws -> Flight {
        var f = old
        let news: AeroFlight
        if let id = old.live?.id { news = try await flight(id: id) } else {
            let a = max(old.scheduledDeparture.addingTimeInterval(-18 * 3600), now.addingTimeInterval(-9.5 * 86_400)), b = min(old.scheduledDeparture.addingTimeInterval(18 * 3600), now.addingTimeInterval(47.5 * 3600))
            guard a < b, let best = AeroFlight.best(try await flights(airline: old.airlineCode, number: old.number, from: a, to: b), for: old) else { throw Failure.notFound }
            news = best
        }
        news.apply(to: &f, now: now)
        if f.wantsPosition(at: now) {
            f.live?.positionChecked = now
            if let p = try? await position(id: news.faFlightId) { f.live?.position = p }
        }
        if f.wantsInbound(at: now), let id = f.live?.inboundID {
            f.live?.inboundChecked = now
            if let near = try? await flight(id: id), let leg = near.leg {
                var legs = [leg]
                if near.actualOut == nil, near.actualOff == nil, let id = near.inboundFaFlightId, let far = try? await flight(id: id), let l = far.leg { legs.insert(l, at: 0) }
                f.inbound = legs
            }
        }
        if f.wantsDelays(at: now) {
            f.live?.delaysChecked = now
            if f.phase(at: now) == .scheduled {
                f.live?.originDelay = (try? await delay(at: f.origin)) ?? nil
                f.airTrafficDelay = f.live?.originDelay?.minutes ?? 0
            } else {
                f.live?.destinationDelay = (try? await delay(at: f.destination)) ?? nil
            }
        }
        return f
    }
}

/// One flight as FlightAware describes it.
public struct AeroFlight: Decodable, Sendable {
    struct List: Decodable { let flights: [AeroFlight] }
    struct Place: Decodable, Sendable { let code, codeIata: String?; var airport: Airport? { codeIata.flatMap(Airports.find) ?? code.flatMap(Airports.find) } }
    let ident: String, identIata, identIcao, operatorIata, flightNumber: String?
    public let faFlightId: String
    let registration, inboundFaFlightId, aircraftType, status: String?
    let cancelled: Bool?
    var diverted: Bool?
    let origin, destination: Place?
    let gateOrigin, gateDestination, terminalOrigin, terminalDestination, baggageClaim: String?
    let scheduledOut, estimatedOut, actualOut, scheduledOff, estimatedOff, actualOff, scheduledOn, estimatedOn, actualOn, scheduledIn, estimatedIn, actualIn: Date?

    /// Gate times where the airline gives them, runway times where it doesn't.
    private var leaves: (plan: Date, now: Date)? { Self.pair(scheduledOut, actualOut ?? estimatedOut, scheduledOff, actualOff ?? estimatedOff) }
    private var lands: (plan: Date, now: Date)? { Self.pair(scheduledIn, actualIn ?? estimatedIn, scheduledOn, actualOn ?? estimatedOn) }
    private static func pair(_ gate: Date?, _ gateNow: Date?, _ runway: Date?, _ runwayNow: Date?) -> (plan: Date, now: Date)? {
        let shift = runway.flatMap { r in runwayNow.map { $0.timeIntervalSince(r) } } ?? 0
        if let gate { return (gate, gateNow ?? gate + shift) }
        return runway.map { ($0, runwayNow ?? $0) }
    }
    /// The flag also covers flights that merely stopped being tracked, so the words have to agree.
    private var isCancelled: Bool { cancelled == true && (status ?? "").lowercased().contains("cancel") }

    func apply(to f: inout Flight, now: Date) {
        guard let d = leaves, let a = lands else { return }
        let rawBlock = a.plan.timeIntervalSince(d.plan)
        let fallbackBlock = f.scheduledArrival.timeIntervalSince(f.scheduledDeparture)
        let block = max(60, rawBlock > 0 ? rawBlock : fallbackBlock)
        let schedArr = a.plan > d.plan ? a.plan : d.plan.addingTimeInterval(block)
        let estArr = a.now > d.now ? a.now : d.now.addingTimeInterval(block)
        f.scheduledDeparture = d.plan; f.estimatedDeparture = d.now
        f.scheduledArrival = schedArr; f.estimatedArrival = estArr
        if diverted == true {
            if let dest = destination?.airport, dest != f.destination {
                if f.originalDestination == nil { f.originalDestination = f.destination }
                f.destination = dest
            }
        } else if let orig = f.originalDestination, destination?.airport == orig {
            f.destination = orig
            f.originalDestination = nil
        }
        if let t = aircraftType.map(AircraftTypes.name), !t.isEmpty { f.aircraft = t }
        if let r = registration, !r.isEmpty { f.tail = r }
        f.gate = gateOrigin ?? f.gate; f.terminal = terminalOrigin ?? f.terminal; f.arrivalGate = gateDestination ?? f.arrivalGate; f.arrivalTerminal = terminalDestination ?? f.arrivalTerminal; f.baggage = baggageClaim ?? f.baggage
        f.cancelled = isCancelled
        var l = f.live ?? LiveStatus(id: faFlightId, checked: now)
        l.id = faFlightId; l.checked = now; l.inboundID = inboundFaFlightId; l.diverted = diverted == true
        l.leftGate = actualOut; l.tookOff = actualOff; l.landed = actualOn; l.reachedGate = actualIn
        l.scheduledTakeoff = scheduledOff; l.scheduledLanding = scheduledOn; l.estimatedTakeoff = estimatedOff; l.estimatedLanding = estimatedOn
        if actualOn != nil || actualIn != nil { l.position = nil }
        f.live = l
    }
    func flight(as airline: Airline, number: String, now: Date) -> Flight? {
        guard let o = origin?.airport, let t = destination?.airport, o != t, let d = leaves, let a = lands else { return nil }
        var f = Flight(airline: airline.name, airlineCode: airline.code, number: number, origin: o, destination: t, scheduledDeparture: d.plan, scheduledArrival: a.plan)
        apply(to: &f, now: now); return f
    }
    func row(departures: Bool) -> BoardFlight? {
        guard let t = departures ? leaves : lands, let other = (departures ? destination : origin)?.airport else { return nil }
        let code = operatorIata ?? identIata.map { String($0.prefix(2)) } ?? ""
        return BoardFlight(airline: code, number: flightNumber ?? "", place: other, planned: t.plan, time: t.now, gate: departures ? gateOrigin : gateDestination, cancelled: isCancelled)
    }
    var leg: InboundLeg? {
        guard let o = origin?.airport, let t = destination?.airport, let d = leaves, let a = lands, !isCancelled else { return nil }
        let code = operatorIata ?? identIata.map { String($0.prefix(2)) }
        return InboundLeg(designator: code.flatMap { c in flightNumber.map { "\(c) \($0)" } } ?? identIata ?? ident, origin: o, destination: t, scheduledDeparture: d.plan, scheduledArrival: a.plan,
                          departureDelay: d.now.timeIntervalSince(d.plan) / 60, arrivalDelay: a.now.timeIntervalSince(a.plan) / 60)
    }
    /// The same number can fly several legs and several days. Takes the one that leaves from the right place at about the right time.
    static func best(_ all: [AeroFlight], for f: Flight) -> AeroFlight? {
        all.filter { $0.origin?.airport == f.origin && ($0.destination?.airport == f.destination || $0.diverted == true) }
            .compactMap { x in x.leaves.map { (x, abs($0.plan.timeIntervalSince(f.scheduledDeparture))) } }.filter { $0.1 < 18 * 3600 }
            .min { $0.1 < $1.1 }?.0
    }
}

/// One line of an airport board.
public struct BoardFlight: Hashable, Sendable, Identifiable {
    public var id: String { "\(airline)\(number)\(planned.timeIntervalSince1970)" }
    public let airline, number: String, place: Airport, planned, time: Date, gate: String?, cancelled: Bool
}

/// A flight from a published timetable.
struct AeroSchedule: Decodable, Sendable {
    struct List: Decodable { let scheduled: [AeroSchedule] }
    let ident: String, identIata, identIcao, aircraftType, originIata, destinationIata: String?
    let scheduledOut, scheduledIn: Date?
    func flight(as named: (Airline, String)? = nil) -> Flight? {
        guard let o = originIata.flatMap(Airports.find), let d = destinationIata.flatMap(Airports.find), o != d, let out = scheduledOut, let back = scheduledIn, back > out else { return nil }
        let a: Airline, n: String
        if let named { (a, n) = named } else {
            guard let i = identIata, i.count > 2 else { return nil }
            let c = String(i.prefix(2)); a = Airlines.find(c) ?? Airline(code: c, icao: "", name: c); n = String(i.dropFirst(2))
        }
        return Flight(airline: a.name, airlineCode: a.code, number: n, origin: o, destination: d, scheduledDeparture: out, scheduledArrival: back, aircraft: aircraftType.map(AircraftTypes.name) ?? "")
    }
}

public enum AircraftTypes {
    private static let names = [
        "BCS1": "Airbus A220-100", "BCS3": "Airbus A220-300", "A318": "Airbus A318", "A319": "Airbus A319", "A19N": "Airbus A319neo", "A320": "Airbus A320", "A20N": "Airbus A320neo", "A321": "Airbus A321", "A21N": "Airbus A321neo",
        "A306": "Airbus A300-600", "A310": "Airbus A310", "A332": "Airbus A330-200", "A333": "Airbus A330-300", "A338": "Airbus A330-800", "A339": "Airbus A330-900", "A342": "Airbus A340-200", "A343": "Airbus A340-300", "A345": "Airbus A340-500", "A346": "Airbus A340-600", "A359": "Airbus A350-900", "A35K": "Airbus A350-1000", "A388": "Airbus A380-800",
        "B712": "Boeing 717-200", "B733": "Boeing 737-300", "B734": "Boeing 737-400", "B735": "Boeing 737-500", "B736": "Boeing 737-600", "B737": "Boeing 737-700", "B738": "Boeing 737-800", "B739": "Boeing 737-900", "B37M": "Boeing 737 MAX 7", "B38M": "Boeing 737 MAX 8", "B39M": "Boeing 737 MAX 9", "B3XM": "Boeing 737 MAX 10",
        "B744": "Boeing 747-400", "B748": "Boeing 747-8", "B752": "Boeing 757-200", "B753": "Boeing 757-300", "B762": "Boeing 767-200", "B763": "Boeing 767-300", "B764": "Boeing 767-400", "B772": "Boeing 777-200", "B77L": "Boeing 777-200LR", "B773": "Boeing 777-300", "B77W": "Boeing 777-300ER", "B778": "Boeing 777-8", "B779": "Boeing 777-9", "B788": "Boeing 787-8", "B789": "Boeing 787-9", "B78X": "Boeing 787-10",
        "E135": "Embraer ERJ-135", "E145": "Embraer ERJ-145", "E170": "Embraer E170", "E75S": "Embraer E175", "E75L": "Embraer E175", "E190": "Embraer E190", "E195": "Embraer E195", "E290": "Embraer E190-E2", "E295": "Embraer E195-E2",
        "CRJ2": "Bombardier CRJ200", "CRJ7": "Bombardier CRJ700", "CRJ9": "Bombardier CRJ900", "CRJX": "Bombardier CRJ1000", "DH8A": "Dash 8-100", "DH8B": "Dash 8-200", "DH8C": "Dash 8-300", "DH8D": "Dash 8-400", "AT43": "ATR 42-300", "AT45": "ATR 42-500", "AT46": "ATR 42-600", "AT72": "ATR 72", "AT75": "ATR 72-500", "AT76": "ATR 72-600",
    ]
    public static func name(_ code: String) -> String { names[code.uppercased()] ?? code }
}
