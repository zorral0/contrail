import SwiftUI

/// Contrail's own icons, drawn solid with the details cut out.
enum Glyph {
    /// A plane in a disc, with a small clock for what's coming up.
    struct Flights: View {
        var body: some View {
            ZStack {
                Circle().frame(width: 19, height: 19)
                Image(systemName: "airplane").font(.system(size: 11.5, weight: .bold)).rotationEffect(.degrees(-45)).offset(x: -0.8, y: -0.4).blendMode(.destinationOut)
                Circle().frame(width: 13, height: 13).offset(x: 7.5, y: 5.5).blendMode(.destinationOut)
                Circle().frame(width: 10.5, height: 10.5).offset(x: 7.5, y: 5.5)
                Path { $0.move(to: CGPoint(x: 17.5, y: 13)); $0.addLine(to: CGPoint(x: 17.5, y: 15.7)); $0.addLine(to: CGPoint(x: 19.5, y: 16.7)) }.stroke(style: .init(lineWidth: 1.3, lineCap: .round, lineJoin: .round)).blendMode(.destinationOut)
            }.frame(width: 20, height: 20).compositingGroup()
        }
    }
    /// A passport with another tucked behind it.
    struct Passport: View {
        var body: some View {
            ZStack {
                RoundedRectangle(cornerRadius: 2.6).frame(width: 13, height: 17).rotationEffect(.degrees(9)).offset(x: 3, y: 0.6)
                RoundedRectangle(cornerRadius: 3.4).frame(width: 15.4, height: 20.4).offset(x: -1.6).blendMode(.destinationOut)
                RoundedRectangle(cornerRadius: 2.6).frame(width: 13, height: 18).offset(x: -1.6)
                Image(systemName: "globe").font(.system(size: 8.5, weight: .bold)).offset(x: -1.6, y: -1.8).blendMode(.destinationOut)
                Capsule().frame(width: 6, height: 1.5).offset(x: -1.6, y: 5.4).blendMode(.destinationOut)
            }.frame(width: 20, height: 20).compositingGroup()
        }
    }
    /// Two people, one a little behind.
    struct Friends: View {
        var body: some View {
            ZStack {
                person.scaleEffect(0.84).offset(x: 5, y: 0.6)
                person.scaleEffect(1.2).offset(x: -2.6, y: 0.4).blendMode(.destinationOut)
                person.offset(x: -2.6, y: 0.4)
            }.frame(width: 22, height: 20).compositingGroup()
        }
        private var person: some View { ZStack { Circle().frame(width: 7.6, height: 7.6).offset(y: -5.2); UnevenRoundedRectangle(topLeadingRadius: 6.4, bottomLeadingRadius: 2.4, bottomTrailingRadius: 2.4, topTrailingRadius: 6.4).frame(width: 13, height: 8).offset(y: 4.4) } }
    }
    /// A control tower: cab, windows and stem.
    struct Tower: View {
        var body: some View {
            ZStack {
                Path { p in
                    p.addLines([CGPoint(x: 2.2, y: 4.4), CGPoint(x: 15.8, y: 4.4), CGPoint(x: 13.4, y: 10.4), CGPoint(x: 4.6, y: 10.4)]); p.closeSubpath()
                    p.addLines([CGPoint(x: 6.6, y: 11.4), CGPoint(x: 11.4, y: 11.4), CGPoint(x: 12.2, y: 18), CGPoint(x: 5.8, y: 18)]); p.closeSubpath()
                    p.addRect(CGRect(x: 8.4, y: 0.6, width: 1.3, height: 3.4))
                }
                Path { p in for x in [6.1, 9.0, 11.9] { p.move(to: CGPoint(x: x + (x - 9) * 0.12, y: 5.7)); p.addLine(to: CGPoint(x: x - (x - 9) * 0.12, y: 9)) } }.stroke(style: .init(lineWidth: 1.7)).blendMode(.destinationOut)
            }.frame(width: 18, height: 18.5).compositingGroup()
        }
    }
    /// A boarding pass: tear line, plane and a line of print.
    struct Ticket: View {
        var body: some View {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2.5).frame(width: 23, height: 14)
                Image(systemName: "airplane").font(.system(size: 6.5, weight: .bold)).offset(x: 2.6, y: 2.2).blendMode(.destinationOut)
                Path { p in for y in stride(from: 1.2, to: 14, by: 2.4) { p.addRect(CGRect(x: 16.6, y: y, width: 1.1, height: 1.3)) }; p.addRect(CGRect(x: 3, y: 10, width: 10.5, height: 1.3)) }.blendMode(.destinationOut)
                Circle().frame(width: 3, height: 3).offset(x: 15.7, y: -1.5).blendMode(.destinationOut); Circle().frame(width: 3, height: 3).offset(x: 15.7, y: 12.5).blendMode(.destinationOut)
            }.frame(width: 23, height: 14).compositingGroup()
        }
    }
    /// An airline seat from the side.
    struct Seat: View {
        var body: some View {
            Canvas { g, _ in
                func line(_ w: CGFloat, _ p: CGPoint...) { var q = Path(); q.addLines(p); g.stroke(q, with: .foreground, style: .init(lineWidth: w, lineCap: .round, lineJoin: .round)) }
                line(4.2, CGPoint(x: 4.2, y: 4.6), CGPoint(x: 6.2, y: 12.4), CGPoint(x: 14.2, y: 12.4))
                line(3.2, CGPoint(x: 3.5, y: 2), CGPoint(x: 3.9, y: 3.6))
                line(1.9, CGPoint(x: 9.2, y: 7.6), CGPoint(x: 14.8, y: 7.6))
                line(1.7, CGPoint(x: 8, y: 14), CGPoint(x: 7, y: 17.8)); line(1.7, CGPoint(x: 13, y: 14), CGPoint(x: 14, y: 17.8))
                line(1.7, CGPoint(x: 5.6, y: 18), CGPoint(x: 15.4, y: 18))
            }.frame(width: 19, height: 19)
        }
    }
    /// Two places and the way between them.
    struct Route: View {
        var body: some View {
            ZStack {
                Path { $0.move(to: CGPoint(x: 4, y: 15)); $0.addLine(to: CGPoint(x: 15, y: 4)) }.stroke(lineWidth: 1.7)
                Circle().frame(width: 6.5, height: 6.5).position(x: 3.8, y: 15.2); Circle().frame(width: 6.5, height: 6.5).position(x: 15.2, y: 3.8)
            }.frame(width: 19, height: 19)
        }
    }
    /// A luggage tag with a flight number.
    struct Number: View {
        var body: some View {
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 2.5, bottomTrailingRadius: 2.5, topTrailingRadius: 5).frame(width: 16, height: 19)
                Circle().frame(width: 3.2, height: 3.2).offset(y: -5.8).blendMode(.destinationOut)
                Text("123").font(.system(size: 7, weight: .heavy)).offset(y: 3).blendMode(.destinationOut)
            }.frame(width: 19, height: 19).compositingGroup()
        }
    }
    /// Out and back.
    struct Return: View {
        var body: some View {
            ZStack {
                Image(systemName: "airplane").font(.system(size: 9.5, weight: .bold)).offset(x: 3.5, y: -4.5)
                Image(systemName: "airplane").font(.system(size: 9.5, weight: .bold)).rotationEffect(.degrees(180)).offset(x: -3.5, y: 4.5)
                Circle().trim(from: 0.53, to: 0.66).stroke(style: .init(lineWidth: 1.5, lineCap: .round, dash: [0.1, 3])).frame(width: 18, height: 18)
                Circle().trim(from: 0.03, to: 0.16).stroke(style: .init(lineWidth: 1.5, lineCap: .round, dash: [0.1, 3])).frame(width: 18, height: 18)
            }.frame(width: 20, height: 20)
        }
    }
}
