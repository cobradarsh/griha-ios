import Foundation

/// What a scanned bill seems to say. Every field is a suggestion the user confirms before saving.
struct BillGuess: Hashable {
    var category: BillCategory? = nil
    var amount: Paise? = nil
    var vendor: String? = nil
    var billDate: Date? = nil
    var units: Double? = nil
    var present: Double? = nil      // present meter reading
    var previous: Double? = nil     // previous meter reading
    var meterMatch: String? = nil   // floor id (or "common") whose meter/account number appears on the bill

    var isEmpty: Bool { category == nil && amount == nil && vendor == nil && billDate == nil && units == nil }
}

/// A piece of recognised text with its box (0...1, top-left origin), used to put table rows back together.
struct TextBox: Hashable {
    var text: String
    var x: Double, y: Double, w: Double, h: Double
}

enum TextRows {
    /// Joins boxes that sit on the same line, left to right, so "Net amount payable" and "3,240.00" printed in two
    /// table columns become one row.
    static func join(_ boxes: [TextBox]) -> [String] {
        let sorted = boxes.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { ($0.y + $0.h / 2) < ($1.y + $1.h / 2) }
        var rows: [[TextBox]] = []
        for b in sorted {
            let mid = b.y + b.h / 2
            if let last = rows.last, let ref = last.first {
                let refMid = ref.y + ref.h / 2
                if abs(mid - refMid) < 0.5 * min(b.h, ref.h) {
                    rows[rows.count - 1].append(b)
                    continue
                }
            }
            rows.append([b])
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map { $0.text }.joined(separator: BillReader.cell) }
    }
}

enum BillReader {
    static func read(_ lines: [String], meters: [String: String] = [:]) -> BillGuess {
        let clean = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let low = clean.map { normalise($0) }
        var g = BillGuess()
        g.category = category(low)
        g.amount = amount(low)
        g.vendor = vendor(clean, low)
        g.billDate = billDate(low)
        g.present = labelled(low, keys: presentKeys)
        g.previous = labelled(low, keys: previousKeys)
        g.units = labelled(low, keys: unitKeys, maxValue: 100_000)
        if g.units == nil, let p = g.present, let q = g.previous, p >= q { g.units = p - q }
        g.meterMatch = meter(low, meters)
        return g
    }

    /// Separator between the cells of one printed row (see TextRows.join).
    static let cell = " | "

    static func normalise(_ s: String) -> String {
        var t = s.lowercased()
        t = t.replacingOccurrences(of: "₹", with: " rs ")
        t = t.replacingOccurrences(of: "\t", with: " ")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        return t.trimmingCharacters(in: .whitespaces)
    }

    // MARK: category

    static let categoryWords: [(BillCategory, String, Int)] = [
        (.electricity, "bescom", 3), (.electricity, "electricity", 2), (.electricity, "kwh", 3),
        (.electricity, "energy charge", 3), (.electricity, "power supply", 2), (.electricity, "units consumed", 2),
        (.electricity, "meter reading", 1), (.electricity, "fixed charge", 1), (.electricity, "tangedco", 3),
        (.electricity, "msedcl", 3), (.electricity, "tata power", 3), (.electricity, "adani electricity", 3),
        (.electricity, "bses", 3), (.electricity, "cesc", 3), (.electricity, "kseb", 3), (.electricity, "tsspdcl", 3),
        (.electricity, "discom", 2), (.electricity, "electric", 1),
        (.water, "bwssb", 3), (.water, "water supply", 3), (.water, "water charge", 3), (.water, "water bill", 3),
        (.water, "sewerage", 2), (.water, "sanitary", 1), (.water, "water tanker", 3), (.water, "water", 1),
        (.wifi, "broadband", 3), (.wifi, "fibernet", 3), (.wifi, "fiber", 1), (.wifi, "internet", 2),
        (.wifi, "wi-fi", 3), (.wifi, "wifi", 3), (.wifi, "mbps", 3), (.wifi, "data usage", 2), (.wifi, "airtel", 1),
        (.wifi, "jio", 1), (.wifi, "hathway", 3), (.wifi, "excitel", 3), (.wifi, "bsnl", 1), (.wifi, "plan", 1),
        (.garbage, "garbage", 3), (.garbage, "solid waste", 3), (.garbage, "waste collection", 3), (.garbage, "swm", 2),
        (.garbage, "waste", 1),
        (.maintenance, "maintenance", 3), (.maintenance, "association", 2), (.maintenance, "society", 1),
        (.maintenance, "housekeeping", 2), (.maintenance, "security charge", 2), (.maintenance, "lift", 1),
        (.maintenance, "amc", 1), (.maintenance, "repair", 1),
    ]

