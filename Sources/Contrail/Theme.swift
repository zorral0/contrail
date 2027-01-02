import FlightCore
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    /// A color that follows light and dark mode.
    init(_ light: UInt32, _ dark: UInt32) {
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { NSColor(Color(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)) })
        #else
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #endif
    }
}

/// Surfaces stay neutral. Green, amber and red mean flight status; blue means routes and controls.
enum Ink {
    static let panel = Color(0xFFFFFF, 0x19191C)
    static let raised = Color(0xF1F1F4, 0x28282C)
    static let band = Color(0xF6F6F8, 0x212125)     // a highlighted row
    static let line = Color(0xE1E1E6, 0x323236)
    static let text = Color(0x111114, 0xE2E2E4)
    static let soft = Color(0x717178, 0x8E8E94)
    static let idle = Color(0xB4B4BA, 0x5A5A60)
    static let accent = Color(0x1268D8, 0x2F83F7)
    static let route = Color(hex: 0x6FA8FF)
    static let good = Color(0x13873F, 0x17BC6B)
    static let warn = Color(0xA86100, 0xF0A52C)
    static let bad = Color(0xD23324, 0xF2493A)
    static let sign = Color(hex: 0xFCC821)      // airport gate signs
    static let share = Color(hex: 0x0091FF)
    static let violet = Color(hex: 0x1D005F)    // passport pages
}

extension Font {
    static func code(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
    static func figure(_ size: CGFloat, _ w: Font.Weight = .semibold) -> Font { .system(size: size, weight: w).monospacedDigit() }
}

extension Animation {
    /// Sheets: quick to leave, slow to settle, never past the end.
    static let panel = Animation.spring(duration: 0.5, bounce: 0)
    static let swap = Animation.spring(duration: 0.34, bounce: 0)
}

enum Show {
    static func time(_ d: Date, _ z: TimeZone) -> String {
        var s = Date.FormatStyle.dateTime.hour().minute(); s.timeZone = z
        return d.formatted(s).replacingOccurrences(of: "\u{202F}", with: "\u{2005}").replacingOccurrences(of: " ", with: "\u{2005}")
    }
    static func day(_ d: Date, _ z: TimeZone, year: Bool = false) -> String {
        var s = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated); if year { s = s.year() }
        s.timeZone = z; return d.formatted(s)
    }
    static func span(_ seconds: TimeInterval) -> String {
        let m = max(0, Int((seconds / 60).rounded()))
        if m >= 2880 { return "\(m / 1440) days" }
        if m >= 60 { return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }
        return "\(m)m"
    }
    /// The longer form used on a flight's own page: 2h 19min.
    static func long(_ seconds: TimeInterval) -> String { let t = span(seconds); return t.hasSuffix("m") ? t + "in" : t }
    static func number(_ x: Double) -> String { Int(x.rounded()).formatted() }
    static var useMiles: Bool {
        get {
            if let v = Settings.store.object(forKey: "useMiles") as? Bool { return v }
            return Locale.current.measurementSystem != .metric
        }
        set { Settings.store.set(newValue, forKey: "useMiles") }
    }
    static func distanceValue(_ km: Double, miles: Bool = Show.useMiles) -> Double { miles ? km * 0.621371 : km }
    static func distanceUnit(miles: Bool = Show.useMiles) -> String { miles ? "mi" : "km" }
    static func distance(_ km: Double, miles: Bool = Show.useMiles) -> String { "\(number(distanceValue(km, miles: miles))) \(distanceUnit(miles: miles))" }
    static func distanceCompact(_ km: Double, miles: Bool = Show.useMiles) -> String { "\(Int((distanceValue(km, miles: miles) / 1000).rounded()))k" }
    static func speed(_ kmh: Double, miles: Bool = Show.useMiles) -> String { miles ? "\(number(kmh * 0.621371)) mph" : "\(number(kmh)) km/h" }
}

extension Flight {
    var plane: Plane? { Plane.pick(aircraft: aircraft, airline: airlineCode) }
    /// Days between the dates on the clocks at each end.
    var nights: Int {
        func day(_ d: Date, _ z: TimeZone) -> Date { var c = Calendar(identifier: .gregorian); c.timeZone = z; let p = c.dateComponents([.year, .month, .day], from: d); c.timeZone = .gmt; return c.date(from: p)! }
        return Int((day(estimatedArrival, destination.timeZone).timeIntervalSince(day(estimatedDeparture, origin.timeZone)) / 86_400).rounded())
    }
    func isMoving(_ now: Date) -> Bool { [.taxiingOut, .airborne, .taxiingIn].contains(phase(at: now)) }
    /// From takeoff to the gate, the only time it means something to show how far along a flight is.
    func isUnderWay(_ now: Date) -> Bool { [.airborne, .taxiingIn].contains(phase(at: now)) }
    func headline(at now: Date) -> (label: String, value: String) {
        switch phase(at: now) {
        case .scheduled: ("Departs in", Show.span(estimatedDeparture.timeIntervalSince(now)))
        case .taxiingOut, .airborne: ("Landing in", Show.span(estimatedArrival.timeIntervalSince(now)))
        case .taxiingIn: ("At the gate in", Show.span(estimatedArrival.timeIntervalSince(now)))
        case .arrived: ("Arrived", Show.time(estimatedArrival, destination.timeZone))
        case .cancelled: ("Status", "Canceled")
        }
    }
    func punctuality(departure: Bool) -> (text: String, color: Color) {
        if cancelled { return ("Canceled", Ink.bad) }
        let m = Int((departure ? departureDelayMinutes : arrivalDelayMinutes).rounded())
        if m < -4 { return ("\(-m)m Early", Ink.good) }
        if m < 5 { return ("On Time", Ink.good) }
        return (Show.span(Double(m) * 60) + " Late", m < 15 ? Ink.warn : Ink.bad)
    }
    /// Status colors appear once a flight is close enough for them to mean something.
    func statusIsLive(_ now: Date) -> Bool { cancelled || estimatedDeparture.timeIntervalSince(now) < 86_400 }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        // Down at once, back up softly, like a real button.
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.7 : 1).scaleEffect(configuration.isPressed && !still ? 0.975 : 1).animation(configuration.isPressed ? .easeOut(duration: 0.07) : .spring(duration: 0.3, bounce: 0.2), value: configuration.isPressed)
    }
}

