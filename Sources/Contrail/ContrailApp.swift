import FlightCore
import MapKit
import SwiftUI
import UniformTypeIdentifiers

@main struct ContrailApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var phase
    init() {
        #if os(macOS)
        AppIcon.exportIfAsked(); PlaneArt.runIfAsked()
        #endif
        let m = AppModel(); _model = State(initialValue: m)
        #if os(iOS)
        Phone.shared.start(m)
        #endif
    }
    var body: some Scene {
        WindowGroup(id: "atlas") {
            RootView().environment(model).tint(Ink.accent).fontDesign(.rounded).defaultAppStorage(Settings.store)
                .preferredColorScheme(CommandLine.arguments.contains("--light") ? .light : CommandLine.arguments.contains("--dark") ? .dark : nil)
            #if os(macOS)
                .frame(minWidth: 390, minHeight: 560)
            #else
                .onOpenURL { u in if u.scheme == "contrail" { if let f = model.find(UUID(uuidString: u.lastPathComponent)) { model.open(f) } } else { model.importFile(u) } }
                .onChange(of: phase) { if phase == .background { Phone.shared.plan() }; Phone.shared.update(); if phase == .active { Task { await model.share() } } }
            #endif
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1024, height: 768)
        #endif
        .commands {
            CommandGroup(after: .sidebar) {
                Button("My Flights") { withAnimation(.swap) { model.report = nil; model.tab = .flights } }.keyboardShortcut("1")
                Button("Friends") { withAnimation(.swap) { model.report = nil; model.tab = .friends } }.keyboardShortcut("2")
                Button("Passport") { withAnimation(.swap) { model.report = nil; model.tab = .passport } }.keyboardShortcut("3")
                Button("Airports") { model.report = nil; if !model.watching { model.watch() } }.keyboardShortcut("4")
                Divider()
                Button("Search Past Flights") { withAnimation(.swap) { model.searchPast() } }.keyboardShortcut("f")
            }
        }
        #if os(macOS)
        MenuBarExtra(isInserted: .init(get: { model.alerts.menuBar && model.next != nil }, set: { if !$0, model.next != nil { model.alerts.menuBar = false } })) { MenuBarFlight().environment(model).defaultAppStorage(Settings.store) } label: {
            if let f = model.next { let b = f.brief(model.clock); HStack { Image(systemName: "airplane"); Text(f.phase(at: model.clock) == .scheduled ? "\(f.designator) \(Show.span(f.estimatedDeparture.timeIntervalSince(model.clock)))" : "\(f.destination.code) \(b.value)") } }
        }.menuBarExtraStyle(.window)
        #endif
    }
}

/// The map fills the window, with the flights in a box along the bottom that pulls up for more. Wide windows can have it at the left instead.
struct RootView: View {
    static let panel: CGFloat = 310
    #if os(iOS)
    static let top: CGFloat = 57 // clear of the Dynamic Island
    #else
    static let top: CGFloat = 44
    #endif
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var level = 0            // box along the bottom: 0 a quarter, 1 about half, 2 nearly all
    @State private var resting = 0          // where it goes back to when a page closes
    @State private var drag: CGFloat = 0
    @State private var dropping = false
    @State private var pulled: CGFloat = 0      // a report, on its way down

