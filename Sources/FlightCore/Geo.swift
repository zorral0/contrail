import Foundation

public struct GeoPoint: Codable, Hashable, Sendable {
    public var latitude, longitude: Double
    public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude }
}

public enum Geo {
    static let earthRadiusKm = 6371.0088

    public static func angle(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let p1 = a.latitude * .pi / 180, p2 = b.latitude * .pi / 180
        let dp = p2 - p1, dl = (b.longitude - a.longitude) * .pi / 180
        let h = pow(sin(dp / 2), 2) + cos(p1) * cos(p2) * pow(sin(dl / 2), 2)
        return 2 * asin(min(1, sqrt(h)))
    }

    public static func distanceKm(_ a: GeoPoint, _ b: GeoPoint) -> Double { angle(a, b) * earthRadiusKm }

    /// Point at `fraction` (0...1) of the great circle from a to b.
    public static func interpolate(_ a: GeoPoint, _ b: GeoPoint, _ fraction: Double) -> GeoPoint {
        let d = angle(a, b)
        guard d > 1e-9 else { return a }
        let f = min(1, max(0, fraction))
        let A = sin((1 - f) * d) / sin(d), B = sin(f * d) / sin(d)
        let r = Double.pi / 180
        let x = A * cos(a.latitude * r) * cos(a.longitude * r) + B * cos(b.latitude * r) * cos(b.longitude * r)
        let y = A * cos(a.latitude * r) * sin(a.longitude * r) + B * cos(b.latitude * r) * sin(b.longitude * r)
        let z = A * sin(a.latitude * r) + B * sin(b.latitude * r)
        return GeoPoint(latitude: atan2(z, hypot(x, y)) / r, longitude: atan2(y, x) / r)
    }

    /// The point on the globe closest to the middle of a set of places.
    public static func middle(of points: [GeoPoint]) -> GeoPoint? {
        let r = Double.pi / 180
        var x = 0.0, y = 0.0, z = 0.0
        for p in points { x += cos(p.latitude * r) * cos(p.longitude * r); y += cos(p.latitude * r) * sin(p.longitude * r); z += sin(p.latitude * r) }
        guard sqrt(x * x + y * y + z * z) > 1e-6 else { return nil }
        return GeoPoint(latitude: atan2(z, hypot(x, y)) / r, longitude: atan2(y, x) / r)
    }

    /// How far above `center` a map camera must be to see every point, in meters. `halfWidth` and `halfHeight` are the tangents
    /// of the angles the usable part of the view spans to each side.
    public static func cameraDistance(toSee points: [GeoPoint], from center: GeoPoint, halfWidth: Double, halfHeight: Double) -> Double {
        let R = earthRadiusKm * 1000
        return points.map { p in
            let t = min(angle(center, p), 1.25), b = bearing(center, p) * .pi / 180, drop = R * (1 - cos(t))
            return max(R * sin(t) * abs(sin(b)) / halfWidth, R * sin(t) * abs(cos(b)) / halfHeight) - drop
        }.max() ?? 0
    }

    /// How far up Apple's globe lets the camera go on a Mac, in meters. It's less toward the poles and in wide windows. Measured at five window sizes.
    public static func ceiling(at latitude: Double, width: Double, height: Double) -> Double { 36_500_000 * height / max(925, width) * cos(latitude * .pi / 180) }

    /// Where to look from when the middle of the places is too near a pole to back up far enough: the closest spot toward the equator that shows them all.
    /// Nil when no such spot does.
    public static func standpoint(toSee points: [GeoPoint], from middle: GeoPoint, halfWidth: Double, halfHeight: Double, ceiling: (Double) -> Double) -> (center: GeoPoint, distance: Double)? {
        for down in stride(from: 0, through: abs(middle.latitude), by: 1) {
            let c = GeoPoint(latitude: middle.latitude - (middle.latitude < 0 ? -down : down), longitude: middle.longitude)
            // Past about 65° around the globe, a place is edge-on or out of sight. Don't move away to somewhere that sees one that badly.
            if points.contains(where: { angle(c, $0) > (down > 0 ? 1.02 : 1.13) }) { continue }
            let far = cameraDistance(toSee: points, from: c, halfWidth: halfWidth, halfHeight: halfHeight)
            if far <= ceiling(c.latitude) { return (c, far) }
        }
        return nil
    }

