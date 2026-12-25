import Foundation

/// Turns the exports of other flight apps into Contrail's own columns.
enum OtherLogs {
    static func tidy(_ h: String) -> String { h.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
    static let cabins = ["economy": "economy", "economy+": "premium", "premium economy": "premium", "premium": "premium", "plus": "premium", "ecolight": "economy", "business": "business", "first": "first", "first class": "first", "private": "first"]
    static let reasons = ["leisure": "personal", "personal": "personal", "vacation": "personal", "business": "business", "work": "business", "crew": "crew"]

    /// Header and rows ready for the normal reader, or nil if it's our own kind of file.
    static func convert(_ rows: [[String]], _ text: String) -> [[String]]? {
        if let r = appInTheAir(text) { return r }
        guard let head = rows.first?.map(tidy) else { return nil }
        let has = Set(head)
        let make: ([String: String]) -> [String: String]
        if has.contains("gate departure scheduled") { make = flighty }
        else if has.isSuperset(of: ["dep time", "arr time", "flight number"]) { make = flightradar }
        else if has.isSuperset(of: ["flight number", "plane", "from", "to"]) { make = openFlights }
        else { return nil }
        return table(rows.dropFirst().map { r in make(Dictionary(zip(head, r.map { $0.trimmingCharacters(in: .whitespaces) }), uniquingKeysWith: { a, _ in a })) })
    }
    private static func table(_ d: [[String: String]]) -> [[String]] { [LogbookCSV.columns] + d.map { r in LogbookCSV.columns.map { r[$0] ?? "" } } }
    private static func code(_ s: String) -> String { CalendarEvent.all(#"\(([A-Za-z0-9]{3})/"#, s).last?[1] ?? s }
    private static func split(_ f: String) -> (String, String) {
        let t = f.replacingOccurrences(of: " ", with: "").uppercased()
        if let m = CalendarEvent.all(#"^([A-Z]{3})([0-9]{1,4})$"#, t).first, let a = Airlines.byICAO(m[1]) { return (a.code, m[2]) }
        return t.count > 2 && Int(t) == nil ? (String(t.prefix(2)), String(t.dropFirst(2))) : ("", t)
    }

    private static func flightradar(_ r: [String: String]) -> [String: String] {
        let (c, n) = split(r["flight number"] ?? ""), dep = r["dep time"] ?? "", arr = r["arr time"] ?? "", known = !(dep.hasPrefix("00:00") && arr.hasPrefix("00:00"))
        func name(_ s: String) -> String { s.components(separatedBy: " (").first ?? s }
        return ["Date": r["date"] ?? "", "Airline": name(r["airline"] ?? ""), "Code": c.isEmpty ? CalendarEvent.all(#"\(([A-Z0-9]{2})/"#, r["airline"] ?? "").first?[1] ?? "" : c, "Flight": n, "From": code(r["from"] ?? ""), "To": code(r["to"] ?? ""),
                "Departure": known ? String(dep.prefix(5)) : "", "Arrival": known ? String(arr.prefix(5)) : "", "Aircraft": CalendarEvent.all(#"\(([A-Z0-9]{3,4})\)"#, r["aircraft"] ?? "").last.map { AircraftTypes.name($0[1]) }.flatMap { $0.count > 4 ? $0 : nil } ?? name(r["aircraft"] ?? ""),
                "Tail": r["registration"] ?? "", "Seat": r["seat number"] ?? "", "Cabin": ["1": "economy", "2": "business", "3": "first", "4": "premium", "5": "first"][r["flight class"] ?? ""] ?? "",
                "Reason": ["1": "personal", "2": "business", "3": "crew"][r["flight reason"] ?? ""] ?? "", "Notes": r["note"] ?? ""]
    }
    private static func openFlights(_ r: [String: String]) -> [String: String] {
        let (c, n) = split(r["flight number"] ?? ""), when = (r["date"] ?? "").split(separator: " ").map(String.init)
        var day = when.first ?? ""
        if let m = CalendarEvent.all(#"^(\d{1,2})/(\d{1,2})/(\d{4})$"#, day).first { day = String(format: "%@-%02d-%02d", m[3], Int(m[1])!, Int(m[2])!) }
        if let m = CalendarEvent.all(#"^(\d{1,2})\.(\d{1,2})\.(\d{4})$"#, day).first { day = String(format: "%@-%02d-%02d", m[3], Int(m[2])!, Int(m[1])!) }
        return ["Date": day, "Airline": r["airline"] ?? "", "Code": c, "Flight": n, "From": r["from"] ?? "", "To": r["to"] ?? "", "Departure": when.count > 1 ? String(when[1].prefix(5)) : "",
                "Aircraft": r["plane"] ?? "", "Tail": r["registration"] ?? "", "Seat": r["seat"] ?? "", "Cabin": ["F": "first", "C": "business", "B": "business", "P": "premium"][r["class"] ?? ""] ?? "",
                "Reason": ["B": "business", "L": "personal", "C": "crew"][r["reason"] ?? ""] ?? "", "Notes": r["note"] ?? ""]
    }
    private static func flighty(_ r: [String: String]) -> [String: String] {
        func at(_ s: String) -> Date? {
            let t = String(s.replacingOccurrences(of: " ", with: "T").prefix(16)); return LogbookCSV.formatter("yyyy-MM-dd'T'HH:mm", .gmt).date(from: t)
        }
        func late(_ a: String, _ b: String) -> String { guard let x = at(r[a] ?? ""), let y = at(r[b] ?? "") else { return "" }; return String(Int(y.timeIntervalSince(x) / 60)) }
        func part(_ k: String, _ f: String) -> String { at(r[k] ?? "").map { LogbookCSV.formatter(f, .gmt).string(from: $0) } ?? "" }
        let given = r["airline"] ?? "", (c, n) = split(r["flight"] ?? ""), line = Airlines.byICAO(given.uppercased()) ?? Airlines.find(given) ?? Airlines.find(c)
        let dep = "gate departure scheduled", arr = "gate arrival scheduled"
        return ["Date": r["date"].flatMap { $0.isEmpty ? nil : String($0.prefix(10)) } ?? part(dep, "yyyy-MM-dd"), "Airline": line?.name ?? given, "Code": c.isEmpty ? line?.code ?? given : c, "Flight": n, "From": r["from"] ?? "", "To": r["to"] ?? "",
                "Departure": part(dep, "HH:mm"), "Arrival Date": part(arr, "yyyy-MM-dd"), "Arrival": part(arr, "HH:mm"), "Departure Delay": late(dep, "gate departure actual"), "Arrival Delay": late(arr, "gate arrival actual"),
                "Aircraft": r["aircraft type name"] ?? "", "Tail": r["tail number"] ?? "", "Seat": r["seat"] ?? "", "Cabin": cabins[(r["cabin class"] ?? "").lowercased()] ?? "",
                "Canceled": r["canceled"] ?? "", "Reason": reasons[(r["flight reason"] ?? "").lowercased()] ?? "", "Notes": r["notes"] ?? "", "Booking": r["pnr"] ?? ""]
    }
    /// App in the Air sent a text file with semicolons instead of a table.
    private static func appInTheAir(_ t: String) -> [[String]]? {
        let m = CalendarEvent.all(#"(?m)^\s*([A-Za-z]+)[^;\n]*;([^;\n]*);([A-Z0-9]{2});(\d{1,4});[^;\n]*;([A-Z]{3});([A-Z]{3});(\d{4}-\d\d-\d\d)T(\d\d:\d\d)[^;\n]*;(\d{4}-\d\d-\d\d)T(\d\d:\d\d)"#, t)
        guard !m.isEmpty else { return nil }
        return table(m.map { x in ["Date": x[7], "Airline": Airlines.find(x[3])?.name ?? "", "Code": x[3], "Flight": x[4], "From": x[5], "To": x[6], "Departure": x[8], "Arrival Date": x[9], "Arrival": x[10], "Seat": x[2] == "None" ? "" : x[2], "Cabin": cabins[x[1].lowercased()] ?? ""] })
    }
}
