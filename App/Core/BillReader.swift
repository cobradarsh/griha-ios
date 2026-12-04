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
    var slope: Double? = nil        // the line's tilt (dy/dx, y down) when the recogniser reports it
    var mid: Double { y + h / 2 }
    var cx: Double { x + w / 2 }
}

enum TextRows {
    /// Joins boxes that sit on the same printed line, left to right, so "Net amount payable" and "3,240.00" printed
    /// in two table columns become one row. A slip photographed a little turned prints each value up to half a line
    /// off its label (the user's BESCOM slips, 2026-12-04), so every box is first levelled by the page's tilt.
    static func join(_ boxes: [TextBox]) -> [String] {
        let bs = boxes.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        let tilt = skew(bs)
        let level = bs.map { (box: $0, y: $0.mid - tilt * $0.cx) }.sorted { $0.y < $1.y }
        var rows: [[(box: TextBox, y: Double)]] = []
        for item in level {
            if let last = rows.last {
                let refY = last.map { $0.y }.reduce(0, +) / Double(last.count)
                let refH = last.map { $0.box.h }.min() ?? item.box.h
                if abs(item.y - refY) < 0.5 * min(item.box.h, refH) {
                    rows[rows.count - 1].append(item)
                    continue
                }
            }
            rows.append([item])
        }
        return rows.map { $0.map { $0.box }.sorted { $0.x < $1.x }.map { $0.text }.joined(separator: BillReader.cell) }
    }

    /// The page's tilt as dy/dx: from the recogniser's own line angles when it reports them, else from each box on
    /// the right and the nearest box wholly to its left (a value and its label). 0 when there is too little to go on.
    static func skew(_ bs: [TextBox]) -> Double {
        let angles = bs.filter { $0.w > 0.2 }.compactMap { $0.slope }
        if angles.count >= 3, let m = median(angles), abs(m) > 0.002 { return max(-0.1, min(0.1, m)) }
        var pairs: [Double] = []
        for v in bs where v.cx > 0.5 {
            let left = bs.filter { $0.x + $0.w < v.x && abs($0.mid - v.mid) < 1.5 * max($0.h, v.h) }
            guard let l = left.min(by: { abs($0.mid - v.mid) < abs($1.mid - v.mid) }) else { continue }
            let dx = v.cx - l.cx
            if dx > 0.25 { pairs.append((v.mid - l.mid) / dx) }
        }
        guard pairs.count >= 3, let m = median(pairs) else { return 0 }
        return max(-0.1, min(0.1, m))
    }

    static func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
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
        let figures = meterFigures(low)
        g.present = figures.present
        g.previous = figures.previous
        g.units = figures.units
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

