import Foundation
import Testing
@testable import FlightCore

private func port(_ c: String) -> Airport { Airports.find(c)! }
private func hop(_ a: String, _ b: String, _ n: String = "758", in h: Double = 5, for d: Double = 5) -> Flight {
    var f = Flight(airline: "Air Canada", airlineCode: "AC", number: n, origin: port(a), destination: port(b), scheduledDeparture: now + h * 3600, scheduledArrival: now + (h + d) * 3600)
    f.live = LiveStatus(id: n, checked: now); return f
}

@Test func tellsYouWhatChanged() {
    let old = hop("YYZ", "SFO")
    func after(_ change: (inout Flight) -> Void) -> [News] { var n = old; change(&n); return News.changes(from: old, to: &n, now: now) }
    #expect(after { _ in }.isEmpty)
    #expect(after { $0.estimatedDeparture += 2400; $0.estimatedArrival += 2400 }.first?.title == "AC 758 is delayed 40min")
    #expect(after { $0.gate = "D20" }.first?.title == "AC 758 leaves from gate D20")
    #expect(after { $0.cancelled = true; $0.gate = "D20" }.map(\.kind) == [.cancelled])
    #expect(after { $0.live?.originDelay = .init(minutes: 45, reason: "Snow") }.first?.body == "Departures are running 45min late. Snow.")
    let late = InboundLeg(designator: "AC 1", origin: port("YVR"), destination: port("YYZ"), scheduledDeparture: now - 7200, scheduledArrival: now + 3600, departureDelay: 50)
    #expect(after { $0.inbound = [late] }.first?.kind == .plane)
    #expect(after { $0.inbound = [late]; $0.reason = .crew }.isEmpty)
}
@Test func smallSlipsAddUp() {
    var f = hop("YYZ", "SFO"), told: [News] = []
    for _ in 0..<4 { var n = f; n.estimatedDeparture += 180; n.estimatedArrival += 180; told += News.changes(from: f, to: &n, now: now); f = n }
    #expect(told.count == 2) // 6 and 12 minutes
}
@Test func landingAndConnections() {
    var old = hop("YYZ", "SFO", in: -5.2); old.live?.tookOff = now - 17_000
    var new = old; new.live?.landed = now - 60; new.arrivalGate = "F3"; new.baggage = "7"
    #expect(News.changes(from: old, to: &new, now: now).map(\.body) == ["Gate F3, bags at 7."])
    let a = hop("LHR", "YYZ", "849", in: 1, for: 7), b = hop("YYZ", "SFO", in: 11); var slow = a; slow.estimatedArrival += 2.5 * 3600
    #expect(News.connection(was: (a, b), now: (slow, b))?.title == "Your connection in Toronto is at risk")
    #expect(News.connection(was: (a, b), now: (a, b)) == nil)
}
@Test func remindersCoverOnlyTheFirstLeg() {
    var f = hop("YYZ", "ORD", in: 60, for: 2); f.bookingCode = "ABC123"; let g = hop("ORD", "SFO", "759", in: 64)
    let r = Reminder.plan([f, g], travel: 45, airport: 60, now: now)
    #expect(Set(r.map(\.flight)) == [f.id]); #expect(r.contains { $0.id.hasPrefix("checkin") && $0.body.contains("ABC123") })
    #expect(r.first { $0.id.hasPrefix("leave") }?.at == f.scheduledDeparture - (15 + 15 + 60 + 45) * 60)
    #expect(Reminder.plan([hop("YYZ", "SFO", in: 1)], travel: 45, airport: 60, now: now).isEmpty)
}
@Test func connectionSteps() {
    func titles(_ a: String, _ via: String, _ b: String) -> [String] { ConnectionGuide(from: hop(a, via), to: hop(via, b, "1", in: 12)).steps.map(\.title) }
    #expect(!titles("YVR", "YYZ", "YUL").contains { $0.contains("assport") || $0 == "Security" })
    #expect(titles("LHR", "YYZ", "SFO").contains("US passport control")); #expect(!titles("LHR", "YYZ", "SFO").contains("Passport control"))
    #expect(titles("LHR", "ORD", "SFO").contains("Bags and customs")); #expect(!titles("YYZ", "ORD", "SFO").contains("Bags and customs"))
    #expect(!titles("CDG", "FRA", "FCO").contains("Passport control")); #expect(titles("CDG", "FRA", "NRT").contains("Passport control"))
}
@Test func readsCalendarEvents() {
    func read(_ t: String, _ p: String = "", _ n: String = "") -> Flight? { CalendarEvent(title: t, place: p, notes: n, start: now, end: now + 5 * 3600).flight }
    func route(_ f: Flight?) -> String { f.map { "\($0.designator) \($0.origin.code)-\($0.destination.code)" } ?? "none" }
    #expect(route(read("Flight to San Francisco (AC 758)", "Toronto YYZ")) == "AC 758 YYZ-SFO")
    #expect(route(read("AC758 YYZ-SFO")) == "AC 758 YYZ-SFO"); #expect(route(read("ACA758 Toronto (YYZ) to San Francisco (SFO)")) == "AC 758 YYZ-SFO")
    #expect(route(read("Air Canada 758: Toronto to San Francisco")) == "AC 758 YYZ-SFO")
    let f = read("Trip", "", "Flight UA 1175\nSFO to ORD\nConfirmation code: K7XQ2P\nSeat 12A")
    #expect(route(f) == "UA 1175 SFO-ORD" && f?.bookingCode == "K7XQ2P" && f?.seat == "12A")
    for t in ["Lunch with Sam", "Call at 9:15 AM 10 people", "MATH 101 to room 200", "Dinner in Toronto"] { #expect(read(t, "Toronto") == nil, "\(t)") }
}
@Test func calendarFilesRoundTrip() {
    var f = hop("YYZ", "SFO"); f.seat = "12A"; f.bookingCode = "K7XQ2P"; f.scheduledDeparture = Date(timeIntervalSince1970: 1_800_000_000); f.estimatedDeparture = f.scheduledDeparture; f.scheduledArrival = f.scheduledDeparture + 18_000; f.estimatedArrival = f.scheduledArrival
    let t = ICS.file([f]); #expect(t.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
    let g = ICS.events(t).first?.flight
    #expect(g?.sameness == f.sameness && g?.scheduledArrival == f.scheduledArrival && g?.seat == "12A" && g?.bookingCode == "K7XQ2P")
    #expect(ICS.events("BEGIN:VEVENT\nDTSTART;TZID=America/Toronto:20261224T091500\nDTEND;TZID=America/Los_Angeles:20261224T113000\nSUMMARY:AC 741 YYZ \n to SFO\nEND:VEVENT").first?.flight?.blockMinutes == 315)
}
@Test func readsOtherAppsLogs() {
    let fr = LogbookCSV.importing("Date,Flight number,From,To,Dep time,Arr time,Duration,Airline,Aircraft,Registration,Seat number,Seat type,Flight class,Flight reason,Note\n2024-05-02,AC849,\"London / Heathrow (LHR/EGLL)\",\"Toronto / Pearson (YYZ/CYYZ)\",12:20:00,15:05:00,07:45:00,Air Canada (AC/ACA),Boeing 787-9 (B789),C-FRSI,22K,1,2,2,\n")
    #expect(fr.problems.isEmpty); let a = fr.flights.first
    #expect(a?.designator == "AC 849" && a?.origin.code == "LHR" && a?.aircraft == "Boeing 787-9" && a?.cabin == .business && a?.reason == .business && a?.blockMinutes == 465 && a?.seat == "22K" && a?.airline == "Air Canada")
    let of = LogbookCSV.importing("\u{FEFF}Date,From,To,Flight_Number,Airline,Distance,Duration,Seat,Seat_Type,Class,Reason,Plane,Registration,Trip,Note,From_OID,To_OID,Airline_OID,Plane_OID\r\n2008-01-18 10:30,DXB,RUH,SV559,Saudi Arabian Airlines,542,01:35,40C,A,Y,B,Boeing 777,HZ-AKH,16,\"First, to Saudi!\",1,2,3,4\r\n")
    #expect(of.problems.isEmpty && of.flights.first?.designator == "SV 559" && of.flights.first?.notes == "First, to Saudi!" && of.flights.first?.tail == "HZ-AKH")
    let fl = LogbookCSV.importing("Date,Airline,Flight,From,To,Dep Terminal,Dep Gate,Arr Terminal,Arr Gate,Canceled,Diverted To,Gate Departure (Scheduled),Gate Departure (Actual),Gate Arrival (Scheduled),Gate Arrival (Actual),Aircraft Type Name,Tail Number,PNR,Seat,Seat Type,Cabin Class,Flight Reason,Notes\n2024-05-02,ACA,758,YYZ,SFO,1,D20,I,G9,false,,2024-05-02T16:10,2024-05-02T16:40,2024-05-02T18:10,2024-05-02T18:25,Airbus A220-300,C-GUPN,ABC123,12A,WINDOW,ECONOMY,LEISURE,\n")
    let f = fl.flights.first
    #expect(fl.problems.isEmpty && f?.designator == "AC 758" && f?.airline == "Air Canada" && f?.departureDelayMinutes == 30 && f?.arrivalDelayMinutes == 15 && f?.bookingCode == "ABC123" && f?.reason == .personal && f?.cancelled == false)
    let ap = LogbookCSV.importing("Ownership.MINE;\nflights:\nBUSINESS;4A;LH;400;x;FRA;JFK;2019-03-01T10:20:00;2019-03-01T13:05:00;2019-03-01T10:20:00;2019-03-01T13:05:00;\n\nhotels:\n")
    #expect(ap.flights.first?.designator == "LH 400" && ap.flights.first?.seat == "4A" && ap.flights.first?.cabin == .business)
}

@Test func diversionAlertNamesNewAndOriginalDestination() {
    let old = hop("YYZ", "SFO")
    var diverted = old
    diverted.originalDestination = port("SFO")
    diverted.destination = port("OAK")
    diverted.live?.diverted = true
    let alerts = News.changes(from: old, to: &diverted, now: now)
    #expect(alerts.first?.title == "AC 758 is diverting")
    #expect(alerts.first?.body == "Diverted to Oakland (OAK) instead of San Francisco.")
}

@Test func smartFlightShortcutsParse() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = .gmt
    let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 12))!
    let s1 = SmartFlightInput.shortcut("AC 758 tomorrow", now: base, calendar: cal)
    #expect(s1?.airline.code == "AC" && s1?.number == "758" && s1?.day != nil)
    let s2 = SmartFlightInput.shortcut("AC758 Dec 24", now: base, calendar: cal)
    #expect(s2?.airline.code == "AC" && s2?.number == "758" && s2?.day != nil)
    let s3 = SmartFlightInput.shortcut("AC 758 YYZ-SFO Dec 24 14:30", now: base, calendar: cal)
    #expect(s3?.airline.code == "AC" && s3?.number == "758" && s3?.origin?.code == "YYZ" && s3?.destination?.code == "SFO" && s3?.departureMinutes == 14 * 60 + 30)
}

