import Foundation

// The data file (Documents/griha.json). Every type decodes tolerantly: a missing or damaged field falls back to
// its default and a damaged list entry is dropped, so an older or newer file never makes the app lose everything.

enum BillCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case electricity, water, commonPower, wifi, garbage, maintenance, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .electricity: return "Electricity"
        case .water: return "Water"
        case .commonPower: return "Common electricity"
        case .wifi: return "Wi-Fi"
        case .garbage: return "Garbage"
        case .maintenance: return "Maintenance"
        case .other: return "Other"
        }
    }

    var shortTitle: String {
        switch self {
        case .commonPower: return "Common power"
        default: return title
        }
    }

    /// The bills the building shares, split between the floors.
    static let shared: [BillCategory] = [.water, .commonPower, .wifi, .garbage, .maintenance]

    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        self = BillCategory(rawValue: s) ?? .other
    }
}

enum PayMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case upi, cash, bank, cheque
    var id: String { rawValue }
    var title: String {
        switch self {
        case .upi: return "UPI"
        case .cash: return "Cash"
        case .bank: return "Bank transfer"
        case .cheque: return "Cheque"
        }
    }
    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        self = PayMode(rawValue: s) ?? .upi
    }
}

/// An amount that applies from a month onwards (rent, a fixed monthly charge), so changing it later
/// never rewrites the months before.
struct AmountStep: Codable, Hashable {
    var from: Month
    var amount: Paise
}

extension Array where Element == AmountStep {
    func value(at m: Month) -> Paise {
        sorted { $0.from < $1.from }.last { $0.from <= m }?.amount ?? 0
    }
    var latest: AmountStep? { sorted { $0.from < $1.from }.last }
    mutating func set(_ amount: Paise, from m: Month) {
        removeAll { $0.from == m }
        append(AmountStep(from: m, amount: amount))
        sort { $0.from < $1.from }
    }
}

struct Floor: Identifiable, Hashable, Codable {
    var id: String
    var level: Int                  // 0 = ground
    var bhk: Int = 2
    var isOwner = false             // the floor the landlord lives on
    var tenant = ""
    var phone = ""
    var rent: [AmountStep] = []
    var dueDay = 5
    var since: Month                // first month tracked
    var vacant = false
    var sharesCommon = true         // takes a share of the shared bills
    var skips: [BillCategory] = []  // shared bills it has its own of (the 3rd floor's own Wi-Fi): no share of those
    var deposit: Paise = 0
    var meterID = ""                // electricity account / RR number, matched when a bill is read
    var startReading: Double? = nil // meter reading before the first tracked month

    enum CodingKeys: String, CodingKey {
        case id, level, bhk, isOwner, tenant, phone, rent, dueDay, since, vacant, sharesCommon, skips, deposit, meterID, startReading
    }

    var name: String { level == 0 ? "Ground" : Floor.ordinal(level) }
    var title: String { level == 0 ? "Ground floor" : "\(name) floor" }
    var short: String { level == 0 ? "G" : String(level) }
    var kind: String { "\(bhk)BHK" }
    var collects: Bool { !isOwner && !vacant }
    /// Takes a share of this shared bill.
    func shares(_ c: BillCategory) -> Bool { sharesCommon && !skips.contains(c) }
    func rent(at m: Month) -> Paise { rent.value(at: m) }

    static func ordinal(_ n: Int) -> String {
        let t = n % 100
        if (11...13).contains(t) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }
}

struct Bill: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var category: BillCategory = .other
    var floorID: String? = nil      // nil = shared by the building
    var month: Month                // the rent month it is charged to
    var amount: Paise = 0
    var title = ""                  // the company, or a short name
    var billDate: Date? = nil
    var added = Date()
    var pages: [String] = []        // file names in Bills/<id>/
    var note = ""
    var charge = true               // false = kept for the record, not charged to anyone
    var units: Double? = nil        // electricity units on the bill

    enum CodingKeys: String, CodingKey {
        case id, category, floorID, month, amount, title, billDate, added, pages, note, charge, units
    }

    var displayTitle: String { title.isEmpty ? category.title : title }
}

struct Reading: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var floorID: String
    var month: Month
    var value: Double
    var date = Date()
    enum CodingKeys: String, CodingKey { case id, floorID, month, value, date }
}

struct Payment: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var floorID: String
    var month: Month
    var amount: Paise
    var date = Date()
    var mode: PayMode = .upi
    var note = ""
    enum CodingKeys: String, CodingKey { case id, floorID, month, amount, date, mode, note }
}

/// A one-off extra charge (positive) or discount (negative) on a floor's month.
struct Adjustment: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var floorID: String
    var month: Month
    var label = ""
    var amount: Paise
    enum CodingKeys: String, CodingKey { case id, floorID, month, label, amount }
}

struct Note: Identifiable, Hashable, Codable {
    static let buildingTag = "building"
    var id: String = UUID().uuidString
    var text = ""
    var tags: [String] = []         // floor ids, or "building"
    var pinned = false
    var created = Date()
    var updated = Date()
    enum CodingKeys: String, CodingKey { case id, text, tags, pinned, created, updated }

    var title: String {
        let first = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return first.trimmingCharacters(in: .whitespaces)
    }
    var body: String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).dropFirst()
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct Settings: Codable, Hashable {
    var ratePerUnit: Paise = 0                  // paise per unit (kWh), for the meter check
    var fixedPerMonth: Paise = 0                // fixed charge on a floor's electricity bill, for the meter check
    var fixed: [String: [AmountStep]] = [:]     // shared category -> monthly amount used when no bill is added
    var commonMeterID = ""
    var faceID = false
    var ownerName = ""
    var buildingName = ""
    enum CodingKeys: String, CodingKey {
        case ratePerUnit, fixedPerMonth, fixed, commonMeterID, faceID, ownerName, buildingName
    }
}

