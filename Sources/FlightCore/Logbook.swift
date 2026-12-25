import Foundation

/// Your flights, saved as one readable JSON file on this device.
public struct LogbookFile {
    struct Contents: Codable { var version = 1; var flights: [Flight] }
    public enum Failure: Error, LocalizedError {
        case newerVersion
        public var errorDescription: String? { "This logbook was saved by a newer version of Contrail." }
    }
    public let url: URL
    public init(url: URL) { self.url = url }

    public static var defaultURL: URL {
        if let p = ProcessInfo.processInfo.environment["CONTRAIL_DATA"] { return URL(fileURLWithPath: p).appendingPathComponent("logbook.json") }
        return URL.applicationSupportDirectory.appendingPathComponent("Contrail/logbook.json")
    }

    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }

    /// Returns an empty list only when no file exists. An unreadable file is an error, so it never gets overwritten by mistake.
    public func load() throws -> [Flight] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let c = try Self.decoder.decode(Contents.self, from: Data(contentsOf: url))
        guard c.version <= 1 else { throw Failure.newerVersion }
        return c.flights.map { f in // pick up corrected names and time zones for known airports
            var f = f
            f.origin = Airports.find(f.origin.code) ?? f.origin
            f.destination = Airports.find(f.destination.code) ?? f.destination
            if let origDest = f.originalDestination { f.originalDestination = Airports.find(origDest.code) ?? origDest }
            if f.estimatedArrival.timeIntervalSinceNow < -28 * 86_400 { f.live = nil }
            return f
        }
    }

    public func save(_ flights: [Flight]) throws {
        let e = Self.encoder; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(Contents(flights: flights))
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let old = try? Data(contentsOf: url), old != data { try? old.write(to: url.appendingPathExtension("backup"), options: .atomic) }
        try data.write(to: url, options: .atomic)
    }

    /// Moves an unreadable file out of the way, keeping it, and returns its new location.
    public func setAside() throws -> URL {
        let to = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try FileManager.default.moveItem(at: url, to: to)
        return to
    }
}

public enum LogbookCSV {
    static let columns = ["Date", "Airline", "Code", "Flight", "From", "To", "Departure", "Arrival Date", "Arrival", "Departure Delay", "Arrival Delay", "Aircraft", "Tail", "Seat", "Cabin", "Canceled", "Notes", "Reason", "Booking"]

    public struct ImportResult: Sendable {
        public var flights: [Flight] = []
        public var problems: [String] = []
        public var duplicates = 0
    }

    static func formatter(_ f: String, _ z: TimeZone) -> DateFormatter {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = z; d.dateFormat = f; d.isLenient = false
        return d
    }

