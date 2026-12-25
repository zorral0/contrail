import Foundation

/// One device's copy of the flights, and when each last changed. Several devices keep theirs side by side in a folder they can all see.
/// Each writes only its own and reads the others', so two can never save over each other.
public struct SharedFlights: Codable, Sendable, Equatable {
    public struct Mark: Codable, Sendable, Equatable {
        /// When you last changed it, and when the airline or the radar last did.
        public var edited, heard: Date
        public init(edited: Date = .init(timeIntervalSince1970: 0), heard: Date = .init(timeIntervalSince1970: 0)) { self.edited = edited; self.heard = heard }
    }
    public var version = 1
    public var device, name: String
    public private(set) var flights: [Flight]
    public private(set) var marks: [String: Mark] = [:]
    /// Flights you deleted, so the others delete them too rather than bring them back.
    public private(set) var removed: [String: Date] = [:]
    public init(device: String = UUID().uuidString, name: String, flights: [Flight] = []) { self.device = device; self.name = name; self.flights = flights.filter { $0.isSample != true } }

    public static func read(_ d: Data) throws -> SharedFlights {
        let s = try LogbookFile.decoder.decode(Self.self, from: d); guard s.version <= 1 else { throw LogbookFile.Failure.newerVersion }; return s
    }
    public func data() throws -> Data { let e = LogbookFile.encoder; e.outputFormatting = .sortedKeys; return try e.encode(self) }
    /// A flight as it reads back from a file, where times are whole seconds. Without this, every start would look like a change.
    public static func plain(_ f: Flight) -> Flight { (try? LogbookFile.encoder.encode(f)).flatMap { try? LogbookFile.decoder.decode(Flight.self, from: $0) } ?? f }

    /// Works out what changed since last time, and whether you did it or the world did.
    public mutating func note(_ new: [Flight], at now: Date) {
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        let new = new.filter { $0.isSample != true }, old = Dictionary(flights.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), ids = Set(new.map(\.id))
        for f in new {
            guard let o = old[f.id] else { marks[f.key, default: .init()].edited = now; removed[f.key] = nil; continue }
            guard o != f else { continue }
            var heard = o; heard.hear(from: f, all: true)
            if heard != f || (o.live == f.live && o.track == f.track && o.outlook == f.outlook) { marks[f.key, default: .init()].edited = now }
            if o.live != f.live || o.track != f.track || o.outlook != f.outlook { marks[f.key, default: .init()].heard = now }
        }
        for f in flights where !ids.contains(f.id) { removed[f.key] = now; marks[f.key] = nil }
        flights = new
    }

    /// Everything the devices know between them. Every device works out the same answer, whatever order it reads them in.
    public func merged(with others: [SharedFlights]) -> SharedFlights {
        let all = ([self] + others).sorted { $0.device < $1.device }
        var out = self, best: [String: (flight: Flight, mark: Mark)] = [:], order: [String] = []
        out.removed = all.reduce(into: [:]) { $0.merge($1.removed) { max($0, $1) } }
        for c in all {
            for f in c.flights {
                let m = c.marks[f.key] ?? .init()
                if let b = best[f.key] { best[f.key] = Self.join(b, (f, m), same: true) } else { best[f.key] = (f, m); order.append(f.key) }
            }
        }
        // Deleted since anyone last touched it.
        for (k, d) in out.removed { if let b = best[k], b.mark.edited < d { best[k] = nil } else if best[k] != nil { out.removed[k] = nil } }
        // The same flight added on two devices is one flight.
        let together = all.map { Set($0.flights.map(\.key)) }
        for (_, keys) in Dictionary(grouping: order.filter { best[$0] != nil }, by: { best[$0]!.flight.sameness }) where keys.count > 1 {
            let keys = keys.sorted(), keep = keys[0]
            for k in keys.dropFirst() where !together.contains(where: { $0.contains(keep) && $0.contains(k) }) {
                let gone = best[k]!; best[keep] = Self.join(best[keep]!, gone, same: false); best[k] = nil
                out.removed[k] = max(gone.mark.edited, gone.mark.heard, Date(timeIntervalSince1970: 0)).addingTimeInterval(1)
            }
        }
        // Your own order first, then what's new.
        let mine = flights.map(\.key).filter { best[$0] != nil }, known = Set(mine)
        let kept = (mine + order.filter { best[$0] != nil && !known.contains($0) }).compactMap { best[$0] }
        out.flights = kept.map(\.flight); out.marks = Dictionary(kept.map { ($0.flight.key, $0.mark) }, uniquingKeysWith: { a, _ in a }).filter { $0.value != .init() }
        return out
    }

    private static func join(_ a: (flight: Flight, mark: Mark), _ b: (flight: Flight, mark: Mark), same: Bool) -> (flight: Flight, mark: Mark) {
        let (new, old) = b.mark.edited > a.mark.edited ? (b, a) : (a, b), tie = a.mark.edited == b.mark.edited
        var f = new.flight
        if old.mark.heard > new.mark.heard { f.hear(from: old.flight, all: old.mark.heard > new.mark.edited) }
        // Nobody knows which came first, so nothing you wrote on either is lost.
        if tie || !same { f.fill(from: old.flight) }
        if !same { f.id = min(a.flight.key, b.flight.key) == a.flight.key ? a.flight.id : b.flight.id }
        return (f, .init(edited: max(a.mark.edited, b.mark.edited), heard: max(a.mark.heard, b.mark.heard)))
    }
}

extension Flight {
    var key: String { id.uuidString }
    /// Takes over what the airline and the radar said, leaving what you wrote. With `all` false, also leaves gates and times you may have typed in since.
    mutating func hear(from o: Flight, all: Bool) {
        live = o.live; track = o.track; outlook = o.outlook ?? outlook; inbound = o.inbound; airTrafficDelay = o.airTrafficDelay; cancelled = o.cancelled
        estimatedDeparture = o.estimatedDeparture; estimatedArrival = o.estimatedArrival; destination = o.destination; originalDestination = o.originalDestination
        if all { scheduledDeparture = o.scheduledDeparture; scheduledArrival = o.scheduledArrival }
        if all || aircraft.isEmpty { aircraft = o.aircraft }; if all || tail.isEmpty { tail = o.tail }
        if all || gate == nil { gate = o.gate }; if all || terminal == nil { terminal = o.terminal }
        if all || arrivalGate == nil { arrivalGate = o.arrivalGate }; if all || arrivalTerminal == nil { arrivalTerminal = o.arrivalTerminal }; if all || baggage == nil { baggage = o.baggage }
    }
    mutating func fill(from o: Flight) {
        seat = seat ?? o.seat; notes = notes ?? o.notes; bookingCode = bookingCode ?? o.bookingCode; reason = reason ?? o.reason; gate = gate ?? o.gate; terminal = terminal ?? o.terminal
        arrivalGate = arrivalGate ?? o.arrivalGate; arrivalTerminal = arrivalTerminal ?? o.arrivalTerminal; baggage = baggage ?? o.baggage; live = live ?? o.live; track = track ?? o.track; outlook = outlook ?? o.outlook
        if aircraft.isEmpty { aircraft = o.aircraft }; if tail.isEmpty { tail = o.tail }
    }
}
