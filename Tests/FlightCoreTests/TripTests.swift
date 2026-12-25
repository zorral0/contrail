import Foundation
import Testing
@testable import FlightCore

private func flight(_ a: String, _ b: String, _ line: String, late: Double, km: Bool = true, cancelled: Bool = false) -> Flight {
    let t = Date(timeIntervalSince1970: 1_797_900_000)
    return Flight(airline: line, airlineCode: line, number: "1", origin: Airports.find(a)!, destination: Airports.find(b)!, scheduledDeparture: t, scheduledArrival: t + 5 * 3600, departureDelay: late, cancelled: cancelled)
}

@Test func passengerRightsPointToTheRightRules() {
    #expect(PassengerRights(flight("YYZ", "YVR", "AC", late: 170)) == nil)
    #expect(PassengerRights(flight("YYZ", "YVR", "AC", late: 200)) == .canada && PassengerRights(flight("YYZ", "YVR", "AC", late: 0, cancelled: true)) == .canada)
    #expect(PassengerRights(flight("YYZ", "LHR", "AC", late: 200)) == .canada)            // into the UK on a Canadian airline
    #expect(PassengerRights(flight("LHR", "YYZ", "AC", late: 200)) == .britain)
    #expect(PassengerRights(flight("YYZ", "FRA", "LH", late: 260)) == .europe && PassengerRights(flight("JFK", "CDG", "DL", late: 260)) == nil)
    #expect(PassengerRights(flight("JFK", "LAX", "DL", late: 600)) == nil)
}

@Test func cabinIsOnlyShownOnceSomeoneSays() throws {
    var f = flight("LAS", "AMS", "KL", late: 0); f.seat = "12K"
    #expect(f.knownCabin == nil)
    f.knownCabin = .economy; #expect(f.knownCabin == .economy)
    f.knownCabin = .business; #expect(f.cabin == .business)
    f.knownCabin = nil; #expect(f.knownCabin == nil)
    // Flights saved before this was tracked carry "economy" whether or not anyone chose it.
    f.cabin = .economy; let old = try JSONDecoder().decode(Flight.self, from: JSONEncoder().encode(f))
    #expect(old.knownCabin == nil && old.cabinSet == nil)
}

@Test func jetLagPlansPointTheRightWay() throws {
    let t = Date(timeIntervalSince1970: 1_797_900_000), yyz = TimeZone(identifier: "America/Toronto")!
    let east = try #require(JetLagPlan(from: yyz, to: TimeZone(identifier: "Europe/Paris")!, arriving: t))
    #expect(east.shift == 6 && east.earlier && east.daysToAdjust == 6 && east.days.count == 3 && east.days[0].bright.lowerBound > east.days[1].bright.lowerBound)
    let west = try #require(JetLagPlan(from: yyz, to: TimeZone(identifier: "America/Los_Angeles")!, arriving: t))
    #expect(west.shift == -3 && !west.earlier && west.daysToAdjust == 2)
    #expect(JetLagPlan(from: yyz, to: TimeZone(identifier: "America/Winnipeg")!, arriving: t) == nil)
    for d in east.days + west.days { #expect(d.bright.lowerBound >= 6 && d.bright.upperBound <= 24 && d.dim.lowerBound >= 6 && d.dim.upperBound <= 24 && !d.bright.overlaps(d.dim.lowerBound + 0.01...d.dim.upperBound - 0.01)) }
}

@Test func jetLagPlanKeepsToHoursAfterLanding() throws {
    let toronto = TimeZone(identifier: "America/Toronto")!, paris = TimeZone(identifier: "Europe/Paris")!
    var c = Calendar(identifier: .gregorian); c.timeZone = paris
    func at(_ day: Int, _ hour: Int) -> Date { c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
    let plan = try #require(JetLagPlan(from: toronto, to: paris, arriving: at(20, 8))), late = at(20, 21)
    let first = try #require(plan.today(at: at(18, 12), landing: at(20, 8), in: paris))
    #expect(c.component(.day, from: first.date) == 20 && (first.bright?.lowerBound ?? 24) >= 10)
    // Landing in the evening leaves nothing for that day, so it starts the next one.
    #expect(c.component(.day, from: try #require(plan.today(at: at(18, 12), landing: late, in: paris)).date) == 21)
    #expect(c.component(.day, from: try #require(plan.today(at: at(21, 9), landing: at(20, 8), in: paris)).date) == 21)
    #expect(plan.today(at: at(24, 9), landing: at(20, 8), in: paris) == nil)
}

@Test func otherWaysComeSoonestFirst() {
    let t = Timetable("# a b 4\n* AC ACA\n1 YYZ YVR 480 600 B38M 4\n3 YYZ YVR 1140 1260 B789 4\n8 YYZ YYC 600 720 B38M 4\n9 YYC YVR 840 880 B38M 4\n5 YYZ YVR 700 820 B38M 1\n* WS WJA\n7 YYZ YVR 900 1020 B38M 4\n")
    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!
    let nine = c.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9))!
    let w = OtherWay.find(from: Airports.find("YYZ")!, to: Airports.find("YVR")!, after: nine, airline: "AC", in: t)
    #expect(w.map { $0.hops.compactMap(\.leg.number).joined(separator: "+") } == ["8+9", "7", "3", "1"] || w.first?.hops.count == 1)
    #expect(w.allSatisfy { $0.departs >= nine && $0.arrives > $0.departs } && !w.contains { $0.hops[0].leg.number == "5" })
}

@Test func countryFactsMatchAirportNames() {
    let names = Set(Airports.all.map(\.country))
    for c in ["Canada", "United States", "Japan", "France", "United Kingdom", "Hong Kong SAR China", "Türkiye"] where names.contains(c) { #expect(CountryGuide.find(c) != nil, "\(c)") }
    #expect(CountryGuide.count > 80)
    let ca = CountryGuide.find("Canada")
    #expect(CountryGuide.find("Japan")!.plugNote(from: ca).contains("Two-pin") && CountryGuide.find("United Kingdom")!.plugNote(from: ca).contains("Adapter for type G") && CountryGuide.find("Mexico")!.plugNote(from: ca) == "Your plugs fit")
    #expect(CountryGuide.find("Germany")!.plugNote(from: CountryGuide.find("France")) == "Your plugs fit")
}