    /// The same for a flat (Mercator) map, which stretches toward the poles. Follows routes across the date line.
    public static func flatCamera(toSee points: [GeoPoint], halfWidth: Double, halfHeight: Double) -> (center: GeoPoint, distance: Double)? {
        guard let first = points.first else { return nil }
        let r = Double.pi / 180; var last = first.longitude
        let x = points.map { p -> Double in var l = p.longitude; while l - last > 180 { l -= 360 }; while l - last < -180 { l += 360 }; last = l; return l * r }
        let y = points.map { log(tan(.pi / 4 + min(84, max(-84, $0.latitude)) * r / 2)) }
        let cx = (x.min()! + x.max()!) / 2, cy = (y.min()! + y.max()!) / 2, lat = 2 * atan(exp(cy)) - .pi / 2
        let far = max((x.max()! - cx) / halfWidth, (y.max()! - cy) / halfHeight) * cos(lat) * earthRadiusKm * 1000
        return (GeoPoint(latitude: lat / r, longitude: (cx / r + 540).truncatingRemainder(dividingBy: 360) - 180), far)
    }

    /// The place a given way and distance from another.
    public static func move(_ p: GeoPoint, bearing: Double, km: Double) -> GeoPoint {
        let r = Double.pi / 180, d = km / earthRadiusKm, a = p.latitude * r, b = bearing * r
        let lat = asin(sin(a) * cos(d) + cos(a) * sin(d) * cos(b)), lon = p.longitude * r + atan2(sin(b) * sin(d) * cos(a), cos(d) - sin(a) * sin(lat))
        return GeoPoint(latitude: lat / r, longitude: (lon / r + 540).truncatingRemainder(dividingBy: 360) - 180)
    }

