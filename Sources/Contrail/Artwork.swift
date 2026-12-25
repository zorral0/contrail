import FlightCore
import SwiftUI

/// Airline brand colors.
enum Livery {
    static func palette(_ code: String) -> (primary: Color, accent: Color) {
        let known: [String: (UInt32, UInt32)] = [
            "AC": (0x1B1D21, 0xD2202E), "WS": (0x0A8A8F, 0x26C6DA), "PD": (0x14274A, 0x4C86C6),
            "TS": (0x1D6FB8, 0x62B6FF), "F8": (0x62B32E, 0x1F2421), "UA": (0x0033A0, 0x5BA4F5),
            "DL": (0x003268, 0xC8102E), "AA": (0x1F4E8C, 0xC8102E), "WN": (0x304CB2, 0xFFBF27),
            "B6": (0x00205B, 0x00A1E0), "AS": (0x01426A, 0x36A79C), "NK": (0xF7D117, 0x1C1C1E),
            "F9": (0x006643, 0x76B82A), "HA": (0x413691, 0xD21F8F), "SY": (0x0B4EA2, 0xF5A623),
            "G4": (0x005DAA, 0xF7941D), "BA": (0x075AAA, 0xE21836), "VS": (0xC8102E, 0x4B1D52),
            "LH": (0x05164D, 0xFFB81C), "AF": (0x002157, 0xE10A17), "KL": (0x00A1DE, 0x003145),
            "LX": (0xC8102E, 0xE6E6EA), "OS": (0xE01A22, 0x005AA0), "SN": (0x003C71, 0xE31C24),
            "SK": (0x000099, 0x3894E8), "AY": (0x0B1560, 0x8FA3D9), "FI": (0x0B3F8C, 0xF2A900),
            "IB": (0xD71920, 0xF6B500), "VY": (0xFFCC00, 0x5E6063), "UX": (0x0081C6, 0x62C6F2),
            "TP": (0x007A33, 0xE4002B), "AZ": (0x003A70, 0x0096D6), "EI": (0x006272, 0x00A651),
            "FR": (0x073590, 0xF1C933), "U2": (0xFF6600, 0xFFFFFF), "W6": (0xC6007E, 0x06038D),
            "DY": (0xD81939, 0x1D2D50), "LO": (0x0C2340, 0x6CACE4), "BT": (0xA8C81E, 0x0C3A4E),
            "LS": (0xD2202E, 0xFFFFFF), "BY": (0x00A3E0, 0xD40E14), "HV": (0x00D66C, 0x004B2D),
            "PC": (0xFFB81C, 0xD81E05), "A3": (0x00338D, 0x00AEEF), "TK": (0xC8102E, 0x1F2429),
            "LY": (0x0038A8, 0x58B0F5), "EK": (0xD71921, 0xC69C3A), "QR": (0x5C0632, 0x8E1850),
            "EY": (0x8B6E4E, 0xC4A77D), "FZ": (0x0077C8, 0xF58220), "SV": (0x006C35, 0xC6A253),
            "GF": (0x6B4C35, 0xC59B27), "MS": (0x002B5C, 0xC5A059), "AT": (0xB5002A, 0x006233),
            "ET": (0x008A3C, 0xFCD116), "KQ": (0xC8102E, 0x006633), "SA": (0x002664, 0xE03C31),
            "AI": (0xB81D33, 0x5D194E), "6E": (0x001B94, 0x457BE8), "SG": (0xE31E24, 0xFFCC00),
            "SQ": (0x002664, 0xFCB131), "TR": (0xFFE100, 0x1A1A1A), "CX": (0x006564, 0xA8C8C4),
            "JL": (0xC8102E, 0x222224), "NH": (0x00468D, 0x1B93D1), "KE": (0x00256C, 0x7BAFD4),
            "OZ": (0x5B4B49, 0xE31837), "CI": (0x003B7E, 0xD94883), "BR": (0x006B3F, 0xF37021),
            "CA": (0xC8102E, 0x1E3A5F), "MU": (0x003478, 0xE1251B), "CZ": (0x008BD0, 0xE4002B),
            "HU": (0xD2202E, 0xF5B82E), "TG": (0x461D7C, 0xE5007D), "MH": (0x0033A0, 0xED1C24),
            "AK": (0xE31837, 0xFFFFFF), "GA": (0x00678E, 0x00A8C6), "VN": (0x006885, 0xC6A253),
            "PR": (0x0038A8, 0xCE1126), "5J": (0xFCD116, 0x0066B3), "QF": (0xE40000, 0xFFFFFF),
            "VA": (0x5C068C, 0xE01A22), "JQ": (0xFF5100, 0x333333), "NZ": (0x141619, 0xFFFFFF),
            "FJ": (0x3D2618, 0x00A8B5), "AM": (0x0B2343, 0xC8102E), "Y4": (0xA6128A, 0x3DB64F),
            "VB": (0x008A3C, 0xFFFFFF), "AV": (0xDA291C, 0xFFFFFF), "CM": (0x0032A0, 0xC5A059),
            "LA": (0x1B0088, 0xE8114B), "G3": (0xFF6700, 0xFFFFFF), "AD": (0x003DA5, 0x00A3E0),
            "AR": (0x007BC4, 0x5CC8FF),
        ]
        if let k = known[code.uppercased()] { return (Color(hex: k.0), Color(hex: k.1)) }
        let h = code.uppercased().unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 360 }
        return (Color(hue: Double(h) / 360, saturation: 0.72, brightness: 0.58), Color(hue: Double((h + 28) % 360) / 360, saturation: 0.78, brightness: 0.76))
    }
    static func color(_ code: String) -> Color { palette(code).primary }
}

