import Foundation

/// Someone whose flights you follow. Kept apart from your own logbook, so their trips never count toward your passport.
public struct Friend: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID, name: String
    /// Picks the color of their badge.
    public var tint: Int
    public var flights: [Flight]
    public init(id: UUID = UUID(), name: String, tint: Int, flights: [Flight] = []) { self.id = id; self.name = name; self.tint = tint; self.flights = flights }

    public var initials: String {
        let w = name.split(separator: " ").filter { $0.first?.isLetter == true }
        return (w.count > 1 ? [w[0], w[w.count - 1]] : Array(w.prefix(1))).compactMap(\.first).map { String($0).uppercased() }.joined()
    }
    public var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

/// Your friends and their flights, in a file of their own beside the logbook.
public struct FriendsFile {
    struct Contents: Codable { var version = 1; var friends: [Friend] }
    public let url: URL
    public init(url: URL = LogbookFile.defaultURL.deletingLastPathComponent().appendingPathComponent("friends.json")) { self.url = url }

    public func load() throws -> [Friend] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        let c = try d.decode(Contents.self, from: Data(contentsOf: url))
        guard c.version <= 1 else { throw LogbookFile.Failure.newerVersion }
        return c.friends.map { f in
            var f = f
            // The same housekeeping as your own flights: live answers go after four weeks.
            f.flights = f.flights.map { x in var x = x; if x.estimatedArrival.timeIntervalSinceNow < -28 * 86_400 { x.live = nil }; return x }
            return f
        }
    }
    public func save(_ friends: [Friend]) throws {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(Contents(friends: friends)).write(to: url, options: .atomic)
    }
}

extension Flight {
    /// What's safe to pass on: the flight itself. Never the booking code, seat, notes or anything bought from FlightAware.
    public var shareText: String {
        func day(_ d: Date, _ z: TimeZone) -> String { LogbookCSV.formatter("EEE d MMM yyyy", z).string(from: d) }
        func time(_ d: Date, _ z: TimeZone) -> String { LogbookCSV.formatter("HH:mm", z).string(from: d) }
        return "\(airlineCode) \(number)\n\(origin.city) (\(origin.code)) to \(destination.city) (\(destination.code))\n\(day(scheduledDeparture, origin.timeZone))\nDeparts \(time(scheduledDeparture, origin.timeZone)), arrives \(time(scheduledArrival, destination.timeZone))"
    }
}