    static func category(_ low: [String]) -> BillCategory? {
        let text = low.joined(separator: " \n ")
        var score: [BillCategory: Int] = [:]
        for (c, word, w) in categoryWords where text.contains(word) { score[c, default: 0] += w }
        guard let best = score.max(by: { $0.value == $1.value ? order($0.key) > order($1.key) : $0.value < $1.value }),
              best.value >= 2 else { return nil }
        return best.key
    }

    private static func order(_ c: BillCategory) -> Int { BillCategory.allCases.firstIndex(of: c) ?? 99 }

    // MARK: amount

    static let amountKeys: [String] = [
        "net amount payable", "total amount payable", "amount payable", "net payable", "total payable",
        "payable amount", "amount to be paid", "pay this amount", "net amount due", "total amount due", "amount due",
        "total due", "bill amount", "net amount", "grand total", "invoice total", "total amount", "balance due",
        "amount", "total",
    ]

    static let badTotalWords = ["unit", "kwh", "tax", "gst", "consum", "sub", "paid", "previous", "arrear", "rebate",
                                "discount", "rate", "charges"]

    static func amount(_ low: [String]) -> Paise? {
        var best: (prio: Int, value: Paise)? = nil
        for (i, l) in low.enumerated() {
            let cells = l.components(separatedBy: cell)
            for (p, key) in amountKeys.enumerated() {
                if let b = best, b.prio <= p { break }
                guard let ci = cells.firstIndex(where: { $0.contains(key) }) else { continue }
                let here = cells[ci]
                // the bare words "amount" and "total" also head tax and unit rows
                if p >= amountKeys.count - 2, badTotalWords.contains(where: { here.contains($0) }) { continue }
                // "amount payable after due date", "late payment fee"
                if here.contains("after") || here.contains("late") || here.contains("before") { continue }
                let next = i + 1 < low.count ? low[i + 1] : nil
                guard let v = value(cells, ci, key, next, { money(in: $0).first }), v > 0, v < 100_000_000 else { continue }
                best = (p, v)
                break
            }
        }
        if let b = best { return b.value }
        // No labelled total: the largest amount written with a rupee sign.
        let marked = low.flatMap { money(in: $0, markedOnly: true) }.filter { $0 > 0 && $0 < 100_000_000 }
        return marked.max()
    }

    /// The value for a label in cell `ci`: later in the same cell, then in the cells after it on the row (up to the
    /// next label), then in the same column of the row below (table layout: labels on one row, values under them).
    static func value<T>(_ cells: [String], _ ci: Int, _ key: String, _ next: String?, _ pick: (String) -> T?) -> T? {
        if let r = cells[ci].range(of: key), let v = pick(String(cells[ci][r.upperBound...])) { return v }
        if ci + 1 < cells.count {
            for c in cells[(ci + 1)...] {
                if hasWords(c) { break }
                if let v = pick(c) { return v }
            }
        }
        guard let next = next, !hasWords(next) else { return nil }
        let below = next.components(separatedBy: cell)
        if below.count == cells.count { return pick(below[ci]) }
        if cells.count == 1 { return pick(next) }
        return nil
    }