@Test func smartFlightExtractDetectsFormatsAndItineraries() {
    let flighty = "Date,Airline,Flight,From,To,Dep Terminal,Dep Gate,Arr Terminal,Arr Gate,Canceled,Diverted To,Gate Departure (Scheduled),Gate Departure (Actual),Gate Arrival (Scheduled),Gate Arrival (Actual),Aircraft Type Name,Tail Number,PNR,Seat,Seat Type,Cabin Class,Flight Reason,Notes\n2024-05-02,ACA,758,YYZ,SFO,1,D20,I,G9,false,,2024-05-02T16:10,2024-05-02T16:40,2024-05-02T18:10,2024-05-02T18:25,Airbus A220-300,C-GUPN,ABC123,12A,WINDOW,ECONOMY,LEISURE,\n"
    let r1 = SmartFlightInput.extractFlights(from: flighty, now: now)
    #expect(r1.source == "Flighty Export" && r1.flights.count == 1)

    let ics = ICS.file([hop("YYZ", "SFO")])
    let r2 = SmartFlightInput.extractFlights(from: ics, now: now)
    #expect(r2.source == "Calendar File" && r2.flights.count == 1)

    let pasted = """
    Booking confirmation: K7XQ2P
    AC 758 YYZ → SFO  Dec 24, 2026  09:15  11:45  Seat 12A
    UA 837 SFO → NRT  Dec 24, 2026  13:20  17:10  Seat 4K
    """
    let r3 = SmartFlightInput.extractFlights(from: pasted, now: now)
    #expect(r3.source == "Pasted Itinerary" && r3.flights.count == 2)
    #expect(r3.flights[0].designator == "AC 758" && r3.flights[0].bookingCode == "K7XQ2P" && r3.flights[0].seat == "12A")
    #expect(r3.flights[1].designator == "UA 837" && r3.flights[1].origin.code == "SFO" && r3.flights[1].destination.code == "NRT")
}