    public static func export(_ flights: [Flight]) -> String {
        var rows = [columns.joined(separator: ",")]
        for f in flights.sorted(by: { $0.scheduledDeparture < $1.scheduledDeparture }) {
            let o = f.origin.timeZone, a = f.destination.timeZone
            let v: [String] = [
                formatter("yyyy-MM-dd", o).string(from: f.scheduledDeparture), f.airline, f.airlineCode, f.number, f.origin.code, f.destination.code,
                formatter("HH:mm", o).string(from: f.scheduledDeparture), formatter("yyyy-MM-dd", a).string(from: f.scheduledArrival),
                formatter("HH:mm", a).string(from: f.scheduledArrival), String(Int(f.departureDelayMinutes)), String(Int(f.arrivalDelayMinutes)),
                f.aircraft, f.tail, f.seat ?? "", f.knownCabin?.rawValue ?? "", f.cancelled ? "yes" : "", f.notes ?? "", f.reason?.rawValue ?? "", f.bookingCode ?? "",
            ]
            rows.append(v.map(quote).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    static func quote(_ s: String) -> String {
        s.contains { ",\"\n\r".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        let c = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        var i = c.first == "\u{FEFF}" ? 1 : 0
        while i < c.count {
            let x = c[i]
            if quoted {
                if x == "\"" { if i + 1 < c.count, c[i + 1] == "\"" { cell.append(x); i += 1 } else { quoted = false } } else { cell.append(x) }
            } else if x == "\"" { quoted = true }
            else if x == "," { row.append(cell); cell = "" }
            else if x == "\n" { row.append(cell); rows.append(row); row = []; cell = "" }
            else { cell.append(x) }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    /// Reads its own files and those of Flighty, myFlightradar24, OpenFlights and App in the Air.
    /// Needs Date (YYYY-MM-DD), Flight, From and To. Missing times are estimated from distance.
    public static func importing(_ text: String, existing: [Flight] = []) -> ImportResult {
        var out = ImportResult()
        var rows = parse(text)
        if let r = OtherLogs.convert(rows, text) { rows = r }
        guard let head = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) else { out.problems = ["The file is empty."]; return out }
        guard ["date", "flight", "from", "to"].allSatisfy(head.contains) else { out.problems = ["The first row needs Date, Flight, From and To columns."]; return out }
        func key(_ f: Flight) -> String { "\(f.airlineCode)\(f.number)|\(f.origin.code)\(f.destination.code)|\(formatter("yyyy-MM-dd", f.origin.timeZone).string(from: f.scheduledDeparture))" }
        var seen = Set(existing.map(key))
        for (n, r) in rows.enumerated().dropFirst() {
            func v(_ name: String) -> String { head.firstIndex(of: name).flatMap { $0 < r.count ? r[$0].trimmingCharacters(in: .whitespaces) : nil } ?? "" }
            guard let o = Airports.find(v("from")), let d = Airports.find(v("to")) else {
                let bad = [v("from"), v("to")].filter { Airports.find($0) == nil }.map { $0.isEmpty ? "(blank)" : $0 }
                out.problems.append("Row \(n + 1): unknown airport \(bad.joined(separator: ", "))"); continue
            }
            let time = v("departure").isEmpty ? "12:00" : v("departure")
            guard let dep = formatter("yyyy-MM-dd HH:mm", o.timeZone).date(from: "\(v("date")) \(time)") else {
                out.problems.append("Row \(n + 1): can't read the date or time"); continue
            }
            var arr = dep.addingTimeInterval(FlightTimes.typicalBlockMinutes(o, d) * 60)
            if !v("arrival").isEmpty {
                let day = v("arrival date").isEmpty ? formatter("yyyy-MM-dd", d.timeZone).string(from: arr) : v("arrival date")
                if let t = formatter("yyyy-MM-dd HH:mm", d.timeZone).date(from: "\(day) \(v("arrival"))"), t > dep { arr = t }
            }
            var code = v("code").uppercased(), num = v("flight").replacingOccurrences(of: " ", with: "").uppercased()
            if code.isEmpty, num.count > 2, Int(num) == nil { code = String(num.prefix(2)); num = String(num.dropFirst(2)) }
            let dd = Double(v("departure delay")) ?? 0
            var f = Flight(airline: v("airline").isEmpty ? code : v("airline"), airlineCode: code, number: num, origin: o, destination: d,
                           scheduledDeparture: dep, scheduledArrival: arr, departureDelay: dd, arrivalDelay: Double(v("arrival delay")) ?? dd,
                           aircraft: v("aircraft"), tail: v("tail"), seat: v("seat").isEmpty ? nil : v("seat"),
                           cabin: SeatCabin(rawValue: v("cabin").lowercased()), cancelled: ["yes", "true", "1"].contains(v("canceled").lowercased()))
            f.reason = TripReason(rawValue: v("reason").lowercased()); f.bookingCode = v("booking").isEmpty ? nil : v("booking")
            f.notes = v("notes").isEmpty ? nil : v("notes")
            if seen.insert(key(f)).inserted { out.flights.append(f) } else { out.duplicates += 1 }
        }
        return out
    }
}

public enum FlightTimes {
    public static func typicalBlockMinutes(_ o: Airport, _ d: Airport) -> Double {
        ((Geo.distanceKm(o.coordinate, d.coordinate) / 830 * 60 + 38) / 5).rounded() * 5
    }
}