    var body: some View {
        @Bindable var model = model
        GeometryReader { geo in
            let wide = geo.size.width >= 700, side = wide && model.atSide, H = geo.size.height, heights = Self.heights(H)
            ZStack(alignment: .topLeading) {
                // The middle of what's left uncovered is the middle of the map.
                let pad = side ? CGSize(width: Self.panel + 13, height: 0) : CGSize(width: 0, height: heights[min(level, 1)])
                TimelineView(.periodic(from: .now, by: 15)) { t in
                    let active = model.airport == nil ? (model.selected.flatMap { $0.isUnderWay(t.date) ? $0 : nil } ?? model.onMap(t.date).first { $0.isUnderWay(t.date) }) : nil
                    ZStack(alignment: .topTrailing) {
                        RouteMap(now: t.date, pad: pad, open: CGSize(width: geo.size.width - pad.width, height: H - pad.height))
                        if let active {
                            FreshnessBadge(flight: active, now: t.date)
                                .padding(.top, wide ? 32 : Self.top)
                                .padding(.trailing, 54)
                                .opacity(wide || level < 2 ? 1 : 0)
                        }
                    }
                }
                #if os(macOS)
                MapCredit(bottom: side || geo.size.width >= 600 + 2 * 85).allowsHitTesting(false).accessibilityHidden(true)
                #endif
                Group { if side { left } else { bottom(heights).frame(maxWidth: wide ? 600 : .infinity).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).transition(reduceMotion ? .opacity : .move(edge: .bottom)) } }.environment(\.canMove, wide)
                // Out of the way once the box covers where they are.
                MapControls().padding(.top, wide ? 32 : Self.top).padding(.trailing, 13).frame(maxWidth: .infinity, alignment: .trailing).opacity(wide || level < 2 ? 1 : 0).allowsHitTesting(wide || level < 2).accessibilityHidden(!wide && level == 2)
                if let r = model.report {
                    Color.black.opacity(0.55).onTapGesture { close() }.transition(.opacity).accessibilityHidden(true)
                    let full = geo.size.width < 520
                    ReportSheet(report: r, close: close).frame(width: full ? geo.size.width : min(480, geo.size.width - 24), height: full ? H - 62 : min(H - 70, 760))
                        .clipShape(.rect(topLeadingRadius: 26, bottomLeadingRadius: full ? 0 : 26, bottomTrailingRadius: full ? 0 : 26, topTrailingRadius: 26, style: .continuous)).shadow(color: .black.opacity(0.4), radius: 30, y: 12)
                        #if os(iOS)
                        .offset(y: max(0, pulled))
                        .gesture(BoxPan(atTop: true) { pulled = $0 } ended: { _, coast in if coast > H * 0.3 { close(); Task { try? await Task.sleep(for: .seconds(0.5)); pulled = 0 } } else { withAnimation(.panel) { pulled = 0 } } })
                        #endif
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: full ? .bottom : .center).transition(reduceMotion ? .opacity : full ? .move(edge: .bottom) : .offset(y: 40).combined(with: .opacity))
                }
                if dropping {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Ink.accent, style: .init(lineWidth: 2.5, dash: [8, 6]))
                        .background(Ink.panel.opacity(0.72), in: .rect(cornerRadius: 22, style: .continuous))
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 32, weight: .semibold)).foregroundStyle(Ink.accent)
                                Text("Drop to Import Flights").font(.system(size: 18, weight: .bold))
                                Text("CSV, Flighty, myFlightradar24, OpenFlights, or .ics").font(.system(size: 12.5)).foregroundStyle(Ink.soft)
                            }
                        }
                        .padding(16)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
        .onDrop(of: [.fileURL, .commaSeparatedText, .plainText, .calendarEvent], isTargeted: $dropping, perform: handleDrop)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { model.wide = $0 }
        .background(.black).foregroundStyle(Ink.text).ignoresSafeArea()
        .animation(reduceMotion ? nil : .panel, value: model.report)
        .sheet(item: $model.editing) { FlightEditor(flight: $0).environment(model).fontDesign(.rounded) }
        .sheet(item: $model.importSession) { ImportSheet(session: $0).fitted().environment(model).fontDesign(.rounded) }
        .sheet(isPresented: $model.connecting) { ConnectView().fitted().environment(model).fontDesign(.rounded) }
        .sheet(isPresented: $model.alerting) { AlertsView().fitted().environment(model).fontDesign(.rounded) }
        .sheet(isPresented: $model.sharing) { DevicesView().fitted().environment(model).fontDesign(.rounded) }
        .sheet(isPresented: $model.reading) { CalendarView().fitted().environment(model).fontDesign(.rounded) }
        .alert("Contrail", isPresented: .init(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) { Button("OK") {} } message: { Text(model.message ?? "") }
    }
    private func close() { model.report = nil }
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in model.importFile(url) }
                }
                return true
            }
            if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                p.loadItem(forTypeIdentifier: UTType.plainText.identifier) { item, _ in
                    let text: String? = (item as? String) ?? (item as? Data).map { String(decoding: $0, as: UTF8.self) }
                    guard let text else { return }
                    Task { @MainActor in model.importText(text) }
                }
                return true
            }
        }
        return false
    }

    private static func heights(_ H: CGFloat) -> [CGFloat] { [max(196, H * 0.25), H * 0.58, H * 0.92] }
    private var left: some View {
        inside.frame(width: Self.panel).frame(maxHeight: .infinity).background(Ink.panel).clipShape(.rect(cornerRadius: 27, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 14, y: 4).padding(.top, 32).padding(.leading, 13).padding(.bottom, 30)
            .transition(reduceMotion ? .opacity : .offset(x: -Self.panel - 40))
    }

    private var low: Bool { level == 0 && !(model.atSide && model.wide) }
    private var inside: some View {
        ZStack(alignment: .bottom) {
            TimelineView(.periodic(from: .now, by: 15)) { t in content(t.date) }.frame(maxHeight: .infinity, alignment: .top)
            if model.selected == nil, model.airport == nil, !low {
                LinearGradient(colors: [Ink.panel.opacity(0), Ink.panel.opacity(0.8)], startPoint: .top, endPoint: .bottom).frame(height: 79 + Here.floor).allowsHitTesting(false).transition(.late)
                TabStrip().padding(.horizontal, 12).padding(.bottom, Here.floor).transition(.late)
            }
        }
    }

    private func content(_ now: Date) -> some View {
        // Pages ride up over the list as sheets of their own. The list stays where it was underneath.
        let slide: AnyTransition = reduceMotion ? .opacity : .move(edge: .bottom), covered = model.airport != nil || model.selected != nil || model.adding || model.watching
        return ZStack(alignment: .top) {
            Group { switch model.tab { case .flights: FlightsView(now: now); case .friends: FriendsView(now: now); case .passport: PassportView(now: now) } }.id(model.tab).transition(.swift).accessibilityHidden(covered)
            if model.adding { AddFlightView(now: now).background(Ink.panel).transition(.swift).zIndex(1) }
            if model.watching { AirportsView(now: now).background(Ink.panel).transition(.swift).zIndex(1).accessibilityHidden(model.airport != nil || model.selected != nil) }
            if let f = model.selected { FlightDetail(flight: f, now: now).id(f.id).sheet().transition(slide).zIndex(2) }
            if let a = model.airport { AirportPage(airport: a, now: now).id(a.code).sheet().transition(slide).zIndex(3) }
        }
    }

    // MARK: Along the bottom

    private func bottom(_ heights: [CGFloat]) -> some View {
        // The box keeps one size and slides, so dragging never has to lay its contents out again.
        VStack(spacing: 0) {
            handle(heights)
            inside.environment(\.low, level == 0).padding(.bottom, heights[2] - heights[level]).geometryGroup()
        }
        .frame(height: heights[2], alignment: .top).frame(maxWidth: .infinity).background(Ink.panel)
        .clipShape(.rect(topLeadingRadius: 27, topTrailingRadius: 27, style: .continuous)).shadow(color: .black.opacity(0.3), radius: 18, y: -3)
        #if os(iOS)
        .gesture(BoxPan(atTop: level == 2) { drag = $0 } ended: { _, coast in settle(coast, heights) })
        .scrollDismissesKeyboard(.interactively)
        #endif
        .offset(y: heights[2] - heights[level] + resist(drag, heights)).tick(level)
        .onChange(of: page, initial: true) { old, new in
            // Pages open far enough to read, then the box goes back to where you had it.
            if old == 0 || old == new { resting = level }
            // On its own, after the page has begun to open, so the camera's move and the box's don't share one animation.
            Task { withAnimation(reduceMotion ? nil : .panel) { level = new == 0 ? resting : max(level, new) } }
        }
    }
    /// How far the box has to be up for what's in it.
    private var page: Int { model.adding ? 2 : model.selectedID != nil || model.airport != nil || model.stop != nil || model.watching || model.tab != .flights ? 1 : 0 }
    /// Follows the finger, but pulls back once past the highest or lowest position.
    private func resist(_ d: CGFloat, _ h: [CGFloat]) -> CGFloat {
        let up = h[level] - h[2], down = h[level] - h[0]
        if d < up { return up - (up - d) / (1 + (up - d) / 60) }
        if d > down { return down + (d - down) / (1 + (d - down) / 60) }
        return d
    }
    private func handle(_ heights: [CGFloat]) -> some View {
        Capsule().fill(Ink.idle.opacity(0.6)).frame(width: 36, height: 5).frame(maxWidth: .infinity).frame(height: 20).contentShape(.rect)
            #if os(macOS)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { drag = $0.translation.height }.onEnded { settle($0.predictedEndTranslation.height, heights) })
            #endif
            .onTapGesture { step() }
            .accessibilityElement().accessibilityLabel("Panel size").accessibilityAddTraits(.isButton).accessibilityAction { step() }
            .accessibilityAdjustableAction { d in level = min(2, max(0, level + (d == .increment ? 1 : -1))) }
    }
    /// Lets go: the box goes to whichever height it was heading for.
    private func settle(_ coast: CGFloat, _ heights: [CGFloat]) {
        let target = heights[level] - coast
        withAnimation(reduceMotion ? nil : .panel) { level = heights.indices.min { abs(heights[$0] - target) < abs(heights[$1] - target) } ?? 1; drag = 0 }
    }
    private func step() { withAnimation(reduceMotion ? nil : .panel) { level = level == 2 ? 1 : level + 1 } }
}

