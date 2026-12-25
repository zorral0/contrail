import FlightCore
import SwiftUI

/// The same flights on every device, through a folder they can all see. There's no server: the folder is yours, in iCloud Drive or anywhere else.
@MainActor @Observable final class DeviceSharing {
    struct Other: Identifiable, Hashable { let id, name: String, seen: Date, count: Int }
    private(set) var folder: URL?
    private(set) var others: [Other] = []
    private(set) var checked: Date?
    private(set) var problem: String?
    @ObservationIgnored private var mine: SharedFlights
    @ObservationIgnored private var plain: [UUID: (raw: Flight, plain: Flight)] = [:]
    @ObservationIgnored private var written: SharedFlights?
    @ObservationIgnored private var busy = false
    private static let place = LogbookFile.defaultURL.deletingLastPathComponent().appendingPathComponent("devices.json"), key = "sharedFolder"
    var on: Bool { folder != nil }

    init() {
        #if os(macOS)
        let name = "Mac"
        #else
        let name = UIDevice.current.name
        #endif
        mine = (try? Data(contentsOf: Self.place)).flatMap { try? SharedFlights.read($0) } ?? SharedFlights(name: name)
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "--folder"), i + 1 < a.count { folder = URL(fileURLWithPath: a[i + 1], isDirectory: true) } // used during development
        else if let d = Settings.store.data(forKey: Self.key) { folder = Self.open(d) }
    }
    private static func open(_ d: Data) -> URL? { var stale = false; let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale); if let u, stale { keep(u) }; return u }
    @discardableResult private static func keep(_ u: URL) -> Bool {
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? u.bookmarkData() else { return false }; Settings.store.set(d, forKey: key); return true
    }
    func choose(_ u: URL) { guard Self.keep(u) else { problem = "That folder can’t be used. Try another."; return }; folder = u; problem = nil; written = nil }
    func stop() { folder = nil; others = []; checked = nil; problem = nil; written = nil; Settings.store.removeObject(forKey: Self.key) }

    /// Compares the logbook with how it was last time. One that went missing hasn't been deleted flight by flight, so it fills up again from the others.
    func start(with flights: [Flight]) {
        if flights.isEmpty, !mine.flights.isEmpty { mine = SharedFlights(device: mine.device, name: mine.name); save() } else { note(flights) }
    }
    /// Writes down what changed, even with no folder chosen yet, so later nothing has to be guessed.
    func note(_ flights: [Flight], at now: Date = .now) {
        let list = flights.filter { $0.isSample != true }.map { f -> Flight in
            if let p = plain[f.id], p.raw == f { return p.plain }
            let p = SharedFlights.plain(f); plain[f.id] = (f, p); return p
        }
        let before = mine; mine.note(list, at: now); if mine != before { save() }
    }
    private func save() { try? FileManager.default.createDirectory(at: Self.place.deletingLastPathComponent(), withIntermediateDirectories: true); try? mine.data().write(to: Self.place, options: .atomic) }

    /// Reads the other devices' copies and leaves this one's. Returns the flights when something came in.
    func sync() async -> [Flight]? {
        guard let folder, !busy else { return nil }
        busy = true; defer { busy = false }
        let me = mine.device
        do {
            let copies = try await Task.detached(priority: .utility) { try Self.read(folder, but: me) }.value
            let was = mine.flights; mine = mine.merged(with: copies.map(\.copy))
            others = copies.map { .init(id: $0.copy.device, name: $0.copy.name, seen: $0.at, count: $0.copy.flights.count) }.sorted { $0.name < $1.name }
            if mine != written {
                let m = mine; save()
                try await Task.detached(priority: .utility) { try Self.write(m, to: folder) }.value; written = m
            }
            checked = .now; problem = nil
            return mine.flights == was ? nil : mine.flights
        } catch { problem = "Contrail can’t use that folder right now. \(error.localizedDescription)"; return nil }
    }

    // MARK: The folder

    nonisolated private static func inside<T>(_ folder: URL, _ go: (URL) throws -> T) throws -> T {
        let ok = folder.startAccessingSecurityScopedResource(); defer { if ok { folder.stopAccessingSecurityScopedResource() } }
        // Whether you pick the same folder or the one Contrail made in it, it ends up in the same place.
        let home = folder.lastPathComponent == "Contrail" ? folder : folder.appending(path: "Contrail", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); return try go(home)
    }
    nonisolated private static func read(_ folder: URL, but me: String) throws -> [(copy: SharedFlights, at: Date)] {
        try inside(folder) { home in
            try FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: [.contentModificationDateKey]).compactMap { u in
                if u.pathExtension == "icloud" { try? FileManager.default.startDownloadingUbiquitousItem(at: u); return nil }
                guard u.pathExtension == "json", u.deletingPathExtension().lastPathComponent != me else { return nil }
                var out: (SharedFlights, Date)?, e: NSError?
                NSFileCoordinator().coordinate(readingItemAt: u, options: .withoutChanges, error: &e) { r in
                    if let d = try? Data(contentsOf: r), let s = try? SharedFlights.read(d) { out = (s, (try? r.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now) }
                }
                return out
            }
        }
    }
    nonisolated private static func write(_ s: SharedFlights, to folder: URL) throws {
        try inside(folder) { home in
            var e: NSError?, failed: Error?
            NSFileCoordinator().coordinate(writingItemAt: home.appending(path: "\(s.device).json"), options: .forReplacing, error: &e) { w in do { try s.data().write(to: w, options: .atomic) } catch { failed = error } }
            if let x = failed ?? e { throw x }
        }
    }
}

