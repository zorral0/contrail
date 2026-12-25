import Foundation
import Testing
@testable import FlightCore

let now = Date(timeIntervalSince1970: 1_797_700_000)
func ap(_ c: String) -> Airport { Airports.find(c)! }
func make(in hours: Double = 3, aircraft: String = "Airbus A320", inboundLate: Double? = nil, gap: Double = 55, atc: Double = 0) -> Flight {
    let dep = now.addingTimeInterval(hours * 3600)
    var legs: [InboundLeg] = []
    if let l = inboundLate {
        let arr = dep.addingTimeInterval(-gap * 60)
        legs = [InboundLeg(designator: "XX 1", origin: ap("DEN"), destination: ap("YYZ"), scheduledDeparture: arr.addingTimeInterval(-200 * 60), scheduledArrival: arr, departureDelay: l)]
    }
    return Flight(airline: "Test", airlineCode: "XX", number: "2", origin: ap("YYZ"), destination: ap("SFO"), scheduledDeparture: dep,
                  scheduledArrival: dep.addingTimeInterval(330 * 60), aircraft: aircraft, inbound: legs, airTrafficDelay: atc)
}

@Test func knownDistance() { #expect(abs(Geo.distanceKm(ap("JFK").coordinate, ap("LHR").coordinate) - 5540) < 30) }

@Test func greatCircleEndpointsAndPacific() {
    let a = ap("SFO").coordinate, b = ap("NRT").coordinate
    #expect(Geo.distanceKm(Geo.interpolate(a, b, 0), a) < 0.01)
    #expect(Geo.distanceKm(Geo.interpolate(a, b, 1), b) < 0.01)
    #expect(Geo.interpolate(a, b, 0.5).latitude > 45) // arcs north instead of crossing straight over
}

@Test func positionMovesForwardOnly() {
    let f = make(in: -1); var last = -1.0
    for m in stride(from: 0.0, through: 330, by: 5) {
        let e = PositionEstimator.estimate(for: f, now: f.estimatedDeparture.addingTimeInterval(m * 60))
        #expect(e.progress >= last); #expect((0...1).contains(e.progress)); last = e.progress
    }
    #expect(last == 1)
    let mid = PositionEstimator.estimate(for: f, now: f.estimatedDeparture.addingTimeInterval(165 * 60))
    #expect((650...1000).contains(mid.speedKmh)); #expect(mid.altitudeFeet > 25_000)
}

@Test func laterInboundMeansLongerDelay() {
    let m = DelayModel(); var last = -1.0
    for late in stride(from: 0.0, through: 180, by: 30) {
        let x = m.forecast(for: make(inboundLate: late), now: now).mean
        #expect(x >= last); last = x
    }
}

@Test func inboundDelayIsPassedOnMinusSpareTime() {
    // 90 late with 55 minutes on the ground and a ~42 minute turn: roughly 65-90 late.
    let f = DelayModel().forecast(for: make(inboundLate: 90), now: now)
    #expect((60...95).contains(f.median)); #expect(f.causes.first?.kind == .lateAircraft)
}

@Test func longGroundTimeAbsorbsDelay() {
    #expect(DelayModel().forecast(for: make(inboundLate: 60, gap: 180), now: now).median < 5)
}

@Test func trafficHoldIsAttributed() {
    let f = DelayModel().forecast(for: make(atc: 70), now: now)
    #expect((50...95).contains(f.median)); #expect(f.causes.first?.kind == .airTraffic)
}

@Test func forecastIsConsistent() {
    for late in [0.0, 40, 120] {
        let m = DelayModel(), a = m.forecast(for: make(inboundLate: late, atc: 20), now: now), b = m.forecast(for: make(inboundLate: late, atc: 20), now: now)
        #expect(a.median == b.median); #expect(abs(a.buckets.reduce(0, +) - 1) < 1e-6)
        #expect(a.likelyLow <= a.median && a.median <= a.likelyHigh); #expect(a.chanceOver60 <= a.chanceOver15)
        #expect(abs(a.causes.reduce(0) { $0 + $1.minutes } - a.mean) < 3)
    }
}

@Test func departedFlightHasKnownDelay() {
    var f = make(in: -1); f.estimatedDeparture += 600
    let x = DelayModel().forecast(for: f, now: now); #expect(x.median == 10 && x.likelyHigh == 10)
}

@Test func connections() {
    let a = make(in: -2); var b = make(); b.origin = a.destination
    b.scheduledDeparture = a.scheduledArrival + 3600; b.estimatedDeparture = b.scheduledDeparture
    #expect(Connection(from: a, to: b)?.risk == .comfortable || Connection(from: a, to: b)?.risk == .tight)
    b.estimatedDeparture = a.estimatedArrival + 600
    #expect(Connection(from: a, to: b)?.risk == .missed)
}

@Test func leavePlanAddsUp() {
    let f = make(), p = LeavePlan(flight: f, travelMinutes: 40, airportMinutes: 50, cushionMinutes: 15)
    #expect(f.estimatedDeparture.timeIntervalSince(p.leaveAt) == 120 * 60)
}

@Test func search() {
    let all = SampleData.flights(now: now)
    func run(_ q: String) -> [Flight] { FlightQuery(q, now: now, flights: all).run(on: all) }
    #expect(run("from Toronto").allSatisfy { $0.origin.code == "YYZ" } && !run("from Toronto").isEmpty)
    #expect(run("YYZ to SFO").map(\.number) == ["758"])
    #expect(run("3 longest flights").count == 3)
    #expect(run("longest 1").first?.distanceKm == all.map(\.distanceKm).max())
    #expect(run("cancelled flights").map(\.number) == ["419"])
    #expect(run("delayed over 60 minutes").map(\.number).sorted() == ["236", "2410"])
    #expect(run("Delta to London").map(\.number) == ["1"])
    #expect(run("business class").count == 2)
    #expect(run("new york").count == 2)
    #expect(run("flibble").isEmpty)
    #expect(run("domestic").allSatisfy { $0.origin.country == $0.destination.country })
}

@Test func stats() {
    let s = TravelStats(SampleData.flights(now: now)); #expect(s.flights == 20); #expect(s.byMonth.reduce(0, +) == 20)
}

@Test func everyAirportLoads() {
    #expect(Airports.all.count > 5000)
    #expect(Airports.all.allSatisfy { TimeZone(identifier: $0.timeZoneID) != nil && abs($0.latitude) <= 90 && !$0.city.isEmpty })
    #expect(Airports.find("YTZ")?.city == "Toronto"); #expect(Airports.find("pns")?.timeZoneID == "America/Chicago")
    #expect(Airports.find("YYZ")?.name == "Toronto Pearson")
}

@Test func airportSuggestions() {
    #expect(Airports.suggestions(for: "lond").first?.code == "LHR")
    #expect(Airports.suggestions(for: "toronto").map(\.code).contains("YTZ"))
    #expect(Airports.suggestions(for: "zurich").first?.code == "ZRH") // typed without the accent
    #expect(Airports.suggestions(for: "heathrow").first?.code == "LHR")
    #expect(Airports.suggestions(for: "zzzz").isEmpty)
}

@Test func coastlineIsOnTheSphere() {
    #expect(Coastline.rings.count > 100)
    #expect(Coastline.rings.joined().allSatisfy { abs(($0 * $0).sum() - 1) < 1e-9 })
}

@Test func flightNumbersAreReadFromText() {
    #expect(Airlines.flight(in: "AC123")?.number == "123")
    #expect(Airlines.flight(in: "ac 0123")?.airline.name == "Air Canada")
    #expect(Airlines.flight(in: "Air Canada 758")?.airline.code == "AC")
    #expect(Airlines.flight(in: "B6416").map { "\($0.airline.code) \($0.number)" } == "B6 416")
    #expect(Airlines.flight(in: "UAL 837")?.airline.code == "UA")
    #expect(Airlines.flight(in: "YYZ") == nil)
    #expect(Airlines.suggestions(for: "west").first?.code == "WS")
    #expect(Set(Airlines.all.map(\.code)).count == Airlines.all.count)
}

@Test func typedDaysAreUnderstood() {
    var c = Calendar(identifier: .gregorian); c.timeZone = .gmt
    let now = c.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 15))! // a Saturday
    func day(_ s: String) -> String? { DayText.parse(s, now: now, calendar: c).map { let p = c.dateComponents([.year, .month, .day], from: $0); return "\(p.year!)-\(p.month!)-\(p.day!)" } }
    #expect(day("today") == "2026-12-19"); #expect(day("tom") == "2026-12-20"); #expect(day("Friday") == "2026-12-25"); #expect(day("sat") == "2026-12-19")
    #expect(day("1/5") == "2027-1-5"); #expect(day("10/5") == "2026-10-5"); #expect(day("Dec 3") == "2026-12-3"); #expect(day("3 Dec 2024") == "2024-12-3"); #expect(day("25/12") == "2026-12-25")
    #expect(day("2025-03-04") == "2025-3-4"); #expect(day("2/30") == nil); #expect(day("hello") == nil)
}

