import Foundation
import Testing
@testable import FlightCore

@Suite struct SharedFlightsTests {
    let t0 = Date(timeIntervalSince1970: 1_797_000_000)
    func flight(_ n: String, day: Double = 0, id: UUID = UUID()) -> Flight {
        let d = t0.addingTimeInterval(day * 86_400)
        return Flight(id: id, airline: "Air Canada", airlineCode: "AC", number: n, origin: Airports.find("YYZ")!, destination: Airports.find("YVR")!, scheduledDeparture: d, scheduledArrival: d.addingTimeInterval(18_000))
    }
    func two(_ f: [Flight]) -> (SharedFlights, SharedFlights) { (SharedFlights(device: "a", name: "Mac", flights: f), SharedFlights(device: "b", name: "iPhone", flights: f)) }

    @Test func changesTravelBothWays() {
        let one = flight("101"), two2 = flight("103", day: 1); var (mac, phone) = two([one, two2])
        var seated = one; seated.seat = "7A"; mac.note([seated, two2], at: t0)
        let new = flight("105", day: 2); phone.note([one, two2, new], at: t0.addingTimeInterval(5))
        let m = mac.merged(with: [phone]), p = phone.merged(with: [mac])
        #expect(m.flights.count == 3); #expect(Set(m.flights) == Set(p.flights)); #expect(p.flights.first { $0.id == one.id }?.seat == "7A")
        #expect(m.merged(with: [phone, p]).flights == m.flights)
    }
    @Test func deletedStaysDeleted() {
        let one = flight("101"), other = flight("103", day: 1); var (mac, phone) = two([one, other])
        phone.note([other], at: t0)
        mac = mac.merged(with: [phone]); #expect(mac.flights.map(\.id) == [other.id])
        // An old copy on a third device doesn't bring it back.
        #expect(mac.merged(with: [SharedFlights(device: "c", name: "iPad", flights: [one, other])]).flights.map(\.id) == [other.id])
        // Changing it after it was deleted elsewhere keeps it.
        var late = SharedFlights(device: "c", name: "iPad", flights: [one, other]); var kept = one; kept.notes = "Window"; late.note([kept, other], at: t0.addingTimeInterval(60))
        #expect(mac.merged(with: [late]).flights.count == 2)
    }
    @Test func seatSurvivesALaterRadarFix() {
        let one = flight("101"); var (mac, phone) = two([one])
        var seated = one; seated.seat = "7A"; phone.note([seated], at: t0)
        var late = one; late.live = LiveStatus(id: "x", checked: t0.addingTimeInterval(30)); late.estimatedArrival += 3600; late.gate = "B22"; mac.note([late], at: t0.addingTimeInterval(30))
        for f in [mac.merged(with: [phone]).flights[0], phone.merged(with: [mac]).flights[0]] { #expect(f.seat == "7A"); #expect(f.gate == "B22"); #expect(f.estimatedArrival == late.estimatedArrival) }
    }
    @Test func newerEditKeepsItsGateAndStillLearnsTheLanding() {
        let one = flight("101"); var (mac, phone) = two([one])
        var landed = one; landed.live = LiveStatus(id: "x", checked: t0); landed.estimatedArrival += 1800; landed.gate = "B22"; mac.note([landed], at: t0)
        var typed = one; typed.gate = "C3"; typed.notes = "Moved"; phone.note([typed], at: t0.addingTimeInterval(60))
        let f = mac.merged(with: [phone]).flights[0]; #expect(f.gate == "C3"); #expect(f.notes == "Moved"); #expect(f.live != nil); #expect(f.estimatedArrival == landed.estimatedArrival)
    }
    @Test func sameFlightAddedTwiceIsOne() {
        var a = flight("101"), b = flight("101"); a.seat = "7A"; b.bookingCode = "QWERTY"
        let mac = SharedFlights(device: "a", name: "Mac", flights: [a]), phone = SharedFlights(device: "b", name: "iPhone", flights: [b])
        let m = mac.merged(with: [phone]), p = phone.merged(with: [mac])
        #expect(m.flights.count == 1); #expect(m.flights == p.flights); #expect(m.flights[0].seat == "7A"); #expect(m.flights[0].bookingCode == "QWERTY")
        #expect(p.merged(with: [m]).flights == m.flights)
    }
    @Test func examplesStayHome() { var x = flight("101"); x.isSample = true; #expect(SharedFlights(name: "Mac", flights: [x]).flights.isEmpty) }
    @Test func survivesTheFile() throws {
        var s = SharedFlights(device: "a", name: "Mac", flights: [flight("101")]); s.note([flight("103")], at: t0); #expect(try SharedFlights.read(s.data()) == s)
    }
}