extension AnyTransition {
    /// Pages that change places: the old one is gone before the new one is fully in, so their words never mix.
    static var swift: AnyTransition { .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.09))) }
    /// Leaves at once, and comes back when the sheet has gone.
    static var late: AnyTransition { .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.34)), removal: .opacity.animation(.easeOut(duration: 0.1))) }
}
extension View {
    /// A page that rides over another: its own rounded top on the panel's color.
    fileprivate func sheet() -> some View { background(Ink.panel).clipShape(.rect(topLeadingRadius: 27, topTrailingRadius: 27, style: .continuous)).shadow(color: .black.opacity(0.18), radius: 10, y: -2) }
}

struct TabStrip: View {
    @Environment(AppModel.self) private var model
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { t in
                    let on = model.tab == t && !model.adding && !model.watching
                    Button { withAnimation(.swap) { if !on { model.tab = t } } } label: {
                        VStack(spacing: 2) { Group { switch t { case .flights: Glyph.Flights(); case .friends: Glyph.Friends(); case .passport: Glyph.Passport() } }.frame(height: 20); Text(t.rawValue).font(.system(size: 9.5, weight: .semibold)) }
                            .foregroundStyle(on ? Ink.accent : Ink.text).frame(maxWidth: .infinity).frame(height: 40)
                            .background { if on { Capsule().fill(Color(0x000000, 0xFFFFFF).opacity(0.09)).matchedGeometryEffect(id: "tab", in: ns) } }.contentShape(.capsule)
                    }.accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(3).background(Ink.panel.opacity(0.6), in: .capsule).glass(in: .capsule)
            Button { model.startAdding(for: model.tab == .friends ? model.friendID : nil) } label: {
                Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).foregroundStyle(model.adding ? Ink.accent : Ink.text).frame(width: 46, height: 46)
                    .glass(in: .circle).contentShape(.circle)
            }.accessibilityLabel("Add a flight").keyboardShortcut("n")
        }.buttonStyle(Press())
    }
}

