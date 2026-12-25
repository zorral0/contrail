import Foundation
import Testing
@testable import FlightCore

private let noon = Date(timeIntervalSince1970: 1_797_850_800)
private func flight(_ o: String = "YYZ", _ d: String = "YVR", _ dep: Date = noon) -> Flight {
    Flight(airline: "Air Canada", airlineCode: "AC", number: "121", origin: Airports.find(o)!, destination: Airports.find(d)!, scheduledDeparture: dep, scheduledArrival: dep + 5 * 3600)
}
/// What the network would have written down for a plane flying between two airports.
private func trace(from o: String, to d: String, off: Date, hours: Double, until: Double = 1, name: String = "ACA121", taxi: Bool = true, base: Date? = nil) -> [[Any]] {
    let a = Airports.find(o)!.coordinate, b = Airports.find(d)!.coordinate, zero = base ?? off - 1200
    var out: [[Any]] = []
    if taxi { for i in 0..<6 { out.append([off.timeIntervalSince(zero) - 300 + Double(i) * 50, a.latitude, a.longitude, "ground", 12.0, 0, 0, 0, ["flight": name + " "]]) } }
    for i in 0...120 {
        let x = Double(i) / 120; if x > until { break }
        let p = Geo.interpolate(a, b, x), feet = min(37_000, min(x, 1 - x) * 200_000 + 900)
        out.append([off.timeIntervalSince(zero) + x * hours * 3600, p.latitude, p.longitude, feet, 450.0, 280.0, 0, 0, ["flight": name + " "]])
    }
    if until >= 1 { out.append([off.timeIntervalSince(zero) + hours * 3600 + 40, b.latitude, b.longitude, "ground", 40.0, 0, 0, 0, NSNull()]) }
    return out
}
private func raw(_ rows: [[Any]], _ zero: Date) -> [Radar.Raw] { Radar.points(try! JSONSerialization.data(withJSONObject: ["timestamp": zero.timeIntervalSince1970, "trace": rows])) }

