import FlightCore
import SwiftUI

extension Friend {
    private static let tints: [(UInt32, UInt32)] = [(0x5B8DEF, 0x2D5BD1), (0xF08A5D, 0xC8552B), (0x3FB68B, 0x1F8761), (0xB678E8, 0x8443BE), (0xE8708F, 0xBD3A5E), (0x3DB2C9, 0x1B7F96), (0xD9A440, 0xA87316), (0x7A86A8, 0x4C587C)]
    var paint: LinearGradient { let t = Self.tints[abs(tint) % Self.tints.count]; return LinearGradient(colors: [Color(hex: t.0), Color(hex: t.1)], startPoint: .top, endPoint: .bottom) }
}
struct Face: View {
    let friend: Friend
    var size: CGFloat = 30
    var body: some View { Text(friend.initials.isEmpty ? "?" : friend.initials).font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white).frame(width: size, height: size).background(friend.paint, in: .circle).accessibilityHidden(true) }
}

/// The people whose flights you follow, each with what's next.
struct FriendsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let now: Date
    @State private var naming = false
    @State private var name = ""
    @State private var renaming: Friend?
    @State private var leaving: Friend?
    @State private var older = Set<UUID>()
    var body: some View {
        VStack(spacing: 0) {
            ScreenTitle(title: "Friends") {
                if !model.friends.isEmpty { Button { name = ""; naming = true } label: { RoundIcon(name: "person.badge.plus") }.accessibilityLabel("Add a friend") }
                MoveButton(); MoreMenu()
            }.padding(.horizontal, 15).padding(.top, 14).padding(.bottom, 8)
            if model.friends.isEmpty { empty } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(order) { f in card(f) }
                    }.padding(.horizontal, 8).padding(.bottom, 90)
                }.scrollIndicators(.hidden)
            }
        }
        .alert(renaming == nil ? "Add a Friend" : "Rename \(renaming!.name)", isPresented: .init(get: { naming || renaming != nil }, set: { if !$0 { naming = false; renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button(renaming == nil ? "Add" : "Rename") { let n = name.trimmingCharacters(in: .whitespacesAndNewlines); if !n.isEmpty { if let r = renaming { model.rename(r.id, n) } else { model.befriend(n) } } }
        }
        .asks("Remove \(leaving?.name ?? "this friend")?", .init(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), note: "This also removes their flights.") { Button("Remove", role: .destructive) { if let l = leaving { model.unfriend(l.id) } } }
    }
    /// Whoever is in the air comes first, then whoever leaves soonest.
    private var order: [Friend] {
        func key(_ f: Friend) -> Date { f.flights.filter { !$0.isOver(now) }.map(\.scheduledDeparture).min() ?? .distantFuture }
        return model.friends.sorted { (key($0), $0.name) < (key($1), $1.name) }
    }
    private var empty: some View {
        VStack(spacing: 14) {
            HStack(spacing: -9) { ForEach([("Ada Moss", 0), ("Ben Lowe", 1), ("Cleo Hart", 2)], id: \.1) { n, i in Face(friend: Friend(name: n, tint: i), size: 40).overlay(Circle().stroke(Ink.panel, lineWidth: 3)) } }
            VStack(spacing: 4) { Text("Follow a Friend’s Flight").font(.system(size: 15, weight: .bold)); Text("Add their flight or paste one they sent you.").font(.system(size: 12)).foregroundStyle(Ink.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            Button { name = ""; naming = true } label: { Text("Add a Friend").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 34).background(Color(hex: 0x0A74E6), in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
        }.padding(.horizontal, 34).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
    }
    private func card(_ f: Friend) -> some View {
        let next = f.flights.filter { !$0.isOver(now) }.sorted { $0.scheduledDeparture < $1.scheduledDeparture }, past = f.flights.filter { $0.isOver(now) }.sorted { $0.scheduledDeparture > $1.scheduledDeparture }, on = model.friendID == f.id
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { withAnimation(still ? nil : .swap) { model.friendID = on ? nil : f.id } } label: {
                    HStack(spacing: 10) { Face(friend: f).overlay { if on { Circle().strokeBorder(Ink.accent, lineWidth: 2).padding(-3.5) } }; VStack(alignment: .leading, spacing: 1) { Text(f.name).font(.system(size: 13.5, weight: .bold)).lineLimit(1); Text(state(next, past)).font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1) }; Spacer(minLength: 0) }.contentShape(.rect)
                }.buttonStyle(Press()).accessibilityHint("Shows their trip on the map")
                Menu {
                    Button("Add a Flight", systemImage: "plus") { model.startAdding(for: f.id) }
                    Button("Paste a Flight", systemImage: "doc.on.clipboard") { paste(f) }
                    Divider()
                    Button("Rename", systemImage: "pencil") { name = f.name; renaming = f }
                    Button("Remove \(f.firstName)", systemImage: "trash", role: .destructive) { leaving = f }
                } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.soft).frame(width: 30, height: 30).contentShape(.rect) }.menuIndicator(.hidden).buttonStyle(.plain).accessibilityLabel("More for \(f.name)")
            }.padding(.leading, 12).padding(.trailing, 7).frame(height: 54)
            ForEach(next) { x in Hairline(); row(x) }
            if next.isEmpty {
                Hairline()
                HStack(spacing: 0) { choice("plus", "Add a Flight") { model.startAdding(for: f.id) }; Rectangle().fill(Ink.line).frame(width: 1, height: 38); choice("doc.on.clipboard", "Paste One") { paste(f) } }
            }
            if !past.isEmpty {
                Hairline()
                Button { withAnimation(still ? nil : .swap) { if older.remove(f.id) == nil { older.insert(f.id) } } } label: { HStack { Text("\(past.count) past \(past.count == 1 ? "flight" : "flights")"); Spacer(); Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold)).rotationEffect(.degrees(older.contains(f.id) ? 180 : 0)) }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.soft).padding(.horizontal, 12).frame(height: 32).contentShape(.rect) }.buttonStyle(Press())
                if older.contains(f.id) { ForEach(past.prefix(20)) { x in Button { model.open(x) } label: { ShortRow(flight: x, year: true).padding(.horizontal, -3) }.buttonStyle(Press()).glow() } }
            }
        }.background(Ink.band, in: .rect(cornerRadius: 16, style: .continuous)).clipShape(.rect(cornerRadius: 16, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.line) }
    }
    private func row(_ x: Flight) -> some View { Button { model.open(x) } label: { FlightRow(flight: x, now: now).padding(.leading, -8).padding(.trailing, -3) }.buttonStyle(Press()).glow().contextMenu { Button("Edit") { model.editing = x }; Button("Delete", role: .destructive) { model.delete(x) } } }
    private func choice(_ i: String, _ t: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { HStack(spacing: 6) { Image(systemName: i).font(.system(size: 11, weight: .bold)); Text(t).font(.system(size: 12, weight: .semibold)) }.foregroundStyle(Ink.accent).frame(maxWidth: .infinity).frame(height: 38).contentShape(.rect) }.buttonStyle(Press()) }
    private func state(_ next: [Flight], _ past: [Flight]) -> String {
        if let f = next.first(where: { $0.isMoving(now) }) { return "Flying to \(f.destination.city)" }
        if let f = next.first(where: { !$0.cancelled }) { let w = f.estimatedDeparture.timeIntervalSince(now); return w < 0 ? "Due to leave \(f.origin.city)" : "Leaves for \(f.destination.city) in \(Show.span(w))" }
        if let f = past.first(where: { !$0.cancelled }) { return "Last seen in \(f.destination.city), \(Show.day(f.estimatedArrival, f.destination.timeZone))" }
        return "No flights yet"
    }
    private func paste(_ f: Friend) {
        guard let t = Clip.read(), !SmartFlightInput.extractFlights(from: t, now: now).flights.isEmpty else { model.message = "No flight on the clipboard. Copy one \(f.firstName) shared, or a booking email, and try again."; return }
        model.paste(t, for: f.id)
    }
}

/// Lights a row up a little while the pointer is on it.
private struct Glow: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View { content.background(Ink.text.opacity(over ? 0.05 : 0)).onHover { over = $0 }.animation(.easeOut(duration: over ? 0.06 : 0.22), value: over) }
}
extension View { func glow() -> some View { modifier(Glow()) } }