/// Map style and framing, floating at the top right.
struct MapControls: View {
    @Environment(AppModel.self) private var model
    @AppStorage("flatMap") private var plain = false
    @AppStorage("mapWeather") private var weather = false
    var body: some View {
        VStack(spacing: 0) {
            Button { model.watch() } label: { Glyph.Tower().foregroundStyle(model.watching ? Color(hex: 0x7DB4FF) : .white).frame(width: 33, height: 36).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel("Airports").help("How airports are running (⌘4)").accessibilityAddTraits(model.watching ? .isSelected : [])
            button(plain ? "globe.americas.fill" : "map.fill", plain ? "Show satellite map" : "Show plain map") { plain.toggle() }
            button("arrow.down.right.and.arrow.up.left", "Fit the route") { model.frameMap() }
            button(weather ? "cloud.sun.fill" : "cloud", weather ? "Hide the weather" : "Show the weather at each airport") { withAnimation(.swap) { weather.toggle() } }
        }.padding(.vertical, 3).background(Color(hex: 0x0C1A22).opacity(0.6), in: .capsule).glass(in: .capsule).environment(\.colorScheme, .dark)
    }
    private func button(_ i: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: i).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).frame(width: 33, height: 34).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(label).help(label)
    }
}

/// Tells the map how much of it is covered. The map paints black where padding is animated for it, so it gets each step of the
/// animation as a plain new value instead.
private struct Covered: ViewModifier, Animatable {
    var left: CGFloat, bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(left, bottom) } set { left = newValue.first; bottom = newValue.second } }
    func body(content: Content) -> some View {
        content.safeAreaPadding(.init(top: 0, leading: left, bottom: bottom, trailing: 0)).transaction(value: CGSize(width: left, height: bottom)) { $0.animation = nil }
    }
}