/// The airline's logo, straight on the page. Dark logos have a white version for dark mode.
struct AirlineMark: View {
    let code: String
    var size: CGFloat = 15
    /// A fixed width, for lists where the names should line up.
    var column: CGFloat?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Group {
            if let i = (scheme == .dark ? Art.image("Logos/\(code)-dark") : nil) ?? Art.image("Logos/\(code)") { i.resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(height: size) }
            else if let i = Airlines.find(code).flatMap({ Art.image("Tails/\($0.icao)") }) { i.resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(height: size).shadow(color: scheme == .dark ? .white.opacity(0.35) : .black.opacity(0.22), radius: 0.5) }
            else { Image(systemName: "airplane").font(.system(size: size * 0.85)).rotationEffect(.degrees(-45)).frame(height: size) }
        }.fixedSize().frame(width: column).accessibilityHidden(true)
    }
}

/// The flight's path through the sky: climb, cruise, descent. The part flown is drawn solid.
struct FlightPath: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            let top = r.minY + 2, low = r.maxY - 2, w = r.width
            p.move(to: CGPoint(x: r.minX, y: low)); p.addLine(to: CGPoint(x: r.minX + w * 0.04, y: low))
            p.addCurve(to: CGPoint(x: r.minX + w * 0.26, y: top), control1: CGPoint(x: r.minX + w * 0.13, y: low), control2: CGPoint(x: r.minX + w * 0.15, y: top))
            p.addLine(to: CGPoint(x: r.minX + w * 0.74, y: top))
            p.addCurve(to: CGPoint(x: r.minX + w * 0.96, y: low), control1: CGPoint(x: r.minX + w * 0.85, y: top), control2: CGPoint(x: r.minX + w * 0.87, y: low))
            p.addLine(to: CGPoint(x: r.maxX, y: low))
        }
    }
}

struct RouteLine: View {
    let progress: Double, color: Color
    var body: some View {
        let p = min(1, max(0, progress))
        FlightPath().stroke(Ink.idle.opacity(0.5), style: .init(lineWidth: 2, lineCap: .round, dash: [1, 5]))
            .overlay { FlightPath().trim(from: 0, to: p).stroke(color, style: .init(lineWidth: 2.2, lineCap: .round, lineJoin: .round)) }
            .overlay {
                GeometryReader { g in
                    if p > 0, p < 1, let at = FlightPath().path(in: CGRect(origin: .zero, size: g.size)).trimmedPath(from: 0, to: max(0.001, p)).currentPoint {
                        Image(systemName: "airplane").font(.system(size: 14, weight: .bold)).foregroundStyle(color)
                            .rotationEffect(.degrees(p < 0.25 && p > 0.05 ? -22 : p > 0.75 && p < 0.95 ? 22 : 0)).position(at)
                    }
                }
            }
            .frame(height: 22).animation(.smooth, value: progress).accessibilityHidden(true)
    }
}

/// A country's flag cropped to a disc.
struct RoundFlag: View {
    let country: String
    var size: CGFloat = 26
    var body: some View { Text(Flag.of(country)).font(.system(size: size * 1.75)).fixedSize().frame(width: size, height: size).clipShape(.circle).overlay { Circle().strokeBorder(.black.opacity(0.1), lineWidth: 0.5) }.accessibilityHidden(true) }
}
