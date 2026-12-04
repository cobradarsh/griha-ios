import Foundation

// What each floor owes for a month, and what the building adds up to. Rules (the user's answers, 2026-12-04):
// - A rented floor pays its base rent + its own electricity BILL amount (meter readings only check the bill)
//   + an equal share of every shared bill + its own extra charges/discounts.
// - Shared bills (water, common electricity, Wi-Fi, garbage, maintenance) split equally between every floor that
//   shares them, the landlord's own floor included; the landlord's share is their own cost, never collected.
// - A shared bill comes from the bills added for that month; with none, the fixed monthly amount in Setup is used.

enum PayStatus: Hashable {
    case paid, partial, due, overdue, vacant, owner, notTracked, nothingDue
}

struct Line: Identifiable, Hashable {
    enum Kind: Hashable {
        case rent, electricity, shared(BillCategory), bill(BillCategory), adjustment
    }
    var id: String
    var kind: Kind
    var label: String
    var detail: String
    var amount: Paise
}

struct MeterCheck: Hashable {
    enum Verdict: Hashable {
        case none
        case matches
        case unitsDiffer(Double)    // bill units minus meter units
        case amountDiffers(Paise)   // bill minus the estimate from the meter
    }
    var previous: Double? = nil
    var current: Double? = nil
    var meterUnits: Double? = nil
    var billUnits: Double? = nil
    var estimate: Paise? = nil
    var billed: Paise? = nil
    var verdict: Verdict = .none
}

struct SharedLine: Identifiable, Hashable {
    var category: BillCategory
    var total: Paise
    var billCount: Int
    var fromFixed: Bool
    var shares: [String: Paise]     // floor id -> share
    var each: Paise                 // a tenant's share (whole rupees when the landlord's floor shares)
    var owner: String? = nil        // the landlord's floor, which takes what rounding leaves over
    var skipped: [String] = []      // floors that share the other bills but have their own of this one
    var id: String { category.rawValue }
    /// True when the tenants' shares had to be rounded to whole rupees.
    var rounded: Bool { owner.map { shares[$0] != nil && shares[$0] != each } ?? false }

    /// How a floor's share came about, for the bill breakdown.
    func detail(for floorID: String) -> String {
        let n = shares.count
        if rounded, floorID == owner {
            return "\(Money.format(total)) less \(n - 1) × \(Money.format(each))"
        }
        return "\(Money.format(total)) ÷ \(n)" + (rounded ? ", rounded" : "")
    }
}

struct FloorMonth: Identifiable, Hashable {
    var floor: Floor
    var month: Month
    var lines: [Line] = []
    var total: Paise = 0
    var payments: [Payment] = []
    var received: Paise = 0
    var status: PayStatus = .due
    var meter = MeterCheck()
    var earlierDue: Paise = 0
    var electricityBilled = false

    var id: String { floor.id + "@" + month.key }
    var balance: Paise { total - received }
    var rent: Paise { sum { $0 == .rent } }
    var electricity: Paise { sum { $0 == .electricity } }
    var shared: Paise { sum { if case .shared = $0 { return true } else { return false } } }
    var extras: Paise { total - rent - electricity - shared }

    private func sum(_ match: (Line.Kind) -> Bool) -> Paise {
        lines.filter { match($0.kind) }.reduce(0) { $0 + $1.amount }
    }
}

struct BuildingMonth: Hashable {
    var month: Month
    var floors: [FloorMonth]        // top floor first
    var shared: [SharedLine]
    var sharing: Int                // floors that split the shared bills
    var toCollect: Paise            // what the rented floors owe this month
    var received: Paise
    var pending: Paise
    var outgoing: Paise             // every bill you pay this month
    var ownerCost: Paise            // your floor's share + bills, plus vacant floors
    var net: Paise { received - outgoing }
    var collecting: [FloorMonth] { floors.filter { $0.floor.collects && $0.status != .notTracked } }
}

struct YearRow: Identifiable, Hashable {
    var month: Month
    var toCollect: Paise
    var received: Paise
    var outgoing: Paise
    var id: String { month.key }
    var net: Paise { received - outgoing }
}

enum Ledger {
    /// Equal split. When the landlord's floor (`owner`) shares, every other floor's share is rounded to whole
    /// rupees (nobody is asked for paise) and the landlord's floor takes what is left, so the shares still add up
    /// to the bill exactly. Without it, the paise are split as evenly as they go.
    static func split(_ total: Paise, among ids: [String], owner: String?) -> [String: Paise] {
        guard !ids.isEmpty else { return [:] }
        let n = ids.count
        if let o = owner, ids.contains(o), n > 1 {
            let each = wholeRupees(Double(total) / Double(n))
            var out: [String: Paise] = [:]
            for id in ids where id != o { out[id] = each }
            out[o] = total - each * (n - 1)
            return out
        }
        let base = total / n
        var rem = total - base * n
        let order = ids
        var out: [String: Paise] = [:]
        for id in order {
            var v = base
            if rem > 0 { v += 1; rem -= 1 } else if rem < 0 { v -= 1; rem += 1 }
            out[id] = v
        }
        return out
    }