@Suite struct RadarTests {
    @Test func findsTakeoffAndLandingInADayOfFlying() {
        // The same plane flew in from Montreal that morning.
        let zero = noon - 5 * 3600, off = noon + 1500
        let rows = trace(from: "YUL", to: "YYZ", off: noon - 4 * 3600, hours: 1.1, name: "ACA401", base: zero) + trace(from: "YYZ", to: "YVR", off: off, hours: 4.4, base: zero)
        let l = Radar.leg(of: raw(rows, zero), for: flight(), now: noon + 6 * 3600)
        #expect(abs((l?.tookOff ?? .distantPast).timeIntervalSince(off)) < 60)
        #expect(abs((l?.landed ?? .distantPast).timeIntervalSince(off + 4.4 * 3600 + 40)) < 60)
        #expect(Geo.distanceKm(l!.points[0].place, Airports.find("YYZ")!.coordinate) < 40)
        #expect(l!.points.count <= 160)
    }
    @Test func ignoresAPlaneGoingSomewhereElse() {
        let zero = noon - 1200
        #expect(Radar.leg(of: raw(trace(from: "LHR", to: "FRA", off: noon, hours: 1.3, name: "BAW904", base: zero), zero), for: flight(), now: noon + 7200) == nil)
        #expect(!flight().couldBe(at: Airports.find("LHR")!.coordinate, noon + 7200))
        #expect(!flight().couldBe(at: Airports.find("YVR")!.coordinate, noon + 1800)) // too far, too soon
    }
    @Test func stillFlyingHasNoLanding() {
        let zero = noon - 1200, l = Radar.leg(of: raw(trace(from: "YYZ", to: "YVR", off: noon + 900, hours: 4.4, until: 0.5, base: zero), zero), for: flight(), now: noon + 900 + 2.25 * 3600)
        #expect(l?.tookOff != nil && l?.landed == nil)
        var t = Track(hex: "c01234", registration: "C-FGDT", type: "B38M", points: l!.points, tookOff: l!.tookOff, checked: noon + 900 + 2.2 * 3600)
        let now = noon + 900 + 2.25 * 3600; var f = flight(); f.learn(t, now: now)
        #expect(f.phase(at: now) == .airborne && f.tail == "C-FGDT" && f.aircraft == "Boeing 737 MAX 8")
        // Half way after 2¼ hours at 833 km/h, so another 2 to 2½ to go.
        let left = f.landing.timeIntervalSince(now) / 3600
        #expect(left > 1.8 && left < 2.6, "\(left)")
        #expect(PositionEstimator.estimate(for: f, now: now).progress > 0.4)
        t.landed = now + 8000; f.learn(t, now: now + 8100)
        #expect(f.phase(at: now + 8100) == .taxiingIn && f.phase(at: now + 9900) == .arrived)
    }
    @Test func airlineTimesWinOverRadar() {
        var f = flight(); f.live = LiveStatus(id: "ACA121-1", checked: noon + 600); f.estimatedArrival = noon + 5.5 * 3600
        f.learn(Track(hex: "c01234", points: [.init(at: noon + 600, place: f.origin.coordinate, feet: 5000, kmh: 500)], tookOff: noon + 500, checked: noon + 600), now: noon + 600)
        #expect(f.estimatedArrival == noon + 5.5 * 3600 && f.estimatedDeparture == noon)
        #expect(f.phase(at: noon + 620) == .airborne) // but radar saw the takeoff first
        #expect(!f.wantsPosition(at: noon + 620))     // and saves paying for a position
    }
    @Test func pathSurvivesTheLogbook() throws {
        let pts = (0..<900).map { i in Track.Point(at: noon + Double(i) * 20, place: Geo.interpolate(Airports.find("YYZ")!.coordinate, Airports.find("YVR")!.coordinate, Double(i) / 899), feet: 36_000 + (200..<700 ~= i ? 2000 : 0), kmh: 830) }
        let thin = Track.thin(pts); #expect(thin.count >= 6 && thin.count < 60 && thin.first == pts.first && thin.last == pts.last)
        let t = Track(hex: "abc123", registration: "C-FGDT", points: thin, tookOff: noon, checked: noon)
        let back = try JSONDecoder().decode(Track.self, from: JSONEncoder().encode(t))
        #expect(back.points.count == thin.count && Geo.distanceKm(back.points[3].place, thin[3].place) < 0.05 && back.tookOff == noon)
        var gap = pts; gap.removeSubrange(300..<500); #expect(Track(hex: "a", points: gap, checked: noon).stretches.count == 2)
    }
    @Test func radioNames() {
        var f = flight(); #expect(f.callsigns.first == "ACA121" && f.callsigns.contains("JZA121"))
        f.live = LiveStatus(id: "JZA8021-1734-airline-0", checked: noon); #expect(f.callsigns.first == "JZA8021")
        f.number = "007"; f.live = nil; #expect(f.callsigns == ["ACA7"])
    }
    @Test func asksOnlyWhenThereIsSomethingToSee() {
        var f = flight(); #expect(f.radarInterval(at: noon - 7200) == nil && f.needsRadar(at: noon))
        f.isSample = true; #expect(!f.needsRadar(at: noon)); f.isSample = nil
        f.track = Track(hex: "a", points: [.init(at: noon + 3600, place: f.origin.coordinate, feet: 36_000, kmh: 800)], checked: noon + 3600)
        #expect(!f.needsRadar(at: noon + 3660) && f.needsRadar(at: noon + 3760))
        f.track?.landed = noon + 5 * 3600; #expect(f.radarInterval(at: noon + 5 * 3600 + 60) == nil)
        var a = Allowance(); for _ in 0..<Allowance.limit { a.add(noon) }; #expect(!a.open(noon) && a.open(noon + 86_400))
    }
    @Test func readsSightings() {
        let j = #"{"now":1797893800500,"ac":[{"hex":"c00a0d","flight":"ACA1360 ","r":"C-FDUY","t":"BCS3","alt_baro":14325,"gs":311.5,"track":236.9,"lat":43.35,"lon":-80.13,"seen_pos":0.5},{"hex":"~29abc1","lat":1,"lon":1},{"hex":"c0ffee","flight":"ACA1 ","alt_baro":"ground","lat":43.6,"lon":-79.6}]}"#
        let s = Radar.sightings(Data(j.utf8)); #expect(s.count == 2)
        #expect(s[0].callsign == "ACA1360" && s[0].point.feet == 14325 && abs(s[0].point.at.timeIntervalSince1970 - 1_797_893_800) < 0.01 && s[1].ground)
    }
}

