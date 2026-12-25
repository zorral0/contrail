#if os(macOS)
import AppKit
import FlightCore
import MapKit
import SwiftUI

/// Moves the Mac's map frame by frame. Left to itself, MapKit on the Mac swings the globe around in a quarter of a second, whatever animation SwiftUI asks for.
@MainActor final class MapGlider: NSObject {
    /// Where the map was last seen looking.
    private(set) var seat: MapShot?
    private var glide: MapGlide?, began: CFTimeInterval = 0, last: CFTimeInterval = 0, link: CADisplayLink?
    /// Sets the camera, or answers false when someone has taken hold of the map.
    private var move: (MapCameraPosition) -> Bool = { _ in false }

    /// The map came to rest here, perhaps after being dragged.
    func rest(_ c: MapCamera) { if glide == nil { seat = MapShot(GeoPoint(latitude: c.centerCoordinate.latitude, longitude: c.centerCoordinate.longitude), distance: c.distance, heading: c.heading) } }

    func go(to: MapShot, seconds: Double, move: @escaping (MapCameraPosition) -> Bool) {
        guard let seat, let screen = NSScreen.main, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { stop(); self.seat = to; _ = move(Self.position(to)); return }
        // A change of mind halfway carries on at the speed it had, and takes no less time than was left.
        let ran = last - began, next = MapGlide(from: seat, to: to, seconds: glide.map { max(seconds, $0.seconds - ran) } ?? seconds, speed: glide?.speed(at: ran) ?? 0)
        if next.isStill { stop(); self.seat = to; _ = move(Self.position(to)); return }
        glide = next; began = 0; self.move = move
        if link == nil { link = screen.displayLink(target: self, selector: #selector(step)); link?.add(to: .main, forMode: .common) }
    }
    func stop() { link?.invalidate(); link = nil; glide = nil }

    @objc private func step(_ link: CADisplayLink) {
        guard let glide else { return stop() }
        if began == 0 { began = link.targetTimestamp }
        last = link.targetTimestamp
        let s = glide.shot(at: last - began); seat = s
        if !move(Self.position(s)) || last - began >= glide.seconds { stop() }
    }
    private static func position(_ s: MapShot) -> MapCameraPosition { .camera(MapCamera(centerCoordinate: s.center.cl, distance: s.distance, heading: s.heading)) }
}
#endif
