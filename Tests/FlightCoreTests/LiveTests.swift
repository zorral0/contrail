import Foundation
import Testing
@testable import FlightCore

private func date(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }
private let reply = """
{"links":null,"num_pages":1,"flights":[
 {"ident":"ACA123","ident_iata":"AC123","fa_flight_id":"ACA123-1","operator_iata":"AC","flight_number":"123","registration":"C-FGDT","inbound_fa_flight_id":"ACA9-1","aircraft_type":"B38M","status":"Scheduled / Delayed","cancelled":false,"diverted":false,
  "origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"CYVR","code_iata":"YVR"},"gate_origin":"D31","gate_destination":null,"terminal_origin":"1","terminal_destination":"M","baggage_claim":"24",
  "scheduled_out":"2026-12-20T14:00:00Z","estimated_out":"2026-12-20T14:25:00Z","actual_out":null,"scheduled_off":"2026-12-20T14:15:00Z","estimated_off":"2026-12-20T14:40:00Z","actual_off":null,
  "scheduled_on":"2026-12-20T19:00:00Z","estimated_on":"2026-12-20T19:20:00Z","actual_on":null,"scheduled_in":"2026-12-20T19:10:00Z","estimated_in":"2026-12-20T19:30:00Z","actual_in":null},
 {"ident":"ACA123","ident_iata":"AC123","fa_flight_id":"ACA123-0","cancelled":true,"status":"Result unknown","origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"CYVR","code_iata":"YVR"},
  "scheduled_out":null,"scheduled_off":"2026-12-19T14:15:00Z","actual_off":"2026-12-19T14:35:00Z","scheduled_on":"2026-12-19T19:00:00Z","actual_on":"2026-12-19T19:05:00Z","scheduled_in":null}
]}
"""
private func flight(_ o: String = "YYZ", _ d: String = "YVR", out: String = "2026-12-20T14:00:00Z", hours: Double = 5) -> Flight {
    Flight(airline: "Air Canada", airlineCode: "AC", number: "123", origin: Airports.find(o)!, destination: Airports.find(d)!, scheduledDeparture: date(out), scheduledArrival: date(out).addingTimeInterval(hours * 3600))
}