    /// Where a label sits in a piece of text, forgiving what the recogniser gets wrong on thermal slips: "l" and "i"
    /// for "t" ("Unils", "Uniis", "Accounl", "Dale"), "e", "a" and "o" for each other ("Nol Payable", "Rata"), and
    /// dots, brackets and missing spaces ("Pres.Rdg.", "Consumption(Units)").
    static func find(_ key: String, in text: String) -> Range<String.Index>? {
        let words = loose(key).split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return nil }
        let t = loose(text)
        guard let r = t.range(of: words.joined(separator: #"\s*"#), options: .regularExpression) else { return nil }
        // loose() changes characters one for one, so the offsets hold in the original text
        let a = t.distance(from: t.startIndex, to: r.lowerBound), b = t.distance(from: t.startIndex, to: r.upperBound)
        return text.index(text.startIndex, offsetBy: a)..<text.index(text.startIndex, offsetBy: b)
    }

    static func loose(_ s: String) -> String {
        String(s.map { c -> Character in
            switch c {
            case "l", "i": return "t"
            case "a", "o": return "e"
            case ".", "(", ")", ":", "/", "-", "_", "[", "]": return " "
            default: return c
            }
        })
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

    /// The labels before "bill amount" say what is to be paid; "bill amount" and the bare words after it are weaker.
    static let strongAmountKeys = amountKeys.firstIndex(of: "bill amount") ?? amountKeys.count

    static func amount(_ low: [String]) -> Paise? {
        var best: (prio: Int, value: Paise)? = nil
        for (i, l) in low.enumerated() {
            let cells = l.components(separatedBy: cell)
            for (p, key) in amountKeys.enumerated() {
                if let b = best, b.prio <= p { break }
                guard let ci = cells.firstIndex(where: { find(key, in: $0) != nil }) else { continue }
                let here = cells[ci]
                // the bare words "amount" and "total" also head tax and unit rows
                if p >= amountKeys.count - 2, badTotalWords.contains(where: { here.contains($0) }) { continue }
                // "amount payable after due date", "late payment fee"
                if here.contains("after") || here.contains("late") || here.contains("before") { continue }
                guard let v = near(low, i, cells, ci, key, { money(in: $0).first })
                    .first(where: { $0 > 0 && $0 < 100_000_000 }) else { continue }
                best = (p, v)
                break
            }
        }
        if let b = best, b.prio < strongAmountKeys { return b.value }
        // BESCOM's receipt line has the payable amount right when the printed one is misread (a faded 9 read as 0)
        if let r = receiptAmount(low) { return r }
        if let b = best { return b.value }
        // No labelled total: the largest amount written with a rupee sign.
        let marked = low.flatMap { money(in: $0, markedOnly: true) }.filter { $0 > 0 && $0 < 100_000_000 }
        return marked.max()
    }

    /// BESCOM's receipt line at the foot of the slip: "<account number>#<amount>" ("1234509876#985").
    static func receiptAmount(_ low: [String]) -> Paise? {
        for l in low {
            guard let r = l.range(of: #"(?<![\d.])\d{8,13} ?# ?\d{1,7}(?:\.\d{1,2})?(?![\d.])"#, options: .regularExpression),
                  let h = l[r].firstIndex(of: "#") else { continue }
            let num = l[l.index(after: h)..<r.upperBound].trimmingCharacters(in: .whitespaces)
            if num.count > 1 && num.hasPrefix("0") { continue }
            if let v = Money.parse(num), v > 0 { return v }
        }
        return nil
    }

    /// Values that may belong to the label in cell `ci` of row `i`, most likely first: later in the same cell, then
    /// in the cells after it on the row (up to the next label); in a table (labels on one row) the same column of the
    /// row below; and for a label alone on its row, a lone value on the row just below, then just above. A slip
    /// photographed a little turned can print a value half a line off its label, onto a row of its own.
    static func near<T>(_ low: [String], _ i: Int, _ cells: [String], _ ci: Int, _ key: String,
                        _ pick: (String) -> T?) -> [T] {
        if let r = find(key, in: cells[ci]), let v = pick(String(cells[ci][r.upperBound...])) { return [v] }
        if ci + 1 < cells.count {
            for c in cells[(ci + 1)...] {
                if hasWords(c) { break }
                if let v = pick(c) { return [v] }
            }
        }
        if cells.count > 1 {
            guard i + 1 < low.count, !hasWords(low[i + 1]) else { return [] }
            let below = low[i + 1].components(separatedBy: cell)
            guard below.count == cells.count, let v = pick(below[ci]) else { return [] }
            return [v]
        }
        var out: [T] = []
        for j in [i + 1, i - 1] where j >= 0 && j < low.count && !hasWords(low[j]) {
            if let v = pick(low[j]) { out.append(v) }
        }
        return out
    }

    /// Amounts in a piece of text, in paise. Dates, times, percentages, unit counts and long reference numbers are skipped.
    static func money(in raw: String, markedOnly: Bool = false) -> [Paise] {
        // separators before dates: "1.23.456" would otherwise pass for a date (dates are never regrouped)
        var s = separators(raw)
        // a rupee sign read as a digit: "₹ 2202.00" came out as "7 2202.00" on a BESCOM slip
        s = s.replacingOccurrences(of: #"(?<![\w.,])\d\s+(?=\d[\d,]*\.\d{2}(?!\d))"#, with: "rs ", options: .regularExpression)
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
            // "070.00" is a misread (the faded top of a 9), not ₹70
            if intPart.count > 1 && intPart.hasPrefix("0") { continue }
            if !marked {
                let before = numRange.location > 0 ? ns.substring(with: NSRange(location: numRange.location - 1, length: 1)) : ""
                // "(1-2)" in "Bill Amount(1-2)" numbers the lines it adds up
                if before.rangeOfCharacter(from: .letters) != nil || before == "." || before == "/" || before == "-" || before == "(" { continue }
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
    /// The units the meter counted, as the bill states them.
    static let consumptionKeys = ["units consumed", "consumption (units)", "consumption (kwh)", "kwh consumed",
                                  "energy consumed", "total units", "consumption"]
    /// A last resort for the units, never the subsidy lines: BESCOM's "Units chargeable" is what is left after
    /// Gruha Jyothi's free units, not what the meter counted.
    static let unitKeys = ["units billed", "billed units", "units"]
    static let notUnits = ["chargeable", "entitlement", "eligible", "subsidy", "average", "free", "rate", "per unit"]
    static let constantKeys = ["meter constant", "multiplying factor", "mult factor", "constant"]

    /// The values near the first line that carries one of the labels (tried in the order given), most likely first.
    static func candidates(_ low: [String], keys: [String], maxValue: Double = 10_000_000, except: [String] = []) -> [Double] {
        for key in keys {
            for (i, l) in low.enumerated() {
                let cells = l.components(separatedBy: cell)
                guard let ci = cells.firstIndex(where: { find(key, in: $0) != nil }),
                      !except.contains(where: { find($0, in: cells[ci]) != nil }) else { continue }
                let found = near(low, i, cells, ci, key, { firstNumber($0) }).filter { $0 >= 0 && $0 < maxValue }
                if !found.isEmpty { return found }
            }
        }
        return []
    }

    static func labelled(_ low: [String], keys: [String], maxValue: Double = 10_000_000) -> Double? {
        candidates(low, keys: keys, maxValue: maxValue).first
    }

    /// Present and previous readings and the units, checked against each other: the pair whose difference is the
    /// bill's stated consumption (times the meter constant) wins over a number that merely sits next to a label.
    static func meterFigures(_ low: [String]) -> (present: Double?, previous: Double?, units: Double?) {
        let p = candidates(low, keys: presentKeys)
        let q = candidates(low, keys: previousKeys)
        let u = candidates(low, keys: consumptionKeys, maxValue: 100_000)
        let k = [1.0] + candidates(low, keys: constantKeys, maxValue: 1_000).filter { $0 > 1 && $0 == $0.rounded() }
        for a in p {
            for b in q where a > b {
                for c in u where k.contains(where: { abs(c - (a - b) * $0) < 0.5 }) { return (a, b, c) }
            }
        }
        // One reading misread by a digit ("6973" read as "5973"): the stated consumption puts it right. The present
        // reading, the one the app keeps, is trusted first.
        for a in p { for c in u { for f in k {
            let b = a - c / f
            if b >= 0, q.contains(where: { oneDigitOff($0, b) }) { return (a, b, c) }
        } } }
        for b in q { for c in u { for f in k {
            let a = b + c / f
            if p.contains(where: { oneDigitOff($0, a) }) { return (a, b, c) }
        } } }
        // nothing to check against: the closest pair, as a month's units are far fewer than the readings themselves
        let pair = p.flatMap { a in q.filter { a > $0 }.map { (a, $0) } }.min { $0.0 - $0.1 < $1.0 - $1.1 }
        let present = pair?.0 ?? p.first, previous = pair?.1 ?? q.first
        if let c = u.first { return (present, previous, c) }
        if let a = present, let b = previous, a >= b { return (present, previous, a - b) }
        return (present, previous, candidates(low, keys: unitKeys, maxValue: 100_000, except: notUnits).first)
    }

    /// Two whole numbers written with the same number of digits that differ in exactly one of them.
    static func oneDigitOff(_ x: Double, _ y: Double) -> Bool {
        guard x >= 0, y >= 0, x < 1e12, y < 1e12, x == x.rounded(), y == y.rounded() else { return false }
        let s = String(Int(x)), t = String(Int(y))
        return s.count == t.count && zip(s, t).filter { $0 != $1 }.count == 1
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
                           "statement date", "date of issue", "issue date", "bill generated on",
                           "rdng date", "reading date", "date of reading", "bill period", "billing period"]
    /// Dates that are not the bill's: due dates, and BESCOM's Gruha Jyothi registration date.
    static let notBillDates = ["due", "last date", "reg date", "registration", "gjs", "valid", "birth", "connection date"]

    static func billDate(_ low: [String]) -> Date? {
        for key in dateKeys {
            for (i, l) in low.enumerated() {
                guard let r = find(key, in: l) else { continue }
                let rest = String(l[r.upperBound...])
                // a billing period's end is the bill's date: "02/11/2026 - 02/12/2026"
                if let d = key.hasSuffix("period") ? lastDate(rest) : firstDate(rest) { return d }
                if i + 1 < low.count, let d = firstDate(low[i + 1]) { return d }
            }
        }
        for l in low where !notBillDates.contains(where: { find($0, in: l) != nil }) {
            if let d = firstDate(l) { return d }
        }
        return nil
    }

    static func lastDate(_ raw: String) -> Date? {
        let s = raw.lowercased(), ns = s as NSString
        guard let re = try? NSRegularExpression(pattern: datePattern1) else { return firstDate(raw) }
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            if let d = firstDate(ns.substring(with: m.range)) { return d }
        }
        return firstDate(raw)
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
        ("bescom", "BESCOM"), ("bangalore electricity supply", "BESCOM"), ("bengaluru electricity supply", "BESCOM"),
        ("bwssb", "BWSSB"), ("act fibernet", "ACT Fibernet"), ("airtel", "Airtel"),
        ("jiofiber", "JioFiber"), ("jio fiber", "JioFiber"), ("hathway", "Hathway"), ("bsnl", "BSNL"),
        ("excitel", "Excitel"), ("tata power", "Tata Power"), ("adani electricity", "Adani Electricity"),
        ("bses", "BSES"), ("tangedco", "TANGEDCO"), ("msedcl", "MSEDCL"), ("mahadiscom", "MSEDCL"),
        ("cesc", "CESC"), ("kseb", "KSEB"), ("tsspdcl", "TSSPDCL"), ("bbmp", "BBMP"),
    ]

    /// Companies known by the tax number on their bills: BESCOM's slips spell its name only in Kannada.
    static let gstins: [(String, String)] = [("29aaccb1412g", "BESCOM")]

    static func vendor(_ clean: [String], _ low: [String]) -> String? {
        let text = low.joined(separator: " ")
        for (k, name) in vendors where text.contains(k) { return name }
        // letters and digits only, with the recogniser's usual swaps undone (l, i -> 1; o -> 0)
        let squashed = String(text.compactMap { c -> Character? in
            guard c.isLetter || c.isNumber else { return nil }
            switch c {
            case "l", "i": return "1"
            case "o": return "0"
            default: return c
            }
        })
        for (k, name) in gstins where squashed.contains(k) { return name }
        let skip = ["bill", "invoice", "receipt", "date", "tax", "page", "statement", "customer", "account", "gstin", "gstn",
                    "details", "address", "consumer", "name"]
        for (i, l) in low.prefix(5).enumerated() {
            let letters = l.filter { $0.isLetter }.count
            guard letters >= 4, Double(letters) / Double(max(1, l.count)) > 0.6,
                  !skip.contains(where: { find($0, in: l) != nil }) else { continue }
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
