import Foundation

/// What stands between one gate and the next, with typical times. Rules of thumb, not live queues.
public struct ConnectionGuide: Sendable {
    public struct Step: Hashable, Sendable { public let icon, title, note: String; public let minutes: Double }
    public let steps: [Step]
    public var minutes: Double { steps.reduce(0) { $0 + $1.minutes } }

    static let schengen: Set<String> = ["Austria", "Belgium", "Bulgaria", "Croatia", "Czech Republic", "Czechia", "Denmark", "Estonia", "Finland", "France", "Germany", "Greece", "Hungary", "Iceland", "Italy", "Latvia", "Lithuania", "Luxembourg", "Malta", "Netherlands", "Norway", "Poland", "Portugal", "Romania", "Slovakia", "Slovenia", "Spain", "Sweden", "Switzerland"]
    static let preclearance: Set<String> = ["YYZ", "YUL", "YVR", "YYC", "YEG", "YOW", "YWG", "YHZ", "DUB", "SNN", "AUH", "NAS", "BDA", "AUA"]
    static func us(_ c: String) -> Bool { c == "United States" || c == "USA" || c == "Puerto Rico" }
    static func canada(_ c: String) -> Bool { c == "Canada" }

    public init(from a: Flight, to b: Flight) {
        let here = b.origin, from = a.origin.country, to = b.destination.country, land = here.country
        func same(_ x: String, _ y: String) -> Bool { x == y || (Self.us(x) && Self.us(y)) || (Self.schengen.contains(x) && Self.schengen.contains(y)) }
        let arriving = !same(from, land), leaving = !same(to, land), cleared = arriving && Self.us(land) && Self.preclearance.contains(a.origin.code)
        var s: [Step] = []
        let front = a.cabin == .business || a.cabin == .first
        s.append(.init(icon: "figure.walk", title: "Get off the plane", note: a.seat.map { "Seat \($0)" } ?? "", minutes: front ? 5 : 12))
        if arriving, !cleared, Self.us(land) || !leaving {
            s.append(.init(icon: "person.text.rectangle", title: "Passport control", note: "Entering \(land)", minutes: 25))
            s.append(.init(icon: "suitcase.rolling", title: "Bags and customs", note: Self.us(land) ? "Collect and recheck your bags" : "Ask if you need to collect your bags", minutes: Self.us(land) ? 25 : 15))
            s.append(.init(icon: "shield.lefthalf.filled", title: "Security", note: "", minutes: 15))
        } else if arriving, !cleared {
            s.append(.init(icon: "shield.lefthalf.filled", title: "Security", note: "", minutes: 15))
        }
        if leaving, Self.us(to), Self.preclearance.contains(here.code) {
            s.append(.init(icon: "person.text.rectangle", title: "US passport control", note: "Before boarding", minutes: 30))
        } else if leaving, !arriving, !Self.us(land), !Self.canada(land), land != "United Kingdom", land != "Ireland" {
            s.append(.init(icon: "person.text.rectangle", title: "Passport control", note: "Leaving \(Self.schengen.contains(land) ? "the Schengen area" : land)", minutes: 15))
        }
        if let x = a.arrivalTerminal, let y = b.terminal, x != y { s.append(.init(icon: "tram", title: "Terminal \(x) to \(y)", note: "", minutes: 20)) }
        else { s.append(.init(icon: "figure.walk.motion", title: b.gate.map { "Walk to gate \($0)" } ?? "Walk to your gate", note: a.arrivalGate.map { "From \($0)" } ?? "", minutes: 10)) }
        s.append(.init(icon: "door.left.hand.closed", title: "Gate closes", note: "15min before departure", minutes: 15))
        steps = s
    }
}
