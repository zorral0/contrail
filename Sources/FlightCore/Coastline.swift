import Foundation

/// Land outlines as points on a unit sphere, ready to draw on a turning globe.
public enum Coastline {
    public static let rings: [[SIMD3<Double>]] = CoastData.rings.split(separator: "\n").map { line in
        line.split(separator: " ").compactMap { pair in
            let p = pair.split(separator: ",").compactMap { Double($0) }
            guard p.count == 2 else { return nil }
            let lo = p[0] * .pi / 180, la = p[1] * .pi / 180
            return SIMD3(cos(la) * sin(lo), sin(la), cos(la) * cos(lo))
        }
    }
}