@Test func liveAnswersFillInTheFlight() throws {
    let all = try AeroAPI.decoder.decode(AeroFlight.List.self, from: Data(reply.utf8)).flights
    var f = flight(out: "2026-12-20T13:30:00Z"); f.seat = "12A"; f.arrivalGate = "C50"
    let best = try #require(AeroFlight.best(all, for: f)); #expect(best.faFlightId == "ACA123-1")
    let now = date("2026-12-20T14:10:00Z"); best.apply(to: &f, now: now)
    #expect(f.departureDelayMinutes == 25 && f.arrivalDelayMinutes == 20)
    #expect(f.gate == "D31" && f.baggage == "24" && f.aircraft == "Boeing 737 MAX 8" && f.tail == "C-FGDT")
    #expect(f.seat == "12A" && f.arrivalGate == "C50") // what you typed survives a blank answer
    #expect(f.takeoff == date("2026-12-20T14:40:00Z"))
    // Still at the gate past its time, because nothing says it has left.
    #expect(f.phase(at: date("2026-12-20T14:30:00Z")) == .scheduled)
    f.live?.tookOff = date("2026-12-20T14:45:00Z"); #expect(f.phase(at: date("2026-12-20T14:50:00Z")) == .airborne)
    // An old answer stops overruling the clock.
    #expect(f.phase(at: date("2026-12-21T14:30:00Z")) == .arrived)
}
@Test func runwayTimesStandInForGateTimes() throws {
    let all = try AeroAPI.decoder.decode(AeroFlight.List.self, from: Data(reply.utf8)).flights
    let f = try #require(all[1].flight(as: Airlines.find("AC")!, number: "123", now: date("2026-12-19T20:00:00Z")))
    #expect(f.departureDelayMinutes == 20 && f.arrivalDelayMinutes == 5)
    #expect(!f.cancelled) // "no longer tracked" isn't the same as canceled
}
@Test func checksComeOftenOnlyWhenItMatters() {
    let f = flight(), d = f.scheduledDeparture
    #expect(f.checkInterval(at: d - 5 * 86_400) == nil)
    #expect(f.checkInterval(at: d - 10 * 3600) == 10_800)
    #expect(f.checkInterval(at: d - 600) == 600 && f.checkInterval(at: d + 3600) == 600)
    var done = f; done.live = LiveStatus(id: "x", checked: d); done.live?.reachedGate = f.scheduledArrival; done.baggage = "4"
    #expect(done.checkInterval(at: f.scheduledArrival + 60) == nil)
    var made = f; made.isSample = true; #expect(made.checkInterval(at: d) == nil)
}
@Test func budgetStartsOverEachMonth() {
    var b = Budget(); let dec = date("2026-12-20T00:00:00Z"), jan = date("2027-01-01T00:10:00Z")
    b.add(4, dec); b.learn(3, dec); #expect(abs(b.left(dec) - 0.5) < 1e-9)
    b.learn(9, dec); #expect(b.left(dec) == 0); #expect(b.left(jan) == Budget.limit)
}
@Test func tripsJoinConnectionsOnly() {
    let a = flight("LHR", "YYZ", out: "2026-12-20T09:00:00Z", hours: 8), other = flight("YUL", "YVR", out: "2026-12-20T12:00:00Z"), b = flight("YYZ", "SFO", out: "2026-12-20T19:00:00Z")
    #expect(Trips.group([b, other, a]).map { $0.map(\.origin.code) } == [["LHR", "YYZ"], ["YUL"]])
    // Out in the morning and home at night is two flights.
    #expect(Trips.group([flight("YYZ", "YUL", out: "2026-12-20T12:00:00Z", hours: 1), flight("YUL", "YYZ", out: "2026-12-20T22:00:00Z", hours: 1)]).count == 2)
}
@Test func radarPositionMovesTheAircraft() {
    var f = flight(); let now = f.scheduledDeparture + 2 * 3600
    f.live = LiveStatus(id: "x", checked: now); f.live?.tookOff = f.scheduledDeparture + 900
    let p = Geo.interpolate(f.origin.coordinate, f.destination.coordinate, 0.3)
    f.live?.position = .init(point: p, heading: 290, altitudeFeet: 36_000, speedKmh: 800, at: now - 600)
    let e = PositionEstimator.estimate(for: f, now: now)
    #expect(e.altitudeFeet == 36_000 && e.progress > 0.32 && e.progress < 0.36)
}

