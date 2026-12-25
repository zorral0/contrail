import FlightCore
import SwiftUI

/// The timetable and route list the app carries, read off the main thread the first time they're wanted.
@MainActor @Observable final class Schedules {
    static let shared = Schedules()
    private(set) var table = Timetable.empty
    private(set) var book = RouteBook("")
    @ObservationIgnored private var days: [String: AirportDay?] = [:]
    @ObservationIgnored private var started = false
    func load() {
        guard !started else { return }; started = true
        Task {
            func read(_ n: String) -> Data? { Bundle.main.resourceURL.flatMap { try? Data(contentsOf: $0.appending(path: "Data/\(n).z")) } }
            let a = read("Timetable"), b = read("Routes")
            if let t = await Task.detached(priority: .userInitiated, operation: { a.flatMap(Timetable.init(packed:)) }).value { table = t; days = [:] }
            if let r = await Task.detached(priority: .utility, operation: { b.flatMap(RouteBook.init(packed:)) }).value { book = r }
        }
    }
    func busy(_ code: String) -> Int { table.airports[code]?.departures ?? 0 }
    /// A normal day at an airport, worked out once.
    func day(_ code: String) -> AirportDay? { guard table.days > 0 else { load(); return nil }; if let d = days[code] { return d }; let d = AirportDay(code, in: table); days[code] = .some(d); return d }
    /// Everywhere a flight number goes: with usual times first, then routes known without them.
    func legs(_ airline: String, _ number: String) -> [Timetable.Leg] {
        let timed = table.legs(airline, number); guard timed.isEmpty else { return timed }
        return book.routes(airline, number).map { .init(airline: airline, flownBy: "", number: number, from: $0.from, to: $0.to, departs: -1, arrives: -1, type: "", days: 0) }
    }
}
