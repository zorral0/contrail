import ActivityKit
import FlightCore
import SwiftUI
import WidgetKit

@main struct ContrailWidgets: WidgetBundle {
    var body: some Widget { NextFlightWidget(); FlightLive() }
}

/// Pictures come out of the app this extension ships inside, so nothing is stored twice.
enum Picture {
    static func image(_ name: String) -> Image? {
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        for e in ["heic", "png"] { if let i = UIImage(contentsOfFile: app.appending(path: "Art/\(name).\(e)").path) { return Image(uiImage: i) } }
        return nil
    }
}

struct Mark: View {
    let code: String, size: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if let i = (scheme == .dark ? Picture.image("Logos/\(code)-dark") : nil) ?? Picture.image("Logos/\(code)") ?? Airlines.find(code).flatMap({ Picture.image("Tails/\($0.icao)") }) { i.resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: size * 1.25, height: size) }
        else { Image(systemName: "airplane").font(.system(size: size * 0.8, weight: .semibold)).rotationEffect(.degrees(-45)) }
    }
}

/// The black-on-yellow tag, like the sign over the gate.
struct SignTag: View {
    let label, value: String
    var size: CGFloat = 13
    var body: some View {
        HStack(spacing: 4) { if !label.isEmpty { Text(label).font(.system(size: size * 0.8, weight: .semibold)) }; Text(value).font(.system(size: size, weight: .heavy)) }
            .foregroundStyle(.black).padding(.horizontal, size * 0.5).padding(.vertical, size * 0.18).background(Tint.sign, in: .rect(cornerRadius: size * 0.36, style: .continuous)).lineLimit(1).fixedSize()
    }
}

/// "Departs in" and the time left, which counts down by itself.
struct Countdown: View {
    let flight: NextUp, now: Date
    var size: CGFloat = 22
    var align: HorizontalAlignment = .leading
    var body: some View {
        let s = flight.stage(now), to = s == .waiting ? flight.leaves : flight.landing
        VStack(alignment: align, spacing: 0) {
            switch s {
            case .cancelled: Text(flight.designator).font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(Tint.soft); Text("Canceled").font(.system(size: size, weight: .bold)).foregroundStyle(Tint.bad)
            case .arrived: Text("Landed in").font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(Tint.soft); Text(flight.toCity).font(.system(size: size, weight: .bold)).minimumScaleFactor(0.7)
            default:
                Text(to > now ? (s == .waiting ? "Departs in" : "Lands in") : (s == .waiting ? "Leaving about now" : "Landing about now")).font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(Tint.soft)
                if to.timeIntervalSince(now) > 86_400 { let d = Int((to.timeIntervalSince(now) / 86_400).rounded()); Text("\(d) day\(d == 1 ? "" : "s")").font(.system(size: size, weight: .bold)) }
                else if to > now { Text(to, style: .relative).font(.system(size: size, weight: .bold)).monospacedDigit().multilineTextAlignment(align == .leading ? .leading : .trailing).minimumScaleFactor(0.6) }
                else { Text(s == .waiting ? flight.fromTime : flight.toTime).font(.system(size: size, weight: .bold)) }
            }
        }.lineLimit(1)
    }
}

/// The way across, filling as the flight goes. Before takeoff it's only a plane, so it can't be mistaken for progress.
struct Along: View {
    let flight: NextUp, now: Date
    var body: some View {
        let s = flight.stage(now)
        Group {
            if s == .flying, flight.landing > flight.takeoff { ProgressView(timerInterval: flight.takeoff...flight.landing, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() } }
            else if s == .arrived { ProgressView(value: 1) }
            else { Image(systemName: s == .cancelled ? "xmark" : "airplane").font(.system(size: 14, weight: .semibold)).foregroundStyle(s == .cancelled ? Tint.bad : Tint.soft).frame(maxWidth: .infinity) }
        }.progressViewStyle(.linear).tint(s == .cancelled ? Tint.bad : Tint.blue)
    }
}

// MARK: Lock Screen and Dynamic Island