/// Answers in place of FlightAware, so nothing leaves this computer.
private final class Stub: URLProtocol {
    override class func canInit(with r: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func stopLoading() {}
    override func startLoading() {
        let ok = request.value(forHTTPHeaderField: "x-apikey") == "good", path = request.url!.path
        let body = path.hasSuffix("usage") ? #"{"total_cost":1.25,"total_calls":3}"# : path.contains("/flights/") ? reply : "{}"
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: ok ? 200 : 401, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
}
private actor Purse { var left: Double, paid = 0.0; init(_ l: Double) { left = l }; func pay(_ c: Double) { paid += c; left -= c } }
private func service(_ key: String, _ purse: Purse) -> AeroAPI {
    let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Stub.self]
    return AeroAPI(key: key, session: URLSession(configuration: c), left: { await purse.left }, paid: { await purse.pay($0) })
}
@Test func wrongKeysAreRefused() async throws {
    await #expect(throws: AeroAPI.Failure.badKey) { try await service("bad", Purse(1)).usage(since: .now) }
    #expect(try await service("good", Purse(1)).usage(since: .now) == 1.25)
}
@Test func spendingStopsAtTheLimit() async throws {
    let p = Purse(0.007), a = service("good", p)
    #expect(try await a.flight(id: "ACA123-1").faFlightId == "ACA123-1"); #expect(await p.paid == 0.005)
    await #expect(throws: AeroAPI.Failure.spent) { try await a.flight(id: "ACA123-1") }
    #expect(await p.paid == 0.005)
}

/// What one flight costs from two days out until the bags arrive, with the app open throughout.
private func cost(hours: Double) -> Double {
    var f = flight(hours: hours), spent = 0.0, now = f.scheduledDeparture - 48 * 3600
    let off = f.scheduledDeparture + 900, on = f.scheduledArrival - 480
    while now < f.scheduledArrival + 3600 {
        if f.needsCheck(at: now) {
            spent += 0.005
            var l = f.live ?? LiveStatus(id: "x", checked: now); l.checked = now; l.inboundID = "y"; l.estimatedLanding = on
            if now >= f.scheduledDeparture { l.leftGate = f.scheduledDeparture }
            if now >= off { l.tookOff = off }
            if now >= on { l.landed = on }
            if now >= f.scheduledArrival { l.reachedGate = f.scheduledArrival; f.baggage = "4" }
            f.live = l
            if f.wantsPosition(at: now) { spent += 0.01; f.live?.positionChecked = now }
            if f.wantsInbound(at: now) { spent += 0.01; f.live?.inboundChecked = now } // two lookups, until that plane leaves
            if f.wantsDelays(at: now) { spent += 0.01; f.live?.delaysChecked = now }
        }
        now += 60
    }
    return spent
}
@Test func flightsStayCheap() {
    let c = [1.0, 5, 13].map(cost); print("COST", c)
    #expect(c[0] < 0.45 && c[1] < 0.6 && c[2] < 0.8)
}
@Test func cruiseIsQuietButLandingIsNot() {
    var f = flight(hours: 8); let off = f.scheduledDeparture + 900
    f.live = LiveStatus(id: "x", checked: off); f.live?.tookOff = off
    #expect(f.checkInterval(at: off + 600) == 600)
    #expect(f.checkInterval(at: off + 3 * 3600) == 2400)
    #expect(f.checkInterval(at: f.scheduledArrival - 3600) == 600)
}

/// Records outgoing requests and serves scripted responses for AeroAPI tests.
private final class RecorderStub: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?
    nonisolated(unsafe) static var seen: [URL] = []
    override class func canInit(with r: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func stopLoading() {}
    override func startLoading() {
        if let u = request.url { Self.seen.append(u) }
        let (code, body) = Self.handler?(request) ?? (404, "{}")
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
}
private func recordedService(_ purse: Purse) -> AeroAPI {
    let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [RecorderStub.self]
    return AeroAPI(key: "good", session: URLSession(configuration: c), left: { await purse.left }, paid: { await purse.pay($0) })
}

@Suite(.serialized) struct RecordedAeroAPITests {
    @Test func destinationDelayOnlyFetchedInFlight() async throws {
        let p = Purse(5), api = recordedService(p)
        let dep = date("2026-12-20T14:00:00Z")
        var sched = flight(out: "2026-12-20T14:00:00Z", hours: 5)
        sched.live = LiveStatus(id: "ACA123-1", checked: dep - 7200)
        let schedJSON = """
        {"num_pages":1,"flights":[{"ident":"ACA123","ident_iata":"AC123","fa_flight_id":"ACA123-1","operator_iata":"AC","flight_number":"123","cancelled":false,"diverted":false,"status":"Scheduled",
         "origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"CYVR","code_iata":"YVR"},
         "scheduled_out":"2026-12-20T14:00:00Z","estimated_out":"2026-12-20T14:00:00Z","scheduled_in":"2026-12-20T19:00:00Z","estimated_in":"2026-12-20T19:00:00Z"}]}
        """
        let delayJSON = #"{"delay_secs":1200,"reasons":[{"reason":"weather"}]}"#
        RecorderStub.seen = []
        RecorderStub.handler = { req in
            if req.url!.path.hasSuffix("/delays") { return (200, delayJSON) }
            return (200, schedJSON)
        }
        let pre = try await api.refresh(sched, now: dep - 1800)
        let preDelays = RecorderStub.seen.filter { $0.path.hasSuffix("/delays") }.map(\.path)
        #expect(preDelays == ["/aeroapi/airports/YYZ/delays"])
        #expect(pre.live?.originDelay?.minutes == 20 && pre.live?.destinationDelay == nil)

        // In-flight within 2h of landing fetches destination delay only.
        let airJSON = """
        {"num_pages":1,"flights":[{"ident":"ACA123","ident_iata":"AC123","fa_flight_id":"ACA123-1","operator_iata":"AC","flight_number":"123","cancelled":false,"diverted":false,"status":"En Route",
         "origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"CYVR","code_iata":"YVR"},
         "scheduled_out":"2026-12-20T14:00:00Z","actual_out":"2026-12-20T14:00:00Z","actual_off":"2026-12-20T14:15:00Z","scheduled_in":"2026-12-20T19:00:00Z","estimated_in":"2026-12-20T19:00:00Z"}]}
        """
        var airborne = sched; airborne.live?.delaysChecked = nil; airborne.live?.positionChecked = dep + 4 * 3600
        RecorderStub.seen = []
        RecorderStub.handler = { req in
            if req.url!.path.hasSuffix("/delays") { return (200, delayJSON) }
            return (200, airJSON)
        }
        let inflight = try await api.refresh(airborne, now: dep + 4 * 3600)
        let airDelays = RecorderStub.seen.filter { $0.path.hasSuffix("/delays") }.map(\.path)
        #expect(airDelays == ["/aeroapi/airports/YVR/delays"])
        #expect(inflight.live?.destinationDelay?.minutes == 20)
    }

    @Test func scheduleRetriesWithCodesharesOnlyWhenEmpty() async throws {
        let p = Purse(5), api = recordedService(p)
        let schedHit = #"{"num_pages":1,"scheduled":[{"ident":"ACA123","ident_iata":"AC123","aircraft_type":"B38M","origin_iata":"YYZ","destination_iata":"YVR","scheduled_out":"2026-12-28T14:00:00Z","scheduled_in":"2026-12-28T19:00:00Z"}]}"#
        let day = date("2026-12-28T12:00:00Z")

        // Case 1: empty on false -> retries with true and returns result.
        RecorderStub.seen = []
        RecorderStub.handler = { req in
            if req.url!.query?.contains("include_codeshares=true") == true { return (200, schedHit) }
            return (200, #"{"num_pages":1,"scheduled":[]}"#)
        }
        let retried = try await api.find(from: Airports.find("YYZ")!, to: Airports.find("YVR")!, day: day)
        #expect(retried.count == 1)
        #expect(RecorderStub.seen.count == 2)
        #expect(RecorderStub.seen[0].query?.contains("include_codeshares=false") == true)
        #expect(RecorderStub.seen[1].query?.contains("include_codeshares=true") == true)

        // Case 2: non-empty on false -> no retry.
        RecorderStub.seen = []
        RecorderStub.handler = { _ in (200, schedHit) }
        let direct = try await api.find(from: Airports.find("YYZ")!, to: Airports.find("YVR")!, day: day)
        #expect(direct.count == 1)
        #expect(RecorderStub.seen.count == 1)
        #expect(RecorderStub.seen[0].query?.contains("include_codeshares=false") == true)
    }
}

@Test func arrivalBeforeDepartureFallsBackToBlockTime() throws {
    let badJSON = """
    {"num_pages":1,"flights":[{"ident":"ACA123","ident_iata":"AC123","fa_flight_id":"ACA123-1","operator_iata":"AC","flight_number":"123","registration":"C-TEST","gate_origin":"D99","cancelled":false,"diverted":false,"status":"Delayed",
     "origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"CYVR","code_iata":"YVR"},
     "scheduled_out":"2026-12-20T14:00:00Z","estimated_out":"2026-12-20T20:00:00Z","scheduled_in":"2026-12-20T19:00:00Z","estimated_in":"2026-12-20T19:00:00Z"}]}
    """
    let af = try #require(try AeroAPI.decoder.decode(AeroFlight.List.self, from: Data(badJSON.utf8)).flights.first)
    var f = flight(out: "2026-12-20T14:00:00Z", hours: 5)
    af.apply(to: &f, now: date("2026-12-20T14:10:00Z"))
    #expect(f.estimatedDeparture == date("2026-12-20T20:00:00Z"))
    #expect(f.estimatedArrival == date("2026-12-21T01:00:00Z"))
    #expect(f.gate == "D99" && f.tail == "C-TEST" && f.live?.id == "ACA123-1")
}

@Test func diversionRecordsAndRestoresOriginalDestination() throws {
    let divJSON = """
    {"num_pages":1,"flights":[{"ident":"ACA758","ident_iata":"AC758","fa_flight_id":"ACA758-1","operator_iata":"AC","flight_number":"758","cancelled":false,"diverted":true,"status":"Diverted",
     "origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"KOAK","code_iata":"OAK"},
     "scheduled_out":"2026-12-20T14:00:00Z","estimated_out":"2026-12-20T14:00:00Z","scheduled_in":"2026-12-20T19:00:00Z","estimated_in":"2026-12-20T19:30:00Z"}]}
    """
    let backJSON = """
    {"num_pages":1,"flights":[{"ident":"ACA758","ident_iata":"AC758","fa_flight_id":"ACA758-1","operator_iata":"AC","flight_number":"758","cancelled":false,"diverted":false,"status":"Arrived",
     "origin":{"code":"CYYZ","code_iata":"YYZ"},"destination":{"code":"KSFO","code_iata":"SFO"},
     "scheduled_out":"2026-12-20T14:00:00Z","estimated_out":"2026-12-20T14:00:00Z","scheduled_in":"2026-12-20T19:00:00Z","estimated_in":"2026-12-20T19:00:00Z"}]}
    """
    let div = try #require(try AeroAPI.decoder.decode(AeroFlight.List.self, from: Data(divJSON.utf8)).flights.first)
    var f = flight("YYZ", "SFO")
    div.apply(to: &f, now: date("2026-12-20T16:00:00Z"))
    #expect(f.destination.code == "OAK" && f.originalDestination?.code == "SFO" && f.live?.diverted == true)

    let back = try #require(try AeroAPI.decoder.decode(AeroFlight.List.self, from: Data(backJSON.utf8)).flights.first)
    back.apply(to: &f, now: date("2026-12-20T19:30:00Z"))
    #expect(f.destination.code == "SFO" && f.originalDestination == nil && f.live?.diverted == false)
}

@Test func mergeLivePreservesConcurrentUserEdits() {
    let base = flight("YYZ", "YVR")
    var updated = base
    updated.estimatedDeparture = base.scheduledDeparture.addingTimeInterval(1800)
    updated.estimatedArrival = base.scheduledArrival.addingTimeInterval(1800)
    updated.gate = "D42"; updated.tail = "C-NEW1"
    updated.live = LiveStatus(id: "ACA123-1", checked: date("2026-12-20T13:00:00Z"))

    // User edited notes, seat, bookingCode, cabin, and reason while the request was in flight.
    var current = base
    current.notes = "Window side"; current.seat = "11A"; current.bookingCode = "XYZ987"; current.cabin = .business; current.reason = .business
    let merged = current.mergeLive(from: updated, fetchedFrom: base)
    #expect(merged)
    #expect(current.notes == "Window side" && current.seat == "11A" && current.bookingCode == "XYZ987" && current.cabin == .business && current.reason == .business)
    #expect(current.gate == "D42" && current.tail == "C-NEW1" && current.departureDelayMinutes == 30 && current.live?.id == "ACA123-1")

    // Changing flight identity or destination aborts the merge.
    var renamed = base; renamed.number = "999"
    let renamedOK = renamed.mergeLive(from: updated, fetchedFrom: base)
    #expect(!renamedOK)
    #expect(renamed.gate == nil && renamed.tail == "")
    var rerouted = base; rerouted.destination = Airports.find("SFO")!
    let reroutedOK = rerouted.mergeLive(from: updated, fetchedFrom: base)
    #expect(!reroutedOK)
    #expect(rerouted.destination.code == "SFO" && rerouted.gate == nil)
}
