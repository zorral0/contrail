import FlightCore
import SwiftUI
import UniformTypeIdentifiers

/// Adding a flight is one search box. Each answer turns into a chip and the next question takes its place.
struct AddFlightView: View {
    enum Step: Hashable { case start, airline, number, from, to, day, pick, times }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let now: Date
    @State private var text = ""
    @State private var route = false        // started from a route rather than a flight number
    @State private var started = false
    @State private var airline: Airline?
    @State private var number: String?
    @State private var from: Airport?
    @State private var to: Airport?
    @State private var day: Date?
    @State private var calendarOpen = false
    @State private var leaves = 9 * 60.0    // minutes after midnight, local to each airport
    @State private var lands: Double?
    @State private var manual = false      // typed in by hand, even with live data on
    @State private var found: [Flight]?
    @State private var trouble: String?
    /// The usual flight picked from the timetable.
    @State private var leg: Timetable.Leg?
    @State private var everyone = false     // on a route, show every airline and not just the one named
    @State private var importingFile = false
    @FocusState private var typing: Bool

    private var lookup: Bool { model.live.on && !manual }
    private var plans: Schedules { .shared }
    private var order: [Step] {
        if lookup { return route ? [.from, .to, .day, .pick] : [.airline, .number, .day, .pick] }
        if !route { return [.airline, .number, .from, .to, .day, .times] }
        return manual ? [.from, .to, .day, .airline, .number, .times] : (airline != nil && leg == nil ? [.airline] : []) + [.from, .to, .day, .pick, .times]
    }
    private func done(_ s: Step) -> Bool { switch s { case .start: started; case .airline: airline != nil; case .number: number != nil; case .from: from != nil; case .to: to != nil; case .day: day != nil; case .pick: leg != nil; case .times: false } }
    private var step: Step { started ? order.first { !done($0) } ?? .times : .start }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Add Flight").font(.system(size: 25, weight: .bold)).accessibilityAddTraits(.isHeader)
                        Text(hint).font(.system(size: 12)).foregroundStyle(Ink.soft).contentTransition(.opacity)
                    }
                    Spacer()
                    Button { model.stopAdding() } label: { RoundIcon(name: "xmark") }.buttonStyle(Press()).accessibilityLabel("Close").keyboardShortcut(.cancelAction)
                }
                bar.padding(.top, 12)
            }.padding(.horizontal, 15).padding(.top, 14).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { results }.padding(.horizontal, 15).padding(.top, 2).padding(.bottom, 71 + Here.floor)
                    .id(step).transition(still ? .opacity : .asymmetric(insertion: .offset(x: 24).combined(with: .opacity), removal: .opacity))
            }.scrollIndicators(.hidden)
        }
        .onAppear { plans.load() }
        .task(id: step) { if step == .pick { if lookup { await search() } } else if step != .times { try? await Task.sleep(for: .milliseconds(80)); typing = true } }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.commaSeparatedText, .plainText, .calendarEvent]) { r in
            if case .success(let u) = r { model.stopAdding(); model.importFile(u) }
            else if case .failure(let e) = r { model.message = "Couldn't read that file. \(e.localizedDescription)" }
        }
    }

    // MARK: The search bar

    private var hint: String {
        switch step { case .start: "Enter a flight number or route"; case .airline: "Enter airline"; case .number: lookup ? "Enter flight number" : "Enter flight number or a city"; case .from: "Enter departure city or airport"; case .to: "Enter arrival city or airport"; case .day: "Enter departure date"; case .pick: "Choose your flight"; case .times: "Check the times" }
    }
    private var prompt: String {
        switch step { case .start: "AC 758 or Toronto to San Francisco"; case .airline: "Air Canada or AC"; case .number: lookup ? "123" : "123 or Vancouver"; case .from, .to: "Toronto or YYZ"; case .day: from == nil ? "10/5 or Friday" : "Friday"; case .pick, .times: "" }
    }
    private var bar: some View {
        HStack(spacing: 6) {
            ForEach(order.filter(done), id: \.self) { s in
                Button { clear(s) } label: { Text(chip(s)).font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 8).frame(height: 36).background(Ink.raised, in: .rect(cornerRadius: 10, style: .continuous)) }
                    .buttonStyle(Press()).accessibilityLabel("\(chip(s)), change").transition(still ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            }
            if step != .times, step != .pick {
                HStack(spacing: 6) {
                    TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).focused($typing).autocorrectionDisabled().codes().onSubmit { submit() }
                    if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.soft) }.buttonStyle(Press()).accessibilityLabel("Clear text") }
                }.padding(.horizontal, 10).frame(height: 36).frame(minWidth: 80).background(Ink.raised, in: .rect(cornerRadius: 10, style: .continuous))
            } else { Spacer(minLength: 0) }
        }
    }
    private func chip(_ s: Step) -> String {
        switch s {
        case .airline: airline?.code ?? ""
        case .number: number ?? ""
        case .from: from?.code ?? ""
        case .to: to?.code ?? ""
        case .pick: leg.map { "\($0.airline) \($0.number ?? "")" } ?? ""
        case .day: day.map { Calendar.current.isDateInToday($0) ? "Today" : $0.formatted(.dateTime.day().month(.abbreviated)) } ?? ""
        default: ""
        }
    }
    private func clear(_ s: Step) { move { switch s { case .airline: airline = nil; leg = nil; case .number: number = nil; if leg != nil { from = nil; to = nil; leg = nil }; case .from: from = nil; leg = nil; case .to: to = nil; leg = nil; case .day: day = nil; case .pick: leg = nil; airline = nil; number = nil; default: break } } }
    private func move(_ change: () -> Void) { withAnimation(still ? nil : .swap) { change(); text = ""; calendarOpen = false; found = nil; trouble = nil } }

    // MARK: Answers

    private struct Answer: Identifiable { let id, title, note: String; let icon: AnyView; var trailingButton: (label: String, action: () -> Void)? = nil; let pick: () -> Void }
    private var answers: [Answer] {
        switch step {
        case .start:
            if text.isEmpty { return [] }
            let q = SmartFlightInput.query(text, now: now, busy: plans.busy)
            if let a = q.airline, let n = q.number { return flightAnswers(a, n, q) }
            if let f = Airlines.flight(in: text) { return flightAnswers(f.airline, f.number, q) }
            if q.origin != nil && q.destination != nil || q.airline != nil && (q.origin ?? q.destination) != nil || q.destination != nil { return routeAnswers(q) }
            return found(startAirline, startAirport)
        case .airline: return (text.isEmpty ? usualAirlines(8) : Airlines.suggestions(for: text, limit: 8)).map { a in airlineAnswer(a) { airline = a } } + typedCode
        case .number: return numberAnswers
        case .from: return airports(8, not: to).map { a in airportAnswer(a) { from = a } }
        case .to: return airports(8, not: from).map { a in airportAnswer(a) { to = a } }
        case .day: return dayAnswers
        case .pick, .times: return []
        }
    }
    private func place(_ code: String) -> String { Airports.find(code)?.city ?? code }
    private func clockText(_ m: Int) -> String { Show.time(Date(timeIntervalSinceReferenceDate: Double(m) * 60), .gmt) }
    /// Everywhere a flight number goes, with the times it usually keeps. One tap fills in the rest.
    private func flightAnswers(_ a: Airline, _ n: String, _ q: SmartFlightInput.Query = .init()) -> [Answer] {
        let legs = plans.legs(a.code, n).filter { (q.origin == nil || q.origin?.code == $0.from) && (q.destination == nil || q.destination?.code == $0.to) }
        guard !legs.isEmpty else { return [flightAnswer(a, n, q)] }
        return legs.prefix(6).map { l in
            Answer(id: "g" + l.id, title: "\(a.code) \(n)", note: "\(place(l.from)) to \(place(l.to))" + (l.timed ? " • \(clockText(l.departs)) – \(clockText(l.arrives))" : ""), icon: AnyView(AirlineMark(code: a.code, size: 18, column: 26))) {
                move { started = true; route = false; take(l, a); if let d = q.day { day = d }; if let m = q.minutes { leaves = Double(m); lands = nil } }
            }
        }
    }
    private func take(_ l: Timetable.Leg, _ a: Airline? = nil) {
        airline = a ?? Airlines.find(l.airline) ?? airline; number = l.number; from = Airports.find(l.from); to = Airports.find(l.to); leg = l
        if l.timed { leaves = Double(l.departs); lands = Double(l.arrives) }
    }
    private func routeAnswers(_ q: SmartFlightInput.Query) -> [Answer] {
        let when = q.day.map { $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        let title = q.origin.map { o in q.destination.map { "\(o.city) to \($0.city)" } ?? "From \(o.city)" } ?? "To \(q.destination?.city ?? "")"
        var out = [Answer(id: "route", title: title, note: [q.airline?.name, when, "see every flight"].compactMap { $0 }.joined(separator: " • "), icon: AnyView(Glyph.Route())) { move { started = true; route = true; airline = q.airline; from = q.origin; to = q.destination; day = q.day } }]
        if !lookup, let o = q.origin, let d = q.destination {
            let legs = plans.table.legs(from: o.code, to: d.code, airline: q.airline?.code), near = q.minutes.map { m in legs.sorted { abs($0.departs - m) < abs($1.departs - m) } } ?? legs
            out += near.prefix(4).map { l in Answer(id: "r" + l.id, title: "\(l.airline) \(l.number ?? "")", note: "\(clockText(l.departs)) – \(clockText(l.arrives)) • \(Airlines.find(l.airline)?.name ?? l.airline)", icon: AnyView(AirlineMark(code: l.airline, size: 18, column: 26))) { move { started = true; route = false; take(l); if let x = q.day { day = x } } } }
        }
        return out
    }
    private func found(_ line: (Airline) -> Answer, _ place: (Airport) -> Answer) -> [Answer] {
        let code = Airports.find(text).map { [$0] } ?? [], a = Airlines.suggestions(for: text, limit: 3).map(line), p = (code + Airports.suggestions(for: text, limit: 5).filter { !code.contains($0) }).map(place)
        return text.trimmingCharacters(in: .whitespaces).count == 3 && !code.isEmpty ? p + a : a + p
    }
    private func startAirline(_ a: Airline) -> Answer { airlineAnswer(a) { route = false; started = true; airline = a } }
    private func startAirport(_ a: Airport) -> Answer { airportAnswer(a) { route = true; started = true; from = a } }
    private func flightAnswer(_ a: Airline, _ n: String, _ q: SmartFlightInput.Query = .init()) -> Answer { Answer(id: "f\(a.code)\(n)", title: "\(a.code) \(n)", note: a.name, icon: AnyView(AirlineMark(code: a.code, size: 18, column: 26))) { move { route = false; started = true; airline = a; number = n; from = q.origin ?? from; to = q.destination ?? to; day = q.day ?? day; if let m = q.minutes { leaves = Double(m); lands = nil } } } }
    private func airlineAnswer(_ a: Airline, _ go: @escaping () -> Void) -> Answer { Answer(id: "l" + a.code, title: a.name, note: [a.code, a.icao].filter { !$0.isEmpty }.joined(separator: " • "), icon: AnyView(AirlineMark(code: a.code, size: 18, column: 26))) { move(go) } }
    private func airportAnswer(_ a: Airport, _ go: @escaping () -> Void) -> Answer {
        Answer(id: "p" + a.code, title: a.name, note: "\(a.code) • \(a.city), \(a.country)", icon: AnyView(RoundFlag(country: a.country, size: 19)),
               trailingButton: step == .start ? ("Airport", { model.stopAdding(); model.show(a) }) : nil) { move(go) }
    }
    private var typedCode: [Answer] {
        let t = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard t.count == 2, Airlines.find(t) == nil, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return [] }
        return [Answer(id: "new", title: "Use \(t)", note: "Airline not in the list", icon: icon("plus.circle"), pick: { move { airline = Airline(code: t, icao: "", name: t) } })]
    }
    private var numberAnswers: [Answer] {
        let t = text.filter(\.isNumber)
        if !t.isEmpty, !lookup, let a = airline, t.count < 5 { return flightAnswers(a, String(t.drop { $0 == "0" })) }
        if t.isEmpty, !text.isEmpty, !lookup { return airports(6, not: nil).map { a in airportAnswer(a) { route = true; from = a } } }
        if !t.isEmpty { return t.count > 4 ? [] : [Answer(id: "n", title: "\(airline?.code ?? "") \(t)", note: airline?.name ?? "", icon: AnyView(AirlineMark(code: airline?.code ?? "", size: 18, column: 26)), pick: { move { number = t } })] }
        var seen = Set<String>()
        return model.flights.filter { $0.airlineCode == airline?.code && (from == nil || from == $0.origin) && (to == nil || to == $0.destination) && seen.insert($0.number).inserted }.prefix(5).map { f in
            Answer(id: "n" + f.number, title: f.designator, note: "\(f.origin.city) to \(f.destination.city)", icon: icon("clock.arrow.circlepath")) { move { number = f.number; from = from ?? f.origin; to = to ?? f.destination } }
        }
    }
    private var dayAnswers: [Answer] {
        let c = Calendar.current, today = c.startOfDay(for: now)
        func one(_ d: Date, _ title: String, _ i: String) -> Answer { Answer(id: "d\(d.timeIntervalSince1970)", title: title, note: d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()), icon: icon(i)) { move { day = d } } }
        if let d = DayText.parse(text, now: now) { return [one(d, d.formatted(.dateTime.weekday(.wide)), "calendar")] }
        guard text.isEmpty else { return [] }
        return [one(today, "Today", "checkmark.circle"), one(c.date(byAdding: .day, value: 1, to: today)!, "Tomorrow", "1.circle"), one(c.date(byAdding: .day, value: -1, to: today)!, "Yesterday", "arrow.uturn.backward.circle")]
    }
    private func icon(_ n: String) -> AnyView { AnyView(Image(systemName: n).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Ink.text)) }

    private func airports(_ n: Int, not other: Airport?) -> [Airport] {
        guard text.isEmpty else { let c = Airports.find(text).map { [$0] } ?? []; return Array((c + Airports.suggestions(for: text, limit: n).filter { !c.contains($0) }).filter { $0 != other }.prefix(n)) }
        return usualAirports(n + 1).filter { $0 != other }
    }
    /// What you fly most, topped up with common choices.
    private func usualAirports(_ n: Int) -> [Airport] { rank(model.flights.flatMap { [$0.origin, $0.destination] }, then: ["YYZ", "YVR", "YUL", "JFK", "LAX", "SFO", "LHR", "ORD", "CDG"].compactMap(Airports.find), n) }
    private func usualAirlines(_ n: Int) -> [Airline] { rank(model.flights.compactMap { Airlines.find($0.airlineCode) }, then: Array(Airlines.all.prefix(n)), n) }
    private func rank<T: Hashable>(_ used: [T], then more: [T], _ n: Int) -> [T] {
        let count = Dictionary(used.map { ($0, 1) }, uniquingKeysWith: +); var seen = Set<T>()
        let mine = used.filter { seen.insert($0).inserted }.enumerated().sorted { (count[$1.element]!, $0.offset) < (count[$0.element]!, $1.offset) }.map(\.element)
        return Array((mine + more.filter { seen.insert($0).inserted }).prefix(n))
    }
    private func submit() {
        if step == .start, !text.isEmpty, text.contains("\n") || !SmartFlightInput.extractFlights(from: text, now: now).flights.isEmpty {
            let content = text
            model.stopAdding()
            model.importText(content)
            return
        }
        if step == .number, let n = numberAnswers.first, !text.isEmpty { n.pick() }
        else if !text.isEmpty || step == .day { answers.first?.pick() }
    }

    // MARK: Pages

    @ViewBuilder private var results: some View {
        switch step {
        case .start where text.isEmpty:
            HStack(spacing: 8) {
                importTile("doc.on.clipboard", "Paste") {
                    if !Here.handheld, let clip = Clip.read(), !SmartFlightInput.extractFlights(from: clip, now: now).flights.isEmpty {
                        model.stopAdding(); model.importText(clip)
                    } else {
                        model.stopAdding(); model.openPasteImport()
                    }
                }
                importTile("doc.badge.plus", "File") { importingFile = true }
                importTile("calendar", "Calendar") { model.stopAdding(); model.reading = true }
            }.padding(.top, 4).padding(.bottom, 6)
            if let f = model.upcoming(now).last ?? model.past(now).first {
                row(Answer(id: "back", title: "Return Flight", note: "\(f.destination.code) → \(f.origin.code)", icon: AnyView(Glyph.Return()), pick: { move { route = true; started = true; from = f.destination; to = f.origin } }), false)
            }
            heading(model.flights.isEmpty ? "Suggested" : "Frequently Used")
            ForEach(usualAirlines(2).map(startAirline)) { row($0, false) }
            ForEach(usualAirports(3).map(startAirport)) { row($0, false) }
            heading("More")
            plainRow(AnyView(Glyph.Route()), "Find by Route") { route = true; started = true }
            plainRow(AnyView(Glyph.Number()), "Find by Flight Number") { route = false; started = true }
            if model.flights.isEmpty { row(Answer(id: "ex", title: "Example Flights", note: "Try the app with sample data", icon: icon("sparkles"), pick: { model.loadSamples(); model.stopAdding() }), false) }
        case .day:
            if !calendarOpen || !text.isEmpty { ForEach(answers) { row($0, $0.id == answers.first?.id) } }
            if text.isEmpty {
                Button { withAnimation(.swap) { calendarOpen.toggle() } } label: { line(icon("calendar"), "Pick from Calendar", nil, false) }.buttonStyle(Press())
                if calendarOpen { MonthPicker(day: day ?? now) { d in move { day = Calendar.current.startOfDay(for: d) } } }
            } else if answers.isEmpty { none("Try a date like 10/5, Dec 3 or Friday.") }
        case .pick: if lookup { picks } else { usual }
        case .times: times
        default:
            if text.isEmpty, !answers.isEmpty { heading("Suggestions") }
            ForEach(answers) { row($0, $0.id == answers.first?.id) }
            if answers.isEmpty { none(step == .number ? "Type the digits after \(airline?.code ?? "the airline code")." : "Nothing matches “\(text)”.") }
        }
    }
    private func none(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Ink.soft).padding(.vertical, 12) }
    private func heading(_ s: String) -> some View { Text(s.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft).padding(.top, 14).padding(.bottom, 3).accessibilityAddTraits(.isHeader) }
    private func plainRow(_ i: AnyView, _ t: String, _ go: @escaping () -> Void) -> some View { Button { move(go) } label: { line(i, t, nil, false) }.buttonStyle(Press()) }
    private func importTile(_ iconName: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: iconName).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Ink.accent)
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.text)
            }
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(Ink.raised, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Ink.line) }
            .contentShape(.rect)
        }.buttonStyle(Press())
    }
    private func row(_ a: Answer, _ first: Bool) -> some View {
        HStack(spacing: 8) {
            Button { a.pick() } label: { line(a.icon, a.title, a.note, first && a.trailingButton == nil) }.buttonStyle(Press())
            if let btn = a.trailingButton {
                Button(action: btn.action) {
                    Text(btn.label).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.accent)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(Ink.accent.opacity(0.14), in: .capsule)
                        .contentShape(.capsule)
                }.buttonStyle(Press()).accessibilityLabel("View \(a.title) airport map")
            }
        }
    }
    private func line(_ i: AnyView, _ t: String, _ n: String?, _ first: Bool) -> some View {
        HStack(spacing: 11) {
            i.frame(width: 26)
            VStack(alignment: .leading, spacing: 1.5) { Text(lit(t)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text); if let n { Text(lit(n)).font(.system(size: 11)).foregroundStyle(Ink.soft) } }.lineLimit(1)
            Spacer(minLength: 4)
            if first { Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft).frame(width: 24, height: 18).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.line)).accessibilityHidden(true) }
        }.frame(minHeight: 49).contentShape(.rect)
    }
    /// Colors the letters that match what's been typed.
    private func lit(_ t: String) -> AttributedString {
        var a = AttributedString(t); let q = text.trimmingCharacters(in: .whitespaces)
        if step != .day, !q.isEmpty, let r = a.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) { a[r].foregroundColor = Ink.accent }
        return a
    }

    // MARK: Real flights

    private func search() async {
        found = nil; trouble = nil
        guard let day else { return }
        do {
            let f = if route, let a = from, let b = to { try await model.live.find(from: a, to: b, day: day) } else if let a = airline, let n = number { try await model.live.find(airline: a, number: n, day: day) } else { [Flight]() }
            guard !Task.isCancelled else { return }
            withAnimation(still ? nil : .swap) { found = f }
        } catch is CancellationError {} catch { withAnimation(still ? nil : .swap) { trouble = error as? AeroAPI.Failure == .notFound ? nil : error.localizedDescription; found = [] } }
    }
    @ViewBuilder private var picks: some View {
        if let found {
            if found.isEmpty { none(trouble ?? "No flights found for that day.") }
            ForEach(found) { f in
                Button { add(f) } label: {
                    HStack(spacing: 11) {
                        AirlineMark(code: f.airlineCode, size: 18, column: 26)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text(f.designator).font(.system(size: 13, weight: .semibold)); Text(route ? f.aircraft : "\(f.origin.city) to \(f.destination.city)").font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1) }
                            RouteTimes(flight: f, live: f.live != nil && f.statusIsLive(now))
                        }
                    }.padding(.vertical, 10).contentShape(.rect)
                }.buttonStyle(Press()).accessibilityHint("Adds this flight")
            }
            Button { move { manual = true } } label: { line(icon("pencil"), "Enter It Yourself", nil, false) }.buttonStyle(Press())
            if !found.isEmpty { Text("Flight data © FlightAware").font(.system(size: 10.5)).foregroundStyle(Ink.soft).padding(.top, 8) }
        } else { HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Looking it up").font(.system(size: 12)).foregroundStyle(Ink.soft) }.padding(.vertical, 16) }
    }
    /// Every flight that usually makes the trip, over the day.
    @ViewBuilder private var usual: some View {
        if let o = from, let d = to, let day {
            let all = plans.table.legs(from: o.code, to: d.code), mine = airline.map { a in all.filter { $0.airline == a.code } } ?? all, legs = everyone || mine.isEmpty ? all : mine
            if all.isEmpty { none("No recent flights from \(o.city) to \(d.city).") }
            else if mine.isEmpty, let a = airline { none("No recent \(a.name) flights. Other airlines:") }
            ForEach(legs) { l in
                Button { move { let on = day; take(l); self.day = on } } label: {
                    HStack(spacing: 11) {
                        AirlineMark(code: l.airline, size: 18, column: 26)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text("\(l.airline) \(l.number ?? "")").font(.system(size: 13, weight: .semibold)); Text(l.aircraft).font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1) }
                            if let f = flight(l, day) { RouteTimes(flight: f, live: false) }
                        }
                    }.padding(.vertical, 10).contentShape(.rect)
                }.buttonStyle(Press()).accessibilityHint("Chooses this flight")
            }
            if !everyone, !mine.isEmpty, mine.count < all.count { Button { withAnimation(still ? nil : .swap) { everyone = true } } label: { line(icon("ellipsis.circle"), "Show Every Airline", "\(all.count - mine.count) more", false) }.buttonStyle(Press()) }
            Button { move { manual = true } } label: { line(icon("pencil"), "Enter It Yourself", nil, false) }.buttonStyle(Press())
            if !legs.isEmpty { Text("Times from recent flights").font(.system(size: 10.5)).foregroundStyle(Ink.soft).padding(.top, 8) }
        }
    }
    private func flight(_ l: Timetable.Leg, _ day: Date) -> Flight? {
        guard let o = Airports.find(l.from), let t = Airports.find(l.to), let dep = moment(Double(l.departs), o.timeZone), let arr = moment(Double(l.arrives), t.timeZone, after: dep) else { return nil }
        return Flight(airline: Airlines.find(l.airline)?.name ?? l.airline, airlineCode: l.airline, number: l.number ?? "", origin: o, destination: t, scheduledDeparture: dep, scheduledArrival: arr, aircraft: l.aircraft)
    }
    private func add(_ f: Flight) {
        if let have = model.joining.first(where: { $0.designator == f.designator && $0.origin == f.origin && abs($0.scheduledDeparture.timeIntervalSince(f.scheduledDeparture)) < 12 * 3600 }) { model.stopAdding(); model.open(have); return }
        model.finishAdding(f); Task { await model.refresh() }
    }

    // MARK: Times

    private var previous: Flight? { model.flights.filter { $0.airlineCode == airline?.code && $0.number == number && $0.origin == from && $0.destination == to }.max { $0.scheduledDeparture < $1.scheduledDeparture } }
    private func moment(_ minutes: Double, _ z: TimeZone, after: Date? = nil) -> Date? {
        guard let day else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = z
        let p = Calendar.current.dateComponents([.year, .month, .day], from: day)
        guard let d = c.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: Int(minutes) / 60, minute: Int(minutes) % 60)) else { return nil }
        guard let after else { return d }
        // The first time that clock reading comes around after departure.
        return (-1...2).compactMap { c.date(byAdding: .day, value: $0, to: d) }.first { $0 > after.addingTimeInterval(600) }
    }
    private func minutes(_ d: Date, _ z: TimeZone) -> Double { var c = Calendar(identifier: .gregorian); c.timeZone = z; return Double(c.component(.hour, from: d) * 60 + c.component(.minute, from: d)) }
    private var draft: Flight? {
        guard let a = airline, let n = number, let o = from, let t = to, let dep = moment(leaves, o.timeZone) else { return nil }
        let arr = lands.flatMap { moment($0, t.timeZone, after: dep) } ?? dep.addingTimeInterval(FlightTimes.typicalBlockMinutes(o, t) * 60)
        return Flight(airline: a.name, airlineCode: a.code, number: n, origin: o, destination: t, scheduledDeparture: dep, scheduledArrival: arr, aircraft: leg.map(\.aircraft).flatMap { $0.isEmpty ? nil : $0 } ?? previous?.aircraft ?? "", terminal: previous?.terminal, arrivalTerminal: previous?.arrivalTerminal)
    }
    @ViewBuilder private var times: some View {
        if let f = draft {
            FlightRow(flight: f, now: now).padding(.horizontal, -15)
            VStack(spacing: 0) {
                clock("Departs", f.origin, leaves) { leaves = $0 }
                Hairline()
                clock("Arrives", f.destination, minutes(f.scheduledArrival, f.destination.timeZone)) { lands = $0 }
            }.padding(.horizontal, 12).card().padding(.top, 8)
            Text(leg?.timed == true ? "Usual times. Check them against your ticket." : previous != nil ? "From your last \(f.designator) flight." : lands == nil && leaves == 540 ? "Set the departure time. The arrival is estimated." : lands == nil ? "Arrival is estimated. Check it against your ticket." : "Times are local to each airport.").font(.system(size: 11)).foregroundStyle(Ink.soft).padding(.vertical, 10)
            Button { model.finishAdding(f) } label: { Text("Add Flight").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 38).background(Color(hex: 0x0A74E6), in: .capsule) }
                .buttonStyle(Press()).keyboardShortcut(.defaultAction)
                .onAppear { if leg?.timed != true, let p = previous { leaves = minutes(p.scheduledDeparture, p.origin.timeZone); lands = minutes(p.scheduledArrival, p.destination.timeZone) } }
        }
    }
    private func clock(_ label: String, _ a: Airport, _ value: Double, _ set: @escaping (Double) -> Void) -> some View {
        HStack {
            ArrowDot(departure: label == "Departs", color: Ink.text, size: 12); Text(label).font(.system(size: 12.5, weight: .semibold)); Text(a.code).font(.system(size: 12.5)).foregroundStyle(Ink.soft); Spacer()
            DatePicker(label, selection: Binding(get: { Date(timeIntervalSinceReferenceDate: value * 60) }, set: { set(($0.timeIntervalSinceReferenceDate / 60).truncatingRemainder(dividingBy: 1440)) }), displayedComponents: .hourAndMinute)
                .labelsHidden().environment(\.timeZone, .gmt)
        }.frame(height: 42)
    }
}

