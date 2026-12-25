import Foundation

/// Predicts departure delay by simulating the aircraft's whole day, leg by leg.
///
/// Each leg can leave only when it is due, its aircraft has arrived and been turned around, and air
/// traffic control lets it go. Running that many times with realistic randomness gives a full range of
/// outcomes rather than a single number, and shows which cause is responsible.
public struct DelayModel: Sendable {
    /// HAND-SET starting values. They have not been fitted to real flights yet.
    public struct Parameters: Codable, Sendable {
        public var calibrated = false
        public var narrowTurn = 42.0, wideTurn = 85.0
        public var turnSpread = 0.18
        /// Chance that a leg picks up its own new delay, and the typical size in minutes.
        public var freshDelayChance = 0.22, freshDelayMedian = 17.0, freshDelaySpread = 0.95
        /// How much likelier a new delay is in the worst weather.
        public var weatherChance = 0.45
        /// Late flights make up some time in the air, up to this share of block time.
        public var recoveryShare = 0.05
        public var arrivalNoise = 6.0
        /// How variable a published traffic hold is.
        public var trafficSpread = 0.45
        public init() {}
    }

    public struct Cause: Sendable, Identifiable, Hashable {
        public enum Kind: String, Sendable { case lateAircraft, airTraffic, weather, airline }
        public let kind: Kind
        public let minutes: Double
        public var id: Kind { kind }
    }

    /// What's going on at the airports, on top of what the flight itself says.
    public struct Conditions: Hashable, Sendable {
        /// Minutes departures are being held, or flights to the destination are.
        public var hold = 0.0
        /// From 0, clear skies, to 1, weather that stops ramps and closes runways.
        public var weather = 0.0
        public init(hold: Double = 0, weather: Double = 0) { self.hold = hold; self.weather = weather }
    }

    public struct Forecast: Sendable, Equatable {
        public let median, likelyLow, likelyHigh: Double
        public let mean, chanceOver15, chanceOver60: Double
        /// Share of outcomes in 0–5, 5–15, 15–30, 30–60, 60–120 and 120+ minutes.
        public let buckets: [Double]
        public let causes: [Cause]
        public let calibrated: Bool
        public static let bucketLabels = ["On time", "5–15", "15–30", "30–60", "1–2h", "2h+"]
    }

    public var parameters: Parameters
    public var runs: Int
    public init(parameters: Parameters = .init(), runs: Int = 3000) { self.parameters = parameters; self.runs = runs }

    public func forecast(for original: Flight, now: Date, conditions: Conditions = .init()) -> Forecast {
        var flight = original; flight.airTrafficDelay = max(original.airTrafficDelay, conditions.hold)
        let sky = conditions.weather
        let all = simulate(flight, now: now, inbound: true, traffic: true, weather: sky)
        // Same random numbers with one cause removed, so each difference is due to that cause alone.
        let noInbound = simulate(flight, now: now, inbound: false, traffic: true, weather: sky)
        let noTraffic = simulate(flight, now: now, inbound: true, traffic: false, weather: sky)
        let mean = Self.mean(all)
        let late = max(0, mean - Self.mean(noInbound)), atc = max(0, mean - Self.mean(noTraffic))
        let storm = sky > 0 ? max(0, mean - Self.mean(simulate(flight, now: now, inbound: true, traffic: true))) : 0
        let known = late + atc + storm, shared = known > mean && known > 0 ? mean / known : 1
        let causes = [Cause(kind: .lateAircraft, minutes: late * shared), Cause(kind: .airTraffic, minutes: atc * shared), Cause(kind: .weather, minutes: storm * shared),
                      Cause(kind: .airline, minutes: max(0, mean - known * shared))]
            .filter { $0.minutes >= 1 }.sorted { $0.minutes > $1.minutes }
        let s = all.sorted(), n = Double(s.count)
        func q(_ p: Double) -> Double { s[min(s.count - 1, Int(p * n))] }
        var b = [Double](repeating: 0, count: 6)
        for x in s { b[[5.0, 15, 30, 60, 120].firstIndex { x < $0 } ?? 5] += 1 / n }
        return Forecast(median: q(0.5), likelyLow: q(0.1), likelyHigh: q(0.9), mean: mean,
                        chanceOver15: Double(s.filter { $0 >= 15 }.count) / n,
                        chanceOver60: Double(s.filter { $0 >= 60 }.count) / n,
                        buckets: b, causes: causes, calibrated: parameters.calibrated)
    }

