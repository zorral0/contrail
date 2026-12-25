import Foundation

/// Where the map looks: the point in the middle, how far out the camera is in meters, and how it's turned.
public struct MapShot: Equatable, Sendable {
    public var center: GeoPoint, distance: Double, heading: Double
    public init(_ center: GeoPoint, distance: Double, heading: Double = 0) { self.center = center; self.distance = distance; self.heading = heading }
}

/// The map's way from one shot to another. It backs out as far as a long way needs, then closes in, so the ground passes at an even pace
/// whether it crosses an ocean or drops to an airport ("Smooth and efficient zooming and panning", van Wijk and Nuij, 2003).
public struct MapGlide: Sendable {
    public let from: MapShot, to: MapShot, seconds: Double
    private let ground: Double, start: Double, length: Double, push: Double
    private static let rho = 1.42, farthest = 23_800_000.0

    /// `speed` is how fast the last glide was still going, so a new one picks up from there.
    public init(from: MapShot, to: MapShot, seconds: Double, speed: Double = 0) {
        self.from = from; self.to = to; self.seconds = max(0.05, seconds)
        ground = Geo.distanceKm(from.center, to.center) * 1000
        let a = max(1, from.distance), b = max(1, to.distance), r = Self.rho
        if ground < a * 0.0005 { start = 0; length = abs(log(b / a)) / r } else {
            func at(_ w: Double, _ sign: Double, _ d: Double) -> Double { let q = (b * b - a * a + sign * r * r * r * r * d * d) / (2 * w * r * r * d); return -asinh(q) }
            start = at(a, 1, ground); length = max(0, (at(b, -1, ground) - start) / r)
        }
        push = length > 0.0001 ? min(3, max(0, speed * self.seconds / length)) : 0
    }
    /// How much there is to see move. A glide that goes nowhere has none.
    public var isStill: Bool { length < 0.0005 && abs(turn) < 0.05 }
    private var turn: Double { let d = (to.heading - from.heading).truncatingRemainder(dividingBy: 360); return d > 180 ? d - 360 : d < -180 ? d + 360 : d }

    /// Starts at the push it was given and always comes to rest gently.
    private func eased(_ x: Double) -> Double { let a = x * x, c = a * x; return (c - 2 * a + x) * push + 3 * a - 2 * c }
    public func speed(at time: Double) -> Double {
        let x = min(1, max(0, time / seconds)); return ((3 * x * x - 4 * x + 1) * push + 6 * x - 6 * x * x) * length / seconds
    }
    public func shot(at time: Double) -> MapShot {
        if time >= seconds { return to }
        if time <= 0 { return from }
        let k = eased(time / seconds), s = k * length, r = Self.rho, a = max(1, from.distance)
        let heading = from.heading + turn * k
        if start == 0 && ground < a * 0.0005 { return MapShot(Geo.interpolate(from.center, to.center, k), distance: a * exp(log(max(1, to.distance) / a) * k), heading: heading) }
        let u = a / (r * r) * (cosh(start) * tanh(r * s + start) - sinh(start)), w = a * cosh(start) / cosh(r * s + start)
        return MapShot(Geo.interpolate(from.center, to.center, min(1, max(0, u / ground))), distance: min(max(a, to.distance, Self.farthest), w), heading: heading)
    }
}