struct FlightLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivity.self) { c in
            LiveCard(flight: c.state.flight).padding(16).activityBackgroundTint(Tint.panel.opacity(0.82)).activitySystemActionForegroundColor(Tint.blue).fontDesign(.rounded)
                .widgetURL(URL(string: "contrail://flight/\(c.attributes.id.uuidString)"))
        } dynamicIsland: { c in
            let f = c.state.flight, now = Date.now, st = f.status(now), s = f.stage(now)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { end(f.from, f.fromTime, st.color, .leading) }
                DynamicIslandExpandedRegion(.trailing) { end(f.to, f.toTime, st.color, .trailing) }
                DynamicIslandExpandedRegion(.center) { HStack(spacing: 5) { Mark(code: f.code, size: 15); Text(f.designator).font(.system(size: 13, weight: .semibold)) }.padding(.top, 5) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if s == .flying || s == .arrived { Along(flight: f, now: now) }
                        HStack(alignment: .bottom) { Countdown(flight: f, now: now, size: 19); Spacer(minLength: 8); if let g = f.sign(now) { SignTag(label: g.label, value: g.value, size: 15).padding(.trailing, 4) } else { Text(st.text).font(.system(size: 14, weight: .bold)).foregroundStyle(st.color) } }
                    }.padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 6).fontDesign(.rounded)
                }
            } compactLeading: {
                // Both ends are cut off rather than shrunk when they're too wide, so they stay well inside.
                HStack(spacing: 3) { Mark(code: f.code, size: 13); Text(s == .waiting ? (f.gate ?? f.to) : f.to).font(.system(size: 12, weight: .bold, design: .rounded)).lineLimit(1) }.padding(.leading, 1)
            } compactTrailing: { short(f, now, st.color).font(.system(size: 12, weight: .bold, design: .rounded)) }
            minimal: { Image(systemName: s == .waiting ? "airplane.departure" : "airplane").font(.system(size: 12, weight: .bold)).foregroundStyle(st.color) }
            .widgetURL(URL(string: "contrail://flight/\(c.attributes.id.uuidString)")).keylineTint(st.color)
        }
    }
    private func end(_ code: String, _ time: String, _ c: Color, _ a: HorizontalAlignment) -> some View {
        VStack(alignment: a, spacing: 0) { Text(code).font(.system(size: 24, weight: .bold)); Text(time).font(.system(size: 13, weight: .semibold)).foregroundStyle(c) }.fontDesign(.rounded).padding(a == .leading ? .leading : .trailing, 4)
    }
    @ViewBuilder private func short(_ f: NextUp, _ now: Date, _ c: Color) -> some View {
        let to = f.stage(now) == .waiting ? f.leaves : f.landing
        switch f.stage(now) {
        case .cancelled: Text("Canceled").foregroundStyle(Tint.bad)
        case .arrived: if let b = f.belt { Text("Belt \(b)").foregroundStyle(Tint.sign) } else { Text("Landed").foregroundStyle(Tint.good) }
        default:
            let left = to.timeIntervalSince(now)
            // Ten hours or more needs another digit in the same space.
            if left > 0 { Text(timerInterval: now...to, countsDown: true).font(.system(size: left >= 36_000 ? 10.5 : 12, weight: .bold, design: .rounded)).monospacedDigit().multilineTextAlignment(.trailing).frame(width: left >= 3600 ? 52 : 42).foregroundStyle(c) } else { Text("Now").foregroundStyle(c) }
        }
    }
}