    static func mean(_ x: [Double]) -> Double { x.reduce(0, +) / Double(max(1, x.count)) }

    /// Simulated departure delays, in minutes.
    func simulate(_ f: Flight, now: Date, inbound: Bool, traffic: Bool, weather: Double = 0) -> [Double] {
        let p = parameters
        // Already left: the answer is known.
        if now >= f.estimatedDeparture { return [max(0, f.departureDelayMinutes)] }
        let wide = ["777", "787", "A330", "A350", "A380", "767"].contains { f.aircraft.contains($0) }
        let legs = inbound ? f.inbound : []
        let noInboundFloor: Date
        if inbound {
            noInboundFloor = f.estimatedDeparture
        } else {
            var nominalReady = Date.distantPast
            for leg in f.inbound {
                let block = leg.scheduledArrival.timeIntervalSince(leg.scheduledDeparture)
                let arr: Date
                if now >= leg.estimatedArrival {
                    arr = leg.estimatedArrival
                } else {
                    let dep = now < leg.estimatedDeparture ? max(leg.estimatedDeparture, nominalReady) : leg.estimatedDeparture
                    let lateBy = max(0, dep.timeIntervalSince(leg.scheduledDeparture))
                    let recovered = min(lateBy, block * p.recoveryShare)
                    let natural = dep.addingTimeInterval(block - recovered)
                    arr = now >= leg.estimatedDeparture ? (leg.arrivalDelay == nil ? natural : leg.estimatedArrival) : natural
                }
                nominalReady = arr.addingTimeInterval(turn(wide, 0) * 60)
            }
            let published = max(0, f.estimatedDeparture.timeIntervalSince(f.scheduledDeparture))
            let inboundPush = max(0, nominalReady.timeIntervalSince(f.scheduledDeparture))
            noInboundFloor = f.scheduledDeparture.addingTimeInterval(max(0, published - inboundPush))
        }
        var out: [Double] = []; out.reserveCapacity(runs)
        for run in 0..<runs {
            var rng = SeededRandom(seed: UInt64(run) &* 0x9E37_79B9_7F4A_7C15 &+ 42)
            let own = fresh(&rng, weather), zTurn = rng.normal(), zTraffic = rng.normal()
            var ready = Date.distantPast
            for leg in legs {
                let noise = rng.normal(), turnZ = rng.normal(), extra = fresh(&rng)
                let block = leg.scheduledArrival.timeIntervalSince(leg.scheduledDeparture)
                let arrival: Date
                if now >= leg.estimatedArrival { arrival = leg.estimatedArrival }
                else {
                    var dep = leg.estimatedDeparture
                    if now < dep { dep = max(dep, ready).addingTimeInterval(extra * 60) }
                    let lateBy = max(0, dep.timeIntervalSince(leg.scheduledDeparture))
                    let recovered = min(lateBy, block * p.recoveryShare)
                    let natural = dep.addingTimeInterval(block - recovered)
                    // Uncertainty shrinks as the flight gets closer to landing.
                    let left = min(1, max(0.15, leg.estimatedArrival.timeIntervalSince(now) / max(block, 1)))
                    let base = now >= leg.estimatedDeparture ? (leg.arrivalDelay == nil ? natural : leg.estimatedArrival) : natural
                    arrival = max(now, base.addingTimeInterval(noise * p.arrivalNoise * left * 60))
                }
                ready = arrival.addingTimeInterval(turn(wide, turnZ) * 60)
            }
            if legs.isEmpty == false { // the final turnaround uses this flight's own draw
                ready = ready.addingTimeInterval((turn(wide, zTurn) - turn(wide, 0)) * 60 * 0.5)
            }
            // A published delay caused by the late aircraft must not survive in the "no late aircraft" run.
            let floor = noInboundFloor
            var dep = max(floor, ready).addingTimeInterval(own * 60)
            if traffic, f.airTrafficDelay > 0 {
                let hold = f.airTrafficDelay * exp(p.trafficSpread * zTraffic - p.trafficSpread * p.trafficSpread / 2)
                dep = max(dep, f.scheduledDeparture.addingTimeInterval((hold + own * 0.5) * 60))
            }
            dep = max(dep, now)
            out.append(max(0, dep.timeIntervalSince(f.scheduledDeparture) / 60))
        }
        return out
    }

