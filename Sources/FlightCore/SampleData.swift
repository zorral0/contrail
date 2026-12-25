import Foundation

/// Made-up flights placed around the current time, so every screen has something to show.
public enum SampleData {
    static func a(_ c: String) -> Airport { Airports.find(c)! }

    static func block(_ o: String, _ d: String) -> Double {
        ((Geo.distanceKm(a(o).coordinate, a(d).coordinate) / 830 * 60 + 38) / 5).rounded() * 5
    }

    static func flight(_ al: String, _ code: String, _ num: String, _ o: String, _ d: String, at dep: Date,
                       delay: Double = 0, aircraft: String, tail: String, gate: String? = nil, seat: String? = nil,
                       cabin: SeatCabin = .economy, cancelled: Bool = false, inbound: [InboundLeg] = [], atc: Double = 0) -> Flight {
        let t = Date(timeIntervalSince1970: (dep.timeIntervalSince1970 / 300).rounded() * 300)
        return Flight(airline: al, airlineCode: code, number: num, origin: a(o), destination: a(d), scheduledDeparture: t,
                      scheduledArrival: t.addingTimeInterval(block(o, d) * 60), departureDelay: delay, aircraft: aircraft, tail: tail,
                      gate: gate, terminal: gate == nil ? nil : terminal(o, code), arrivalTerminal: gate == nil ? nil : terminal(d, code),
                      seat: seat, cabin: cabin, cancelled: cancelled, inbound: inbound, airTrafficDelay: atc)
    }

    private static func terminal(_ airport: String, _ airline: String) -> String? {
        ["YYZ-AC": "1", "LHR-AC": "2", "SFO-AC": "2", "SFO-UA": "3", "NRT-UA": "1"]["\(airport)-\(airline)"]
    }

    static func leg(_ num: String, _ o: String, _ d: String, at dep: Date, delay: Double) -> InboundLeg {
        InboundLeg(designator: num, origin: a(o), destination: a(d), scheduledDeparture: dep,
                   scheduledArrival: dep.addingTimeInterval(block(o, d) * 60), departureDelay: delay)
    }

    public static func flights(now: Date) -> [Flight] {
        raw(now: now).map { var f = $0; f.isSample = true; if f.number == "758" { f.arrivalGate = "F12"; f.baggage = "4" }; if f.number == "849" { f.arrivalGate = "E77"; f.baggage = "9"; f.track = path(f, now: now) }; return f }
    }