struct LiveCard: View {
    let flight: NextUp
    var body: some View {
        let now = Date.now, st = flight.status(now)
        VStack(spacing: 9) {
            HStack(spacing: 7) {
                Mark(code: flight.code, size: 17); Text(flight.designator).font(.system(size: 14, weight: .semibold)); Spacer()
                Text(st.text).font(.system(size: 14, weight: .bold)).foregroundStyle(st.color)
            }
            HStack(alignment: .center, spacing: 12) {
                side(flight.from, flight.fromTime, st.color, .leading)
                Along(flight: flight, now: now).padding(.top, 2)
                side(flight.to, flight.toTime, st.color, .trailing)
            }
            HStack(alignment: .bottom) {
                Countdown(flight: flight, now: now, size: 21); Spacer(minLength: 8)
                if let s = flight.seat, flight.stage(now) == .waiting { VStack(alignment: .trailing, spacing: 0) { Text("Seat").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Tint.soft); Text(s).font(.system(size: 17, weight: .bold)) } }
                if let g = flight.sign(now) { SignTag(label: g.label, value: g.value, size: 17) }
            }
        }
    }
    private func side(_ code: String, _ time: String, _ c: Color, _ a: HorizontalAlignment) -> some View {
        VStack(alignment: a, spacing: 0) { Text(code).font(.system(size: 26, weight: .bold)); Text(time).font(.system(size: 13, weight: .semibold)).foregroundStyle(c) }.fixedSize()
    }
}

// MARK: Home Screen and Lock Screen widgets

struct Moment: TimelineEntry { let date: Date, flight: NextUp?, then: NextUp? }

struct Times: TimelineProvider {
    static let sample: NextUp = {
        let out = Calendar.current.date(bySettingHour: 17, minute: 40, second: 0, of: .now) ?? .now, on = out.addingTimeInterval(5 * 3600 + 600)
        return NextUp(id: UUID(), code: "PD", number: "311", from: "YYZ", fromCity: "Toronto", to: "YVR", toCity: "Vancouver", fromZone: "America/Toronto", toZone: "America/Vancouver", leaves: out, lands: on, plannedLeaves: out, plannedLands: on, takeoff: out.addingTimeInterval(900), landing: on.addingTimeInterval(-420), tookOff: false, landed: false, terminal: "3", gate: "B22", arrivalTerminal: nil, arrivalGate: nil, belt: nil, seat: "7A", cancelled: false, aircraft: "E295")
    }()
    func placeholder(in c: Context) -> Moment { .init(date: .now, flight: Self.sample, then: nil) }
    func getSnapshot(in c: Context, completion done: @escaping (Moment) -> Void) { let n = Shelf.read(); done(moment(.now, n.isEmpty && c.isPreview ? [Self.sample] : n)) }
    func getTimeline(in c: Context, completion done: @escaping (Timeline<Moment>) -> Void) {
        let all = Shelf.read(), now = Date.now
        // Redrawn when the flight changes stage, and at each full day while it's still days away.
        var at = [now]
        for f in all { at += f.turns + [f.landing.addingTimeInterval(2 * 3600), f.leaves.addingTimeInterval(-86_400)]; at += (1...13).map { f.leaves.addingTimeInterval(-86_400 * (Double($0) + 0.5)) } }
        let list = Set(at.filter { $0 >= now }).sorted().prefix(40).map { moment($0, all) }
        done(.init(entries: Array(list), policy: .after(now.addingTimeInterval(6 * 3600))))
    }
    private func moment(_ d: Date, _ all: [NextUp]) -> Moment {
        let left = all.filter { $0.landing.addingTimeInterval(2 * 3600) > d }
        return .init(date: d, flight: left.first, then: left.dropFirst().first)
    }
}