@Test func publishedDelayWithoutLateInboundIsAirline() {
    let m = DelayModel()
    var noInbound = make(); noInbound.estimatedDeparture = noInbound.scheduledDeparture.addingTimeInterval(60 * 60)
    let f1 = m.forecast(for: noInbound, now: now)
    #expect(f1.causes.first?.kind == .airline)
    #expect(!f1.causes.contains { $0.kind == .lateAircraft })

    var onTimeInbound = make(inboundLate: 0, gap: 90); onTimeInbound.estimatedDeparture = onTimeInbound.scheduledDeparture.addingTimeInterval(60 * 60)
    let f2 = m.forecast(for: onTimeInbound, now: now)
    #expect(f2.causes.first?.kind == .airline)
    #expect(!f2.causes.contains { $0.kind == .lateAircraft })

    var lateInbound = make(inboundLate: 90, gap: 55); lateInbound.estimatedDeparture = lateInbound.scheduledDeparture.addingTimeInterval(60 * 60)
    let f3 = m.forecast(for: lateInbound, now: now)
    #expect(f3.causes.first?.kind == .lateAircraft)
}

@Test func delayOutcomeLogRecordsArrivedRealFlightsOnly() {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("contrail-outcomes-\(UUID())/delay-outcomes.json")
    let log = DelayOutcomeLog(url: url)

    var arrived = make(in: -8); arrived.live = LiveStatus(id: "arr-1", checked: now); arrived.live?.reachedGate = arrived.scheduledArrival
    arrived.estimatedDeparture = arrived.scheduledDeparture.addingTimeInterval(25 * 60)
    arrived.estimatedArrival = arrived.scheduledArrival.addingTimeInterval(20 * 60)

    let first = log.record(flight: arrived, now: now)
    #expect(first != nil && first?.actualDepartureDelay == 25 && first?.actualArrivalDelay == 20)
    // Nothing was forecast before it left, so none is made up now that the answer is known.
    #expect(first?.forecast == nil)
    #expect(log.load().count == 1)
    // Deduplicates by flight ID.
    #expect(log.record(flight: arrived, now: now) == nil)
    #expect(log.load().count == 1)

    // Ignores sample, cancelled, and scheduled flights.
    var sample = make(in: -8); sample.isSample = true
    #expect(log.record(flight: sample, now: now) == nil)
    var cancelled = make(in: -8); cancelled.cancelled = true
    #expect(log.record(flight: cancelled, now: now) == nil)
    // A forecast kept beforehand stays as it was, whatever happened next.
    var soon = make(in: 2); #expect(Outlook.due(soon, now: now)); soon.outlook = Outlook(soon, now: now); #expect(!Outlook.due(soon, now: now))
    let said = soon.outlook; soon.live = LiveStatus(id: "later", checked: now + 9 * 3600); soon.live?.reachedGate = now + 8 * 3600; soon.estimatedDeparture += 7200
    #expect(log.record(flight: soon, now: now + 9 * 3600)?.forecast == said && log.load().count == 2)
    let upcoming = make(in: 4)
    #expect(log.record(flight: upcoming, now: now) == nil)
    #expect(log.load().count == 2)
}

