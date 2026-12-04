import SwiftUI
import UIKit

enum Tab: String, Hashable { case building, bills, notes, setup }

enum Route: Hashable {
    case floor(String)
    case category(BillCategory)
    case year
    case bill(String)
}

enum SetupRoute: Hashable {
    case floor(String)
    case fixed(BillCategory)
    case meter
    case about
}

/// A scan or manual entry in progress, shown full screen from the root.
struct ScanRequest: Identifiable {
    enum Source {
        case camera
        case photos([UIImage])
        case images([UIImage])  // pages already flat (tests)
        case manual
    }
    let id = UUID()
    var source: Source
    var preset: Bill
    var lockCategory = false    // started from a floor or a shared-bill row: keep what it asked for
}

/// The app's data, saved to Documents/griha.json after every change; scanned pages in Documents/Bills/<id>/.
final class Store: ObservableObject {
    @Published var data: GrihaData {
        didSet {
            cache = [:]
            persist()
        }
    }
    @Published var month: Month
    @Published var tab: Tab = .building
    @Published var homePath: [Route] = []
    @Published var billsPath: [Route] = []
    @Published var setupPath: [SetupRoute] = []
    @Published var scan: ScanRequest?
    @Published var locked = false
    @Published var problem: String?
    @Published var openNote: Note?
    @Published var toast: String?

    let root: URL
    let demo: Bool
    private var cache: [Month: BuildingMonth] = [:]
    private var loading = true
    private let thumbs = NSCache<NSString, UIImage>()