    /// A made-up path with a bend in it, and a gap over the ocean where radar can't see.
    private static func path(_ f: Flight, now: Date) -> Track {
        let off = f.estimatedDeparture + PositionEstimator.taxi(for: f.estimatedArrival.timeIntervalSince(f.estimatedDeparture)).out, air = now.timeIntervalSince(off)
        let points = stride(from: 0.0, through: 1, by: 0.02).compactMap { x -> Track.Point? in
            guard !(0.24..<0.71).contains(x) else { return nil }
            let e = PositionEstimator.estimate(origin: f.origin, destination: f.destination, departure: f.estimatedDeparture, arrival: f.estimatedArrival, now: off + air * x)
            return .init(at: off + air * x, place: Geo.move(e.point, bearing: e.heading + 90, km: sin(x * .pi) * 90), feet: min(38_000, e.altitudeFeet), kmh: e.speedKmh + sin(x * 21) * 14).tidy
        }
        return Track(hex: "example", type: "B789", points: points, tookOff: Date(timeIntervalSince1970: off.timeIntervalSince1970.rounded()), checked: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded()))
    }

    /// Moves example flights left over from an earlier day back around the current time. Removed ones stay removed.
    public static func refresh(_ kept: [Flight], now: Date) -> [Flight] {
        guard let next = kept.first(where: { $0.isSample == true && $0.number == "758" }), next.estimatedArrival < now else { return kept }
        let fresh = Dictionary(flights(now: now).map { ($0.designator, $0) }, uniquingKeysWith: { a, _ in a })
        return kept.map { f in
            guard f.isSample == true, let n = fresh[f.designator] else { return f }
            var g = f
            g.scheduledDeparture = n.scheduledDeparture; g.scheduledArrival = n.scheduledArrival; g.estimatedDeparture = n.estimatedDeparture; g.estimatedArrival = n.estimatedArrival
            g.track = n.track; g.inbound = n.inbound; g.aircraft = n.aircraft; g.arrivalGate = n.arrivalGate; g.baggage = n.baggage
            return g
        }
    }

    private static func raw(now: Date) -> [Flight] {
        func h(_ x: Double) -> Date { now.addingTimeInterval(x * 3600) }
        /// A day before or after today, at a local clock time in the departure city.
        func on(_ days: Int, _ hour: Int, _ minute: Int, _ code: String) -> Date {
            var c = Calendar(identifier: .gregorian); c.timeZone = a(code).timeZone
            return c.date(bySettingHour: hour, minute: minute, second: 0, of: now.addingTimeInterval(Double(days) * 86400))!
        }
        let next = h(3.2)
        // The inbound plane is due 55 minutes before departure but is running 48 minutes late.
        let inDep = next.addingTimeInterval(-(55 + block("DEN", "YYZ")) * 60)
        let firstDep = inDep.addingTimeInterval(-(60 + block("SFO", "DEN")) * 60)
        return [
            flight("Air Canada", "AC", "849", "LHR", "YYZ", at: h(-5.7), delay: 6, aircraft: "Boeing 787-9", tail: "C-DEMO1", gate: "B36", seat: "18A"),
            flight("Air Canada", "AC", "758", "YYZ", "SFO", at: next, aircraft: "Boeing 787-8", tail: "C-DEMO2", gate: "D31", seat: "12F",
                   inbound: [leg("AC 737", "SFO", "DEN", at: firstDep, delay: 31), leg("AC 1038", "DEN", "YYZ", at: inDep, delay: 48)], atc: 12),
            flight("United", "UA", "837", "SFO", "NRT", at: h(11.2), aircraft: "Boeing 777-300ER", tail: "N-DEMO3", gate: "G96", seat: "4K", cabin: .business),
            flight("WestJet", "WS", "706", "YVR", "YYZ", at: on(12, 15, 30, "YVR"), aircraft: "Boeing 737 MAX 8", tail: "C-DEMO4", seat: "7C"),
            flight("Icelandair", "FI", "602", "YYZ", "KEF", at: on(47, 20, 40, "YYZ"), aircraft: "Boeing 737 MAX 9", tail: "TF-DEMO", seat: "22A"),
            flight("Porter", "PD", "231", "YYZ", "YHZ", at: on(-21, 8, 15, "YYZ"), delay: 4, aircraft: "Embraer E195-E2", tail: "C-DEMO5", seat: "9A"),
            flight("Porter", "PD", "236", "YHZ", "YYZ", at: on(-18, 17, 45, "YHZ"), delay: 72, aircraft: "Embraer E195-E2", tail: "C-DEMO6", seat: "3D"),
            flight("Delta", "DL", "4920", "YYZ", "JFK", at: on(-63, 13, 20, "YYZ"), delay: 38, aircraft: "Airbus A220-100", tail: "N-DEMO7", seat: "14C"),
            flight("Delta", "DL", "1", "JFK", "LHR", at: on(-62, 19, 30, "JFK"), delay: 11, aircraft: "Airbus A330-900", tail: "N-DEMO8", seat: "31H", cabin: .premium),
            flight("British Airways", "BA", "486", "LHR", "BCN", at: on(-58, 7, 25, "LHR"), aircraft: "Airbus A320neo", tail: "G-DEMO", seat: "11F"),
            flight("Air Canada", "AC", "823", "BCN", "YUL", at: on(-49, 11, 10, "BCN"), delay: 24, aircraft: "Airbus A330-300", tail: "C-DEMO9", seat: "27K"),
            flight("Air Canada", "AC", "419", "YUL", "YYZ", at: on(-49, 19, 0, "YUL"), cancelled: true, inbound: []),
            flight("Japan Airlines", "JL", "15", "HND", "YVR", at: on(-133, 18, 20, "HND"), delay: 0, aircraft: "Boeing 787-9", tail: "JA-DEMO", seat: "5A", cabin: .business),
            flight("Air Canada", "AC", "1", "YYZ", "HND", at: on(-147, 13, 35, "YYZ"), delay: 19, aircraft: "Boeing 777-300ER", tail: "C-DEMO10", seat: "33A"),
            flight("American", "AA", "2410", "YYZ", "MIA", at: on(-290, 6, 40, "YYZ"), delay: 95, aircraft: "Boeing 737-800", tail: "N-DEMO11", seat: "16F"),
            flight("American", "AA", "1188", "MIA", "YYZ", at: on(-283, 17, 5, "MIA"), delay: 2, aircraft: "Boeing 737-800", tail: "N-DEMO12", seat: "16A"),
            // Previous year flights so year-on-year comparison and trip grouping render on screen.
            flight("Air Canada", "AC", "416", "YYZ", "YUL", at: on(-415, 16, 0, "YYZ"), delay: 10, aircraft: "Airbus A220-300", tail: "C-DEMO13", seat: "14A"),
            flight("Air France", "AF", "345", "YUL", "CDG", at: on(-415, 19, 55, "YUL"), delay: 14, aircraft: "Airbus A350-900", tail: "F-DEMO14", seat: "19K", cabin: .premium),
            flight("Air France", "AF", "356", "CDG", "YYZ", at: on(-407, 13, 50, "CDG"), delay: 0, aircraft: "Boeing 787-9", tail: "F-DEMO15", seat: "24A"),
            flight("Lufthansa", "LH", "471", "YYZ", "FRA", at: on(-535, 17, 45, "YYZ"), delay: 22, aircraft: "Airbus A340-300", tail: "D-DEMO16", seat: "28C"),
            flight("Lufthansa", "LH", "470", "FRA", "YYZ", at: on(-525, 13, 30, "FRA"), delay: 5, aircraft: "Airbus A340-300", tail: "D-DEMO17", seat: "28A"),
        ]
    }

    static func flight(_ al: String, _ code: String, _ num: String, _ o: String, _ d: String, at: Date, cancelled: Bool, inbound: [InboundLeg]) -> Flight {
        flight(al, code, num, o, d, at: at, aircraft: "Airbus A220-300", tail: "C-DEMO0", cancelled: cancelled, inbound: inbound)
    }
}