@Test func sampleDataCoversTwoYearsAndTrips() {
    let cal = Calendar.current
    let all = SampleData.flights(now: now)
    let past = all.filter { $0.scheduledDeparture < now && !$0.cancelled }
    let thisYear = cal.component(.year, from: now)
    let cut = cal.date(byAdding: .year, value: -1, to: now)!
    let years = Set(past.map { cal.component(.year, from: $0.scheduledDeparture) })
    #expect(years.count >= 2)
    #expect(past.contains { cal.component(.year, from: $0.scheduledDeparture) == thisYear - 1 && $0.scheduledDeparture <= cut })
    #expect(Trips.group(past).contains { $0.count > 1 })
}

@Test func searchHandlesAircraftTailsAndRoutes() {
    let all = SampleData.flights(now: now)
    func run(_ q: String) -> [Flight] { FlightQuery(q, now: now, flights: all).run(on: all) }
    #expect(run("Boeing 737 MAX 8").map(\.number) == ["706"])
    #expect(run("C-DEMO1").map(\.number) == ["849"])
    #expect(run("YYZ – SFO").map(\.number) == ["758"])
    #expect(!run("Air Canada").isEmpty && run("Air Canada").allSatisfy { $0.airlineCode == "AC" })
}

@Test func geoRibbonBuildsClosedPolygonOfExpectedWidth() {
    let a = GeoPoint(latitude: 43.67, longitude: -79.64)
    let b = GeoPoint(latitude: 43.68, longitude: -79.61)
    let poly = Geo.ribbon(along: [a, b], widthMeters: 60)
    #expect(poly.count == 4)
    let widthMeters = Geo.distanceKm(poly[0], poly[3]) * 1000
    #expect(abs(widthMeters - 60) < 3)
}