extension View {
    /// Liquid Glass on systems that have it, a plain frosted surface elsewhere. For controls that float over a page or the map.
    @ViewBuilder func glass(in shape: some Shape, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, iOS 26, *) { glassEffect(.regular.tint(tint).interactive(), in: shape) }
        else { background(tint ?? Ink.raised.opacity(0.7), in: shape).background(.ultraThinMaterial, in: shape) }
        #else
        background(tint ?? Ink.raised.opacity(0.7), in: shape).background(.ultraThinMaterial, in: shape)
        #endif
    }
}

struct RoundIcon: View {
    let name: String
    var floating = false
    var body: some View {
        let i = Image(systemName: name).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Ink.text).frame(width: 35, height: 35)
        if floating { i.glass(in: .circle).contentShape(.circle) } else { i.background(Ink.raised, in: .circle).contentShape(.circle) }
    }
}

struct Hairline: View { var body: some View { Rectangle().fill(Ink.line).frame(height: 1) } }

extension View {
    /// The thin outlined card most of a page is built from.
    func card() -> some View { clipShape(.rect(cornerRadius: 14, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.line) } }
}

/// YYZ 12:50 PM at one end and YVR 2:50 PM at the other. The gap fills up as the flight goes; before it takes off there's just an arrow.
struct RouteTimes: View {
    let flight: Flight, live: Bool
    var progress: Double?
    var body: some View {
        HStack(spacing: 8) {
            end(true)
            GeometryReader { g in
                let w = g.size.width, x = (progress ?? 0) * w
                if progress != nil {
                    Capsule().fill(Ink.idle.opacity(0.55)).frame(height: 1.5).frame(maxHeight: .infinity)
                    Capsule().fill(flight.punctuality(departure: false).color).frame(width: x, height: 1.5).frame(maxHeight: .infinity)
                    Image(systemName: "airplane").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.text).position(x: min(w - 5, max(5, x)), y: g.size.height / 2)
                } else { Image(systemName: "arrow.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.idle).position(x: w / 2, y: g.size.height / 2) }
            }.frame(minWidth: 16).frame(height: 12).accessibilityHidden(true)
            end(false)
        }
    }
    private func end(_ departure: Bool) -> some View {
        let a = departure ? flight.origin : flight.destination, t = departure ? flight.estimatedDeparture : flight.estimatedArrival
        return HStack(spacing: 5) {
            Text(a.code).foregroundStyle(Ink.soft).accessibilityLabel(departure ? "Leaves \(a.code)" : "Arrives \(a.code)")
            Text(Show.time(t, a.timeZone)).fontWeight(.medium).monospacedDigit().foregroundStyle(live ? flight.punctuality(departure: departure).color : Ink.text).strikethrough(flight.cancelled)
            if !departure, flight.nights != 0 { Text(flight.nights > 0 ? "+\(flight.nights)" : "−\(-flight.nights)").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.soft).baselineOffset(4).padding(.leading, -3).accessibilityLabel("\(flight.nights) day") }
        }.font(.system(size: 12)).fixedSize()
    }
}

struct ArrowDot: View {
    let departure: Bool, color: Color, size: CGFloat
    var body: some View {
        Image(systemName: departure ? "arrow.up.right" : "arrow.down.right").font(.system(size: size * 0.52, weight: .heavy)).foregroundStyle(Ink.panel)
            .frame(width: size, height: size).background(color, in: .circle).accessibilityLabel(departure ? "Departs" : "Arrives")
    }
}

struct GateSign: View {
    let gate: String
    var icon = "arrow.up.right", name = "Gate"
    var body: some View {
        HStack(spacing: 2) { Image(systemName: icon).font(.system(size: 11, weight: .bold)); Text(gate).font(.system(size: 15, weight: .bold)) }
            .foregroundStyle(.black).padding(.horizontal, 7).frame(height: 25).background(Ink.sign, in: .rect(cornerRadius: 6, style: .continuous)).fixedSize().accessibilityElement().accessibilityLabel("\(name) \(gate)")
    }
}

struct Pill: View {
    let text: String, icon: String?, color: Color
    var body: some View {
        HStack(spacing: 4) { if let icon { Image(systemName: icon).font(.system(size: 10.5, weight: .semibold)) }; Text(text) }.font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 7).frame(height: 19).background(color, in: .rect(cornerRadius: 5, style: .continuous)).fixedSize()
    }
}

/// A row of choices where the chosen one is outlined.
struct Chip: View {
    let text: String, on: Bool
    var icon: String?
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            HStack(spacing: 4) { Text(text); if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) } }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? Ink.text : Ink.soft).padding(.horizontal, on ? 12 : 7).frame(height: 28).overlay { if on { Capsule().strokeBorder(Ink.line) } }.contentShape(.capsule)
        }.buttonStyle(Press()).fixedSize().accessibilityAddTraits(on ? .isSelected : [])
    }
}
