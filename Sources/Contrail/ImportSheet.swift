import FlightCore
import SwiftUI

/// Preview & paste session for importing flights from files, drag-and-drop, or clipboard text.
@MainActor @Observable final class ImportSession: Identifiable {
    let id = UUID()
    var source: String
    var flights: [Flight]
    var duplicates: Int
    var problems: [String]
    var pasteMode: Bool
    var draftText = ""
    /// Set when these are a friend's flights.
    var friend: UUID?

    init(source: String, flights: [Flight] = [], duplicates: Int = 0, problems: [String] = [], pasteMode: Bool = false) {
        self.source = source
        self.flights = flights
        self.duplicates = duplicates
        self.problems = problems
        self.pasteMode = pasteMode
    }

    static func from(text: String, existing: [Flight]) -> ImportSession {
        let preview = SmartFlightInput.extractFlights(from: text)
        var seen = Set(existing.map(\.sameness))
        var fresh: [Flight] = []
        var dupes = 0
        for f in preview.flights {
            if seen.insert(f.sameness).inserted { fresh.append(f) } else { dupes += 1 }
        }
        return ImportSession(source: preview.source, flights: fresh, duplicates: dupes, problems: preview.problems, pasteMode: false)
    }
}

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: ImportSession
    @State private var skip = Set<UUID>()
    @State private var showProblems = false

    var body: some View {
        let picked = session.flights.filter { !skip.contains($0.id) }
        VStack(alignment: .leading, spacing: 14) {
            SheetHead(title: session.pasteMode ? "Paste Flight Details" : "Import Flights")
            if session.pasteMode {
                Text("Paste a confirmation email, itinerary, CSV or calendar invite.")
                    .font(.system(size: 12.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $session.draftText)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 110)
                    .background(Ink.raised, in: .rect(cornerRadius: 10, style: .continuous))
                    .onChange(of: session.draftText) { _, newValue in
                        let parsed = ImportSession.from(text: newValue, existing: model.joining)
                        session.source = parsed.source
                        session.flights = parsed.flights
                        session.duplicates = parsed.duplicates
                        session.problems = parsed.problems
                        skip = []
                    }
                HStack {
                    #if os(macOS)
                    Button {
                        if let t = Clip.read(), !t.isEmpty { session.draftText = t }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.clipboard")
                            Text("Paste from Clipboard")
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.accent)
                        .padding(.horizontal, 10).frame(height: 28).background(Ink.accent.opacity(0.14), in: .capsule)
                    }.buttonStyle(Press())
                    #else
                    // Apple's own button, so iOS doesn't stop to ask whether pasting is all right.
                    PasteButton(payloadType: String.self) { t in Task { @MainActor in if let t = t.first, !t.isEmpty { session.draftText = t } } }.buttonBorderShape(.capsule).tint(Ink.accent)
                    #endif
                    Spacer()
                }
            } else {
                HStack(spacing: 8) {
                    Text(session.source.uppercased())
                        .font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.accent)
                        .padding(.horizontal, 7).frame(height: 20).background(Ink.accent.opacity(0.14), in: .capsule)
                    Text("\(session.flights.count) new" + (session.duplicates > 0 ? " • \(session.duplicates) already saved" : ""))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.soft)
                    Spacer()
                }
            }

            if !session.flights.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(session.flights) { f in
                            Button {
                                if skip.remove(f.id) == nil { skip.insert(f.id) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: skip.contains(f.id) ? "circle" : "checkmark.circle.fill")
                                        .font(.system(size: 17)).foregroundStyle(skip.contains(f.id) ? Ink.idle : Ink.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(f.origin.city) to \(f.destination.city)").font(.system(size: 13, weight: .semibold))
                                        Text([f.designator, "\(Show.day(f.scheduledDeparture, f.origin.timeZone, year: true)), \(Show.time(f.scheduledDeparture, f.origin.timeZone))", f.bookingCode, f.seat.map { "Seat \($0)" }].compactMap { $0 }.joined(separator: " • "))
                                            .font(.system(size: 11)).foregroundStyle(Ink.soft).lineLimit(1)
                                    }
                                    Spacer()
                                    AirlineMark(code: f.airlineCode, size: 17)
                                }.padding(.horizontal, 12).frame(height: 50).contentShape(.rect)
                            }.buttonStyle(Press()).accessibilityAddTraits(skip.contains(f.id) ? [] : .isSelected)
                            if f.id != session.flights.last?.id { Hairline().padding(.leading, 40) }
                        }
                    }
                }.scrollIndicators(.hidden).frame(height: min(290, CGFloat(session.flights.count) * 51)).card()
            } else if !session.pasteMode {
                Text(session.duplicates > 0 ? "All \(session.duplicates) flights are already in your logbook." : "No flights found.")
                    .font(.system(size: 13)).foregroundStyle(Ink.soft)
            }

            if !session.problems.isEmpty && (!session.pasteMode || !session.draftText.isEmpty) {
                DisclosureGroup(isExpanded: $showProblems) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(session.problems.prefix(8), id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Ink.soft) }
                        if session.problems.count > 8 { Text("and \(session.problems.count - 8) more…").font(.system(size: 11)).foregroundStyle(Ink.soft) }
                    }.padding(.top, 4)
                } label: {
                    Text("\(session.problems.count) \(session.problems.count == 1 ? "note" : "notes")").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.warn)
                }
            }

            Button {
                if let w = session.friend { model.add(picked, to: w) } else { model.add(picked) }
                dismiss()
            } label: {
                Text(picked.isEmpty ? "Done" : "Import \(picked.count) \(picked.count == 1 ? "Flight" : "Flights")")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .background(Color(hex: 0x0A74E6), in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(Press())
            .disabled(picked.isEmpty && !session.pasteMode)
            .opacity(picked.isEmpty && !session.pasteMode ? 0.5 : 1)
            .keyboardShortcut(.defaultAction)
        }
        .padding(20).foregroundStyle(Ink.text).background(Ink.panel)
        #if os(macOS)
        .frame(width: 420)
        #endif
    }
}
