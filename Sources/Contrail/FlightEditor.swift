import FlightCore
import SwiftUI

struct FlightEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let original: Flight?
    @State private var airline: String
    @State private var code: String
    @State private var number: String
    @State private var from: String
    @State private var to: String
    @State private var seat: String
    @State private var aircraft: String
    @State private var tail: String
    @State private var terminal: String
    @State private var arrivalGate: String
    @State private var arrivalTerminal: String
    @State private var baggage: String
    @State private var gate: String
    @State private var notes: String
    // Wall-clock times, shown in GMT and converted on save.
    @State private var dep: Date
    @State private var arr: Date
    @State private var arrTouched: Bool
    @State private var depDelay: Int
    @State private var arrDelay: Int
    @State private var cabin: SeatCabin?
    @State private var cancelled: Bool
    @State private var reason: TripReason?

    init(flight f: Flight?) {
        original = f
        func wall(_ d: Date, _ z: TimeZone) -> Date { d.addingTimeInterval(Double(z.secondsFromGMT(for: d))) }
        _airline = State(initialValue: f?.airline ?? ""); _code = State(initialValue: f?.airlineCode ?? ""); _number = State(initialValue: f?.number ?? "")
        _from = State(initialValue: f?.origin.code ?? ""); _to = State(initialValue: f?.destination.code ?? "")
        _seat = State(initialValue: f?.seat ?? ""); _aircraft = State(initialValue: f?.aircraft ?? ""); _tail = State(initialValue: f?.tail ?? "")
        _terminal = State(initialValue: f?.terminal ?? ""); _arrivalGate = State(initialValue: f?.arrivalGate ?? ""); _arrivalTerminal = State(initialValue: f?.arrivalTerminal ?? ""); _baggage = State(initialValue: f?.baggage ?? "")
        _gate = State(initialValue: f?.gate ?? ""); _notes = State(initialValue: f?.notes ?? "")
        let today = Date(timeIntervalSince1970: (wall(.now, .current).timeIntervalSince1970 / 3600).rounded(.up) * 3600)
        _dep = State(initialValue: f.map { wall($0.scheduledDeparture, $0.origin.timeZone) } ?? today)
        _arr = State(initialValue: f.map { wall($0.scheduledArrival, $0.destination.timeZone) } ?? today.addingTimeInterval(7200))
        _arrTouched = State(initialValue: f != nil)
        _depDelay = State(initialValue: Int(f?.departureDelayMinutes ?? 0)); _arrDelay = State(initialValue: Int(f?.arrivalDelayMinutes ?? 0))
        _cabin = State(initialValue: f?.knownCabin); _cancelled = State(initialValue: f?.cancelled ?? false); _reason = State(initialValue: f?.reason)
    }

    private func absolute(_ wall: Date, _ z: TimeZone) -> Date {
        let guess = wall.addingTimeInterval(-Double(z.secondsFromGMT(for: wall)))
        return wall.addingTimeInterval(-Double(z.secondsFromGMT(for: guess)))
    }
    private var origin: Airport? { Airports.find(from) }
    private var destination: Airport? { Airports.find(to) }
    private var problem: String? {
        if number.isEmpty || code.isEmpty { return "Add the airline code and flight number." }
        if from.count >= 3, origin == nil { return "Choose the departure airport from the list, or use its 3-letter code." }
        if to.count >= 3, destination == nil { return "Choose the arrival airport from the list, or use its 3-letter code." }
        guard let o = origin, let d = destination else { return "Add both airports. You can type a city or a code." }
        if o == d { return "The two airports need to be different." }
        if absolute(arr, d.timeZone) <= absolute(dep, o.timeZone) { return "Arrival has to be after departure. Both use local time." }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Spacer(); Text(original == nil ? "Add a flight" : "Edit flight").font(.headline); Spacer()
                Button("Save") { save() }.fontWeight(.semibold).disabled(problem != nil).keyboardShortcut(.defaultAction) }.buttonStyle(.borderless).padding(18)
            Form {
                Section { field("Airline", $airline, "Air Canada"); field("Airline code", $code, "AC"); field("Flight number", $number, "758") }
                Section("Route") {
                    airportField("From", $from, origin); airportField("To", $to, destination)
                    DatePicker("Departs (local time)", selection: $dep); DatePicker("Arrives (local time)", selection: Binding(get: { arr }, set: { arr = $0; arrTouched = true }))
                }
                Section("How it went") {
                    Stepper("Left \(depDelay) min late", value: $depDelay, in: -60...1440, step: 5); Stepper("Arrived \(arrDelay) min late", value: $arrDelay, in: -120...1440, step: 5); Toggle("Canceled", isOn: $cancelled)
                }
                Section("Details") {
                    field("Seat", $seat); Picker("Cabin", selection: $cabin) { Text("Not Set").tag(SeatCabin?.none); ForEach(SeatCabin.allCases, id: \.self) { Text($0.label).tag(Optional($0)) } }
                    Picker("Reason", selection: $reason) { Text("Not set").tag(TripReason?.none); ForEach(TripReason.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) } }
                    field("Departure gate", $gate); field("Departure terminal", $terminal); field("Arrival gate", $arrivalGate); field("Arrival terminal", $arrivalTerminal); field("Baggage belt", $baggage); field("Aircraft", $aircraft); field("Tail number", $tail); TextField("Notes", text: $notes, axis: .vertical)
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(Ink.soft) }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).environment(\.timeZone, .gmt)
        }
        .background(Ink.panel)
        .onChange(of: [from, to, "\(dep)"]) { fillArrival() }
        #if os(macOS)
        .frame(width: 410, height: 680)
        #endif
    }
    /// iOS hides a field's name once it has something in it, so the name goes beside it there.
    @ViewBuilder private func field(_ n: String, _ t: Binding<String>, _ hint: String = "") -> some View {
        #if os(macOS)
        TextField(n, text: t, prompt: hint.isEmpty ? nil : Text(hint))
        #else
        LabeledContent(n) { TextField(hint, text: t).multilineTextAlignment(.trailing).foregroundStyle(Ink.text) }
        #endif
    }
    private func airportField(_ n: String, _ t: Binding<String>, _ a: Airport?) -> some View {
        VStack(alignment: .leading, spacing: 3) { field(n, t, "City or code"); if let a { Text("\(a.name), \(a.city)").font(.footnote).foregroundStyle(Ink.soft) }
            else { ForEach(Airports.suggestions(for: t.wrappedValue)) { s in
                Button { t.wrappedValue = s.code } label: {
                    HStack { Text(s.code).font(.code(13)).frame(width: 46, alignment: .leading); VStack(alignment: .leading, spacing: 0) { Text("\(s.city), \(s.country)"); Text(s.name).font(.caption).foregroundStyle(Ink.soft) }; Spacer() }
                        .lineLimit(1).padding(.vertical, 5).contentShape(.rect)
                }.buttonStyle(Press())
            } }
        }
    }
    /// Suggests an arrival time until you set one yourself.
    private func fillArrival() {
        guard !arrTouched, let o = origin, let d = destination, o != d else { return }
        let t = absolute(dep, o.timeZone).addingTimeInterval(FlightTimes.typicalBlockMinutes(o, d) * 60)
        arr = t.addingTimeInterval(Double(d.timeZone.secondsFromGMT(for: t)))
    }
    private func save() {
        guard problem == nil, let o = origin, let d = destination else { return }
        func opt(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        let c = code.trimmingCharacters(in: .whitespaces).uppercased()
        var f = Flight(id: original?.id ?? UUID(), airline: opt(airline) ?? c, airlineCode: c, number: number.trimmingCharacters(in: .whitespaces), origin: o, destination: d,
                       scheduledDeparture: absolute(dep, o.timeZone), scheduledArrival: absolute(arr, d.timeZone), departureDelay: Double(depDelay), arrivalDelay: Double(arrDelay),
                       aircraft: opt(aircraft) ?? "", tail: opt(tail) ?? "", gate: opt(gate), terminal: opt(terminal), arrivalTerminal: opt(arrivalTerminal), baggage: opt(baggage),
                       seat: opt(seat), cabin: cabin, cancelled: cancelled, inbound: original?.inbound ?? [], airTrafficDelay: original?.airTrafficDelay ?? 0)
        f.notes = opt(notes); f.arrivalGate = opt(arrivalGate); f.isSample = original?.isSample; f.bookingCode = original?.bookingCode; f.reason = reason
        // Keep the live connection when it's still the same flight.
        if let o = original, o.sameness == f.sameness, o.destination == f.destination {
            f.live = o.live; f.track = o.track; f.outlook = o.outlook
            f.originalDestination = o.originalDestination
        }
        model.save(f); dismiss()
    }
}