@Suite struct AirportStatusTests {
    static let xml = """
    <AIRPORT_STATUS_INFORMATION><Update_Time>Mon Dec 21 22:56:16 2026 GMT</Update_Time>
    <Delay_type><Name>Ground Stop Programs</Name><Ground_Stop_List><Program><ARPT>EWR</ARPT><Reason>thunderstorms</Reason><End_Time>8:15 pm EST</End_Time></Program></Ground_Stop_List></Delay_type>
    <Delay_type><Name>Ground Delay Programs</Name><Ground_Delay_List><Ground_Delay><ARPT>SFO</ARPT><Reason>low ceilings</Reason><Avg>47 minutes</Avg><Max>2 hours and 8 minutes</Max></Ground_Delay><Ground_Delay><ARPT>CYYZ</ARPT><Reason>WX:Snow-Ice</Reason><Avg>1 hour and 5 minutes</Avg><Max>3 hours</Max></Ground_Delay></Ground_Delay_List></Delay_type>
    <Delay_type><Name>General Arrival/Departure Delay Info</Name><Arrival_Departure_Delay_List><Delay><ARPT>DCA</ARPT><Reason>TM Initiatives:MIT:VOL</Reason><Arrival_Departure Type="Departure"><Min>16 minutes</Min><Max>30 minutes</Max><Trend>Increasing</Trend></Arrival_Departure></Delay></Arrival_Departure_Delay_List></Delay_type>
    <Delay_type><Name>Airport Closures</Name><Airport_Closure_List><Airport><ARPT>LAX</ARPT><Reason>!LAX 05/277 LAX AD AP CLSD TO NON SKED TRANSIENT GA ACFT EXC 24HR PPR</Reason><Start>x</Start><Reopen>May 28 at 16:00 UTC.</Reopen></Airport><Airport><ARPT>ASE</ARPT><Reason>!ASE 12/021 ASE AD AP CLSD 2612212100-2612220100</Reason><Start>x</Start><Reopen>Dec 22 at 01:00 UTC.</Reopen></Airport></Airport_Closure_List></Delay_type></AIRPORT_STATUS_INFORMATION>
    """
    @Test func readsTheFAA() {
        let r = AirportFeeds.faa(Data(Self.xml.utf8))
        #expect(r["EWR"]?.first?.kind == .groundStop && r["EWR"]?.first?.level == .major && r["EWR"]?.first?.until == "8:15 pm EST")
        #expect(r["SFO"]?.first?.minutes == 47 && r["SFO"]?.first?.longest == 128 && r["SFO"]?.first?.reason == "Low ceilings")
        #expect(r["YYZ"]?.first?.minutes == 65 && r["YYZ"]?.first?.reason == "Snow-Ice")
        #expect(r["DCA"]?.first?.kind == .departures && r["DCA"]?.first?.reason == "Heavy traffic" && r["DCA"]?.first?.trend == "Increasing" && r["DCA"]?.first?.level == .minor)
        #expect(r["LAX"] == nil) // closed to a few private planes, open to you
        #expect(r["ASE"]?.first?.kind == .closed)
        var s = AirportStatus(airport: Airports.find("DCA")!); s.issues = r["DCA"]!; #expect(s.departureHold == 23 && s.arrivalHold == 0)
        s.issues = r["SFO"]!; #expect(s.arrivalHold == 47 && s.departureHold == 0)
    }
    @Test func readsWeatherStations() {
        let j = #"[{"icaoId":"CYYZ","obsTime":1797890400,"temp":-3,"wspd":24,"wgst":38,"visib":0.5,"wxString":"+SN BLSN","clouds":[{"cover":"OVC","base":400}]},{"icaoId":"KSFO","obsTime":1797890160,"temp":12.2,"wspd":16,"wgst":null,"visib":"10+","wxString":null,"clouds":[{"cover":"FEW","base":900}]},{"icaoId":"EGLL","obsTime":1797890160,"temp":5,"wspd":3,"visib":0.1,"wxString":"FZFG","clouds":[]}]"#
        let r = AirportFeeds.reports(Data(j.utf8))
        #expect(r["YYZ"]?.trouble?.text == "Heavy snow" && r["SFO"]?.trouble == nil && r["LHR"]?.trouble?.text == "Dense fog")
        var s = AirportStatus(airport: Airports.find("YYZ")!); s.report = r["YYZ"]; #expect(s.level == .watch)
    }
    @Test func everyHubIsKnown() {
        #expect(HubList.airports.count == HubList.table.split { $0 == "|" || $0 == "\n" }.count)
        for a in HubList.airports { #expect(HubList.icao(a).flatMap(HubList.airport(icao:)) == a, "\(a.code)") }
        #expect(HubList.icao(Airports.find("YXU")!) == "CYXU" && HubList.region(Airports.find("YXU")!) == .northAmerica && HubList.region(Airports.find("SVO")!) == .europe)
    }
    @Test func badWeatherAndHoldsRaiseTheForecast() {
        let f = flight("YYZ", "SFO"), m = DelayModel(), now = noon - 3 * 3600, calm = m.forecast(for: f, now: now)
        let snow = m.forecast(for: f, now: now, conditions: .init(weather: 0.95)), held = m.forecast(for: f, now: now, conditions: .init(hold: 47))
        #expect(snow.chanceOver15 > calm.chanceOver15 + 0.2 && snow.causes.contains { $0.kind == .weather } && !calm.causes.contains { $0.kind == .weather })
        #expect(held.median > 30 && held.causes.first?.kind == .airTraffic)
    }
}

@Suite struct GroundTests {
    @Test func signsNameRealTerminalsOnly() {
        let want: [String: String?] = ["Heathrow Terminal 5": "T5", "Terminal 2A": "T2A", "T3IB": nil, "Royal Suite": nil, "Concourse B": "B", "Terminal 1 Flugsteig A": "A", "222;223": nil, "第3旅客ターミナル": "T3",
            "東京国際空港新貴賓室": nil, "Vancouver International Airport - Domestic Terminal": "Domestic", "International Terminal Main Hall": "Intl", "General Aviation Terminal": nil, "T4-TBIT Connector": nil, "Terminal 1.5": nil, "B-pier": "B", "AB-link": nil, "El Prat Barcelona – T2B": "T2B", "Harvey Milk Terminal 1": "T1", "Zone Domestique": "Domestic", "Concourse E/F & Concourse E/F Link": nil]
        for (name, sign) in want { #expect(AirportLayout.shortenTerminalLabel(name) == sign, "\(name)") }
        let lhr = AirportLayout.bundled("LHR")!.terminalSigns.map(\.name)
        #expect(Set(lhr).count == lhr.count && lhr.contains("T5") && !lhr.contains("Royal Suite"))
    }

    @Test func runwayEndsPointTheRightWay() {
        for (code, ref, west) in [("SFO", "10L/28R", "10L"), ("LHR", "09L/27R", "09L"), ("YYZ", "05/23", "05")] {
            let e = AirportLayout.bundled(code)!.runways.first { $0.ref == ref }!.ends
            #expect(e.count == 2 && e.min { $0.place.longitude < $1.place.longitude }!.name == west, "\(code)")
            for x in e { let off = abs(((Double(x.name.prefix { $0.isNumber })! * 10) - x.heading + 540).truncatingRemainder(dividingBy: 360) - 180); #expect(off < 25, "\(code) \(x.name) \(x.heading)") }
        }
    }
    @Test func countsTerminalsNotBuildings() {
        #expect(AirportLayout.bundled("SFO")?.terminalNames?.count == 4)
        #expect(AirportLayout.bundled("LHR")?.terminalNames?.count == 4 || AirportLayout.bundled("LHR")?.terminalNames?.count == 5)
        #expect((AirportLayout.bundled("YVR")?.terminalNames?.count ?? 0) <= 3)
    }
    @Test func gateSignsKeepTheirDistance() {
        let g = (0..<60).map { AirportLayout.Gate(name: "\("ABC".map(String.init)[$0 / 20])\($0 % 20 + 1)", place: .init(latitude: 43.68 + Double($0 / 20) * 0.004, longitude: -79.63 + Double($0 % 20) * 0.0004)) }
        let l = AirportLayout(code: "YYZ", runways: [], terminals: [], gates: g), s = l.signs(every: 250, first: ["B7"])
        #expect(s.first?.name == "B7" && s.count > 6 && s.count < 30)
        for a in s { for b in s where a != b { #expect(Geo.distanceKm(a.place, b.place) * 1000 >= 249) } }
        #expect(l.signs(every: 0).count == 60)
    }
    @Test func gatesComeFromTheMap() {
        let j = #"{"elements":[{"type":"node","id":1,"lat":43.68,"lon":-79.62,"tags":{"aeroway":"gate","ref":"E69/F69"}},{"type":"node","id":2,"lat":43.681,"lon":-79.62},{"type":"node","id":3,"lat":43.69,"lon":-79.60},{"type":"way","id":9,"nodes":[2,3],"tags":{"aeroway":"runway","ref":"05/23"}}]}"#
        #expect(AirportLayout.parseOverpass(Data(j.utf8), code: "yyz")?.gates?.map(\.name) == ["E69"])
    }
}

@Suite struct FriendTests {
    @Test func friendsKeepTheirOwnFile() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("friends-\(UUID()).json"); defer { try? FileManager.default.removeItem(at: u) }
        let file = FriendsFile(url: u); #expect(try file.load().isEmpty)
        try file.save([Friend(name: "Ana María López", tint: 2, flights: [flight()])])
        let f = try file.load(); #expect(f.first?.initials == "AL" && f.first?.firstName == "Ana" && f.first?.flights.first?.designator == "AC 121")
    }
    @Test func sharedFlightsReadBackAndKeepSecrets() {
        var f = flight(); f.bookingCode = "QX7RT2"; f.seat = "18A"; f.notes = "surprise"
        #expect(!f.shareText.contains("QX7RT2") && !f.shareText.contains("18A") && !f.shareText.contains("surprise"))
        let back = SmartFlightInput.extractFlights(from: f.shareText, now: noon).flights
        #expect(back.count == 1 && back.first?.designator == f.designator && back.first?.origin == f.origin && back.first?.destination == f.destination)
        #expect(back.first?.scheduledDeparture == f.scheduledDeparture && back.first?.scheduledArrival == f.scheduledArrival, "\(String(describing: back.first?.scheduledDeparture)) \(f.shareText)")
    }
    @Test func shortConnectionsAreAtRisk() {
        let a = flight("YVR", "YYZ"); var b = flight("YYZ", "YHZ", a.scheduledArrival + 3600)
        let need = ConnectionGuide(from: a, to: b).minutes
        b.scheduledDeparture = a.scheduledArrival + (need - 5) * 60; b.estimatedDeparture = b.scheduledDeparture
        #expect(Connection(from: a, to: b)?.risk == .missed)
        b.scheduledDeparture += 600; b.estimatedDeparture = b.scheduledDeparture; #expect(Connection(from: a, to: b)?.risk == .tight)
    }
}
