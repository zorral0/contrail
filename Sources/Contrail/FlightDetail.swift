import FlightCore
import SwiftUI

struct FlightDetail: View {
    @Environment(\.low) private var low
    @Environment(AppModel.self) private var model
    let flight: Flight, now: Date
    @State private var confirmDelete = false
    @State private var leaving: Forecast?
    @State private var landing: Forecast?
    @State private var scrolled = false
    @State private var settled = false
    @State private var planning = false
    @State private var editingCode = false
    @State private var editingSeat = false
    @State private var editingNotes = false
    @State private var draft = ""
    @State private var copiedCode = false
    @State private var outlook: DelayModel.Forecast?
    @State private var ways: [OtherWay] = []
    @State private var rebooking = false
    @Environment(\.openURL) private var openURL
    @AppStorage("travelMinutes") private var travel = 45.0
    @AppStorage("airportMinutes") private var airport = 60.0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let friend = model.owner(flight.id), phase = flight.phase(at: now), soon = phase == .scheduled && flight.estimatedDeparture.timeIntervalSince(now) < 2 * 86_400
        VStack(spacing: 0) {
            header.overlay(alignment: .bottom) { Hairline().opacity(scrolled ? 1 : 0) }
            ScrollViewReader { page in ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        if flight.inboundPlane(now) == nil { status(phase) } else { Button { withAnimation(still ? nil : .panel) { page.scrollTo("plane", anchor: .top) } } label: { status(phase) }.buttonStyle(Press()).accessibilityHint("Shows where your plane is") }
                        VStack(alignment: .leading, spacing: 0) {
                            endpoint(departure: true)
                            HStack(spacing: 4) { Image(systemName: "clock"); Text("\(Show.long(flight.estimatedArrival.timeIntervalSince(flight.estimatedDeparture))) • \(Show.distance(flight.distanceKm, miles: model.useMiles))").fixedSize(); Hairline().padding(.leading, 3) }
                                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft).padding(.vertical, 10)
                            endpoint(departure: false)
                        }.padding(.horizontal, 3).padding(.top, 22).padding(.bottom, 12)
                    }
                    source(phase)
                    if trouble, !ways.isEmpty, rebooks { otherWays }
                    if friend == nil { HStack(spacing: 12) { bookingCode; seat } }
                    if friend == nil, soon, !model.connects(flight) { checkIn; leave }
                    if let x = outlook, looksAhead, !trouble { OutlookCard(forecast: x) }
                    connection(phase)
                    goodToKnow(phase)
                    if phase != .cancelled, now < flight.estimatedArrival + 86_400, flight.origin.country != flight.destination.country, model.stay(after: flight) ?? 1 > 0.4, let g = CountryGuide.find(flight.destination.country) { GroundCard(flight: flight, guide: g) }
                    if friend == nil, phase != .cancelled, flight.estimatedDeparture.timeIntervalSince(now) < 3 * 86_400, let p = JetLagPlan(from: flight.origin.timeZone, to: flight.destination.timeZone, arriving: flight.scheduledArrival, stay: model.stay(after: flight)) { JetLagCard(flight: flight, plan: p, now: now) }
                    wheresMyPlane(phase).id("plane")
                    if let t = flight.track, t.points.count >= 8 { ProfileCard(flight: flight, track: t, now: now, miles: model.useMiles) }
                    timetable(phase)
                    airlineCard
                    if friend == nil, let r = PassengerRights(flight), now < flight.scheduledArrival + 30 * 86_400 { RightsRow(rights: r) }
                    if friend == nil { history }
                    notes
                }.padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 78)
            }
            .scrollIndicators(.hidden).onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 4 } action: { _, v in scrolled = v } }
        }
        .overlay(alignment: .bottom) { if settled, !low { actions.transition(.opacity) } }
        .task { try? await Task.sleep(for: .milliseconds(still ? 0 : 380)); withAnimation(.easeOut(duration: 0.2)) { settled = true } }
        .task(id: flight.estimatedArrival) {
            async let a = Forecast.fetch(flight.origin, at: soon ? now : flight.estimatedDeparture), b = Forecast.fetch(flight.destination, at: flight.estimatedArrival)
            let w = await (a, b); withAnimation(.swap) { leaving = phase == .scheduled ? w.0 : nil; landing = w.1 }
        }
        .task(id: outlookKey) {
            guard looksAhead else { return }
            var c = model.ports.conditions(for: flight, now: now)
            // The forecast for the hour you leave counts as much as the sky right now.
            let words = [leaving, landing].compactMap { $0?.text }, sky = words.contains("Thunderstorms") ? 0.6 : words.contains("Snow") ? 0.45 : words.contains("Fog") ? 0.35 : 0
            c.weather = max(c.weather, sky)
            let f = flight, n = now, x = c, r = await Task.detached(priority: .userInitiated) { DelayModel().forecast(for: f, now: n, conditions: x) }.value
            if !Task.isCancelled { withAnimation(still ? nil : .swap) { outlook = r } }
        }
        .task(id: [rebooks, Schedules.shared.table.days > 0, flight.cancelled]) { guard rebooks else { return }; let w = await OtherWaysView.look(for: flight, now: now); withAnimation(still ? nil : .swap) { ways = w } }
        .onChange(of: [travel, airport]) { model.remind() }
        .sheet(isPresented: $rebooking) { OtherWaysView(flight: flight, ways: ways).fitted().fontDesign(.rounded) }
        .asks("Delete \(flight.designator) from your flights?", $confirmDelete) { Button("Delete Flight", role: .destructive) { model.delete(flight) } }
    }

    private var trouble: Bool { flight.cancelled || flight.departureDelayMinutes >= 60 }
    /// Only on the page when something is wrong. Otherwise it's in the ⋯ menu.
    private var otherWays: some View {
        Button { rebooking = true } label: {
            HStack(spacing: 10) { Image(systemName: "airplane.departure").font(.system(size: 14)).foregroundStyle(Ink.accent).frame(width: 20); Text("See Other Flights").font(.system(size: 12.5, weight: .semibold)); Spacer(minLength: 0); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft) }.padding(.horizontal, 12).frame(height: 44).contentShape(.rect)
        }.buttonStyle(Press()).card()
    }
    /// While another flight could still help.
    private var rebooks: Bool { let p = flight.phase(at: now); return p == .scheduled && flight.scheduledDeparture < now + 2 * 86_400 || p == .cancelled && flight.scheduledDeparture > now - 12 * 3600 && flight.scheduledDeparture < now + 7 * 86_400 }
    /// From a day before until it's due out. Any earlier and there's nothing to go on.
    private var looksAhead: Bool { flight.phase(at: now) == .scheduled && flight.estimatedDeparture > now && flight.estimatedDeparture.timeIntervalSince(now) < 86_400 }
    private var outlookKey: [AnyHashable] { [looksAhead, Int(now.timeIntervalSince1970 / 300), flight.estimatedDeparture, model.ports.checked, leaving?.text, landing?.text, flight.inbound.last?.estimatedArrival] }
    private var header: some View {
        HStack(spacing: 9) {
            AirlineMark(code: flight.airlineCode, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.owner(flight.id).map { "\($0.firstName) • " } ?? "")\(flight.designator) • \(Show.day(flight.scheduledDeparture, flight.origin.timeZone, year: flight.scheduledArrival < now.addingTimeInterval(-86_400 * 30)))".uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft)
                Text("\(flight.origin.city) to \(flight.destination.city)").font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 6)
            Button { model.close() } label: { RoundIcon(name: "xmark") }.buttonStyle(Press()).accessibilityLabel("Close").keyboardShortcut(model.airport == nil ? .cancelAction : nil)
        }.padding(.horizontal, 15).frame(height: 62)
    }

    private var phase0: FlightPhase { flight.phase(at: now) }
    /// More and Share stay in reach at the bottom, with the page passing behind them.
    private var actions: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Ink.panel.opacity(0), Ink.panel.opacity(0.8)], startPoint: .top, endPoint: .bottom).frame(height: 76).allowsHitTesting(false)
            HStack {
                Menu {
                    if flight.checkInterval(at: now) != nil || flight.radarInterval(at: now) != nil { Button("Check for Updates", systemImage: "arrow.clockwise") { Task { await model.refresh(only: flight) } }.keyboardShortcut("r") }
                    Button("Edit Flight", systemImage: "pencil") { model.editing = flight }
                    if phase0 != .arrived { Button("Add to Calendar", systemImage: "calendar.badge.plus") { if !CalendarFile.open(flight) { model.message = "Couldn’t open Calendar." } } }
                    if rebooks, !ways.isEmpty { Button("See Other Flights", systemImage: "airplane.departure") { rebooking = true } }
                    Button("Copy Flight Number", systemImage: "doc.on.doc") { Clip.copy(flight.designator) }
                    Divider()
                    Button("Delete Flight", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { RoundIcon(name: "ellipsis", floating: true) }.menuIndicator(.hidden).buttonStyle(.plain).accessibilityLabel("More")
                Spacer()
                Menu {
                    ShareLink(item: Snapshot { ShareCard(flight: flight) }, preview: SharePreview("\(flight.designator) to \(flight.destination.city)")) { Label("Share a Picture", systemImage: "photo") }
                    ShareLink(item: flight.shareText) { Label("Share as Text", systemImage: "text.alignleft") }
                    Button("Copy for a Friend", systemImage: "doc.on.doc") { Clip.copy(flight.shareText) }
                } label: {
                    HStack(spacing: 6) { Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .medium)); Text("Share").font(.system(size: 13.5, weight: .semibold)) }.foregroundStyle(.white).padding(.horizontal, 14).frame(height: 35).background(Ink.share, in: .capsule).contentShape(.capsule)
                }.menuIndicator(.hidden).buttonStyle(.plain)
            }.padding(.horizontal, Here.handheld ? 13 : 9).padding(.bottom, Here.floor - 4)
        }
    }

    // MARK: Status and times

    private func status(_ phase: FlightPhase) -> some View {
        let live = flight.statusIsLive(now) || phase == .arrived, p = flight.punctuality(departure: phase == .scheduled), color = live ? p.color : Ink.text, b = flight.brief(now)
        let (lead, value): (String, String) = switch phase {
        case .scheduled: live ? ("Gate Departure in ", Show.long(flight.estimatedDeparture.timeIntervalSince(now))) : ("Departs in ", Show.span(flight.estimatedDeparture.timeIntervalSince(now)))
        case .cancelled: ("", "Flight Canceled")
        case .arrived: ("Arrived ", p.text)
        default: (b.lead + " ", b.value)
        }
        return VStack(alignment: .leading, spacing: 3) {
            (Text(lead).fontWeight(.semibold) + Text(value).fontWeight(.bold)).font(.system(size: 12.5)).contentTransition(.numericText(countsDown: true))
            // Nothing to show progress of until it has taken off.
            if phase == .taxiingIn { RouteLine(progress: 1, color: p.color).padding(.vertical, 3) } else if phase == .airborne {
                let e = PositionEstimator.estimate(for: flight, now: now)
                RouteLine(progress: e.progress, color: p.color).padding(.vertical, 3)
                Text("\(Show.distance(e.remainingKm, miles: model.useMiles)) to go • \(Show.number((e.altitudeFeet / 100).rounded() * 100)) ft • \(Show.speed(e.speedKmh, miles: model.useMiles))").font(.system(size: 11.5)).monospacedDigit()
            } else if let n = note(phase) { (Text(n) + Text(flight.inboundPlane(now) == nil ? "" : " \(Image(systemName: "chevron.right"))")).font(.system(size: 11.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
        }
        .foregroundStyle(color).padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
        .background(live ? color.opacity(0.19) : .clear, in: .rect(cornerRadius: 14, style: .continuous)).background(live ? Color(0xFFFFFF, 0x000000) : Ink.raised, in: .rect(cornerRadius: 14, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(live ? color.opacity(0.22) : .clear) }
        .animation(.swap, value: value).accessibilityElement(children: .combine)
    }
    /// Something the headline and the times below don't already say, or nothing.
    private func note(_ phase: FlightPhase) -> String? {
        switch phase {
        case .scheduled:
            let late = flight.inbound.last.map { $0.arrivalDelay ?? $0.departureDelay } ?? 0
            if !flight.statusIsLive(now) { return nil }
            if now > flight.estimatedDeparture { return "Still at the gate" }
            if late >= 15, flight.departureDelayMinutes >= 15 { return "Your plane from \(flight.inbound.last!.origin.city) is \(Show.long(late * 60)) late" }
            if late >= 15 { return "Your plane is \(Show.long(late * 60)) late" }
            if flight.airTrafficDelay >= 1 { return "\(flight.origin.code) departures are \(Int(flight.airTrafficDelay))min late" }
            if let l = flight.inbound.last { return now < l.estimatedArrival ? "Your plane arrives at \(Show.time(l.estimatedArrival, l.destination.timeZone))" : "Your plane is at \(l.destination.code)" }
            return nil
        case _ where flight.live?.diverted == true:
            if let orig = flight.originalDestination { return "Diverted to \(flight.destination.city) (\(flight.destination.code)) instead of \(orig.city) (\(orig.code))" }
            return "Diverted to another airport"
        default: return nil
        }
    }

    /// Where these times come from and how fresh they are.
    @ViewBuilder private func source(_ phase: FlightPhase) -> some View {
        if flight.isSample != true, model.radar.available, flight.radarInterval(at: now) != nil {
            let seen = flight.track?.points.last.map { now.timeIntervalSince($0.at) }
            Button { Task { await model.refresh(only: flight) } } label: {
                HStack(spacing: 5) {
                    Image(systemName: seen == nil ? "dot.radiowaves.left.and.right" : "airplane.radiowaves.left").symbolEffect(.pulse, isActive: model.radar.looking == flight.id && !still)
                    Text(seen.map { $0 < 90 ? "Radar • Just now" : $0 < 1500 ? "Radar • \(Show.long($0)) ago" : "Radar • Last seen \(Show.long($0)) ago" } ?? "Radar • No signal yet"); Spacer(); Image(systemName: "arrow.clockwise")
                }.font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft).padding(.horizontal, 3).contentShape(.rect)
            }.buttonStyle(Press()).accessibilityHint("Looks again")
        }
        if let l = flight.live {
            if phase != .arrived {
                Button { Task { await model.refresh(only: flight) } } label: {
                    HStack(spacing: 4) { Image(systemName: "dot.radiowaves.left.and.right"); Text("FlightAware • \(now.timeIntervalSince(l.checked) < 60 ? "Updated just now" : "Updated \(Show.long(now.timeIntervalSince(l.checked))) ago")"); Spacer(); Image(systemName: "arrow.clockwise") }
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft).padding(.horizontal, 3).contentShape(.rect)
                }.buttonStyle(Press()).accessibilityHint("Checks for updates")
            }
        } else if !model.live.on, flight.isSample != true, phase != .arrived, !flight.cancelled {
            Button { model.connecting = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "antenna.radiowaves.left.and.right").font(.system(size: 15)).foregroundStyle(Ink.accent).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) { Text("Get Gate and Delay Updates").font(.system(size: 12.5, weight: .semibold)); Text("Connect FlightAware").font(.system(size: 11)).foregroundStyle(Ink.soft) }
                    Spacer(minLength: 0); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft)
                }.padding(.horizontal, 12).frame(height: 50).contentShape(.rect)
            }.buttonStyle(Press()).card()
        }
    }

    private func endpoint(departure dep: Bool) -> some View {
        let a = dep ? flight.origin : flight.destination, p = flight.punctuality(departure: dep), live = flight.statusIsLive(now)
        let est = dep ? flight.estimatedDeparture : flight.estimatedArrival, sch = dep ? flight.scheduledDeparture : flight.scheduledArrival, terminal = dep ? flight.terminal : flight.arrivalTerminal
        return VStack(alignment: .leading, spacing: 3) {
            Button { model.show(a) } label: {
                HStack(spacing: 5) {
                    ArrowDot(departure: dep, color: Ink.text, size: 10)
                    Text("\(a.code) • \(a.name)").lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.accent)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.vertical, 2).padding(.trailing, 4)
                .contentShape(.rect)
            }.buttonStyle(Press()).accessibilityHint("Shows the airport map, runways, and terminals")
            HStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Show.time(est, a.timeZone).replacingOccurrences(of: "\u{2005}", with: "\u{2006}")).font(.system(size: 24, weight: .semibold)).monospacedDigit().tracking(-0.4).foregroundStyle(live ? p.color : Ink.text).strikethrough(flight.cancelled)
                    if abs(est.timeIntervalSince(sch)) >= 300, !flight.cancelled { Text(Show.time(sch, a.timeZone)).strikethrough().font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft) }
                }.lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                if dep, let g = flight.gate { GateSign(gate: g) }
                if !dep, let b = flight.baggage { GateSign(gate: b, icon: "suitcase.rolling.fill", name: "Baggage claim") }
                if !dep, let g = flight.arrivalGate { GateSign(gate: g, icon: "arrow.down.right") }
            }.frame(height: 27)
            HStack(spacing: 0) {
                if live { Text(p.text).fontWeight(.semibold).foregroundStyle(p.color); if !flight.cancelled { Text(" • ") } }
                if !flight.cancelled { Text(Show.day(est, a.timeZone)) }
                Spacer(minLength: 4)
                if let terminal { Text("Terminal "); Text(terminal).fontWeight(.semibold).foregroundStyle(Ink.text) }
            }.font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft).lineLimit(1)
        }.accessibilityElement(children: .combine)
    }

    // MARK: Your booking

    private func tile(_ icon: AnyView, _ title: String, _ note: String, badge: (title: String, label: String, action: () -> Void)? = nil, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 2) {
                icon.foregroundStyle(Ink.text).frame(height: 19)
                Spacer(minLength: 5)
                Text(title).font(.system(size: 12.5, weight: .semibold)); Text(note).font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 76).contentShape(.rect)
        }.buttonStyle(Press()).card().overlay(alignment: .topTrailing) {
            if let badge {
                Button(action: badge.action) {
                    Text(badge.title).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(badge.title == "COPIED" ? Ink.good : Ink.accent)
                        .padding(.horizontal, 6).frame(height: 18)
                        .background((badge.title == "COPIED" ? Ink.good : Ink.accent).opacity(0.16), in: .rect(cornerRadius: 5))
                }.buttonStyle(Press()).padding(11).accessibilityLabel(badge.label)
            }
        }
    }
    private func copyCode(_ code: String) {
        Clip.copy(code)
        withAnimation(.swap) { copiedCode = true }
        Task { try? await Task.sleep(for: .milliseconds(1600)); withAnimation(.swap) { copiedCode = false } }
    }
    private func change(_ edit: (inout Flight) -> Void) { var f = flight; edit(&f); model.save(f) }
    private func clean(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }

    private var bookingCode: some View {
        let badge: (String, String, () -> Void)
        if let code = flight.bookingCode {
            badge = (copiedCode ? "COPIED" : "COPY", "Copy booking code", { copyCode(code) })
        } else {
            badge = ("PASTE", "Paste booking code", {
                let t = (Clip.read() ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if (5...8).contains(t.count), t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { change { $0.bookingCode = t } } else { model.message = "No booking code on the clipboard." }
            })
        }
        return tile(AnyView(Glyph.Ticket()), flight.bookingCode ?? "Booking Code", flight.bookingCode == nil ? "Tap to Edit" : "Booking Code", badge: badge) { draft = flight.bookingCode ?? ""; editingCode = true }
        .popover(isPresented: $editingCode, arrowEdge: .trailing) { box("Booking Code", "ABC123") { change { $0.bookingCode = clean(draft.uppercased()) }; editingCode = false }.presentationCompactAdaptation(.popover) }
    }
    private var seat: some View {
        tile(AnyView(Glyph.Seat()), flight.seat.map { "Seat \($0)" } ?? "Seat", flight.seat == nil ? "Tap to Edit" : flight.knownCabin?.label ?? "Add Cabin") { draft = flight.seat ?? ""; editingSeat = true }
            .popover(isPresented: $editingSeat, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Cabin", selection: .init(get: { flight.knownCabin }, set: { c in change { $0.knownCabin = c } })) { Text("Cabin").tag(SeatCabin?.none); ForEach(SeatCabin.allCases, id: \.self) { Text($0.label).tag(Optional($0)) } }.labelsHidden()
                    box("Seat", "12A") { change { $0.seat = clean(draft.uppercased()) }; editingSeat = false }.padding(-14)
                }.padding(14).presentationCompactAdaptation(.popover)
            }
    }
    private func box(_ name: String, _ hint: String, _ done: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(name).font(.system(size: 12, weight: .semibold)); HStack { TextField(hint, text: $draft).textFieldStyle(.roundedBorder).frame(width: 130).onSubmit(done); Button("Save", action: done) } }.padding(14)
    }

    /// From a day ahead until it's time to be at the airport.
    @ViewBuilder private var checkIn: some View {
        let wait = flight.estimatedDeparture.timeIntervalSince(now)
        if wait < 86_400, wait > 2700, let site = Airlines.website(flight.airlineCode) {
            Button {
                if let code = flight.bookingCode { copyCode(code) }
                if let url = URL(string: "https://" + site) { openURL(url) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 16)).foregroundStyle(Ink.accent).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Check In with \(flight.airline)").font(.system(size: 12.5, weight: .semibold))
                        if let code = flight.bookingCode { Text(copiedCode ? "Copied \(code)" : "Copies code \(code)").font(.system(size: 11)).foregroundStyle(Ink.soft) }
                    }
                    Spacer(minLength: 0); Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft)
                }.padding(.horizontal, 12).frame(height: 50).contentShape(.rect)
            }.buttonStyle(Press()).card()
        }
    }
    @ViewBuilder private func connection(_ phase: FlightPhase) -> some View {
        if phase != .arrived, phase != .cancelled, let n = model.following(flight), let c = Connection(from: flight, to: n) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) { Text("Your Connection").font(.system(size: 15.5, weight: .bold)); Spacer(); Text("\(Show.long(max(0, c.minutes) * 60)) in \(n.origin.code)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c.risk == .comfortable ? Ink.good : c.risk == .tight ? Ink.warn : Ink.bad) }
                Button { model.open(n) } label: { HStack(spacing: 5) { AirlineMark(code: n.airlineCode, size: 13); Text("\(n.designator) to \(n.destination.city)"); Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)) }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.soft).contentShape(.rect) }.buttonStyle(Press())
                ConnectionSteps(from: flight, to: n, spare: c.minutes)
            }.padding(12).card()
        }
    }

    private var leave: some View {
        let p = LeavePlan(flight: flight, travelMinutes: travel, airportMinutes: airport, cushionMinutes: 15), z = flight.origin.timeZone
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(still ? nil : .swap) { planning.toggle() } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: "car.fill").font(.system(size: 15)).frame(height: 18); Spacer(minLength: 8)
                    Text(p.leaveAt > now ? "Leave by \(Show.time(p.leaveAt, z))" : "Time to Leave").font(.system(size: 12.5, weight: .semibold))
                    Text(planning ? "At \(flight.origin.code) by \(Show.time(p.arriveAtAirport, z)), at the gate by \(Show.time(p.atGateBy, z))" : "\(Show.long(travel * 60)) to \(flight.origin.code)").font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.9)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 80).background(alignment: .topTrailing) { if !planning { Trip().frame(width: 130, height: 80) } }.contentShape(.rect)
            }.buttonStyle(Press())
            if planning { Hairline(); VStack(spacing: 0) { stepper("Getting to \(flight.origin.code)", $travel, 5...180); Hairline(); stepper("Bags and security", $airport, 15...180) }.padding(.leading, 12) }
        }.card()
    }
    private func stepper(_ name: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        func button(_ icon: String, _ by: Double, _ label: String) -> some View {
            Button { withAnimation(.swap) { v.wrappedValue = min(r.upperBound, max(r.lowerBound, v.wrappedValue + by)) } } label: { Image(systemName: icon).font(.system(size: 10, weight: .bold)).frame(width: 28, height: 24).contentShape(.rect) }
                .buttonStyle(Press()).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
        }
        return HStack(spacing: 0) {
            Text(name); Spacer()
            HStack(spacing: 0) { button("minus", -5, "Less time"); Text(Show.span(v.wrappedValue * 60)).fontWeight(.semibold).monospacedDigit().contentTransition(.numericText()).frame(minWidth: 46); button("plus", 5, "More time") }.background(Ink.raised, in: .capsule)
        }.font(.system(size: 12)).padding(.trailing, 10).frame(height: 40)
    }

    // MARK: Good to know

    @ViewBuilder private func goodToKnow(_ phase: FlightPhase) -> some View {
        let gap = flight.destination.timeZone.secondsFromGMT(for: flight.scheduledArrival) - flight.origin.timeZone.secondsFromGMT(for: flight.scheduledArrival)
        let here = flight.live?.originDelay ?? delay(flight.origin, leaving: true) ?? (flight.airTrafficDelay > 0 ? .init(minutes: flight.airTrafficDelay, reason: nil) : nil), there = flight.live?.destinationDelay ?? delay(flight.destination, leaving: false)
        if phase != .arrived, phase != .cancelled, gap != 0 || leaving != nil || landing != nil || here != nil || there != nil {
            Text("Good to Know").font(.system(size: 15.5, weight: .bold)).padding(.leading, 3).padding(.top, 8).accessibilityAddTraits(.isHeader)
            VStack(spacing: 7) {
                if phase == .scheduled, let d = here { airport(flight.origin, d, departure: true) }
                if let d = there { airport(flight.destination, d, departure: false) }
                if let w = leaving { fact(w.icon, flight.estimatedDeparture.timeIntervalSince(now) < 2 * 86_400 ? "Current \(flight.origin.code) Weather" : "Departure Weather", "\(w.temperature) and \(w.text.lowercased())").card() }
                if let w = landing { fact(w.icon, "Arrival Weather", "\(w.temperature) and \(w.text.lowercased())").card() }
                if gap != 0 { fact(gap < 0 ? "clock.arrow.trianglehead.counterclockwise.rotate.90" : "clock.arrow.trianglehead.clockwise.rotate.90.path.dotted", "\(gap > 0 ? "+" : "−")\(abs(gap) % 3600 == 0 ? "\(abs(gap) / 3600)" : String(format: "%.1f", Double(abs(gap)) / 3600)) \(abs(gap) == 3600 ? "Hour" : "Hours") Timezone Change",
                     "\(Show.time(flight.estimatedArrival, flight.destination.timeZone)) arrival is \(Show.time(flight.estimatedArrival, flight.origin.timeZone)) in \(flight.origin.city)").card() }
            }
        }
    }
    /// What the FAA says, on the day of the flight.
    private func delay(_ a: Airport, leaving: Bool) -> LiveStatus.Delay? {
        guard flight.isSample != true, flight.estimatedDeparture.timeIntervalSince(now) < 12 * 3600, let s = model.ports.all[a.code], let i = s.worst else { return nil }
        let m = leaving ? s.departureHold : s.arrivalHold; return m > 0 ? .init(minutes: m, reason: i.reason ?? i.title) : nil
    }
    private func airport(_ a: Airport, _ d: LiveStatus.Delay, departure: Bool) -> some View {
        let ok = d.minutes < 10, color = ok ? Ink.good : d.minutes < 60 ? Ink.warn : Ink.bad
        return VStack(spacing: 0) {
            Button { model.show(a) } label: {
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 7, height: 7).background(Circle().fill(color.opacity(0.25)).frame(width: 15, height: 15)).frame(width: 18)
                    Text(a.code).font(.system(size: 12.5, weight: .semibold)); Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.soft); Spacer()
                    Text(ok ? "Normal Operations" : d.minutes < 60 ? "Minor Issues" : "Major Issues").fontWeight(.semibold).foregroundStyle(color)
                }.font(.system(size: 11)).padding(.horizontal, 12).frame(height: 30).contentShape(.rect)
            }.buttonStyle(Press())
            if !ok { Hairline(); fact(departure ? "airplane.departure" : "airplane.arrival", departure ? "Departure Delays" : "Arrival Delays", d.reason.map { "\(Show.long(d.minutes * 60)) • \($0)" } ?? "\(Show.long(d.minutes * 60)) on average").padding(.vertical, 4) }
        }.card()
    }
    private func fact(_ icon: String, _ title: String, _ note: String) -> some View {
        HStack(spacing: 10) {
            Group { if ["cloud", "sun", "moon"].contains(where: icon.hasPrefix) { WeatherIcon(name: icon, size: 15) } else { Image(systemName: icon).font(.system(size: 15)) } }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 12.5, weight: .semibold)); Text(note).font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.85) }
            Spacer(minLength: 0)
        }.padding(.horizontal, 12).frame(height: 47).accessibilityElement(children: .combine)
    }

    // MARK: The plane

    private func wheresMyPlane(_ phase: FlightPhase) -> some View {
        let tracking = phase == .scheduled && !flight.inbound.isEmpty, shown = flight.plane
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tracking ? "Where’s My Plane?" : "My Plane").font(.system(size: 15.5, weight: .bold)).foregroundStyle(.white)
                Text(flight.aircraft.isEmpty ? flight.airline : [flight.aircraft, flight.tail].filter { !$0.isEmpty }.joined(separator: " • ")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.82))
                if let t = shown?.standIn { Text("Shown as \(t)").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.82)) }
                if let shown { PlaneSide(plane: shown).padding(.top, 8).padding(.bottom, tracking ? 18 : 22) }
            }.padding(.horizontal, 12).padding(.top, 11).frame(maxWidth: .infinity, alignment: .leading).background { Sky() }
            if tracking { inbound }
        }.card()
    }

    private var inbound: some View {
        let last = flight.inbound.last!, late = last.arrivalDelay ?? last.departureDelay, gap = flight.estimatedDeparture.timeIntervalSince(last.estimatedArrival)
        return VStack(alignment: .leading, spacing: 8) {
            if now >= last.estimatedArrival { Pill(text: "AT THE AIRPORT", icon: "checkmark.circle", color: Color(hex: 0x2E9A52)) }
            else if late >= 15 { Pill(text: "RUNNING LATE", icon: "exclamationmark.triangle.fill", color: Color(hex: 0xD6402F)) }
            else { Pill(text: "NO ISSUE", icon: "checkmark.circle", color: Color(hex: 0x2E9A52)) }
            Text(gap < 0 ? "Lands after your departure time" : "\(Show.long(gap)) on the ground before your flight").font(.system(size: 12.5, weight: .medium)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.up").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.idle).frame(width: 18); Text("This Flight").fontWeight(.semibold); Spacer()
                    let p = flight.punctuality(departure: true); Text(p.text).foregroundStyle(p.color).fontWeight(.medium)
                }.font(.system(size: 11.5)).padding(.horizontal, 6).frame(height: 26).background(Ink.band, in: .rect(cornerRadius: 8, style: .continuous)).padding(.horizontal, -6)
                stop(flight.origin.code, done: false)
                ForEach(Array(flight.inbound.reversed().enumerated()), id: \.element.id) { i, leg in
                    let done = now >= leg.estimatedArrival, flying = now >= leg.estimatedDeparture && !done, l = leg.arrivalDelay ?? leg.departureDelay
                    rail(done || flying) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(leg.origin.city) to \(leg.destination.city)").font(.system(size: 12, weight: .semibold))
                            HStack { Text(done ? "Arrived \(Show.time(leg.estimatedArrival, leg.destination.timeZone))" : flying ? "Lands in \(Show.long(leg.estimatedArrival.timeIntervalSince(now)))" : "Leaves \(Show.time(leg.estimatedDeparture, leg.origin.timeZone))"); Spacer()
                                Text(l >= 5 ? "\(Show.long(l * 60)) Late" : "On Time").foregroundStyle(l >= 15 ? Ink.bad : l >= 5 ? Ink.warn : Ink.good) }.font(.system(size: 11, weight: .medium))
                        }.padding(.vertical, 7)
                    }
                    stop(leg.origin.code, done: now >= leg.estimatedDeparture, plane: flying)
                }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func rail(_ done: Bool, @ViewBuilder _ c: () -> some View) -> some View {
        HStack(spacing: 10) { RoundedRectangle(cornerRadius: 1).fill(done ? Ink.soft : Ink.idle.opacity(0.7)).frame(width: 2).frame(width: 18); c() }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
    private func stop(_ code: String, done: Bool, plane: Bool = false) -> some View {
        HStack(spacing: 10) {
            Group {
                if plane { MapPlane(size: 20) } else if done { Circle().fill(Ink.soft).frame(width: 7, height: 7) } else { Circle().strokeBorder(Ink.idle, lineWidth: 1.5).frame(width: 11, height: 11) }
            }.frame(width: 18, height: 17)
            Text(plane ? "Left \(code)" : code).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft); Spacer()
        }
    }

    // MARK: The rest of the record

    private func timetable(_ phase: FlightPhase) -> some View {
        let o = flight.origin.timeZone, d = flight.destination.timeZone, l = flight.live
        let a = flight.punctuality(departure: true).color, b = flight.punctuality(departure: false).color
        func word(_ real: Date?, _ over: Bool) -> String { real != nil || (l == nil && over) ? "Actual" : "Estimated" }
        let off = word(l?.tookOff ?? flight.track?.tookOff, false), on = word(l?.landed ?? flight.track?.landed, false), out = word(l?.leftGate, now > flight.estimatedArrival), gate = word(l?.reachedGate, now > flight.estimatedArrival)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Detailed Timetable").font(.system(size: 15.5, weight: .bold)).padding(12)
            group("DEPART") {
                line("Gate Departure", Show.time(flight.scheduledDeparture, o), out, Show.time(flight.estimatedDeparture, o), a)
                line("Taxi", Show.long(flight.scheduledTakeoff.timeIntervalSince(flight.scheduledDeparture)), off, Show.long(flight.takeoff.timeIntervalSince(flight.estimatedDeparture)), Ink.text)
                line("Take Off", Show.time(flight.scheduledTakeoff, o), off, Show.time(flight.takeoff, o), a)
            }
            Hairline()
            group("ARRIVE") {
                line("Land", Show.time(flight.scheduledLanding, d), on, Show.time(flight.landing, d), b)
                line("Taxi", Show.long(flight.scheduledArrival.timeIntervalSince(flight.scheduledLanding)), gate, Show.long(flight.estimatedArrival.timeIntervalSince(flight.landing)), Ink.text)
                line("Gate Arrival", Show.time(flight.scheduledArrival, d), gate, Show.time(flight.estimatedArrival, d), b)
            }
            Hairline()
            group("TOTALS") {
                line("Air Time", Show.long(flight.scheduledLanding.timeIntervalSince(flight.scheduledTakeoff)), on, Show.long(flight.landing.timeIntervalSince(flight.takeoff)), Ink.text)
                line("Total Time", Show.long(flight.blockMinutes * 60), gate, Show.long(flight.estimatedArrival.timeIntervalSince(flight.estimatedDeparture)), Ink.text)
            }
        }.card()
    }
    private func group(_ name: String, @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { Text(name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.soft); c() }.padding(12)
    }
    private func line(_ name: String, _ s: String, _ kind: String, _ e: String, _ c: Color) -> some View {
        func cell(_ t: String, _ v: String, _ c: Color, _ w: CGFloat) -> some View { VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 10.5)).foregroundStyle(Ink.soft); Text(v).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(c).lineLimit(1).fixedSize() }.frame(width: w, alignment: .leading) }
        return HStack(spacing: 0) { Text(name).font(.system(size: 12, weight: .medium)); Spacer(); cell("Scheduled", s, Ink.text, 68); cell(kind, e, flight.cancelled ? Ink.soft : c, 60) }.accessibilityElement(children: .combine)
    }

    private var airlineCard: some View {
        let icao = Airlines.find(flight.airlineCode)?.icao ?? "", mine = model.flights.filter { $0.airlineCode == flight.airlineCode && $0.estimatedArrival < now && !$0.cancelled }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) { AirlineMark(code: flight.airlineCode, size: 26); VStack(alignment: .leading, spacing: 1) { Text(flight.airline).font(.system(size: 15.5, weight: .bold)); if let a = Airlines.alliance(flight.airlineCode) { Text(a).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft) } } }
            columns([("IATA", flight.airlineCode, nil), ("ICAO", icao.isEmpty ? "–" : icao, nil), ("My Flights", "\(mine)", nil)])
            HStack(spacing: 8) {
                if let s = Airlines.website(flight.airlineCode) { link("Website", s) }
                if !icao.isEmpty { link("FlightAware", "flightaware.com/live/flight/\(icao)\(flight.number)") }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
    }
    private func link(_ name: String, _ address: String) -> some View {
        Link(destination: URL(string: "https://" + address)!) { Text(name.uppercased()).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.text).frame(maxWidth: .infinity).frame(height: 28).background(Ink.raised, in: .rect(cornerRadius: 7, style: .continuous)).contentShape(.rect) }.buttonStyle(Press())
    }
    private func columns(_ c: [(String, String, String?)]) -> some View {
        HStack(alignment: .top, spacing: 0) { ForEach(c, id: \.0) { x in VStack(alignment: .leading, spacing: 4) { Text(x.0).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.soft); HStack(spacing: 3) { if let i = x.2 { Image(systemName: i).font(.system(size: 11)) }; Text(x.1).font(.system(size: 12, weight: .semibold)).monospacedDigit() } }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine) } }
    }
    @ViewBuilder private var history: some View {
        let mine = model.past(now).filter { $0.id != flight.id && !$0.cancelled && Set([$0.origin, $0.destination]) == Set([flight.origin, flight.destination]) }
        if !mine.isEmpty { VStack(alignment: .leading, spacing: 12) {
            Text("My History on This Route").font(.system(size: 15.5, weight: .bold))
            columns([("Flights", "\(mine.count)", "airplane.departure"), ("Distance", Show.distance(mine.reduce(0) { $0 + $1.distanceKm }, miles: model.useMiles), "arrow.up.right.circle.fill"), ("Flight Time", Show.span(mine.reduce(0) { $0 + $1.estimatedArrival.timeIntervalSince($1.estimatedDeparture) }), "clock.fill")])
            VStack(spacing: 0) { ForEach(mine.prefix(4)) { f in Button { model.open(f) } label: { ShortRow(flight: f, year: true).padding(.horizontal, -15) }.buttonStyle(Press()) } }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card() }
    }
    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes").font(.system(size: 14, weight: .bold)); Hairline().padding(.trailing, -12)
            TextField("Tap to Edit", text: .init(get: { flight.notes ?? "" }, set: { t in change { $0.notes = t.isEmpty ? nil : t } }), axis: .vertical).textFieldStyle(.plain).font(.system(size: 12)).lineLimit(3...12)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

extension SeatCabin { var label: String { self == .premium ? "Premium Economy" : rawValue.capitalized } }

enum Clip {
    static func copy(_ s: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        #else
        UIPasteboard.general.string = s
        #endif
    }
    static func read() -> String? {
        #if os(macOS)
        NSPasteboard.general.string(forType: .string)
        #else
        UIPasteboard.general.string
        #endif
    }
}

/// You, the airport, and the road between.
private struct Trip: View {
    var body: some View {
        Canvas { ctx, s in
            func road(_ p: [(Double, Double)], _ w: Double) { ctx.stroke(Path { q in q.move(to: CGPoint(x: p[0].0 * s.width, y: p[0].1 * s.height)); for i in stride(from: 1, to: p.count - 1, by: 2) { q.addQuadCurve(to: CGPoint(x: p[i + 1].0 * s.width, y: p[i + 1].1 * s.height), control: CGPoint(x: p[i].0 * s.width, y: p[i].1 * s.height)) } }, with: .color(Ink.idle.opacity(0.28)), lineWidth: w) }
            road([(0, 0.6), (0.3, 0.35), (0.55, 0.5), (0.8, 0.65), (1, 0.4)], 2); road([(0.35, 0), (0.5, 0.4), (0.42, 1)], 1.2); road([(0.1, 1), (0.5, 0.7), (1, 0.95)], 1.2); road([(0.75, 0), (0.7, 0.3), (1, 0.2)], 1)
            ctx.stroke(Path { $0.move(to: CGPoint(x: s.width * 0.5, y: s.height * 0.47)); $0.addLine(to: CGPoint(x: s.width * 0.82, y: s.height * 0.82)) }, with: .color(Ink.idle), style: .init(lineWidth: 3, lineCap: .round))
        }
        .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .init(x: 0.55, y: 0.5)))
        .overlay { GeometryReader { g in
            pin("house.fill", Ink.soft).position(x: g.size.width * 0.5, y: g.size.height * 0.3); pin("airplane", Color(hex: 0x3E86F0)).position(x: g.size.width * 0.82, y: g.size.height * 0.62)
        } }.accessibilityHidden(true)
    }
    private func pin(_ i: String, _ c: Color) -> some View { Image(systemName: i).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(c.gradient, in: .circle).overlay(Circle().strokeBorder(Ink.idle, lineWidth: 2).padding(-2)) }
}