@Test func airportLayoutParsesOverpassRunwaysAndTerminals() {
    let json = """
    {"elements":[
      {"type":"node","id":1,"lat":43.67,"lon":-79.65},
      {"type":"node","id":2,"lat":43.68,"lon":-79.61},
      {"type":"node","id":10,"lat":43.680,"lon":-79.615},
      {"type":"node","id":11,"lat":43.680,"lon":-79.610},
      {"type":"node","id":12,"lat":43.684,"lon":-79.610},
      {"type":"node","id":13,"lat":43.684,"lon":-79.615},
      {"type":"node","id":20,"lat":43.675,"lon":-79.625},
      {"type":"node","id":21,"lat":43.675,"lon":-79.620},
      {"type":"node","id":22,"lat":43.678,"lon":-79.620},
      {"type":"node","id":23,"lat":43.678,"lon":-79.625},
      {"type":"way","id":100,"nodes":[1,2],"tags":{"aeroway":"runway","ref":"05/23","width":"60"}},
      {"type":"way","id":200,"nodes":[10,11,12,13,10],"tags":{"aeroway":"terminal","name":"Terminal 1"}},
      {"type":"way","id":301,"nodes":[20,21,22]},
      {"type":"way","id":302,"nodes":[22,23,20]},
      {"type":"relation","id":400,"tags":{"type":"multipolygon","aeroway":"terminal","name":"Terminal 3"},"members":[
        {"type":"way","ref":301,"role":"outer"},
        {"type":"way","ref":302,"role":"outer"}
      ]}
    ]}
    """
    let layout = AirportLayout.parseOverpass(Data(json.utf8), code: "YYZ")
    #expect(layout != nil)
    #expect(layout?.runways.count == 1 && layout?.runways[0].ref == "05/23" && layout?.runways[0].widthMeters == 60)
    #expect(layout?.terminals.count == 2)
    let labels = Set(layout?.terminals.compactMap(\.shortLabel) ?? [])
    #expect(labels == ["T1", "T3"])
}

@Test func bundledAirportLayoutsHaveRunwaysAndTerminals() {
    for code in ["YYZ", "SFO", "LHR", "YVR", "JFK"] {
        let layout = AirportLayout.bundled(code)
        #expect(layout != nil, "Missing bundled layout for \(code)")
        #expect(!(layout?.runways.isEmpty ?? true), "No runways for \(code)")
        #expect(!(layout?.terminals.isEmpty ?? true), "No terminals for \(code)")
    }
}