    /// Amounts in a piece of text, in paise. Dates, times, percentages, unit counts and long reference numbers are skipped.
    static func money(in raw: String, markedOnly: Bool = false) -> [Paise] {
        // separators before dates: "1.23.456" would otherwise pass for a date (dates are never regrouped)
        var s = separators(raw)
        for p in [datePattern1, datePattern2, datePattern3, #"\b\d{1,2}:\d{2}(:\d{2})?\b"#] {
            s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression)
        }
        let pattern = #"(rs\.?|inr|₹)?\s*((?:\d{1,3}(?:,\d{2,3})+|\d+)(?:\.\d{1,2})?)(?![\d,]*\d)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        var out: [Paise] = []
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let marked = m.range(at: 1).location != NSNotFound
            if markedOnly && !marked { continue }
            let numRange = m.range(at: 2)
            let num = ns.substring(with: numRange)
            let intPart = num.split(separator: ".").first.map { $0.replacingOccurrences(of: ",", with: "") } ?? ""
            if intPart.count > 7 { continue }
            if !marked {
                let before = numRange.location > 0 ? ns.substring(with: NSRange(location: numRange.location - 1, length: 1)) : ""
                if before.rangeOfCharacter(from: .letters) != nil || before == "." || before == "/" || before == "-" { continue }
            }
            let after = ns.substring(from: numRange.location + numRange.length).trimmingCharacters(in: .whitespaces)
            if after.hasPrefix("%") || after.hasPrefix("unit") || after.hasPrefix("kwh") || after.hasPrefix("kl") ||
               after.hasPrefix("days") || after.hasPrefix("mbps") || after.hasPrefix("gb") { continue }
            if let v = Money.parse(num) { out.append(v) }
        }
        return out
    }

    /// OCR often swaps a comma and a full stop: the iPhone read "3,240.00" as "3.240.00". Such numbers are rewritten
    /// as "3,240.00": the last separator is the decimal point when one or two digits follow it, and every other one
    /// groups digits. Numbers that fit neither Indian nor Western grouping (dates, versions, addresses) and numbers
    /// starting "0." are left alone. With `loneDot` false, "4.512" stays a decimal (a meter reading).
    static func separators(_ s: String, loneDot: Bool = true) -> String {
        guard let re = try? NSRegularExpression(pattern: #"(?<![\d,])(?<!\d\.)\d+(?:[.,]\d+)+"#) else { return s }
        var out = s
        // last match first, so the ranges of the earlier ones stay valid
        for m in re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).reversed() {
            guard let r = Range(m.range, in: out), let fixed = regroup(String(out[r]), loneDot: loneDot) else { continue }
            out.replaceSubrange(r, with: fixed)
        }
        return out
    }

    private static func regroup(_ t: String, loneDot: Bool) -> String? {
        var groups = t.split(whereSeparator: { $0 == "." || $0 == "," }).map(String.init)
        guard groups.count >= 2, let last = groups.last else { return nil }
        var decimals = ""
        if last.count <= 2 {
            decimals = "." + groups.removeLast()
        } else if last.count != 3 || (!loneDot && groups.count == 2 && !t.contains(",")) {
            return nil
        }
        if groups.count > 1 {
            guard let first = groups.first, (1...3).contains(first.count), !first.hasPrefix("0"),
                  groups.last?.count == 3,
                  groups.dropFirst().dropLast().allSatisfy({ $0.count == 2 || $0.count == 3 }) else { return nil }
        }
        return groups.joined(separator: ",") + decimals
    }

    private static func hasWords(_ s: String) -> Bool {
        let letters = s.replacingOccurrences(of: "rs", with: "").replacingOccurrences(of: "inr", with: "")
            .replacingOccurrences(of: "kwh", with: "").replacingOccurrences(of: "units", with: "")
        return letters.range(of: "[a-z]{3,}", options: .regularExpression) != nil
    }

    // MARK: readings and units

    static let presentKeys = ["present reading", "current reading", "present rdg", "pres rdg", "pres. rdg", "curr reading",
                              "curr. reading", "closing reading", "final reading", "present read"]
    static let previousKeys = ["previous reading", "prev reading", "prev. reading", "previous rdg", "prev rdg", "prev. rdg",
                               "past reading", "opening reading", "initial reading", "previous read"]
    static let unitKeys = ["units consumed", "consumption (units)", "units billed", "total units", "kwh consumed",
                           "energy consumed", "consumption", "units"]

    static func labelled(_ low: [String], keys: [String], maxValue: Double = 10_000_000) -> Double? {
        for key in keys {
            for (i, l) in low.enumerated() {
                let cells = l.components(separatedBy: cell)
                guard let ci = cells.firstIndex(where: { $0.contains(key) }) else { continue }
                let next = i + 1 < low.count ? low[i + 1] : nil
                if let v = value(cells, ci, key, next, { firstNumber($0) }), v >= 0, v < maxValue { return v }
            }
        }
        return nil
    }

    static func firstNumber(_ raw: String) -> Double? {
        var s = separators(raw, loneDot: false)
        for p in [datePattern1, datePattern2, datePattern3] { s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression) }
        guard let r = s.range(of: #"\d{1,3}(,\d{2,3})+(\.\d+)?|\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        return Money.number(String(s[r]))
    }

    // MARK: date

    static let datePattern1 = #"\b\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}\b"#
    static let datePattern2 = #"\b\d{1,2}[-/ .]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[-/ .,]*\d{2,4}\b"#
    static let datePattern3 = #"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* \d{1,2},? \d{4}\b"#
    static let dateKeys = ["bill date", "billing date", "date of bill", "bill dt", "invoice date", "bill issue date",
                           "statement date", "date of issue", "issue date", "bill generated on"]

    static func billDate(_ low: [String]) -> Date? {
        for key in dateKeys {
            for (i, l) in low.enumerated() {
                guard let r = l.range(of: key) else { continue }
                if let d = firstDate(String(l[r.upperBound...])) { return d }
                if i + 1 < low.count, let d = firstDate(low[i + 1]) { return d }
            }
        }
        for l in low where !l.contains("due") && !l.contains("last date") {
            if let d = firstDate(l) { return d }
        }
        return nil
    }

    static let monthWords = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func firstDate(_ raw: String) -> Date? {
        let s = raw.lowercased()
        var candidates: [(Int, Date)] = []
        if let r = s.range(of: datePattern1, options: .regularExpression) {
            let p = s[r].split(whereSeparator: { "-/.".contains($0) }).compactMap { Int($0) }
            if p.count == 3, let d = make(p[2], p[1], p[0]) { candidates.append((s.distance(from: s.startIndex, to: r.lowerBound), d)) }
        }
        if let r = s.range(of: datePattern2, options: .regularExpression) {
            let t = String(s[r])
            let nums = t.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
            if nums.count >= 2, let mi = monthWords.firstIndex(where: { t.contains($0) }), let d = make(nums[nums.count - 1], mi + 1, nums[0]) {
                candidates.append((s.distance(from: s.startIndex, to: r.lowerBound), d))
            }
        }
        if let r = s.range(of: datePattern3, options: .regularExpression) {
            let t = String(s[r])
            let nums = t.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
            if nums.count >= 2, let mi = monthWords.firstIndex(where: { t.hasPrefix($0) }), let d = make(nums[nums.count - 1], mi + 1, nums[0]) {
                candidates.append((s.distance(from: s.startIndex, to: r.lowerBound), d))
            }
        }
        return candidates.min { $0.0 < $1.0 }?.1
    }

    static func make(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        let y = year < 100 ? 2000 + year : year
        guard (2000...2100).contains(y), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let cal = Calendar.india
        guard let d = cal.date(from: DateComponents(year: y, month: month, day: day, hour: 12)),
              cal.component(.day, from: d) == day else { return nil }
        return d
    }

    // MARK: vendor and meter

    static let vendors: [(String, String)] = [
        ("bescom", "BESCOM"), ("bwssb", "BWSSB"), ("act fibernet", "ACT Fibernet"), ("airtel", "Airtel"),
        ("jiofiber", "JioFiber"), ("jio fiber", "JioFiber"), ("hathway", "Hathway"), ("bsnl", "BSNL"),
        ("excitel", "Excitel"), ("tata power", "Tata Power"), ("adani electricity", "Adani Electricity"),
        ("bses", "BSES"), ("tangedco", "TANGEDCO"), ("msedcl", "MSEDCL"), ("mahadiscom", "MSEDCL"),
        ("cesc", "CESC"), ("kseb", "KSEB"), ("tsspdcl", "TSSPDCL"), ("bbmp", "BBMP"),
    ]

    static func vendor(_ clean: [String], _ low: [String]) -> String? {
        let text = low.joined(separator: " ")
        for (k, name) in vendors where text.contains(k) { return name }
        let skip = ["bill", "invoice", "receipt", "date", "tax", "page", "statement", "customer", "account", "gstin"]
        for (i, l) in low.prefix(5).enumerated() {
            let letters = l.filter { $0.isLetter }.count
            guard letters >= 4, Double(letters) / Double(max(1, l.count)) > 0.6,
                  !skip.contains(where: { l.contains($0) }) else { continue }
            let s = clean[i].components(separatedBy: cell).first?.trimmingCharacters(in: .whitespaces) ?? clean[i]
            return s.count > 44 ? String(s.prefix(44)) : s
        }
        return nil
    }

    static func meter(_ low: [String], _ meters: [String: String]) -> String? {
        let text = String(low.joined().filter { $0.isLetter || $0.isNumber })
        for (id, raw) in meters.sorted(by: { $0.key < $1.key }) {
            let n = String(raw.lowercased().filter { $0.isLetter || $0.isNumber })
            if n.count >= 4 && text.contains(n) { return id }
        }
        return nil
    }
}