/// Night above the plane in dark mode, daylight in light mode.
struct Sky: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Group {
            if scheme == .dark {
                LinearGradient(stops: [.init(color: Color(hex: 0x000C26), location: 0), .init(color: Color(hex: 0x060F22), location: 0.55), .init(color: Ink.panel, location: 1)], startPoint: .top, endPoint: .bottom)
                    .overlay { Canvas { ctx, s in
                        for i in 0..<44 {
                            func r(_ k: Double) -> Double { let v = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453; return v - v.rounded(.down) }
                            let y = r(2) * 0.9, d = i % 11 == 0 ? 2.6 : 0.7 + r(3) * 0.9, at = CGRect(x: r(1) * s.width, y: y * s.height, width: d, height: d)
                            if i % 11 == 0 { ctx.fill(Path(ellipseIn: at.insetBy(dx: -2, dy: -2)), with: .color(Color(hex: 0x5B8CFF).opacity(0.22))) }
                            ctx.fill(Path(ellipseIn: at), with: .color(Color(hex: i % 3 == 0 ? 0xA9C4FF : 0xFFFFFF).opacity((1 - y) * 0.85)))
                        }
                    } }
            } else {
                LinearGradient(stops: [.init(color: Color(hex: 0x1C66A6), location: 0), .init(color: Color(hex: 0x3F86C4), location: 0.5), .init(color: Color(hex: 0xA9CDEA), location: 0.85), .init(color: Ink.panel, location: 1)], startPoint: .top, endPoint: .bottom)
            }
        }.clipped().accessibilityHidden(true)
    }
}