    var billsDir: URL { root.appendingPathComponent("Bills", isDirectory: true) }
    var dataURL: URL { root.appendingPathComponent("griha.json") }
    var cachesDir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }

    init() {
        let env = ProcessInfo.processInfo.environment
        demo = env["GRIHA_DEMO"] == "1"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = demo ? docs.appendingPathComponent("Demo", isDirectory: true) : docs
        month = Month.current()
        data = GrihaData.fresh()
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("Bills", isDirectory: true),
                                                 withIntermediateDirectories: true)
        load()
        if demo && data.bills.isEmpty { data = DemoData.make(self) }
        locked = data.settings.faceID && !demo
        loading = false
        if !FileManager.default.fileExists(atPath: dataURL.path) { persist() }
    }

    // MARK: load / save

    private func load() {
        guard let raw = try? Data(contentsOf: dataURL) else { return }
        do {
            data = try GrihaData.decoder.decode(GrihaData.self, from: raw)
            try? raw.write(to: root.appendingPathComponent("griha.previous.json"), options: .atomic)
        } catch {
            let keep = root.appendingPathComponent("griha.unreadable-\(Dates.stamp(Date())).json")
            try? raw.write(to: keep, options: .atomic)
            problem = "Your saved data couldn't be read, so Griha started fresh. The old file was kept as \(keep.lastPathComponent)."
        }
    }

    private func persist() {
        guard !loading else { return }
        do {
            let d = try GrihaData.encoder.encode(data)
            try d.write(to: dataURL, options: .atomic)
        } catch {
            problem = "Couldn't save: \(error.localizedDescription)"
        }
    }

    func update(_ change: (inout GrihaData) -> Void) {
        var d = data
        change(&d)
        data = d
    }

    func flash(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.toast == text { self?.toast = nil }
        }
    }

    // MARK: reading

    func building(_ m: Month) -> BuildingMonth {
        if let c = cache[m] { return c }
        let b = Ledger.building(data, m, today: Date())
        cache[m] = b
        return b
    }

    func floorMonth(_ id: String, _ m: Month) -> FloorMonth? {
        building(m).floors.first { $0.floor.id == id }
    }

    func floor(_ id: String?) -> Floor? { data.floor(id) }
    func bill(_ id: String) -> Bill? { data.bills.first { $0.id == id } }

    /// The bills behind a floor's month: its own bills and the shared ones.
    func bills(for fm: FloorMonth) -> [Bill] {
        data.bills.filter { b in
            b.month == fm.month && (b.floorID == fm.floor.id || (b.floorID == nil && b.charge))
        }.sorted { $0.category.title < $1.category.title }
    }

    func notes(tagged tag: String?) -> [Note] {
        data.notes.filter { tag == nil || $0.tags.contains(tag!) }
            .sorted { $0.pinned != $1.pinned ? $0.pinned : $0.updated > $1.updated }
    }

    var meterIDs: [String: String] {
        var m: [String: String] = [:]
        for f in data.floors where !f.meterID.isEmpty { m[f.id] = f.meterID }
        if !data.settings.commonMeterID.isEmpty { m["common"] = data.settings.commonMeterID }
        return m
    }

    func tagName(_ tag: String) -> String {
        if tag == Note.buildingTag { return "Building" }
        guard let f = floor(tag) else { return tag }
        return f.isOwner ? "\(f.name) (you)" : f.name
    }

    func tagColor(_ tag: String) -> Color {
        guard let f = floor(tag) else { return Theme.gold }
        return Theme.color(f)
    }

    func payerName(_ b: Bill) -> String {
        if !b.charge { return "Record only" }
        guard let f = floor(b.floorID) else { return "Shared" }
        return f.isOwner ? "\(f.title) (you)" : f.title
    }

    // MARK: pages

    func pageURL(_ b: Bill, _ page: String) -> URL {
        billsDir.appendingPathComponent(b.id, isDirectory: true).appendingPathComponent(page)
    }

    func pageImage(_ b: Bill, _ page: String) -> UIImage? {
        UIImage(contentsOfFile: pageURL(b, page).path)
    }

    func thumbnail(_ b: Bill) async -> UIImage? {
        guard let p = b.pages.first else { return nil }
        let key = (b.id + "/" + p) as NSString
        if let t = thumbs.object(forKey: key) { return t }
        let url = pageURL(b, p)
        let t = await Task.detached(priority: .utility) { ImageTools.thumbnail(url: url, maxPixel: 260) }.value
        if let t = t { thumbs.setObject(t, forKey: key) }
        return t
    }

    // MARK: changes

    func newBill(category: BillCategory = .other, floorID: String? = nil) -> Bill {
        Bill(category: category, floorID: floorID, month: month)
    }

    func saveBill(_ bill: Bill, images: [UIImage]) {
        var b = bill
        if !images.isEmpty {
            let dir = billsDir.appendingPathComponent(b.id, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for img in images {
                let name = "p\(b.pages.count + 1)-\(UUID().uuidString.prefix(6)).jpg"
                if let jpg = img.jpegData(compressionQuality: 0.84) {
                    do {
                        try jpg.write(to: dir.appendingPathComponent(name), options: .atomic)
                        b.pages.append(name)
                    } catch {
                        problem = "Couldn't save a page: \(error.localizedDescription)"
                    }
                }
            }
        }
        update { d in
            if let i = d.bills.firstIndex(where: { $0.id == b.id }) { d.bills[i] = b } else { d.bills.append(b) }
        }
    }

    func deleteBill(_ id: String) {
        update { $0.bills.removeAll { $0.id == id } }
        try? FileManager.default.removeItem(at: billsDir.appendingPathComponent(id, isDirectory: true))
    }

    func savePayment(_ p: Payment) {
        update { d in
            if let i = d.payments.firstIndex(where: { $0.id == p.id }) { d.payments[i] = p } else { d.payments.append(p) }
        }
    }

    func deletePayment(_ id: String) { update { $0.payments.removeAll { $0.id == id } } }

    func setReading(_ floorID: String, _ m: Month, _ value: Double, date: Date = Date()) {
        update { d in
            d.readings.removeAll { $0.floorID == floorID && $0.month == m }
            d.readings.append(Reading(floorID: floorID, month: m, value: value, date: date))
        }
    }

    func deleteReading(_ floorID: String, _ m: Month) {
        update { $0.readings.removeAll { $0.floorID == floorID && $0.month == m } }
    }

    /// A scanned bill's previous reading, kept when nothing earlier is known for the floor: up to the first tracked
    /// month it becomes the floor's starting reading, after that the previous month's reading.
    func startMeter(_ floorID: String, before m: Month, at value: Double) {
        update { d in
            guard let i = d.floors.firstIndex(where: { $0.id == floorID }),
                  !d.readings.contains(where: { $0.floorID == floorID && $0.month < m }) else { return }
            if m <= d.floors[i].since {
                if d.floors[i].startReading == nil { d.floors[i].startReading = value }
            } else {
                d.readings.append(Reading(floorID: floorID, month: m.previous, value: value, date: m.previous.date(day: 28)))
            }
        }
    }

    func saveAdjustment(_ a: Adjustment) {
        update { d in
            if let i = d.adjustments.firstIndex(where: { $0.id == a.id }) { d.adjustments[i] = a } else { d.adjustments.append(a) }
        }
    }

    func deleteAdjustment(_ id: String) { update { $0.adjustments.removeAll { $0.id == id } } }

    func saveNote(_ n: Note) {
        var note = n
        note.updated = Date()
        update { d in
            if let i = d.notes.firstIndex(where: { $0.id == note.id }) { d.notes[i] = note } else { d.notes.append(note) }
        }
    }

    func deleteNote(_ id: String) { update { $0.notes.removeAll { $0.id == id } } }

    func togglePin(_ id: String) {
        update { d in
            if let i = d.notes.firstIndex(where: { $0.id == id }) { d.notes[i].pinned.toggle() }
        }
    }

    func saveFloor(_ f: Floor) {
        update { d in
            if f.isOwner { for i in d.floors.indices where d.floors[i].id != f.id { d.floors[i].isOwner = false } }
            if let i = d.floors.firstIndex(where: { $0.id == f.id }) { d.floors[i] = f }
        }
    }

    func setFixed(_ c: BillCategory, _ amount: Paise, from m: Month) {
        update { d in
            var steps = d.settings.fixed[c.rawValue] ?? []
            steps.set(amount, from: m)
            d.settings.fixed[c.rawValue] = steps
        }
    }

    func clearFixed(_ c: BillCategory) { update { $0.settings.fixed[c.rawValue] = nil } }

    func saveSettings(_ s: Settings) { update { $0.settings = s } }

    // MARK: backup

    /// Writes "Griha backup <date>.zip" (griha.json + every scanned page) to the temporary folder.
    func exportBackup() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Griha backup \(Dates.day(Date())).zip")
        try? FileManager.default.removeItem(at: url)
        guard let zip = ZipWriter(url: url), let json = try? GrihaData.encoder.encode(data) else { return nil }
        zip.add("griha.json", json)
        for b in data.bills {
            for p in b.pages {
                if let d = try? Data(contentsOf: pageURL(b, p)) { zip.add("Bills/\(b.id)/\(p)", d) }
            }
        }
        zip.finish()
        return url
    }

    /// Nothing entered yet: no tenant, no rent, no bill, no payment.
    var isNew: Bool {
        data.bills.isEmpty && data.payments.isEmpty
            && data.floors.allSatisfy { $0.isOwner || ($0.tenant.isEmpty && ($0.rent.latest?.amount ?? 0) == 0) }
    }

    // MARK: links (griha://building, griha://floor/f3, griha://scan, ...)

    func open(_ url: URL) {
        guard url.scheme == "griha" else { return }
        let host = url.host ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "building": tab = .building; homePath = []
        case "bills": tab = .bills; billsPath = []
        case "notes": tab = .notes
        case "setup": tab = .setup; setupPath = []
        case "floor":
            if let id = parts.first, floor(id) != nil { tab = .building; homePath = [.floor(id)] }
        case "year": tab = .building; homePath = [.year]
        case "scan": scan = ScanRequest(source: .camera, preset: newBill())
        case "_diag": Diag.handle(parts, store: self)
        default: break
        }
    }

    /// Simulator screenshots: GRIHA_TAB / GRIHA_SHEET pick the screen to open.
    func applyLaunchEnvironment() {
        let env = ProcessInfo.processInfo.environment
        if let t = env["GRIHA_TAB"], let tab = Tab(rawValue: t) { self.tab = tab }
        guard let sheet = env["GRIHA_SHEET"] else { return }
        let p = sheet.split(separator: ":").map(String.init)
        switch p.first ?? "" {
        case "floor": tab = .building; homePath = [.floor(p.count > 1 ? p[1] : "f3")]
        case "category": tab = .building; homePath = [.category(BillCategory(rawValue: p.count > 1 ? p[1] : "water") ?? .water)]
        case "year": tab = .building; homePath = [.year]
        case "bill":
            tab = .bills
            if let b = data.bills.first(where: { !$0.pages.isEmpty }) { billsPath = [.bill(b.id)] }
        case "crop":
            scan = ScanRequest(source: .photos([SampleBill.photo().image]), preset: newBill())
        case "editor":
            scan = ScanRequest(source: .images([SampleBill.paper()]), preset: newBill())
        case "note":
            tab = .notes
            openNote = data.notes.first
        case "flooreditor": tab = .setup; setupPath = [.floor(p.count > 1 ? p[1] : "f3")]
        case "fixed": tab = .setup; setupPath = [.fixed(.wifi)]
        default: break
        }
    }
}