struct GrihaData: Codable {
    var version = 2
    var floors: [Floor]
    var bills: [Bill] = []
    var readings: [Reading] = []
    var payments: [Payment] = []
    var adjustments: [Adjustment] = []
    var notes: [Note] = []
    var settings = Settings()

    enum CodingKeys: String, CodingKey { case version, floors, bills, readings, payments, adjustments, notes, settings }

    /// The building as the user described it: Ground = 1BHK, 1st to 3rd = 2BHK, the landlord on the 2nd; and
    /// (2026-12-04) the 3rd floor has its own Wi-Fi, so the building's Wi-Fi is split between the other three.
    static func defaultFloors(since: Month) -> [Floor] {
        [Floor(id: "g", level: 0, bhk: 1, since: since),
         Floor(id: "f1", level: 1, bhk: 2, since: since),
         Floor(id: "f2", level: 2, bhk: 2, isOwner: true, since: since),
         Floor(id: "f3", level: 3, bhk: 2, since: since, skips: [.wifi])]
    }

    static func fresh(_ now: Date = Date()) -> GrihaData {
        GrihaData(floors: defaultFloors(since: Month.current(now)))
    }

    func floor(_ id: String?) -> Floor? {
        guard let id = id else { return nil }
        return floors.first { $0.id == id }
    }
    var owner: Floor? { floors.first { $0.isOwner } }
    var floorsTopDown: [Floor] { floors.sorted { $0.level > $1.level } }
}

// MARK: - tolerant decoding

struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension KeyedDecodingContainer {
    func get<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) -> T {
        if let v = try? decodeIfPresent(T.self, forKey: key) { return v }
        return fallback()
    }
    func opt<T: Decodable>(_ key: Key) -> T? {
        if let v = try? decodeIfPresent(T.self, forKey: key) { return v }
        return nil
    }
    func list<T: Decodable>(_ key: Key) -> [T] {
        guard let raw = try? decodeIfPresent([Lossy<T>].self, forKey: key) else { return [] }
        return raw.compactMap { $0.value }
    }
}

extension Floor {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        level = c.get(.level, 0)
        bhk = c.get(.bhk, 2)
        isOwner = c.get(.isOwner, false)
        tenant = c.get(.tenant, "")
        phone = c.get(.phone, "")
        rent = c.list(.rent)
        dueDay = c.get(.dueDay, 5)
        since = c.get(.since, Month.current())
        vacant = c.get(.vacant, false)
        sharesCommon = c.get(.sharesCommon, true)
        skips = c.list(.skips)
        deposit = c.get(.deposit, 0)
        meterID = c.get(.meterID, "")
        startReading = c.opt(.startReading)
    }
}

extension Bill {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        month = try c.decode(Month.self, forKey: .month)
        category = c.get(.category, .other)
        floorID = c.opt(.floorID)
        amount = c.get(.amount, 0)
        title = c.get(.title, "")
        billDate = c.opt(.billDate)
        added = c.get(.added, Date())
        pages = c.get(.pages, [])
        note = c.get(.note, "")
        charge = c.get(.charge, true)
        units = c.opt(.units)
    }
}

extension Reading {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID().uuidString)
        floorID = try c.decode(String.self, forKey: .floorID)
        month = try c.decode(Month.self, forKey: .month)
        value = try c.decode(Double.self, forKey: .value)
        date = c.get(.date, Date())
    }
}

extension Payment {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID().uuidString)
        floorID = try c.decode(String.self, forKey: .floorID)
        month = try c.decode(Month.self, forKey: .month)
        amount = try c.decode(Paise.self, forKey: .amount)
        date = c.get(.date, Date())
        mode = c.get(.mode, .upi)
        note = c.get(.note, "")
    }
}

extension Adjustment {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID().uuidString)
        floorID = try c.decode(String.self, forKey: .floorID)
        month = try c.decode(Month.self, forKey: .month)
        label = c.get(.label, "")
        amount = try c.decode(Paise.self, forKey: .amount)
    }
}

extension Note {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.get(.id, UUID().uuidString)
        text = c.get(.text, "")
        tags = c.get(.tags, [])
        pinned = c.get(.pinned, false)
        created = c.get(.created, Date())
        updated = c.get(.updated, created)
    }
}

extension Settings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ratePerUnit = c.get(.ratePerUnit, 0)
        fixedPerMonth = c.get(.fixedPerMonth, 0)
        fixed = c.get(.fixed, [:])
        commonMeterID = c.get(.commonMeterID, "")
        faceID = c.get(.faceID, false)
        ownerName = c.get(.ownerName, "")
        buildingName = c.get(.buildingName, "")
    }
}

extension GrihaData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.get(.version, 1)
        let fl: [Floor] = c.list(.floors)
        floors = fl.isEmpty ? GrihaData.defaultFloors(since: Month.current()) : fl
        // Files from version 1 were made before the user said the 3rd floor has its own Wi-Fi (2026-12-04).
        if version < 2, !fl.isEmpty, let i = floors.firstIndex(where: { $0.id == "f3" }), !floors[i].skips.contains(.wifi) {
            floors[i].skips.append(.wifi)
        }
        version = max(version, 2)
        bills = c.list(.bills)
        readings = c.list(.readings)
        payments = c.list(.payments)
        adjustments = c.list(.adjustments)
        notes = c.list(.notes)
        settings = c.get(.settings, Settings())
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
