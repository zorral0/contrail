import Foundation

/// Parses single-line flight shortcuts ("AC 758 tomorrow") and freeform confirmation/export text.
public enum SmartFlightInput {
    public struct ParsedShortcut: Sendable {
        public let airline: Airline
        public let number: String
        public let day: Date?
        public let origin: Airport?
        public let destination: Airport?
        public let departureMinutes: Double?

        public init(airline: Airline, number: String, day: Date? = nil, origin: Airport? = nil, destination: Airport? = nil, departureMinutes: Double? = nil) {
            self.airline = airline
            self.number = number
            self.day = day
            self.origin = origin
            self.destination = destination
            self.departureMinutes = departureMinutes
        }
    }

    public struct ImportPreview: Sendable {
        public let source: String
        public let flights: [Flight]
        public let problems: [String]
    }

    /// Reads one-line shorthand like "AC 758 tomorrow", "AC758 Dec 24", or "AC 758 YYZ-SFO Dec 24 14:30".
    public static func shortcut(_ text: String, now: Date, calendar: Calendar = .current) -> ParsedShortcut? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n") else { return nil }
        // Must contain a flight designator at or near the start.
        guard let fnMatch = CalendarEvent.all(#"(?i)\b([A-Z]{2,3}|[0-9][A-Z]|[A-Z][0-9])\s*([0-9]{1,4})\b"#, trimmed).first else {
            return nil
        }
        let codeToken = fnMatch[1].uppercased()
        let rawDigits = fnMatch[2]
        let digits = String(rawDigits.drop { $0 == "0" })
        guard !digits.isEmpty else { return nil }
        // Reject common time words like "PM 10" or airport-only inputs.
        if codeToken == "AM" || codeToken == "PM" { return nil }
        guard let airline = Airlines.find(codeToken) ?? Airlines.byICAO(codeToken) ?? (codeToken.count == 2 ? Airline(code: codeToken, icao: "", name: codeToken) : nil) else {
            return nil
        }
        // Remove the flight designator from the rest of the text.
        var rest = trimmed.replacingOccurrences(of: fnMatch[0], with: " ", options: [.caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }

        // Optional departure time ("14:30", "2:30pm", "9:15 AM").
        var depMinutes: Double?
        if let tm = CalendarEvent.all(#"(?i)\b([0-2]?[0-9]):([0-5][0-9])\s*(am|pm)?\b"#, rest).first,
           var hour = Int(tm[1]), let minute = Int(tm[2]) {
            let ampm = tm[3].lowercased()
            if ampm == "pm" && hour < 12 { hour += 12 }
            if ampm == "am" && hour == 12 { hour = 0 }
            if (0...23).contains(hour) {
                depMinutes = Double(hour * 60 + minute)
                rest = rest.replacingOccurrences(of: tm[0], with: " ")
            }
        }

        // Optional origin/destination pair ("YYZ-SFO", "YYZ to SFO", "YYZ → SFO", "YYZ SFO").
        var origin: Airport?
        var destination: Airport?
        if let rm = CalendarEvent.all(#"(?i)\b([A-Z]{3})\s*(?:[-–—→/>]|to)\s*([A-Z]{3})\b"#, rest).first,
           let o = Airports.find(rm[1]), let d = Airports.find(rm[2]), o != d {
            origin = o; destination = d
            rest = rest.replacingOccurrences(of: rm[0], with: " ")
        } else {
            let codes = CalendarEvent.all(#"(?i)\b([A-Z]{3})\b"#, rest)
                .compactMap { Airports.find($0[1]) }
            if codes.count >= 2 && codes[0] != codes[1] {
                origin = codes[0]; destination = codes[1]
                rest = rest.replacingOccurrences(of: codes[0].code, with: " ", options: [.caseInsensitive])
                rest = rest.replacingOccurrences(of: codes[1].code, with: " ", options: [.caseInsensitive])
            }
        }

        // Try parsing remaining tokens as a day via DayText (whole string, or trailing 1–3 words).
        let dayTokens = rest.split { $0.isWhitespace || $0 == "," }.map(String.init)
        var parsedDay: Date?
        outer: for len in stride(from: min(3, dayTokens.count), through: 1, by: -1) {
            for start in 0...(dayTokens.count - len) {
                let candidate = dayTokens[start..<(start + len)].joined(separator: " ")
                if let d = DayText.parse(candidate, now: now, calendar: calendar) {
                    parsedDay = d
                    break outer
                }
            }
        }

        guard parsedDay != nil || origin != nil || depMinutes != nil else { return nil }
        return ParsedShortcut(airline: airline, number: digits, day: parsedDay, origin: origin, destination: destination, departureMinutes: depMinutes)
    }

    /// What someone typed in one line, in any order: "AC 758", "Air Canada Toronto to San Francisco Friday 2pm", "YYZ SFO tomorrow".
    public struct Query: Sendable, Equatable {
        public var airline: Airline?, number: String?, origin: Airport?, destination: Airport?, day: Date?, minutes: Int?
        public init() {}
        public var isEmpty: Bool { airline == nil && origin == nil && destination == nil }
    }
    /// `busy` breaks ties between airports that share a city: the one with more flights wins.
    public static func query(_ text: String, now: Date, calendar: Calendar = .current, busy: (String) -> Int = { _ in 0 }) -> Query {
        var q = Query(), rest = " " + text.replacingOccurrences(of: #"[,()→>–—]"#, with: " ", options: .regularExpression).replacingOccurrences(of: #"(?<=\p{L})-(?=\p{L}{3}\b)"#, with: " to ", options: .regularExpression) + " "
        func take(_ m: String) { if let r = rest.range(of: m) { rest.replaceSubrange(r, with: " ") } }
        // The time first, so its digits aren't read as a flight number.
        for m in CalendarEvent.all(#"(?i)\b(?:at |around |about )?([0-2]?[0-9])(?::([0-5][0-9]))? ?(am|pm|a\.m\.|p\.m\.)(?=\W)|\b(?:at |around |about )?([0-2]?[0-9]):([0-5][0-9])\b"#, rest) {
            guard var h = Int(m[1].isEmpty ? m[4] : m[1]), h < 24 else { continue }
            let half = m[3].lowercased().prefix(1); if half == "p", h < 12 { h += 12 }; if half == "a", h == 12 { h = 0 }
            q.minutes = h * 60 + (Int(m[2].isEmpty ? m[5] : m[2]) ?? 0); take(m[0]); break
        }
        // Then the flight number, tried on one, two or three words with digits right after them.
        for m in CalendarEvent.all(#"(?i)(?<![\w])((?:[\p{L}']+ ){0,2}(?=[0-9]?\p{L})[\p{L}0-9]{2,}?) ?#?([0-9]{1,4})(?![\w/:.-]|th\b)"#, rest) {
            var words = m[1].split(separator: " ").map(String.init), hit: Airline?
            while hit == nil, !words.isEmpty { let name = words.joined(separator: " "), up = name.uppercased(); if up != "AM", up != "PM" || name.count > 2 { hit = Airlines.find(name) ?? Airlines.byICAO(up) ?? Airlines.named(name) }; if hit == nil { words.removeFirst() } }
            if let hit, let n = Int(m[2]), n > 0 { q.airline = hit; q.number = String(n); take(words.joined(separator: " ") + m[0].dropFirst(m[1].count)); break }
        }
        var words = rest.split(separator: " ").map(String.init)
        // Days run up to three words. The longest reading wins.
        days: for n in stride(from: min(3, words.count), through: 1, by: -1) { for i in 0...(words.count - n) {
            let w = words[i..<(i + n)].joined(separator: " "); if n == 1, Airports.find(w) != nil, !["sun", "sat"].contains(w.lowercased()) || w == w.uppercased() { continue }
            if let d = DayText.parse(w, now: now, calendar: calendar) { q.day = d; words.removeSubrange(i..<(i + n)); if i > 0, ["on", "this", "next"].contains(words[i - 1].lowercased()) { words.remove(at: i - 1) }; break days }
        } }
        var i = 0, toward = false
        while i < words.count {
            if ["to", "-", "from", "on", "and"].contains(words[i].lowercased()) { toward = toward || words[i].lowercased() == "to"; i += 1; continue }
            var used = 0
            for n in stride(from: min(3, words.count - i), through: 1, by: -1) {
                let w = words[i..<(i + n)].joined(separator: " ")
                if q.airline == nil, let a = Airlines.named(w) ?? (n == 1 && w.count == 2 ? Airlines.find(w) : nil) { q.airline = a; used = n; break }
                if let p = Airports.city(w, busy: busy) { if toward || q.origin != nil { if q.destination == nil, p != q.origin { q.destination = p } } else { q.origin = p }; used = n; break }
            }
            i += max(1, used)
        }
        return q
    }

    /// Detects file format (ICS, Flighty, myFlightradar24, OpenFlights, App in the Air, CSV, or pasted itinerary text).
    public static func extractFlights(from text: String, now: Date = .now, calendar: Calendar = .current) -> ImportPreview {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ImportPreview(source: "Text", flights: [], problems: ["Nothing to import."]) }

        if trimmed.contains("BEGIN:VCALENDAR") {
            let flights = ICS.events(trimmed).compactMap(\.flight)
            return ImportPreview(source: "Calendar File", flights: flights, problems: flights.isEmpty ? ["No flights found in calendar file."] : [])
        }

        let source = detectSource(trimmed)
        if source != nil {
            let res = LogbookCSV.importing(trimmed)
            return ImportPreview(source: source!, flights: res.flights, problems: res.problems)
        }

        let pasted = parseItinerary(trimmed, now: now, calendar: calendar)
        if !pasted.isEmpty {
            return ImportPreview(source: "Pasted Itinerary", flights: pasted, problems: [])
        }

        // Last resort: try CSV importer in case headers had non-standard formatting.
        let fallback = LogbookCSV.importing(trimmed)
        if !fallback.flights.isEmpty {
            return ImportPreview(source: "CSV File", flights: fallback.flights, problems: fallback.problems)
        }
        return ImportPreview(source: "Pasted Text", flights: [], problems: ["Couldn’t find any flights in that text. Include a flight number (like AC 758) and route (like YYZ to SFO)."])
    }

    private static func detectSource(_ text: String) -> String? {
        if text.contains("Ownership.MINE;") { return "App in the Air Export" }
        let firstLine = text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        guard firstLine.contains(",") else { return nil }
        let headers = Set(firstLine.split(separator: ",").map { OtherLogs.tidy(String($0)) })
        if headers.contains("gate departure scheduled") { return "Flighty Export" }
        if headers.isSuperset(of: ["dep time", "arr time", "flight number"]) { return "myFlightradar24 Export" }
        if headers.isSuperset(of: ["flight number", "plane", "from", "to"]) { return "OpenFlights Export" }
        if headers.isSuperset(of: ["date", "flight", "from", "to"]) { return "CSV File" }
        return nil
    }

    private static func parseItinerary(_ text: String, now: Date, calendar: Calendar) -> [Flight] {
        // Extract shared booking code if present anywhere in the pasted email.
        let sharedPNR = CalendarEvent.all(#"(?i)(?:confirmation|booking|reservation|reference|locator|pnr)(?:[ #:]|code|number|reference|is|no\.?)*([A-Z0-9]{5,7})\b"#, text)
            .map { $0[1].uppercased() }
            .first { $0.contains(where: \.isLetter) && $0 != "FLIGHT" && $0 != "NUMBER" && $0 != "BOARD" }

        // Extract shared date fallback from the document.
        let sharedDay = findDate(in: text, now: now, calendar: calendar)

        // Split into candidate leg chunks whenever a line introduces a flight designator.
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var blocks: [String] = []
        var current: [String] = []
        for line in lines {
            if findFlightDesignator(in: line) != nil, !current.isEmpty, findFlightDesignator(in: current.joined(separator: " ")) != nil {
                blocks.append(current.joined(separator: "\n"))
                current = [line]
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { blocks.append(current.joined(separator: "\n")) }

        var results: [Flight] = []
        for block in blocks {
            guard let (airline, num) = findFlightDesignator(in: block) else { continue }
            var airports = findAirports(in: block)
            if airports.count < 2, let pair = findCityRoute(in: block) { airports = [pair.0, pair.1] }
            guard airports.count >= 2, airports[0] != airports[1] else { continue }
            let origin = airports[0], dest = airports[1]

            let day = findDate(in: block, now: now, calendar: calendar) ?? sharedDay ?? now
            let times = findTimes(in: block)
            let dep = dateOn(day, minutes: times.first ?? 9 * 60, zone: origin.timeZone, calendar: calendar)
            let arr: Date
            if times.count >= 2 {
                let candidate = dateOn(day, minutes: times[1], zone: dest.timeZone, calendar: calendar)
                arr = candidate > dep.addingTimeInterval(15 * 60) ? candidate : candidate.addingTimeInterval(86_400)
            } else {
                arr = dep.addingTimeInterval(FlightTimes.typicalBlockMinutes(origin, dest) * 60)
            }

            var f = Flight(airline: airline.name, airlineCode: airline.code, number: num, origin: origin, destination: dest, scheduledDeparture: dep, scheduledArrival: arr)
            f.bookingCode = CalendarEvent.all(#"(?i)(?:confirmation|booking|reservation|reference|locator|pnr)(?:[ #:]|code|number|reference|is|no\.?)*([A-Z0-9]{5,7})\b"#, block)
                .map { $0[1].uppercased() }
                .first { $0.contains(where: \.isLetter) } ?? sharedPNR
            f.seat = CalendarEvent.all(#"(?i)\bseats?:? ?([0-9]{1,2}[A-K])\b"#, block).first?[1].uppercased()
            results.append(f)
        }
        return results
    }

    private static func findFlightDesignator(in text: String) -> (Airline, String)? {
        for m in CalendarEvent.all(#"\b([A-Z][A-Z0-9]|[0-9][A-Z])\s?([0-9]{1,4})\b"#, text.uppercased()) {
            if m[1] == "AM" || m[1] == "PM" { continue }
            if Airlines.commonCodes.contains(m[1]), let a = Airlines.find(m[1]), let n = Int(m[2]), n > 0 { return (a, String(n)) }
        }
        for m in CalendarEvent.all(#"\b([A-Z]{3})\s?([0-9]{1,4})\b"#, text.uppercased()) {
            if let a = Airlines.byICAO(m[1]), let n = Int(m[2]), n > 0 { return (a, String(n)) }
        }
        for a in Airlines.common {
            let rx = "(?i)" + NSRegularExpression.escapedPattern(for: a.name) + #"\s+(?:flight\s+)?([0-9]{1,4})\b"#
            if let m = CalendarEvent.all(rx, text).first, let n = Int(m[1]), n > 0 { return (a, String(n)) }
        }
        return nil
    }

    private static func findAirports(in text: String) -> [Airport] {
        var seen = Set<String>()
        var out: [Airport] = []
        // Prefer explicit route patterns like "YYZ → SFO", "YYZ-SFO", "YYZ to SFO", or "(YYZ)".
        let paren = CalendarEvent.all(#"\(([A-Z]{3})\)"#, text).compactMap { Airports.find($0[1]) }
        for a in paren where seen.insert(a.code).inserted { out.append(a) }
        if out.count >= 2 { return out }
        let routePairs = CalendarEvent.all(#"\b([A-Z]{3})\s*(?:[-–—→/>]|to)\s*([A-Z]{3})\b"#, text.uppercased())
        for pair in routePairs {
            if let a = Airports.find(pair[1]), let b = Airports.find(pair[2]), a != b {
                return [a, b]
            }
        }
        for m in CalendarEvent.all(#"\b([A-Z]{3})\b"#, text) {
            if let a = Airports.find(m[1]), seen.insert(a.code).inserted { out.append(a) }
        }
        return out
    }

    private static func findCityRoute(in text: String) -> (Airport, Airport)? {
        guard let m = CalendarEvent.all(#"(?i)([A-Za-z .']+?)\s+(?:to|→|->)\s+([A-Za-z .']+)"#, text).first else { return nil }
        func resolve(_ s: String) -> Airport? {
            let words = s.split { !$0.isLetter && $0 != "." && $0 != "'" }.map(String.init)
            for n in stride(from: min(3, words.count), to: 0, by: -1) {
                if let c = Airports.codes(named: words.suffix(n).joined(separator: " ").lowercased())?.first { return Airports.find(c) }
                if let c = Airports.codes(named: words.prefix(n).joined(separator: " ").lowercased())?.first { return Airports.find(c) }
            }
            return nil
        }
        guard let a = resolve(m[1]), let b = resolve(m[2]), a != b else { return nil }
        return (a, b)
    }

    private static func findDate(in text: String, now: Date, calendar: Calendar) -> Date? {
        let patterns = [
            #"\b\d{4}-\d{2}-\d{2}\b"#,
            #"(?i)\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+\d{1,2}(?:,?\s+\d{4})?\b"#,
            #"(?i)\b\d{1,2}\s+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*(?:\s+\d{4})?\b"#,
            #"\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b"#,
            #"(?i)\b(?:today|tomorrow|yesterday)\b"#,
        ]
        for p in patterns {
            for m in CalendarEvent.all(p, text) {
                let cleaned = m[0].replacingOccurrences(of: ",", with: "")
                if let d = DayText.parse(cleaned, now: now, calendar: calendar) { return d }
            }
        }
        return nil
    }

    private static func findTimes(in text: String) -> [Double] {
        CalendarEvent.all(#"(?i)\b([0-2]?[0-9]):([0-5][0-9])\s*(am|pm)?\b"#, text).compactMap { m in
            guard var h = Int(m[1]), let min = Int(m[2]) else { return nil }
            let ap = m[3].lowercased()
            if ap == "pm" && h < 12 { h += 12 }
            if ap == "am" && h == 12 { h = 0 }
            guard (0...23).contains(h) else { return nil }
            return Double(h * 60 + min)
        }
    }

    private static func dateOn(_ day: Date, minutes: Double, zone: TimeZone, calendar: Calendar) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = calendar.dateComponents([.year, .month, .day], from: day)
        return c.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: Int(minutes) / 60, minute: Int(minutes) % 60)) ?? day
    }
}
