import Foundation

/// Finds the flight in a calendar event, however the airline or mail app worded it.
public struct CalendarEvent: Sendable {
    public var title, place, notes: String, start, end: Date
    public init(title: String, place: String = "", notes: String = "", start: Date, end: Date) { self.title = title; self.place = place; self.notes = notes; self.start = start; self.end = end }

    static func all(_ pattern: String, _ text: String) -> [[String]] {
        guard let r = try? NSRegularExpression(pattern: pattern) else { return [] }
        let n = text as NSString
        return r.matches(in: text, range: NSRange(location: 0, length: n.length)).map { m in (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : n.substring(with: m.range(at: $0)) } }
    }
    private static func number(_ t: String) -> (Airline, String)? {
        for m in all(#"\b([A-Z][A-Z0-9]|[0-9][A-Z])( ?)([0-9]{1,4})\b"#, t) {
            // "9:15 AM 10 December" isn't Aeroméxico.
            if m[1] == "AM" || m[1] == "PM", m[2] == " " { continue }
            if Airlines.commonCodes.contains(m[1]), let a = Airlines.find(m[1]) { return (a, String(Int(m[3])!)) }
        }
        for m in all(#"\b([A-Z]{3}) ?([0-9]{1,4})\b"#, t) { if let a = Airlines.byICAO(m[1]) { return (a, String(Int(m[2])!)) } }
        let low = " " + t.lowercased()
        for a in Airlines.common where low.contains(" " + a.name.lowercased() + " ") { if let m = all("(?i)" + NSRegularExpression.escapedPattern(for: a.name) + #" (?:flight )?([0-9]{1,4})\b"#, t).first { return (a, String(Int(m[1])!)) } }
        return nil
    }
    private static func airports(_ t: String) -> [Airport] {
        var seen = Set<String>(); return all(#"\b([A-Z]{3})\b"#, t).compactMap { Airports.find($0[1]) }.filter { seen.insert($0.code).inserted }
    }
    private static func city(_ t: String) -> Airport? {
        let words = t.split { !$0.isLetter && $0 != "." && $0 != "'" }.map(String.init)
        for n in stride(from: min(3, words.count), to: 0, by: -1) {
            if let c = Airports.codes(named: words.suffix(n).joined(separator: " ").lowercased())?.first { return Airports.find(c) }
            if let c = Airports.codes(named: words.prefix(n).joined(separator: " ").lowercased())?.first { return Airports.find(c) }
        }
        return nil
    }

    public var flight: Flight? {
        let hours = end.timeIntervalSince(start) / 3600
        guard hours > 0.3, hours < 22, let (airline, n) = Self.number(title) ?? Self.number(notes) else { return nil }
        var ends = Self.airports(title)
        if ends.count < 2 {
            // "Flight to San Francisco (AC 758)", with where you leave from as the place.
            let to = Self.all(#"(?i)(?:^|\b)(?:(.*?) )?to ([\p{L}.' -]+)"#, title).first
            let o = (Self.airports(place).first ?? Self.city(place)) ?? to.flatMap { $0[1].isEmpty ? nil : Self.city($0[1]) }, d = ends.first { $0 != o } ?? to.flatMap { Self.city($0[2]) }
            if let o, let d, o != d { ends = [o, d] } else { ends = Self.airports(notes) }
        }
        guard ends.count >= 2, ends[0] != ends[1] else { return nil }
        var f = Flight(airline: airline.name, airlineCode: airline.code, number: n, origin: ends[0], destination: ends[1], scheduledDeparture: start, scheduledArrival: end)
        let text = title + "\n" + notes
        f.bookingCode = Self.all(#"(?i:confirmation|booking|reservation|reference|locator|pnr)(?i:[ #:]|code|number|reference|is|no\.?)*([A-Z0-9]{6})\b"#, text).map { $0[1] }.first { $0.contains(where: \.isLetter) }
        f.seat = Self.all(#"(?i)\bseats?:? ?([0-9]{1,2}[A-K])\b"#, text).first?[1].uppercased()
        return f
    }
}

extension Flight {
    /// The same flight on the same day, whoever told us about it.
    public var sameness: String { var c = Calendar(identifier: .gregorian); c.timeZone = origin.timeZone; let d = c.dateComponents([.year, .month, .day], from: scheduledDeparture); return "\(airlineCode)\(number)|\(origin.code)|\(d.year!)-\(d.month!)-\(d.day!)" }
}

/// Calendar files, as airlines and TripIt send them.
public enum ICS {
    public static func events(_ text: String) -> [CalendarEvent] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "").split(separator: "\n").map(String.init)
        var out: [CalendarEvent] = [], now: [String: (String, String)]?
        for l in lines {
            if l == "BEGIN:VEVENT" { now = [:]; continue }
            if l == "END:VEVENT" {
                if let e = now, let a = e["DTSTART"].flatMap(date), let b = e["DTEND"].flatMap(date) { out.append(.init(title: plain(e["SUMMARY"]), place: plain(e["LOCATION"]), notes: plain(e["DESCRIPTION"]), start: a, end: b)) }
                now = nil; continue
            }
            guard now != nil, let c = l.firstIndex(of: ":") else { continue }
            let head = l[..<c], name = String(head.prefix { $0 != ";" }).uppercased()
            if now?[name] == nil { now?[name] = (String(head), String(l[l.index(after: c)...])) }
        }
        return out
    }
    private static func plain(_ v: (String, String)?) -> String { (v?.1 ?? "").replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";") }
    private static func date(_ v: (String, String)) -> Date? {
        let z = v.1.hasSuffix("Z") ? TimeZone.gmt : CalendarEvent.all(#"TZID="?([^";:]+)"#, v.0).first.flatMap { TimeZone(identifier: $0[1]) } ?? .current
        return LogbookCSV.formatter("yyyyMMdd'T'HHmmss", z).date(from: v.1.replacingOccurrences(of: "Z", with: ""))
    }
    public static func file(_ flights: [Flight], now: Date = .now) -> String {
        let f = LogbookCSV.formatter("yyyyMMdd'T'HHmmss'Z'", .gmt)
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: "\n", with: "\\n") }
        func fold(_ s: String) -> String { var out = "", n = 0; for c in s { let w = c.utf8.count; if n + w > 73 { out += "\r\n "; n = 1 }; out.append(c); n += w }; return out }
        var l = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Contrail//EN"]
        for x in flights {
            let notes = [x.terminal.map { "Terminal \($0)" }, x.gate.map { "Gate \($0)" }, x.seat.map { "Seat \($0)" }, x.bookingCode.map { "Booking code \($0)" }].compactMap { $0 }.joined(separator: "\n")
            l += ["BEGIN:VEVENT", "UID:\(x.id)@contrail.local", "DTSTAMP:\(f.string(from: now))", "DTSTART:\(f.string(from: x.estimatedDeparture))", "DTEND:\(f.string(from: x.estimatedArrival))",
                  "SUMMARY:\(esc("\(x.designator) \(x.origin.code) to \(x.destination.code)"))", "LOCATION:\(esc("\(x.origin.name) (\(x.origin.code))"))"] + (notes.isEmpty ? [] : ["DESCRIPTION:\(esc(notes))"]) + ["END:VEVENT"]
        }
        return (l + ["END:VCALENDAR"]).map(fold).joined(separator: "\r\n") + "\r\n"
    }
}
