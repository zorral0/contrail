import ActivityKit
import FlightCore
import Security
import SwiftUI

/// What the Lock Screen, the Dynamic Island and the widgets need to know about a flight. The app writes it; the widgets only read it.
struct NextUp: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    let code, number: String
    let from, fromCity, to, toCity: String
    let fromZone, toZone: String
    var leaves, lands, plannedLeaves, plannedLands: Date
    var takeoff, landing: Date
    /// Set once each has really been seen, so a late flight isn't shown as gone.
    var tookOff, landed: Bool
    var terminal, gate, arrivalTerminal, arrivalGate, belt, seat: String?
    var cancelled: Bool
    var aircraft: String

    enum Stage: Hashable, Sendable { case waiting, flying, arrived, cancelled }
    func stage(_ now: Date) -> Stage { cancelled ? .cancelled : landed || now >= landing ? .arrived : tookOff || now >= takeoff ? .flying : .waiting }
    var designator: String { "\(code) \(number)" }
    /// Minutes behind the timetable at the end that matters now.
    func late(_ now: Date) -> Int { Int((stage(now) == .waiting ? leaves.timeIntervalSince(plannedLeaves) : lands.timeIntervalSince(plannedLands)) / 60) }
    func status(_ now: Date) -> (text: String, color: Color) {
        if cancelled { return ("Canceled", Tint.bad) }
        let m = late(now); if m >= 15 { return ("\(Self.span(m)) Late", Tint.bad) }; if m >= 5 { return ("\(Self.span(m)) Late", Tint.warn) }; if m <= -5 { return ("\(Self.span(-m)) Early", Tint.good) }
        return ("On Time", Tint.good)
    }
    static func span(_ m: Int) -> String { m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }
    var fromTime: String { Self.time(leaves, fromZone) }
    var toTime: String { Self.time(lands, toZone) }
    static func time(_ d: Date, _ zone: String) -> String { var s = Date.FormatStyle.dateTime.hour().minute(); s.timeZone = TimeZone(identifier: zone) ?? .current; return d.formatted(s).replacingOccurrences(of: "\u{202F}", with: "\u{2005}") }
    static func day(_ d: Date, _ zone: String) -> String { var s = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day(); s.timeZone = TimeZone(identifier: zone) ?? .current; return d.formatted(s) }
    /// The sign to look for next: your gate before you leave, the belt or the gate you'll pull up to after.
    func sign(_ now: Date) -> (label: String, value: String)? {
        switch stage(now) {
        case .cancelled: nil
        case .waiting: gate.map { ("Gate", $0) } ?? terminal.map { ("Terminal", $0) }
        case .flying, .arrived: belt.map { ("Bags", $0) } ?? arrivalGate.map { ("Gate", $0) } ?? arrivalTerminal.map { ("Terminal", $0) }
        }
    }
    /// When what's shown has to change by itself.
    var turns: [Date] { [takeoff, landing] }
}

extension NextUp {
    init(_ f: Flight) {
        id = f.id; code = f.airlineCode; number = f.number; from = f.origin.code; fromCity = f.origin.city; to = f.destination.code; toCity = f.destination.city
        fromZone = f.origin.timeZoneID; toZone = f.destination.timeZoneID
        leaves = f.estimatedDeparture; lands = f.estimatedArrival; plannedLeaves = f.scheduledDeparture; plannedLands = f.scheduledArrival; takeoff = f.takeoff; landing = f.landing
        tookOff = f.live?.tookOff != nil || f.track?.tookOff != nil; landed = f.live?.landed != nil || f.track?.landed != nil
        terminal = f.terminal; gate = f.gate; arrivalTerminal = f.arrivalTerminal; arrivalGate = f.arrivalGate; belt = f.baggage; seat = f.seat; cancelled = f.cancelled; aircraft = f.aircraft
    }
}

/// Where the app leaves the next few flights for the widgets to find: a keychain entry both can open.
/// An app group is the usual way, but Apple's profiles for free accounts can come back without one.
enum Shelf {
    private static var entry: [CFString: Any] {
        var e: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "local.contrail.next", kSecAttrAccount: "flights"]
        if let g = Bundle.main.object(forInfoDictionaryKey: "ContrailShelf") as? String { e[kSecAttrAccessGroup] = g }
        return e
    }
    static func read() -> [NextUp] {
        var out: CFTypeRef?
        guard SecItemCopyMatching(entry.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return [] }
        return (try? JSONDecoder().decode([NextUp].self, from: d)) ?? []
    }
    /// True when something changed.
    @discardableResult static func write(_ n: [NextUp]) -> Bool {
        guard n != read(), let d = try? JSONEncoder().encode(n) else { return false }
        let new: [CFString: Any] = [kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let s = SecItemUpdate(entry as CFDictionary, new as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound && SecItemAdd(entry.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

struct FlightActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable { var flight: NextUp }
    let id: UUID
}

/// The app's status colors, for the surfaces that can't see its theme.
enum Tint {
    static let good = pair(0x13873F, 0x2BD07F), warn = pair(0xA86100, 0xF0A52C), bad = pair(0xD23324, 0xFF5A4B), blue = pair(0x1268D8, 0x5BA0FF)
    static let sign = Color(red: 0.988, green: 0.784, blue: 0.129)
    static let panel = pair(0xFFFFFF, 0x19191C), soft = pair(0x717178, 0x9A9AA0), line = pair(0xE1E1E6, 0x3A3A3F)
    private static func pair(_ l: UInt32, _ d: UInt32) -> Color { Color(uiColor: UIColor { let v = $0.userInterfaceStyle == .dark ? d : l; return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }) }
}
