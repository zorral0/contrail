import Foundation

/// Easing into a new time zone, from the usual sleep-clinic rules: the body moves about an hour a day, a little faster going west;
/// bright light just after its coldest point (some two hours before waking) moves it earlier, and light just before moves it later.
public struct JetLagPlan: Sendable, Equatable {
    public struct Day: Sendable, Equatable, Identifiable {
        public let id: Int
        /// Local hours of the day, from 0 to 24.
        public let bright: ClosedRange<Double>, dim: ClosedRange<Double>
    }
    /// Hours the clock moves. Positive when the destination is ahead.
    public let shift: Double
    /// The shorter way round for the body: earlier (true) or later.
    public let earlier: Bool
    public let days: [Day]
    public let daysToAdjust: Int

    /// Nil when the change is too small, or the stay too short, to be worth it.
    public init?(from a: TimeZone, to b: TimeZone, arriving: Date, wake: Double = 7.5, stay: Double? = nil) {
        let s = Double(b.secondsFromGMT(for: arriving) - a.secondsFromGMT(for: arriving)) / 3600
        guard abs(s) >= 3, stay ?? 99 >= 2.5 else { return nil }
        // Ten hours ahead is easier as fourteen behind.
        let ahead = s > 9 ? s - 24 : s < -12 ? s + 24 : s
        shift = s; earlier = ahead > 0; let rate = ahead > 0 ? 1.0 : 1.5, total = Int((abs(ahead) / rate).rounded(.up)); daysToAdjust = total
        func clock(_ x: Double) -> Double { let m = x.truncatingRemainder(dividingBy: 24); return m < 0 ? m + 24 : m }
        var out: [Day] = []
        for d in 0..<min(3, total) {
            // The body's coldest point, in destination time, moving a little each day.
            let left = max(0, abs(ahead) - Double(d) * rate), low = clock(wake - 2.5 + (ahead > 0 ? left : -left))
            let seek = ahead > 0 ? (low, low + 3) : (low - 3, low), avoid = ahead > 0 ? (low - 3, low) : (low, low + 3)
            // Kept to waking hours. Light while you'd be asleep isn't something to plan.
            func awake(_ r: (Double, Double)) -> ClosedRange<Double>? { let x = clock(r.0), y = x + 3, lo = max(x, 7), hi = min(y, 23); return hi - lo >= 1 ? lo...hi : y - 24 > 8 ? 7...(y - 24) : nil }
            let good = awake(seek) ?? (ahead > 0 ? 7...10 : 17...20), bad = awake(avoid) ?? (ahead > 0 ? 20...23 : 7...9)
            out.append(Day(id: d, bright: good, dim: bad))
        }
        days = out
    }

    /// The day to go by now: the first one until you land, then whichever one it is. Hours before you're out of the airport are left out,
    /// and when that leaves nothing the plan starts the next morning. Nil once it's over.
    public func today(at now: Date, landing: Date, in z: TimeZone) -> (date: Date, bright: ClosedRange<Double>?, dim: ClosedRange<Double>?)? {
        var c = Calendar(identifier: .gregorian); c.timeZone = z
        let first = c.startOfDay(for: landing), i = max(0, c.dateComponents([.day], from: first, to: c.startOfDay(for: now)).day ?? 0)
        guard i < days.count else { return nil }
        guard i == 0 else { return (c.date(byAdding: .day, value: i, to: first)!, days[i].bright, days[i].dim) }
        let out = (landing.timeIntervalSince(first) / 1800).rounded(.up) / 2 + 1
        func after(_ r: ClosedRange<Double>) -> ClosedRange<Double>? { let a = max(out, r.lowerBound); return r.upperBound - a >= 1 ? a...r.upperBound : nil }
        let b = after(days[0].bright), d = after(days[0].dim)
        if b == nil, d == nil, days.count > 1 { return (c.date(byAdding: .day, value: 1, to: first)!, days[1].bright, days[1].dim) }
        return (first, b, d)
    }
}