struct NextFlightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next", provider: Times()) { m in NextFlightView(moment: m).fontDesign(.rounded).widgetURL(m.flight.flatMap { URL(string: "contrail://flight/\($0.id.uuidString)") }) }
            .configurationDisplayName("Next Flight").description("Your next flight, its gate and the time left.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct NextFlightView: View {
    @Environment(\.widgetFamily) private var family
    let moment: Moment
    var body: some View {
        let now = moment.date
        Group {
            if let f = moment.flight {
                switch family {
                case .systemMedium: medium(f, now)
                case .accessoryRectangular: rectangular(f, now)
                case .accessoryInline: Label("\(f.designator) \(f.stage(now) == .waiting ? f.fromTime : "lands \(f.toTime)")", systemImage: "airplane")
                case .accessoryCircular: circular(f, now)
                default: small(f, now)
                }
            } else {
                switch family {
                case .accessoryInline: Text("No flights coming up")
                case .accessoryCircular: ZStack { AccessoryWidgetBackground(); Image(systemName: "airplane").font(.system(size: 20, weight: .semibold)) }
                default: VStack(spacing: 5) { Image(systemName: "airplane").font(.system(size: 20, weight: .semibold)).rotationEffect(.degrees(-45)).foregroundStyle(Tint.soft); Text("No Flights Coming Up").font(.system(size: 12.5, weight: .semibold)).multilineTextAlignment(.center) }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }.containerBackground(for: .widget) { Tint.panel }
    }
    private func small(_ f: NextUp, _ now: Date) -> some View {
        let st = f.status(now)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) { Mark(code: f.code, size: 15); Text(f.designator).font(.system(size: 12, weight: .semibold)).foregroundStyle(Tint.soft) }
            HStack(spacing: 5) { Text(f.from); Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Tint.soft); Text(f.to) }.font(.system(size: 19, weight: .bold)).padding(.top, 5)
            Spacer(minLength: 4)
            Countdown(flight: f, now: now, size: 20)
            HStack(spacing: 5) {
                Text(f.leaves.timeIntervalSince(now) > 86_400 ? NextUp.day(f.leaves, f.fromZone) : f.stage(now) == .waiting ? f.fromTime : f.toTime).font(.system(size: 12, weight: .semibold)).foregroundStyle(st.color)
                Spacer(minLength: 2); if let g = f.sign(now) { SignTag(label: g.label == "Gate" ? "" : String(g.label.prefix(1)), value: g.value, size: 12) }
            }.padding(.top, 4)
        }.lineLimit(1).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
    private func medium(_ f: NextUp, _ now: Date) -> some View {
        let st = f.status(now), far = f.leaves.timeIntervalSince(now) > 86_400
        return VStack(spacing: 7) {
            HStack(spacing: 6) { Mark(code: f.code, size: 16); Text("\(f.designator) • \(NextUp.day(f.leaves, f.fromZone))").font(.system(size: 12, weight: .semibold)).foregroundStyle(Tint.soft); Spacer(); if !far { Text(st.text).font(.system(size: 13, weight: .bold)).foregroundStyle(st.color) } }
            HStack(spacing: 11) { side(f.from, f.fromTime, far ? Tint.soft : st.color, .leading); Along(flight: f, now: now); side(f.to, f.toTime, far ? Tint.soft : st.color, .trailing) }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) { Countdown(flight: f, now: now, size: 19); Spacer(minLength: 6); if let g = f.sign(now) { SignTag(label: g.label, value: g.value, size: 15) } else if let t = moment.then { VStack(alignment: .trailing, spacing: 1) { Text("Then").font(.system(size: 10, weight: .medium)).foregroundStyle(Tint.soft); Text("\(t.toCity), \(NextUp.day(t.leaves, t.fromZone))").font(.system(size: 12, weight: .semibold)) } } }
        }.lineLimit(1)
    }
    private func side(_ code: String, _ time: String, _ c: Color, _ a: HorizontalAlignment) -> some View { VStack(alignment: a, spacing: 0) { Text(code).font(.system(size: 23, weight: .bold)); Text(time).font(.system(size: 12, weight: .semibold)).foregroundStyle(c) }.fixedSize() }
    private func rectangular(_ f: NextUp, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) { Image(systemName: "airplane").font(.system(size: 11, weight: .bold)); Text("\(f.from) to \(f.to)").font(.system(size: 14, weight: .bold)); if let g = f.sign(now) { Text("\(g.label) \(g.value)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) } }.widgetAccentable()
            Countdown(flight: f, now: now, size: 18)
        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func circular(_ f: NextUp, _ now: Date) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) { Image(systemName: f.stage(now) == .waiting ? "airplane.departure" : "airplane").font(.system(size: 11, weight: .bold)); Text(f.stage(now) == .waiting ? (f.gate ?? f.to) : f.to).font(.system(size: 14, weight: .bold)).minimumScaleFactor(0.7) }.padding(4)
        }
    }
}
