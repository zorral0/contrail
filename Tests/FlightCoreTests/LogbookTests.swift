import Foundation
import Testing
@testable import FlightCore

func tempFile() -> LogbookFile { LogbookFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("contrail-\(UUID())/logbook.json")) }

@Test func savesAndLoads() throws {
    let f = tempFile(), all = SampleData.flights(now: now)
    #expect(try f.load().isEmpty)
    try f.save(all); #expect(try f.load() == all)
    try f.save(Array(all.prefix(2))); #expect(try f.load().count == 2)
    #expect(FileManager.default.fileExists(atPath: f.url.path + ".backup"))
}

@Test func unreadableFileIsKept() throws {
    let f = tempFile(); try f.save([]); try Data("oops".utf8).write(to: f.url)
    #expect(throws: (any Error).self) { try f.load() }
    let kept = try f.setAside()
    #expect(try String(contentsOf: kept, encoding: .utf8) == "oops"); #expect(try f.load().isEmpty)
}

@Test func csvRoundTrip() {
    var all = SampleData.flights(now: now); all[3].notes = "Window, \"left\" side\nfog"
    let r = LogbookCSV.importing(LogbookCSV.export(all))
    #expect(r.problems.isEmpty && r.flights.count == all.count)
    let byNumber = Dictionary(uniqueKeysWithValues: r.flights.map { ($0.designator, $0) })
    for a in all {
        let b = byNumber[a.designator]
        #expect(b?.estimatedDeparture == a.estimatedDeparture && b?.estimatedArrival == a.estimatedArrival, "\(a.designator)")
        #expect(b?.notes == a.notes && b?.seat == a.seat && b?.cabin == a.cabin && b?.cancelled == a.cancelled)
    }
    #expect(LogbookCSV.importing(LogbookCSV.export(all), existing: all).duplicates == all.count)
}

@Test func csvProblemsAreReported() {
    let r = LogbookCSV.importing("Date,Flight,From,To\n2025-03-01,AC123,YYZ,XXX\nsoon,AC1,YYZ,LHR\n2025-03-02,AC856,YYZ,LHR\n")
    #expect(r.problems.count == 2); #expect(r.flights.first?.designator == "AC 856")
    #expect(LogbookCSV.importing("a,b\n1,2").problems.count == 1)
}

@Test func mapCamerasSeeTheWholeRoute() {
    let sfo = Airports.find("SFO")!.coordinate, nrt = Airports.find("NRT")!.coordinate, yyz = Airports.find("YYZ")!.coordinate
    // Across the date line the flat map centers on the Pacific, not on Africa.
    let p = Geo.flatCamera(toSee: [sfo, nrt], halfWidth: 0.2, halfHeight: 0.2)!
    #expect(abs(p.center.longitude) > 150)
    // Farther apart, or through a narrower view, means higher up.
    let m = Geo.middle(of: [sfo, yyz])!, near = Geo.cameraDistance(toSee: [sfo, yyz], from: m, halfWidth: 0.2, halfHeight: 0.2)
    #expect(Geo.cameraDistance(toSee: [sfo, yyz], from: m, halfWidth: 0.1, halfHeight: 0.2) > near)
    #expect(near > 1_000_000)
}

@Test func originalDestinationRoundTripsAndOldLogsDecode() throws {
    let f = tempFile()
    var flight = SampleData.flights(now: now)[0]
    flight.originalDestination = Airports.find("SFO")
    try f.save([flight])
    let loaded = try f.load()
    #expect(loaded.first?.originalDestination?.code == "SFO")

    // Old JSON without originalDestination still decodes cleanly.
    let raw = String(decoding: try Data(contentsOf: f.url), as: UTF8.self)
    var obj = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
    var arr = try #require(obj["flights"] as? [[String: Any]])
    arr[0].removeValue(forKey: "originalDestination")
    obj["flights"] = arr
    let oldData = try JSONSerialization.data(withJSONObject: obj)
    try oldData.write(to: f.url)
    #expect(try f.load().first?.originalDestination == nil)
}
