import Foundation

/// Money is kept in paise (1 rupee = 100 paise) so splits and totals always add up exactly.
typealias Paise = Int

enum Money {
    /// "₹1,24,860" or "₹250.25", with Indian digit grouping (last three digits, then pairs).
    static func format(_ p: Paise, symbol: Bool = true, decimals: Bool = false) -> String {
        let neg = p < 0
        let a = abs(p)
        var s = group(a / 100)
        if a % 100 != 0 || decimals { s += "." + String(format: "%02d", a % 100) }
        return (neg ? "−" : "") + (symbol ? "₹" : "") + s
    }

    /// 1234567 -> "12,34,567"
    static func group(_ n: Int) -> String {
        let digits = String(n)
        if digits.count <= 3 { return digits }
        let last3 = String(digits.suffix(3))
        var head = String(digits.dropLast(3))
        var parts: [String] = []
        while head.count > 2 {
            parts.insert(String(head.suffix(2)), at: 0)
            head = String(head.dropLast(2))
        }
        if !head.isEmpty { parts.insert(head, at: 0) }
        return parts.joined(separator: ",") + "," + last3
    }

    /// Short form for tight spaces: ₹26k, ₹3.2k, ₹1.2L, ₹850.
    static func short(_ p: Paise) -> String {
        let r = Double(p) / 100
        let a = abs(r)
        let sign = r < 0 ? "−" : ""
        if a >= 100_000 { return sign + "₹" + trim(a / 100_000) + "L" }
        if a >= 1000 { return sign + "₹" + trim(a / 1000) + "k" }
        return sign + "₹" + String(Int(a.rounded()))
    }

    static func trim(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// What goes back into a text field: "2400", "2400.5", "" for zero.
    static func plain(_ p: Paise) -> String {
        if p == 0 { return "" }
        let a = abs(p)
        let s = a % 100 == 0 ? String(a / 100) : String(format: "%d.%02d", a / 100, a % 100)
        return (p < 0 ? "-" : "") + s
    }

    /// Reads what people type: "2400", "2,400", "₹ 2,400.50", "Rs.2400", "2,400/-", "2.4k", "1.2L", "1 lakh".
    static func parse(_ raw: String) -> Paise? {
        var s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "\u{2212}", with: "-")
        var negative = false
        if s.hasPrefix("-") { negative = true; s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespaces)
        for p in ["₹", "inr", "rs.", "rs"] where s.hasPrefix(p) {
            s.removeFirst(p.count)
            break
        }
        s = s.replacingOccurrences(of: "/-", with: "")
        s = s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        if s.hasPrefix("-") { negative.toggle(); s.removeFirst() }
        var mult: Decimal = 1
        let suffixes: [(String, Decimal)] = [("crores", 10_000_000), ("crore", 10_000_000), ("cr", 10_000_000),
                                             ("lakhs", 100_000), ("lakh", 100_000), ("lacs", 100_000), ("lac", 100_000),
                                             ("l", 100_000), ("k", 1000)]
        for (suf, m) in suffixes where s.hasSuffix(suf) {
            s.removeLast(suf.count)
            mult = m
            break
        }
        guard !s.isEmpty, s != ".",
              s.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }),
              s.filter({ $0 == "." }).count <= 1,
              let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        var v = d * mult * 100
        var r = Decimal()
        NSDecimalRound(&r, &v, 0, .plain)
        let n = NSDecimalNumber(decimal: r).intValue
        return negative ? -n : n
    }

    /// Meter readings and units: "392", "392.5", "4,512".
    static func number(_ raw: String) -> Double? {
        let s = raw.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }) else { return nil }
        return Double(s)
    }

    static func units(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        if r == r.rounded() { return group(Int(r)) }
        let whole = Int(r)
        var frac = String(format: "%.2f", r - Double(whole)).dropFirst(1)  // ".50"
        while frac.hasSuffix("0") { frac = frac.dropLast() }
        return group(whole) + frac
    }
}

extension Calendar {
    /// Gregorian calendar on Indian time, used for every date in the app.
    static var india: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .current
        c.locale = Locale(identifier: "en_IN")
        return c
    }
}

/// A rent month, written "2026-12" in the data file.
struct Month: Hashable, Comparable, Identifiable, Codable {
    let year: Int
    let month: Int  // 1...12

    init(_ year: Int, _ month: Int) {
        let idx = year * 12 + (month - 1)
        self.year = idx >= 0 ? idx / 12 : (idx - 11) / 12
        self.month = idx - self.year * 12 + 1
    }

    init(date: Date, calendar: Calendar = .india) {
        let c = calendar.dateComponents([.year, .month], from: date)
        self.init(c.year ?? 2026, c.month ?? 1)
    }

    init?(key: String) {
        let p = key.split(separator: "-")
        guard p.count == 2, let y = Int(p[0]), let m = Int(p[1]), (1...12).contains(m) else { return nil }
        self.init(y, m)
    }

    static func current(_ now: Date = Date()) -> Month { Month(date: now) }

    var key: String { String(format: "%04d-%02d", year, month) }
    var id: String { key }

    func adding(_ n: Int) -> Month { Month(year, month + n) }
    var next: Month { adding(1) }
    var previous: Month { adding(-1) }
    func monthsUntil(_ other: Month) -> Int { (other.year - year) * 12 + (other.month - month) }

    static func < (a: Month, b: Month) -> Bool { a.year != b.year ? a.year < b.year : a.month < b.month }

    static let names = ["January", "February", "March", "April", "May", "June", "July",
                        "August", "September", "October", "November", "December"]
    var name: String { Month.names[month - 1] }
    var shortName: String { String(name.prefix(3)) }
    var title: String { "\(name) \(year)" }
    var shortTitle: String { "\(shortName) \(year)" }

    /// Noon on the given day of this month (clamped to the month's length), Indian time.
    func date(day: Int, calendar: Calendar = .india) -> Date {
        let d = min(max(1, day), days(calendar))
        return calendar.date(from: DateComponents(year: year, month: month, day: d, hour: 12)) ?? Date()
    }

    func days(_ calendar: Calendar = .india) -> Int {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let r = calendar.range(of: .day, in: .month, for: first) else { return 30 }
        return r.count
    }

    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let m = Month(key: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad month \(s)"))
        }
        self = m
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(key)
    }
}

enum Dates {
    static func short(_ d: Date) -> String { fmt("d MMM", d) }
    static func medium(_ d: Date) -> String { fmt("d MMM yyyy", d) }
    static func long(_ d: Date) -> String { fmt("d MMMM yyyy", d) }
    static func stamp(_ d: Date) -> String { fmt("yyyy-MM-dd-HHmmss", d) }
    static func day(_ d: Date) -> String { fmt("yyyy-MM-dd", d) }

    static func fmt(_ pattern: String, _ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = .india
        f.timeZone = Calendar.india.timeZone
        f.locale = Locale(identifier: "en_IN")
        f.dateFormat = pattern
        return f.string(from: d)
    }
}
