import Foundation
import Testing
@testable import FlightCore

private let toronto = GeoPoint(latitude: 43.68, longitude: -79.63), tokyo = GeoPoint(latitude: 35.55, longitude: 139.78)

@Test func glideStartsAndEndsWhereAsked() {
    for (a, b) in [(MapShot(toronto, distance: 9_000_000, heading: 350), MapShot(tokyo, distance: 4_000)), (MapShot(tokyo, distance: 3_000), MapShot(tokyo, distance: 20_000_000)), (MapShot(toronto, distance: 2e6), MapShot(toronto, distance: 2e6, heading: 90))] {
        let g = MapGlide(from: a, to: b, seconds: 2)
        let first = g.shot(at: 0.0001), end = g.shot(at: 1.9999)
        #expect(!g.isStill && g.shot(at: 9) == b)
        #expect(Geo.distanceKm(first.center, a.center) < 1 && abs(first.distance / a.distance - 1) < 0.001)
        #expect(Geo.distanceKm(end.center, b.center) < 0.01 && abs(end.distance / b.distance - 1) < 0.001)
    }
    #expect(MapGlide(from: MapShot(toronto, distance: 5e6), to: MapShot(toronto, distance: 5e6), seconds: 2).isStill)
}

@Test func glideNeverJumps() {
    // Across the Pacific and down to a gate, no frame moves the picture by more than a small part of what's in view.
    let g = MapGlide(from: MapShot(toronto, distance: 5_000_000), to: MapShot(tokyo, distance: 5_000), seconds: 2.2)
    var was = g.shot(at: 0)
    for i in 1...264 {
        let s = g.shot(at: Double(i) / 120)
        #expect(Geo.distanceKm(was.center, s.center) * 1000 < 0.12 * was.distance && abs(log(s.distance / was.distance)) < 0.12)
        #expect(s.distance <= 23_800_000)
        was = s
    }
}

@Test func glideKeepsItsSpeedWhenYouChangeYourMind() {
    let a = MapGlide(from: MapShot(toronto, distance: 9e6), to: MapShot(tokyo, distance: 9e6), seconds: 2)
    let b = MapGlide(from: a.shot(at: 1), to: MapShot(toronto, distance: 4e6), seconds: 2, speed: a.speed(at: 1))
    #expect(a.speed(at: 1) > 0 && abs(b.speed(at: 0) / a.speed(at: 1) - 1) < 0.01 && b.speed(at: 2) < 0.0001)
    #expect(b.shot(at: 5) == b.to)
}

@Test func glideTurnsTheShortWay() {
    let g = MapGlide(from: MapShot(toronto, distance: 1e6, heading: 350), to: MapShot(toronto, distance: 1e6, heading: 10), seconds: 1)
    let mid = g.shot(at: 0.5).heading
    #expect(abs(mid - 360) < 0.5)
}

@Test func bothEndsOfAPolarCrossingFit() throws {
    let toronto = GeoPoint(latitude: 43.68, longitude: -79.63), tokyo = GeoPoint(latitude: 35.55, longitude: 139.78)
    let route = [0, 0.25, 0.5, 0.75, 1].map { Geo.interpolate(toronto, tokyo, $0) }, m = try #require(Geo.middle(of: route))
    func top(_ width: Double) -> (Double) -> Double { { Geo.ceiling(at: $0, width: width, height: 930) } }
    // From right above the middle, the map can't back up far enough.
    #expect(Geo.cameraDistance(toSee: route, from: m, halfWidth: 0.26, halfHeight: 0.22) > top(1480)(m.latitude))
    let s = try #require(Geo.standpoint(toSee: route, from: m, halfWidth: 0.26, halfHeight: 0.22, ceiling: top(1480)))
    #expect(s.center.latitude < m.latitude && s.center.latitude > 20)
    #expect(s.distance <= top(1480)(s.center.latitude))
    #expect(route.allSatisfy { Geo.angle(s.center, $0) <= 1.13 })
    // A short hop stays centered, and a narrow strip has no such spot.
    let hop = [toronto, GeoPoint(latitude: 49.19, longitude: -123.18)], h = try #require(Geo.middle(of: hop))
    #expect(Geo.standpoint(toSee: hop, from: h, halfWidth: 0.26, halfHeight: 0.22, ceiling: top(1480))?.center == h)
    #expect(Geo.standpoint(toSee: route, from: m, halfWidth: 0.05, halfHeight: 0.22, ceiling: top(1480)) == nil)
}