struct DevicesView: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false
    var body: some View {
        let d = model.devices
        VStack(alignment: .leading, spacing: 14) {
            SheetHead(title: "My Other Devices")
            if !d.on { Text("Choose the same iCloud Drive folder on each device to share flights between them.").font(.system(size: 13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
            if let u = d.folder {
                VStack(spacing: 0) {
                    row("folder.fill", u.lastPathComponent, d.checked.map { "Checked \($0.timeIntervalSinceNow > -60 ? "just now" : "\(Show.span(-$0.timeIntervalSinceNow)) ago")" } ?? "Looking…")
                    ForEach(d.others) { o in Hairline().padding(.leading, 44); row(o.name == "Mac" ? "laptopcomputer" : o.name.contains("iPad") ? "ipad" : "iphone", o.name, "\(o.count) \(o.count == 1 ? "flight" : "flights") • Last change \(o.seen.timeIntervalSinceNow > -60 ? "just now" : "\(Show.span(-o.seen.timeIntervalSinceNow)) ago")") }
                    if d.others.isEmpty, d.checked != nil { Hairline().padding(.leading, 44); row("iphone", "No Other Devices Yet", "Choose this folder on the other device") }
                }.card()
            }
            if let p = d.problem { Text(p).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.bad).fixedSize(horizontal: false, vertical: true) }
            if d.on {
                HStack(spacing: 8) { pill("Change Folder", Ink.text, Ink.raised) { choosing = true }; pill("Stop Sharing", Ink.bad, Ink.raised) { d.stop() } }
            } else { pill("Choose a Folder", .white, Color(hex: 0x0A74E6)) { choosing = true } }
            VStack(alignment: .leading, spacing: 3) {
                Text("Different Apple Accounts?").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text)
                Text("Share the folder with your other account from \(Here.files) and allow changes. Then choose it on both devices.")
            }.font(.system(size: 11.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            Text("The folder holds your seats and booking codes, so don’t share it with anyone else.").font(.system(size: 11.5)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }.padding(20).foregroundStyle(Ink.text).background(Ink.panel)
        #if os(macOS)
        .frame(width: 400)
        #endif
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { r in if case .success(let u) = r { d.choose(u); Task { await model.share() } } }
    }
    private func row(_ i: String, _ t: String, _ n: String) -> some View {
        HStack(spacing: 11) { Image(systemName: i).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.accent).frame(width: 22); VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 13, weight: .semibold)); Text(n).font(.system(size: 11)).foregroundStyle(Ink.soft) }; Spacer() }.lineLimit(1).padding(.horizontal, 12).frame(height: 50)
    }
    private func pill(_ t: String, _ ink: Color, _ back: Color, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(ink).frame(maxWidth: .infinity).frame(height: 38).background(back, in: .capsule).contentShape(.capsule) }.buttonStyle(Press())
    }
}
