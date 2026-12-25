import Foundation
import Testing
@testable import FlightCore

private let sample = Timetable("""
# 2026.12.15 2026.12.20 5
@ YYZ 21 8 303 306
@ SFO 18 7 500 502
@ YUL 15 6 200 199
* AC ACA
123 YYZ YVR 480 610 B789 5
123 YVR YYJ 700 725 DH8D 2
758 SFO YUL 1395 435 A321 5
759 YYZ SFO 1080 1230 B38M 5
* AC JZA
8001 YYZ YUL 420 500 E75S 4
* BA BAW
- YYZ SFO 600 750 A320 1
* OO SKW
5432 SFO YYZ 540 1010 E75L 3
* UA UAL
700 YYZ SFO 420 575 A319 4
""")

@Test func timetableFindsFlightsByNumberAndRoute() {
    #expect(sample.days == 5 && sample.from == "2026.12.15")
    #expect(sample.legs("AC", "123").map(\.to) == ["YVR", "YYJ"])
    #expect(sample.legs("AC", "8001").first?.flownBy == "JZA")
    // SkyWest's number is United's here, since it leaves from a United hub.
    #expect(sample.legs("UA", "5432").first?.from == "SFO" && sample.legs("AC", "5432").isEmpty)
    #expect(sample.legs(from: "YYZ", to: "SFO").map(\.airline) == ["UA", "AC"])
    #expect(sample.legs(from: "YYZ", to: "SFO", airline: "AC").map(\.number) == ["759"])
    #expect(sample.legs(from: "YYZ", to: "SFO", unnumbered: true).count == 3)
    #expect(sample.destinations(from: "YYZ", airline: "AC").first == "SFO")
}

@Test func airportDayAddsUp() throws {
    let d = try #require(AirportDay("YYZ", in: sample))
    #expect(abs(d.known - 3.8) < 0.001 && d.leaving[7] > d.leaving[8] && d.departures >= d.known)
    #expect(d.airlines.first?.code == "AC" && d.taxiOut == 21 && d.rank == 2)
    #expect(d.routes.first?.code == "SFO" && d.routes.first?.airlines == ["AC", "UA", "BA"])
    #expect(AirportDay("XXX", in: sample) == nil)
}

@Test func routeBookLooksUpNumbers() {
    let b = RouteBook("* AC\n7 YVR HKG\n75 YYZ YUL\n* WS\n7 YYC YYZ\n")
    #expect(b.routes("AC", "7").map(\.to) == ["HKG"] && b.routes("WS", "7").first?.from == "YYC" && b.routes("AC", "9").isEmpty)
}

@Test func queriesReadInAnyOrder() {
    var c = Calendar(identifier: .gregorian); c.timeZone = .gmt
    let now = c.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!
    func q(_ t: String) -> SmartFlightInput.Query { SmartFlightInput.query(t, now: now, calendar: c) }
    var r = q("ac758"); #expect(r.airline?.code == "AC" && r.number == "758" && r.origin == nil && r.day == nil)
    r = q("Air Canada 758 tomorrow"); #expect(r.airline?.code == "AC" && r.number == "758" && r.day.map { c.component(.day, from: $0) } == 23)
    r = q("Air Canada Toronto to San Francisco Friday 2pm"); #expect(r.airline?.code == "AC" && r.number == nil && r.origin?.city == "Toronto" && r.destination?.code == "SFO" && r.minutes == 840 && r.day.map { c.component(.weekday, from: $0) } == 6)
    r = q("YYZ-SFO"); #expect(r.origin?.code == "YYZ" && r.destination?.code == "SFO" && r.airline == nil)
    r = q("porter yow yyz dec 24 9:15"); #expect(r.airline?.code == "PD" && r.origin?.code == "YOW" && r.destination?.code == "YYZ" && r.minutes == 555 && r.day.map { c.component(.day, from: $0) } == 24)
    r = q("to vancouver on westjet"); #expect(r.airline?.code == "WS" && r.origin == nil && r.destination?.code == "YVR")
    r = q("New York to London"); #expect(r.origin?.city == "New York" && r.destination?.city == "London")
    r = q("B6 1234"); #expect(r.airline?.code == "B6" && r.number == "1234")
    r = q("hello there"); #expect(r.isEmpty)
}

@Test func airportForecastReadsHourByHour() {
    func part(_ a: Int, _ b: Int, _ change: String, _ more: String) -> String { "{\"timeFrom\":\(a * 3600),\"timeTo\":\(b * 3600),\"fcstChange\":\(change),\"clouds\":[],\"wgst\":null,\(more)}" }
    let taf = "[{\"validTimeTo\":\(30 * 3600),\"fcsts\":[" + [part(0, 6, "null", "\"visib\":\"6+\",\"wspd\":8,\"wxString\":null,\"probability\":null"), part(6, 30, "\"FM\"", "\"visib\":2,\"wspd\":10,\"wxString\":\"SN\",\"probability\":null"), part(2, 4, "\"PROB\"", "\"visib\":1,\"wspd\":10,\"wxString\":\"TSRA\",\"probability\":30")].joined(separator: ",") + "]}]"
    let h = SkyOutlook.hours(Data(taf.utf8), from: Date(timeIntervalSince1970: 1200))
    #expect(h.count == 24 && h[0].strength == 0 && h[2].text == "Thunderstorms" && !h[2].certain && h[7].text == "Snow" && h[7].certain)
    #expect(SkyOutlook.summary(h) { "\(Int($0.timeIntervalSince1970 / 3600))h" }?.hasPrefix("Thunderstorms possible from 2h") == true)
}