    /// Paise rounded to the nearest whole rupee (halves away from zero).
    static func wholeRupees(_ paise: Double) -> Paise {
        Paise((paise / 100).rounded(.toNearestOrAwayFromZero)) * 100
    }

    /// The floors that split the shared bills; with a category, the ones that split that bill (a floor with its own
    /// Wi-Fi takes no share of the building's).
    static func sharingFloors(_ d: GrihaData, for c: BillCategory? = nil) -> [Floor] {
        d.floors.filter { f in c.map { f.shares($0) } ?? f.sharesCommon }.sorted { $0.level < $1.level }
    }

    /// "Split 3 ways · 3rd floor has its own", for a shared bill some floors have their own of.
    static func ownNote(ways: Int, own: [String]) -> String {
        "Split \(ways) ways · " + own.joined(separator: ", ") + (own.count == 1 ? " has its own" : " have their own")
    }

    static func shared(_ d: GrihaData, _ m: Month) -> [SharedLine] {
        let everyone = sharingFloors(d).map { $0.id }
        let owner = d.owner?.id
        var out: [SharedLine] = []
        for c in BillCategory.allCases where c != .electricity {
            let ids = sharingFloors(d, for: c).map { $0.id }
            let bills = d.bills.filter { b in
                guard b.floorID == nil, b.month == m, b.charge else { return false }
                // An electricity bill with no floor can only be the common meter.
                return b.category == c || (c == .commonPower && b.category == .electricity)
            }
            var total = bills.reduce(0) { $0 + $1.amount }
            var fromFixed = false
            if bills.isEmpty, c != .other {
                let f = (d.settings.fixed[c.rawValue] ?? []).value(at: m)
                if f != 0 { total = f; fromFixed = true }
            }
            if c == .other && bills.isEmpty { continue }
            let shares = split(total, among: ids, owner: owner)
            let tenant = ids.first { $0 != owner }.flatMap { shares[$0] }
            out.append(SharedLine(category: c, total: total, billCount: bills.count, fromFixed: fromFixed,
                                  shares: shares, each: tenant ?? (shares.values.max() ?? 0), owner: owner,
                                  skipped: everyone.filter { !ids.contains($0) }))
        }
        return out
    }

    static func floorMonth(_ d: GrihaData, _ f: Floor, _ m: Month, today: Date,
                           shared sh: [SharedLine]? = nil, withEarlier: Bool = true) -> FloorMonth {
        var fm = FloorMonth(floor: f, month: m)
        if m < f.since {
            fm.status = .notTracked
            return fm
        }
        let sh = sh ?? shared(d, m)
        var lines: [Line] = []
        if f.collects {
            lines.append(Line(id: "rent", kind: .rent, label: "Base rent", detail: f.kind, amount: f.rent(at: m)))
        }

        let elec = d.bills.filter { $0.category == .electricity && $0.floorID == f.id && $0.month == m && $0.charge }
        let elecTotal = elec.reduce(0) { $0 + $1.amount }
        var billUnits: Double? = nil
        if elec.contains(where: { $0.units != nil }) {
            billUnits = elec.reduce(0.0) { $0 + ($1.units ?? 0) }
        }
        fm.electricityBilled = !elec.isEmpty
        var elecDetail: String
        if elec.isEmpty { elecDetail = "No bill yet" }
        else if let u = billUnits { elecDetail = "\(Money.units(u)) units" }
        else { elecDetail = elec.count == 1 ? "From the bill" : "\(elec.count) bills" }
        if elec.count > 1, billUnits != nil { elecDetail += " · \(elec.count) bills" }
        lines.append(Line(id: "elec", kind: .electricity, label: "Electricity", detail: elecDetail, amount: elecTotal))

        for s in sh where s.total != 0 {
            guard let share = s.shares[f.id] else { continue }
            lines.append(Line(id: "sh-" + s.category.rawValue, kind: .shared(s.category), label: s.category.title,
                              detail: s.detail(for: f.id), amount: share))
        }
        for b in d.bills where b.floorID == f.id && b.category != .electricity && b.month == m && b.charge {
            lines.append(Line(id: "b-" + b.id, kind: .bill(b.category), label: b.displayTitle,
                              detail: b.category.title, amount: b.amount))
        }
        for a in d.adjustments where a.floorID == f.id && a.month == m {
            let label = a.label.isEmpty ? (a.amount < 0 ? "Discount" : "Extra charge") : a.label
            lines.append(Line(id: "a-" + a.id, kind: .adjustment, label: label,
                              detail: a.amount < 0 ? "Discount" : "Extra", amount: a.amount))
        }

        fm.lines = lines
        fm.total = lines.reduce(0) { $0 + $1.amount }
        fm.payments = d.payments.filter { $0.floorID == f.id && $0.month == m }.sorted { $0.date < $1.date }
        fm.received = fm.payments.reduce(0) { $0 + $1.amount }
        fm.meter = meter(d, f, m, billed: elec.isEmpty ? nil : elecTotal, billUnits: billUnits)
        fm.status = status(fm, today: today)
        if withEarlier && f.collects { fm.earlierDue = earlier(d, f, m, today: today) }
        return fm
    }