    private func turn(_ wide: Bool, _ z: Double) -> Double {
        (wide ? parameters.wideTurn : parameters.narrowTurn) * exp(parameters.turnSpread * z)
    }

    /// Bad weather makes a new delay likelier, and longer.
    private func fresh(_ rng: inout SeededRandom, _ weather: Double = 0) -> Double {
        let u = rng.uniform(), z = rng.normal(), w = min(1, max(0, weather))
        return u < parameters.freshDelayChance + parameters.weatherChance * w ? parameters.freshDelayMedian * (1 + w) * exp(parameters.freshDelaySpread * z) : 0
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func uniform() -> Double { (Double(next() >> 11) + 0.5) / 9007199254740992 }
    mutating func normal() -> Double { sqrt(-2 * log(uniform())) * cos(2 * .pi * uniform()) }
}

/// What the forecast said before a flight, and what it was based on.
public struct Outlook: Codable, Hashable, Sendable {
    public let at: Date, median, mean, chanceOver15: Double
    public let inboundLate: Double?, hold: Double
    /// Worth keeping once, in the last three hours before departure, while the answer is still unknown.
    public static func due(_ f: Flight, now: Date) -> Bool {
        f.outlook == nil && f.isSample != true && f.phase(at: now) == .scheduled && now < f.scheduledDeparture && f.scheduledDeparture.timeIntervalSince(now) < 3 * 3600
    }
    public init(_ f: Flight, conditions: DelayModel.Conditions = .init(), now: Date, model: DelayModel = DelayModel(runs: 1000)) {
        let x = model.forecast(for: f, now: now, conditions: conditions)
        at = now; median = x.median; mean = x.mean; chanceOver15 = x.chanceOver15
        inboundLate = f.inbound.last.map { $0.arrivalDelay ?? $0.departureDelay }; hold = max(f.airTrafficDelay, conditions.hold)
    }
}

/// How one flight turned out, beside what was forecast beforehand.
public struct DelayOutcome: Codable, Hashable, Sendable {
    public let flightID: UUID
    public let recordedAt: Date
    public let origin, destination, airlineCode, aircraft: String
    public let scheduledDeparture: Date
    public let actualDepartureDelay, actualArrivalDelay, blockMinutes: Double
    /// Nil when no forecast was kept before departure. It is never worked out afterwards, when the answer is known.
    public let forecast: Outlook?
}

/// Keeps forecasts and results on this device, to tune the model with later.
public struct DelayOutcomeLog: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public static var defaultURL: URL {
        LogbookFile.defaultURL.deletingLastPathComponent().appendingPathComponent("delay-outcomes.json")
    }

    public func load() -> [DelayOutcome] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (try? d.decode([DelayOutcome].self, from: data)) ?? []
    }

    @discardableResult
    public func record(flight: Flight, now: Date = .now) -> DelayOutcome? {
        guard !flight.cancelled, flight.isSample != true, flight.phase(at: now) == .arrived else { return nil }
        var entries = load()
        guard !entries.contains(where: { $0.flightID == flight.id }) else { return nil }
        let outcome = DelayOutcome(flightID: flight.id, recordedAt: now, origin: flight.origin.code, destination: flight.originalDestination?.code ?? flight.destination.code,
                                   airlineCode: flight.airlineCode, aircraft: flight.aircraft, scheduledDeparture: flight.scheduledDeparture,
                                   actualDepartureDelay: flight.departureDelayMinutes, actualArrivalDelay: flight.arrivalDelayMinutes, blockMinutes: flight.blockMinutes, forecast: flight.outlook)
        entries.append(outcome)
        if entries.count > 500 { entries = Array(entries.suffix(500)) }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? e.encode(entries) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        return outcome
    }
}