/// Flag emoji from a country's English name.
enum Flag {
    private static let codes: [String: String] = {
        let en = Locale(identifier: "en_US")
        var d = Dictionary(Locale.Region.isoRegions.filter { $0.identifier.count == 2 }.compactMap { r in en.localizedString(forRegionCode: r.identifier).map { ($0, r.identifier) } }, uniquingKeysWith: { a, _ in a })
        d["Hong Kong"] = "HK"; d["Türkiye"] = "TR"; d["Macau"] = "MO"; return d
    }()
    static func code(_ country: String) -> String? { codes[country] }
    static func of(_ country: String) -> String {
        guard let c = codes[country] else { return "🌐" }
        return String(String.UnicodeScalarView(c.unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }))
    }
}

/// One month across the full width of the page.
struct MonthPicker: View {
    let pick: (Date) -> Void
    private let chosen: Date
    @State private var month: Date
    init(day: Date, pick: @escaping (Date) -> Void) { chosen = day; self.pick = pick; _month = State(initialValue: Calendar.current.dateInterval(of: .month, for: day)!.start) }
    var body: some View {
        let c = Calendar.current, count = c.range(of: .day, in: .month, for: month)!.count, lead = (c.component(.weekday, from: month) - c.firstWeekday + 7) % 7
        let names = (0..<7).map { c.veryShortWeekdaySymbols[($0 + c.firstWeekday - 1) % 7] }
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 13.5, weight: .bold)).contentTransition(.opacity); Spacer()
                turn("chevron.left", -1, "Previous month"); turn("chevron.right", 1, "Next month")
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { Text(names[$0]).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity).frame(height: 20).accessibilityHidden(true) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead { Color.clear.frame(height: 34) } else {
                        let d = c.date(byAdding: .day, value: i - lead, to: month)!, on = c.isDate(d, inSameDayAs: chosen), today = c.isDateInToday(d)
                        Button { pick(d) } label: {
                            Text("\(i - lead + 1)").font(.system(size: 13, weight: on || today ? .semibold : .regular)).monospacedDigit().foregroundStyle(on ? .white : today ? Ink.accent : Ink.text)
                                .frame(width: 31, height: 31).background(on ? Color(hex: 0x0A74E6) : .clear, in: .circle).frame(maxWidth: .infinity).frame(height: 34).contentShape(.rect)
                        }.buttonStyle(Press()).accessibilityLabel(d.formatted(date: .complete, time: .omitted)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }.id(month).transition(.opacity)
        }.padding(.vertical, 8)
    }
    private func turn(_ icon: String, _ by: Int, _ label: String) -> some View {
        Button { withAnimation(.swap) { month = Calendar.current.date(byAdding: .month, value: by, to: month)! } } label: { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.accent).frame(width: 32, height: 32).contentShape(.rect) }.buttonStyle(Press()).accessibilityLabel(label)
    }
}