    static func status(_ fm: FloorMonth, today: Date) -> PayStatus {
        let f = fm.floor
        if f.isOwner { return .owner }
        if f.vacant { return .vacant }
        if fm.total <= 0 { return fm.received > 0 ? .paid : .nothingDue }   // no rent set yet, or discounts cover it
        if fm.received >= fm.total { return .paid }
        if fm.received > 0 { return .partial }
        let now = Month(date: today)
        if fm.month < now { return .overdue }
        if fm.month == now && Calendar.india.component(.day, from: today) > f.dueDay { return .overdue }
        return .due
    }

    /// What is still unpaid from the months before `m` (overpayments count against it), at most 3 years back.
    static func earlier(_ d: GrihaData, _ f: Floor, _ m: Month, today: Date) -> Paise {
        var sum = 0
        var cur = max(f.since, m.adding(-36))
        while cur < m {
            let fm = floorMonth(d, f, cur, today: today, withEarlier: false)
            sum += fm.total - fm.received
            cur = cur.next
        }
        return max(0, sum)
    }

    static func reading(_ d: GrihaData, _ floorID: String, _ m: Month) -> Reading? {
        d.readings.filter { $0.floorID == floorID && $0.month == m }.max { $0.date < $1.date }
    }

    static func previousReading(_ d: GrihaData, _ f: Floor, before m: Month) -> Double? {
        let earlier = d.readings.filter { $0.floorID == f.id && $0.month < m }
        let last = earlier.max { a, b in a.month == b.month ? a.date < b.date : a.month < b.month }
        return last?.value ?? f.startReading
    }

    static func meter(_ d: GrihaData, _ f: Floor, _ m: Month, billed: Paise?, billUnits: Double?) -> MeterCheck {
        var c = MeterCheck()
        c.current = reading(d, f.id, m)?.value
        c.previous = previousReading(d, f, before: m)
        if let cur = c.current, let prev = c.previous, cur >= prev { c.meterUnits = cur - prev }
        c.billed = billed
        c.billUnits = billUnits
        let rate = d.settings.ratePerUnit
        if let u = c.meterUnits, rate > 0 {
            c.estimate = Int((u * Double(rate)).rounded()) + d.settings.fixedPerMonth
        }
        if let mu = c.meterUnits, let bu = billUnits {
            let diff = bu - mu
            c.verdict = abs(diff) <= max(2, mu * 0.03) ? .matches : .unitsDiffer(diff)
        } else if let est = c.estimate, let b = billed {
            let diff = b - est
            c.verdict = abs(diff) <= max(10_000, b / 10) ? .matches : .amountDiffers(diff)
        }
        return c
    }

    static func building(_ d: GrihaData, _ m: Month, today: Date, withEarlier: Bool = true) -> BuildingMonth {
        let sh = shared(d, m)
        let floors = d.floorsTopDown.map { floorMonth(d, $0, m, today: today, shared: sh, withEarlier: withEarlier) }
        let collecting = floors.filter { $0.floor.collects && $0.status != .notTracked }
        let billsPaid = d.bills.filter { $0.month == m }.reduce(0) { $0 + $1.amount }
        let fixedPaid = sh.filter { $0.fromFixed }.reduce(0) { $0 + $1.total }
        return BuildingMonth(
            month: m,
            floors: floors,
            shared: sh,
            sharing: sharingFloors(d).count,
            toCollect: collecting.reduce(0) { $0 + $1.total },
            received: collecting.reduce(0) { $0 + $1.received },
            pending: collecting.reduce(0) { $0 + max(0, $1.balance) },
            outgoing: billsPaid + fixedPaid,
            ownerCost: floors.filter { !$0.floor.collects && $0.status != .notTracked }.reduce(0) { $0 + $1.total })
    }

    /// One row per month of the year up to `today`'s month (later months only when they already hold data).
    static func year(_ d: GrihaData, _ y: Int, today: Date) -> [YearRow] {
        let now = Month(date: today)
        return (1...12).map { Month(y, $0) }.compactMap { m in
            let hasData = d.bills.contains { $0.month == m } || d.payments.contains { $0.month == m }
            guard m <= now || hasData else { return nil }
            let b = building(d, m, today: today, withEarlier: false)
            return YearRow(month: m, toCollect: b.toCollect, received: b.received, outgoing: b.outgoing)
        }
    }
}