    /// Initial heading from a to b, in degrees clockwise from north.
    public static func bearing(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let r = Double.pi / 180
        let dl = (b.longitude - a.longitude) * r
        let y = sin(dl) * cos(b.latitude * r)
        let x = cos(a.latitude * r) * sin(b.latitude * r) - sin(a.latitude * r) * cos(b.latitude * r) * cos(dl)
        return (atan2(y, x) / r + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Expands a polyline (such as a runway centerline) into a closed geographic ribbon polygon of `widthMeters`.
    public static func ribbon(along points: [GeoPoint], widthMeters: Double) -> [GeoPoint] {
        guard points.count >= 2 else { return points }
        let half = max(4, widthMeters / 2)
        let refLat = points[0].latitude
        let mPerLat = 111_132.0
        let mPerLon = max(1.0, 111_320.0 * cos(refLat * .pi / 180))
        var left: [GeoPoint] = []
        var right: [GeoPoint] = []
        left.reserveCapacity(points.count)
        right.reserveCapacity(points.count)
        for i in points.indices {
            let prev = points[max(0, i - 1)]
            let next = points[min(points.count - 1, i + 1)]
            let dx = (next.longitude - prev.longitude) * mPerLon
            let dy = (next.latitude - prev.latitude) * mPerLat
            let len = hypot(dx, dy)
            let nx = len > 1e-6 ? -dy / len : 0
            let ny = len > 1e-6 ? dx / len : 0
            let dLon = (nx * half) / mPerLon
            let dLat = (ny * half) / mPerLat
            left.append(GeoPoint(latitude: points[i].latitude + dLat, longitude: points[i].longitude + dLon))
            right.append(GeoPoint(latitude: points[i].latitude - dLat, longitude: points[i].longitude - dLon))
        }
        return left + right.reversed()
    }
}

/// Estimates where a plane is from its times alone, so the map keeps working with no connection.
public enum PositionEstimator {
    public struct Estimate: Sendable {
        public let point: GeoPoint
        public let heading, progress, remainingKm, altitudeFeet, speedKmh: Double
    }

    public static func taxi(for block: TimeInterval) -> (out: TimeInterval, in: TimeInterval) {
        (min(16 * 60, block * 0.15), min(8 * 60, block * 0.08))
    }

    /// Share of the distance covered at time share `t`, with speed ramping up in climb and down in descent.
    static func distanceShare(_ t: Double, climb: Double, descent: Double) -> Double {
        let start = 0.45 // speed at each end, relative to cruise
        let total = 1 - (climb + descent) * (1 - start) / 2
        func ramp(_ s: Double, _ w: Double) -> Double { w <= 0 ? 0 : start * s + (1 - start) * s * s / (2 * w) }
        let x = min(1, max(0, t))
        if x < climb { return ramp(x, climb) / total }
        if x > 1 - descent { return 1 - ramp(1 - x, descent) / total }
        return (ramp(climb, climb) + x - climb) / total
    }

    public static func estimate(origin: Airport, destination: Airport, departure: Date, arrival: Date, now: Date) -> Estimate {
        let t = taxi(for: arrival.timeIntervalSince(departure))
        let up = departure.addingTimeInterval(t.out), down = arrival.addingTimeInterval(-t.in)
        let air = max(60, down.timeIntervalSince(up))
        let share = min(1, max(0, now.timeIntervalSince(up) / air))
        let climb = min(0.3, 22 * 60 / air), descent = min(0.3, 25 * 60 / air)
        let a = origin.coordinate, b = destination.coordinate
        let km = Geo.distanceKm(a, b)
        let p = distanceShare(share, climb: climb, descent: descent)
        let here = Geo.interpolate(a, b, p)
        let heading = p < 0.999 ? Geo.bearing(here, b) : Geo.bearing(Geo.interpolate(a, b, 0.99), b)
        let cruise = min(37_000, 12_000 + km * 22)
        let vertical = min(1, min(share / climb, (1 - share) / descent))
        let dt = 0.005
        let hi = min(1, share + dt), lo = max(0, share - dt)
        let ds = distanceShare(hi, climb: climb, descent: descent) - distanceShare(lo, climb: climb, descent: descent)
        let flying = share > 0 && share < 1
        return Estimate(point: here, heading: heading, progress: p, remainingKm: km * (1 - p),
                        altitudeFeet: flying ? max(0, cruise * vertical) : 0,
                        speedKmh: flying ? ds / (hi - lo) * km / (air / 3600) : 0)
    }

    public static func estimate(for f: Flight, now: Date) -> Estimate {
        // A recent radar position beats the timetable. Carry it on toward the destination at the speed it had.
        if let p = f.position, f.phase(at: now) == .airborne, now.timeIntervalSince(p.at) < 3600 {
            let whole = f.distanceKm, left = Geo.distanceKm(p.point, f.destination.coordinate), moved = min(left * 0.98, p.speedKmh * max(0, now.timeIntervalSince(p.at)) / 3600)
            let here = Geo.interpolate(p.point, f.destination.coordinate, left > 1 ? moved / left : 0)
            return Estimate(point: here, heading: moved < 20 ? p.heading ?? Geo.bearing(here, f.destination.coordinate) : Geo.bearing(here, f.destination.coordinate), progress: min(0.995, max(0.005, 1 - (left - moved) / max(1, whole))), remainingKm: left - moved, altitudeFeet: p.altitudeFeet, speedKmh: p.speedKmh)
        }
        return estimate(origin: f.origin, destination: f.destination, departure: f.estimatedDeparture, arrival: f.estimatedArrival, now: now)
    }
}
