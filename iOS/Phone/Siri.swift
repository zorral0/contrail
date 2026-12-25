import AppIntents
import FlightCore

/// "When's my next flight in Contrail?"
struct NextFlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Flight"
    static let description = IntentDescription("Says when your next flight leaves, from which gate, and whether it’s on time.")
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let now = Date.now
        guard let f = Shelf.read().first(where: { $0.stage(now) != .arrived }) else { return .result(value: "No flights coming up", dialog: "You have no flights coming up.") }
        let line: String = switch f.stage(now) {
        case .cancelled: "\(f.designator) to \(f.toCity) was canceled."
        case .flying: "\(f.designator) lands in \(f.toCity) at \(f.toTime). It’s \(f.status(now).text.lowercased())."
        default: "\(f.designator) to \(f.toCity) leaves \(Calendar.current.isDateInToday(f.leaves) ? "today" : NextUp.day(f.leaves, f.fromZone)) at \(f.fromTime)" + (f.gate.map { " from gate \($0)" } ?? f.terminal.map { " from terminal \($0)" } ?? "") + (f.late(now) >= 5 ? ". It’s \(f.status(now).text.lowercased())." : ".")
        }
        return .result(value: line, dialog: "\(line)")
    }
}
struct ContrailShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextFlightIntent(), phrases: ["When’s my next flight in \(.applicationName)", "Next flight in \(.applicationName)", "Is my flight on time in \(.applicationName)"], shortTitle: "Next Flight", systemImageName: "airplane.departure")
    }
}