struct RouteMap: View {
    @Environment(AppModel.self) private var model
    @AppStorage("flatMap") private var plain = false
    @AppStorage("mapWeather") private var showWeather = false
    @State private var weather: [String: Forecast] = [:]
    @State private var ready = false
    @State private var size = CGSize(width: 1024, height: 768)
    @State private var height = 6_000.0     // the camera's, in meters
    @State private var turned = 0.0
    let now: Date, pad: CGSize, open: CGSize
    var body: some View {
        @Bindable var model = model
        let history = model.selected == nil && model.tab == .passport, shown = model.onMap(now), coming = model.airport == nil ? model.selected : nil
        // One line for each route you've flown, thicker the more you fly it.
        let flown = history ? Dictionary(shown.map { ($0.route, (1, $0.id)) }, uniquingKeysWith: { ($0.0 + $1.0, $0.1) }) : [:]
        let airports = Array(Set(shown.flatMap { [$0.origin, $0.destination] })).sorted { $0.code < $1.code }
        Map(position: $model.camera, interactionModes: [.pan, .zoom, .rotate]) {
            if let a = model.airport { if let l = model.airportLayout, l.code == a.code { ground(l) } }
            else if model.watching, model.selected == nil { ForEach(dots) { s in Annotation(s.airport.city, coordinate: s.airport.coordinate.cl) { AirportDot(status: s) { model.show(s.airport) } }.annotationTitles(.hidden) } }
            if let f = coming, let p = f.inboundPlane(now) {
                MapPolyline(coordinates: [p.point.cl, f.origin.coordinate.cl], contourStyle: .geodesic).stroke(.white.opacity(0.6), style: .init(lineWidth: 1.3, lineCap: .round, dash: [4, 4]))
                Annotation("Your plane, estimated position", coordinate: p.point.cl) { if p.flying { MapPlane(size: 24, airline: f.airlineCode).rotationEffect(.degrees(p.heading)) } else { dot(8, 2) } }.annotationTitles(.hidden)
            }
            ForEach(shown) { f in
                let flying = f.isMoving(now), ends = [f.origin.coordinate.cl, f.destination.coordinate.cl]
                if history { let n = flown[f.route] ?? (1, f.id); if n.1 == f.id { MapPolyline(coordinates: ends, contourStyle: .geodesic).stroke(Ink.route, style: .init(lineWidth: min(6, 1.3 + 0.9 * Double(n.0 - 1)), lineCap: .round)) } }
                else if flying {
                    let e = PositionEstimator.estimate(for: f, now: now)
                    MapPolyline(coordinates: [e.point.cl, f.destination.coordinate.cl], contourStyle: .geodesic).stroke(.white.opacity(0.7), style: .init(lineWidth: 2, lineCap: .round, dash: [2, 6]))
                    if let t = f.track, t.points.count > 1 { seen(f, t, to: e.point) } else if e.progress > 0.001 { beam([f.origin.coordinate.cl, e.point.cl]) }
                    Annotation("\(f.designator), \(f.position == nil || f.isSample == true ? "estimated" : "radar") position", coordinate: e.point.cl) {
                        Button { model.open(f) } label: {
                            MapPlane(size: 34, aircraft: f.aircraft, airline: f.airlineCode).rotationEffect(.degrees(e.heading)).background { Circle().fill(RadialGradient(colors: [Ink.route.opacity(0.7), Ink.route.opacity(0.4), Ink.route.opacity(0)], center: .center, startRadius: 3, endRadius: 24)).frame(width: 48, height: 48) }
                                .contentShape(.circle)
                        }.buttonStyle(Press()).accessibilityLabel("\(f.designator), \(f.position == nil || f.isSample == true ? "estimated" : "radar") position").accessibilityHint("Opens flight details")
                    }.annotationTitles(.hidden)
                } else {
                    if let t = f.track, t.points.count > 1, coming != nil, f.isOver(now) { seen(f, t, to: t.landed == nil ? nil : f.destination.coordinate) } else { beam(ends) }
                    if !history, coming == nil {
                        let mid = Geo.interpolate(f.origin.coordinate, f.destination.coordinate, 0.5)
                        Annotation(f.designator, coordinate: mid.cl) {
                            Button { model.open(f) } label: {
                                Text(f.designator).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 6).frame(height: 17)
                                    .background(Color(hex: 0x0C1A22).opacity(0.72), in: .capsule)
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                                    .fixedSize().environment(\.colorScheme, .dark)
                            }.buttonStyle(Press()).accessibilityLabel("Open \(f.designator)")
                        }.annotationTitles(.hidden)
                    }
                }
                if history, (flown[f.route] ?? (1, f.id)).1 == f.id {
                    let mid = Geo.interpolate(f.origin.coordinate, f.destination.coordinate, 0.5)
                    Annotation("\(f.origin.code) – \(f.destination.code)", coordinate: mid.cl) {
                        RouteHit(label: "\(f.origin.code) – \(f.destination.code)") { model.open(f) }
                    }.annotationTitles(.hidden)
                }
            }
            ForEach(airports) { a in
                Annotation(a.city, coordinate: a.coordinate.cl, anchor: .center) {
                    Button { model.show(a) } label: {
                        dot(history ? 6 : 8, history ? 1.5 : 2).padding(7).contentShape(.circle)
                    }.buttonStyle(Press()).accessibilityLabel("\(a.city) (\(a.code))").accessibilityHint("Shows the airport")
                    .overlay(alignment: .leading) {
                        HStack(spacing: 4) {
                            if !history || coming != nil { Button { model.show(a) } label: { tag(a) }.buttonStyle(Press()).accessibilityHidden(true) }
                            if showWeather, let w = weather[a.code] { sky(w) }
                        }.offset(x: 20)
                    }
                }.annotationTitles(.hidden)
            }
        }
        .mapStyle(plain ? .standard(elevation: .realistic, emphasis: .automatic, pointsOfInterest: .including([.nationalPark])) : .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)).mapControlVisibility(.hidden)
        .modifier(Covered(left: pad.width, bottom: pad.height))
        .onMapCameraChange(frequency: .onEnd) { c in
            #if os(macOS)
            model.glider.rest(c.camera)
            #endif
            height = c.camera.distance; turned = c.camera.heading
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
            size = s; measure()
            // Keep the route in view as the window changes shape, unless you've moved the map yourself.
            if ready, !model.camera.positionedByUser { model.frameMap(seconds: 0.4) }
        }
        .onChange(of: open) { _, new in
            model.view = (new, size.width, size.height)
            if ready, !model.camera.positionedByUser { Task { model.frameMap(seconds: 0.9) } }
        }
        // A camera set before the map is on screen can leave its markers undrawn, so frame the routes once it is.
        .task { try? await Task.sleep(for: .milliseconds(600)); model.frameMap(nudge: true, seconds: 1.1); ready = true }
        .onChange(of: [plain, showWeather]) {
            if !model.camera.positionedByUser { model.frameMap(seconds: 0.8) }
        }
        .task(id: showWeather ? airports.prefix(12).map(\.code) : []) {
            guard showWeather else { return }
            for a in airports.prefix(12) where weather[a.code] == nil { if let w = await Forecast.fetch(a, at: now) { withAnimation(.swap) { weather[a.code] = w } } }
        }
    }
    private func measure() { model.view = (open, size.width, size.height) }
    private func dot(_ size: CGFloat, _ line: CGFloat) -> some View { Circle().fill(Color(hex: 0xBBD6FF)).stroke(Color(hex: 0x3E7BE8), lineWidth: line).frame(width: size, height: size) }
    private func sky(_ w: Forecast) -> some View {
        HStack(spacing: 3) { WeatherIcon(name: w.icon, size: 10); Text(w.temperature) }.font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 5).frame(height: 16).background(Color(hex: 0x0C1A22).opacity(0.75), in: .rect(cornerRadius: 3)).fixedSize().environment(\.colorScheme, .dark)
    }
    /// The way it really went, from radar. Dashes stand in where nobody could see it, as over an ocean.
    @MapContentBuilder private func seen(_ f: Flight, _ t: Track, to end: GeoPoint?) -> some MapContent {
        let runs = t.stretches, last = runs.last!.last!
        let first: [[GeoPoint]] = Geo.distanceKm(f.origin.coordinate, runs[0][0].place) > 3 ? [[f.origin.coordinate, runs[0][0].place]] : []
        let fresh = end != nil && (t.landed != nil || now.timeIntervalSince(last.at) < 1500)
        let gaps = first + zip(runs, runs.dropFirst()).map { [$0.last!.place, $1[0].place] } + (end != nil && !fresh ? [[last.place, end!]] : [])
        ForEach(Array(gaps.enumerated()), id: \.offset) { _, g in MapPolyline(coordinates: g.map(\.cl), contourStyle: .geodesic).stroke(Color(hex: 0x9DC3FF).opacity(0.85), style: .init(lineWidth: 2, lineCap: .round, dash: [5, 5])) }
        ForEach(Array(runs.enumerated()), id: \.offset) { i, r in beam(r.map(\.place.cl) + (fresh && i == runs.count - 1 ? [end!.cl] : [])) }
    }
    /// Every airport with something going on, and the rest as quiet specks.
    private var dots: [AirportStatus] { model.ports.all.values.filter { s in model.ports.region.map { HubList.region(s.airport) == $0 } ?? true }.sorted { ($0.level, $0.id) < ($1.level, $1.id) } }

    /// An airport from above: gate signs in airport yellow, and each runway's number at the end you'd land on.
    @MapContentBuilder private func ground(_ l: AirportLayout) -> some MapContent {
        let point = 2 * height * tan(15 * .pi / 180) / Double(max(300, size.height)), mine = myGates(l.code)
        if plain {
            ForEach(l.terminals) { t in MapPolygon(coordinates: t.ring.map(\.cl)).foregroundStyle(Color(hex: 0x6B7BD6).opacity(0.16)).stroke(Color(hex: 0x6B7BD6).opacity(0.5), lineWidth: 1) }
            ForEach(l.runways) { r in MapPolygon(coordinates: r.polygon.map(\.cl)).foregroundStyle(Color(hex: 0x56616E).opacity(0.55)) }
        }
        ForEach(l.runways) { r in
            ForEach(r.ends, id: \.name) { e in
                Annotation("Runway \(e.name)", coordinate: Geo.move(e.place, bearing: e.heading + 180, km: point * 17 / 1000).cl) {
                    Text(e.name).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 5).frame(height: 17)
                        .background(Color(hex: 0x14181D).opacity(0.9), in: .rect(cornerRadius: 4, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.7))
                        .fixedSize().rotationEffect(.degrees(e.heading - turned))
                }.annotationTitles(.hidden)
            }
        }
        ForEach(l.terminalSigns) { t in
            Annotation(t.name, coordinate: t.place.cl) {
                Text(t.name).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 7).frame(height: 19).background(Color(hex: 0x14181D).opacity(0.82), in: .capsule).overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.6)).fixedSize()
            }.annotationTitles(.hidden)
        }
        ForEach(l.signs(every: point * 34, first: mine)) { g in
            let own = mine.contains(g.name)
            Annotation("Gate \(g.name)", coordinate: g.place.cl) {
                HStack(spacing: 2) { if own { Image(systemName: "airplane").font(.system(size: 8.5, weight: .black)).rotationEffect(.degrees(-45)) }; Text(g.name).font(.system(size: own ? 12.5 : 8.5, weight: .bold)) }
                    .foregroundStyle(.black).padding(.horizontal, own ? 6 : 3.5).frame(height: own ? 21 : 13).background(Ink.sign, in: .rect(cornerRadius: own ? 5 : 3, style: .continuous))
                    .overlay { if own { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white, lineWidth: 1.5) } }.shadow(color: .black.opacity(0.45), radius: own ? 5 : 1.5, y: 1).fixedSize()
            }.annotationTitles(.hidden)
        }
    }
    /// The gates you'll use here in the next day or so.
    private func myGates(_ code: String) -> [String] {
        model.flights.filter { !$0.isOver(now) && !$0.cancelled && $0.estimatedDeparture.timeIntervalSince(now) < 36 * 3600 }.flatMap { [$0.origin.code == code ? $0.gate : nil, $0.destination.code == code ? $0.arrivalGate : nil].compactMap { $0 } }
    }
    /// A bright line inside a soft blue one.
    @MapContentBuilder private func beam(_ p: [CLLocationCoordinate2D]) -> some MapContent {
        MapPolyline(coordinates: p, contourStyle: .geodesic).stroke(Color(hex: 0x2F6BE0), style: .init(lineWidth: 5, lineCap: .round))
        MapPolyline(coordinates: p, contourStyle: .geodesic).stroke(Color(hex: 0x9DC3FF), style: .init(lineWidth: 2.5, lineCap: .round))
    }
    private func tag(_ a: Airport) -> some View {
        HStack(spacing: 0) {
            Text(a.city).padding(.horizontal, 5).frame(height: 16).background(Color(hex: 0x2F6BE0))
            Text(a.code).fontWeight(.semibold).padding(.horizontal, 4).frame(height: 16).background(Color(hex: 0x4A8CF5))
        }.font(.system(size: 10, weight: .medium)).foregroundStyle(.white).clipShape(.rect(cornerRadius: 3)).fixedSize()
    }
}

