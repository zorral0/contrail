import Foundation

/// Which country's passenger rules cover a flight that was canceled or got in very late, and where the official page is.
/// Whether money is owed turns on the cause, which only the airline knows, so nothing here says or hints that it is.
public enum PassengerRights: String, Sendable {
    case canada, europe, britain
    /// Who publishes the page the link opens.
    public var source: String { switch self { case .canada: "Canadian Transportation Agency"; case .europe: "European Union"; case .britain: "UK Civil Aviation Authority" } }
    public var link: URL { switch self {
        case .canada: URL(string: "https://otc-cta.gc.ca/eng/air-passenger-protection-regulations-highlights")!
        case .europe: URL(string: "https://europa.eu/youreurope/citizens/travel/passenger-rights/air/index_en.htm")!
        case .britain: URL(string: "https://www.caa.co.uk/passengers-and-public/resolving-travel-problems/delays-and-cancellations/delays/")! } }

    static let eu: Set<String> = ["Austria", "Belgium", "Bulgaria", "Croatia", "Cyprus", "Czech Republic", "Czechia", "Denmark", "Estonia", "Finland", "France", "Germany", "Greece", "Hungary", "Ireland", "Italy", "Latvia", "Lithuania", "Luxembourg", "Malta", "Netherlands",
        "Poland", "Portugal", "Romania", "Slovakia", "Slovenia", "Spain", "Sweden", "Iceland", "Norway", "Switzerland"]
    static let uk: Set<String> = ["United Kingdom"]
    static let euAirlines = Set("A3 AF AY AZ BT DE DY D8 EI EN EW FB FI FR HV IB I2 KL KM LG LH LO LX NO OA OB OS OU PC_ QS RO SK SN TO TP TB UX VY V7 W4 W6 WK WF X3 XR XQ_ 4Y EC".split(separator: " ").map(String.init))
    static let ukAirlines = Set("BA VS U2 LS BY LM T3 W9 QS_".split(separator: " ").map(String.init))

    public init?(_ f: Flight) {
        guard f.cancelled || f.arrivalDelayMinutes >= 180 else { return nil }
        let from = f.origin.country, to = f.destination.country, line = f.airlineCode
        if Self.uk.contains(from) || Self.uk.contains(to) && (Self.ukAirlines.contains(line) || Self.euAirlines.contains(line)) || Self.eu.contains(to) && Self.ukAirlines.contains(line) && !Self.eu.contains(from) { self = .britain }
        else if Self.eu.contains(from) || Self.eu.contains(to) && Self.euAirlines.contains(line) { self = .europe }
        else if from == "Canada" || to == "Canada" { self = .canada }
        else { return nil }
    }
}