extension Flight { var route: String { [origin.code, destination.code].sorted().joined() } }

/// Shows whether the active moving aircraft uses live radar or a timetable estimate.
private struct FreshnessBadge: View {
    let flight: Flight, now: Date
    var body: some View {
        let radar = flight.position.flatMap { flight.isSample != true && flight.phase(at: now) == .airborne && now.timeIntervalSince($0.at) < 3600 ? $0 : nil }
        let label: String = {
            guard let p = radar else { return flight.isSample == true ? "Example" : "Estimated" }
            let ago = now.timeIntervalSince(p.at)
            return ago < 60 ? "Radar • just now" : "Radar • \(Show.span(ago)) ago"
        }()
        HStack(spacing: 5) {
            Circle().fill(radar != nil ? Ink.good : .white.opacity(0.55)).frame(width: 6, height: 6)
            Text(label).font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9).frame(height: 28)
        .background(Color(hex: 0x0C1A22).opacity(0.6), in: .capsule)
        .glass(in: .capsule)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(flight.designator) position: \(label)")
    }
}

/// Invisible hit target on a history route midpoint that reveals its label on hover.
private struct RouteHit: View {
    let label: String, action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(label).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 6).frame(height: 17)
                .background(Color(hex: 0x0C1A22).opacity(0.75), in: .capsule)
                .opacity(hovering ? 1 : 0)
                .frame(minWidth: 22, minHeight: 22)
                .contentShape(.rect)
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Open flight on \(label)")
    }
}

/// An airport's state on the globe: a speck when all is well, a glow when it isn't.
private struct AirportDot: View {
    let status: AirportStatus, go: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var over = false
    @State private var beat = false
    var body: some View {
        let l = status.level, c = l.tint, busy = l >= .minor, size: CGFloat = busy ? 10 : l == .watch ? 7 : 4.5
        Button(action: go) {
            ZStack {
                if busy { Circle().fill(RadialGradient(colors: [c.opacity(0.75), c.opacity(0)], center: .center, startRadius: 2, endRadius: 17)).frame(width: 34, height: 34).scaleEffect(beat ? 1.25 : 0.9).opacity(beat ? 0.55 : 1) }
                Circle().fill(c).stroke(.white.opacity(busy ? 0.95 : 0.5), lineWidth: busy ? 1.5 : 0.6).frame(width: size, height: size)
            }.frame(width: 26, height: 26).contentShape(.circle)
        }.buttonStyle(Press())
            .overlay(alignment: .top) { if over || busy { Text(status.id).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 4).frame(height: 14).background(Color(hex: 0x0C1A22).opacity(0.8), in: .rect(cornerRadius: 3)).fixedSize().offset(y: 25).allowsHitTesting(false) } }
            .onHover { over = $0 }
            .onAppear { if busy, !still { withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) { beat = true } } }
            .accessibilityLabel("\(status.airport.city), \(l.word)")
    }
}
extension AirportStatus.Level {
    var tint: Color { switch self { case .clear: Color(hex: 0x3BD98A); case .watch: Color(hex: 0x8EC5FF); case .minor: Color(hex: 0xFFB02E); case .major: Color(hex: 0xFF453A) } }
    var ink: Color { switch self { case .clear: Ink.good; case .watch: Ink.accent; case .minor: Ink.warn; case .major: Ink.bad } }
    var word: String { switch self { case .clear: "Nothing Reported"; case .watch: "Weather Watch"; case .minor: "Minor Issues"; case .major: "Major Issues" } }
}
