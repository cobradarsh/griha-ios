import Foundation

// Logic tests for App/Core, built on the Mac runner by tests/run.sh. Every name, amount and bill below is
// SYNTHETIC. Never put the user's real tenants, rents or bills in this public repo.

@main
struct CoreTests {
    static var failures = 0
    static var checks = 0

    static func check(_ ok: Bool, _ what: String, line: Int = #line) {
        checks += 1
        if ok { print("ok   \(what)") } else { failures += 1; print("FAIL \(what)  (line \(line))") }
    }

    static func eq<T: Equatable>(_ a: T, _ b: T, _ what: String, line: Int = #line) {
        check(a == b, "\(what): \(a) == \(b)", line: line)
    }

    static func main() {
        moneyTests()
        monthTests()
        splitTests()
        ledgerTests()
        meterTests()
        readerTests()
        rowTests()
        codableTests()
        zipTest()
        print("\n\(checks - failures)/\(checks) checks passed")
        exit(failures == 0 ? 0 : 1)
    }

    static func moneyTests() {
        eq(Money.format(12_486_000), "₹1,24,860", "Indian grouping")
        eq(Money.format(25_025), "₹250.25", "paise shown")
        eq(Money.format(-5_000), "−₹50", "negative")
        eq(Money.format(0), "₹0", "zero")
        eq(Money.format(100_000_000), "₹10,00,000", "ten lakh")
        eq(Money.format(123_456_789_00), "₹12,34,56,789", "crore grouping")
        eq(Money.parse("2400"), 240_000, "plain")
        eq(Money.parse("2,400"), 240_000, "comma")
        eq(Money.parse("₹ 2,400.50"), 240_050, "rupee sign and paise")
        eq(Money.parse("Rs.2400"), 240_000, "Rs. prefix")
        eq(Money.parse("2,400/-"), 240_000, "/- suffix")
        eq(Money.parse("2.4k"), 240_000, "k")
        eq(Money.parse("1.2L"), 12_000_000, "L")
        eq(Money.parse("1 lakh"), 10_000_000, "lakh")
        eq(Money.parse("-500"), -50_000, "minus")
        eq(Money.parse("abc"), nil, "words")
        eq(Money.parse(""), nil, "empty")
        eq(Money.parse("1.2.3"), nil, "two dots")
        eq(Money.short(2_600_000), "₹26k", "short k")
        eq(Money.short(320_000), "₹3.2k", "short 3.2k")
        eq(Money.short(12_000_000), "₹1.2L", "short L")
        eq(Money.short(85_000), "₹850", "short small")
        eq(Money.plain(240_050), "2400.50", "plain paise")
        eq(Money.plain(240_000), "2400", "plain whole")
        eq(Money.units(392), "392", "units whole")
        eq(Money.units(4512.5), "4,512.5", "units fraction")
        eq(Money.number("4,512"), 4512, "reading with comma")
    }

    static func monthTests() {
        eq(Month(2026, 13), Month(2027, 1), "month rolls over")
        eq(Month(2026, 1).previous, Month(2025, 12), "previous across years")
        eq(Month(2026, 12).key, "2026-12", "key")
        eq(Month(key: "2026-12"), Month(2026, 12), "parse key")
        eq(Month(key: "2026-13"), nil, "bad key")
        eq(Month(2028, 2).days(), 29, "leap February")
        eq(Month(2026, 11).monthsUntil(Month(2027, 2)), 3, "months between")
        check(Month(2026, 11) < Month(2026, 12) && Month(2026, 12) < Month(2027, 1), "ordering")
        eq(Month(2026, 12).title, "December 2026", "title")
    }

    static func splitTests() {
        let ids = ["g", "f1", "f2", "f3"]
        let s1 = Ledger.split(240_000, among: ids, owner: "f2")
        check(s1.values.allSatisfy { $0 == 60_000 }, "₹2,400 splits into four ₹600 shares")
        let s2 = Ledger.split(119_900, among: ids, owner: "f2")
        eq(s2["g"], 30_000, "tenants pay whole rupees: ₹1,199 ÷ 4 -> ₹300")
        eq(s2["f2"], 29_900, "the landlord's floor takes the rounding")
        eq(s2.values.reduce(0, +), 119_900, "rounded split adds up")
        let s3 = Ledger.split(64_250, among: ids, owner: "f2")
        eq(s3["f3"], 16_100, "₹642.50 ÷ 4 -> ₹161")
        eq(s3["f2"], 15_950, "landlord ₹159.50")
        eq(s3.values.reduce(0, +), 64_250, "paise bill split adds up")
        let s4 = Ledger.split(-10, among: ids, owner: "f2")
        eq(s4.values.reduce(0, +), -10, "refund split adds up")
        let s5 = Ledger.split(100_001, among: ids, owner: nil)
        eq(s5["g"], 25_001, "without the landlord's floor the odd paisa goes in order")
        eq(s5.values.reduce(0, +), 100_001, "paise split adds up")
        eq(Ledger.split(500, among: [], owner: nil).count, 0, "nobody to split with")
        eq(Ledger.wholeRupees(16_062.5), 16_100, "round half up")
        eq(Ledger.wholeRupees(-16_062.5), -16_100, "round half away from zero")
    }

    // A synthetic building like the user's: Ground 1BHK, 1st-3rd 2BHK, landlord on the 2nd.
    static let dec = Month(2026, 12)
    static let today = Month(2026, 12).date(day: 10)

    static func building() -> GrihaData {
        var d = GrihaData.fresh(dec.date(day: 1))
        func setRent(_ id: String, _ r: Paise) {
            let i = d.floors.firstIndex { $0.id == id }!
            d.floors[i].rent.set(r, from: dec)
        }
        setRent("g", 1_500_000)
        setRent("f1", 2_200_000)
        setRent("f3", 2_400_000)
        if let i = d.floors.firstIndex(where: { $0.id == "f3" }) { d.floors[i].startReading = 4120; d.floors[i].meterID = "1234509876" }
        d.settings.fixed[BillCategory.wifi.rawValue] = [AmountStep(from: dec, amount: 119_900)]
        d.bills = [
            Bill(category: .electricity, floorID: "f3", month: dec, amount: 324_000, units: 392),
            Bill(category: .electricity, floorID: "g", month: dec, amount: 121_050),
            Bill(category: .water, month: dec, amount: 240_000),
            Bill(category: .maintenance, month: dec, amount: 300_000),
            Bill(category: .other, month: dec, amount: 50_000, charge: false),
        ]
        d.payments = [
            Payment(floorID: "f3", month: dec, amount: 2_889_000, date: dec.date(day: 3)),
            Payment(floorID: "g", month: dec, amount: 500_000, date: dec.date(day: 4), mode: .cash),
        ]
        d.readings = [Reading(floorID: "f3", month: dec, value: 4512)]
        return d
    }

    static func ledgerTests() {
        let d = building()
        let b = Ledger.building(d, dec, today: today)
        eq(b.floors.map { $0.floor.id }, ["f3", "f2", "f1", "g"], "top floor first")
        eq(b.sharing, 4, "shared 4 ways")
        let f3 = b.floors.first { $0.floor.id == "f3" }!
        eq(f3.rent, 2_400_000, "3rd rent")
        eq(f3.electricity, 324_000, "3rd pays its electricity bill")
        eq(f3.shared, 60_000 + 30_000 + 75_000, "3rd shares water, Wi-Fi (fixed, ₹1,199 ÷ 4 rounded) and maintenance")
        eq(f3.total, 2_889_000, "3rd total")
        eq(f3.status, .paid, "3rd paid")
        let g = b.floors.first { $0.floor.id == "g" }!
        eq(g.total, 1_786_050, "ground total")
        eq(g.status, .partial, "ground part paid")
        eq(g.balance, 1_286_050, "ground balance")
        let f1 = b.floors.first { $0.floor.id == "f1" }!
        eq(f1.total, 2_365_000, "1st total without an electricity bill")
        check(!f1.electricityBilled, "1st has no electricity bill yet")
        eq(f1.status, .overdue, "1st overdue after the 5th")
        let f2 = b.floors.first { $0.floor.id == "f2" }!
        eq(f2.status, .owner, "2nd is the landlord's")
        eq(f2.rent, 0, "no rent on the landlord's floor")
        eq(f2.total, 164_900, "landlord's own share")
        eq(b.toCollect, 7_040_050, "to collect")
        eq(b.received, 3_389_000, "received")
        eq(b.pending, 3_651_050, "pending")
        eq(b.outgoing, 324_000 + 121_050 + 240_000 + 300_000 + 50_000 + 119_900, "everything paid out, record-only bill and fixed Wi-Fi included")
        eq(b.ownerCost, 164_900, "landlord cost")
        // everything charged is either collected or the landlord's own share
        let charged = 324_000 + 121_050 + 240_000 + 300_000 + 119_900
        eq(b.toCollect + b.ownerCost, 6_100_000 + charged, "rents + charged bills add up exactly")
        let water = b.shared.first { $0.category == .water }!
        eq(water.each, 60_000, "water each")
        eq(water.billCount, 1, "water from one bill")
        let wifiLine3 = f3.lines.first { $0.id == "sh-wifi" }!
        eq(wifiLine3.detail, "₹1,199 ÷ 4, rounded", "tenant's Wi-Fi line says it was rounded")
        let wifiLine2 = f2.lines.first { $0.id == "sh-wifi" }!
        eq(wifiLine2.detail, "₹1,199 less 3 × ₹300", "landlord's Wi-Fi line shows the rest")
        eq(f3.lines.first { $0.id == "sh-water" }!.detail, "₹2,400 ÷ 4", "exact split has no note")
        let wifi = b.shared.first { $0.category == .wifi }!
        check(wifi.fromFixed && wifi.total == 119_900, "Wi-Fi from the fixed monthly amount")
        let garbage = b.shared.first { $0.category == .garbage }!
        eq(garbage.total, 0, "garbage not added")

        // a Wi-Fi bill replaces the fixed amount for its month only
        var d2 = d
        let jan = dec.next
        d2.bills.append(Bill(category: .wifi, month: jan, amount: 100_000))
        let wifiJan = Ledger.shared(d2, jan).first { $0.category == .wifi }!
        check(!wifiJan.fromFixed && wifiJan.total == 100_000, "a bill beats the fixed amount")
        let wifiFeb = Ledger.shared(d2, jan.next).first { $0.category == .wifi }!
        check(wifiFeb.fromFixed && wifiFeb.total == 119_900, "fixed amount again the month after")

        // unpaid months carry into the next month's view
        let gJan = Ledger.floorMonth(d, d.floor("g")!, jan, today: today)
        eq(gJan.earlierDue, 1_286_050, "ground's December balance shows in January")
        let f1Jan = Ledger.floorMonth(d, d.floor("f1")!, jan, today: today)
        eq(f1Jan.earlierDue, 2_365_000, "1st's unpaid December shows in January")

        // months before tracking began
        let nov = Ledger.floorMonth(d, d.floor("f3")!, dec.previous, today: today)
        eq(nov.status, .notTracked, "November not tracked")
        eq(nov.total, 0, "nothing due before tracking")

        // rent change from a later month keeps earlier months
        var d3 = d
        let i3 = d3.floors.firstIndex { $0.id == "f3" }!
        d3.floors[i3].rent.set(2_500_000, from: Month(2027, 6))
        eq(d3.floors[i3].rent(at: Month(2027, 5)), 2_400_000, "old rent until May")
        eq(d3.floors[i3].rent(at: Month(2027, 6)), 2_500_000, "new rent from June")
        eq(d3.floors[i3].rent(at: dec), 2_400_000, "December unchanged")

        // a vacant floor is not collected; its share falls on the landlord
        var d4 = d
        let i1 = d4.floors.firstIndex { $0.id == "f1" }!
        d4.floors[i1].vacant = true
        let b4 = Ledger.building(d4, dec, today: today)
        eq(b4.toCollect, 2_889_000 + 1_786_050, "vacant floor not collected")
        eq(b4.ownerCost, 164_900 + 165_000, "landlord carries the vacant floor's share")
        eq(b4.floors.first { $0.floor.id == "f1" }!.status, .vacant, "vacant status")

        // a new building: nothing to pay yet, so no floor says "Due"
        let empty = Ledger.building(GrihaData.fresh(today), dec, today: today)
        check(empty.floors.allSatisfy { $0.status == ($0.floor.isOwner ? PayStatus.owner : .nothingDue) }, "new building: nothing due")

        // extra charge and discount
        var d5 = d
        d5.adjustments = [Adjustment(floorID: "f1", month: dec, label: "Plumber", amount: 80_000),
                          Adjustment(floorID: "f1", month: dec, amount: -20_000)]
        let f1b = Ledger.floorMonth(d5, d5.floor("f1")!, dec, today: today)
        eq(f1b.total, 2_365_000 + 60_000, "adjustments counted")
        eq(f1b.extras, 60_000, "extras")
        check(f1b.lines.contains { $0.label == "Discount" && $0.amount == -20_000 }, "unnamed discount labelled")

        // a floor that does not share common bills
        var d6 = d
        let ig = d6.floors.firstIndex { $0.id == "g" }!
        d6.floors[ig].sharesCommon = false
        let b6 = Ledger.building(d6, dec, today: today)
        eq(b6.sharing, 3, "split 3 ways")
        eq(b6.floors.first { $0.floor.id == "g" }!.shared, 0, "ground takes no share")
        eq(b6.shared.first { $0.category == .water }!.each, 80_000, "water ₹800 each")

        // year summary
        let rows = Ledger.year(d, 2026, today: today)
        eq(rows.count, 12, "12 months up to December")
        eq(rows.last?.toCollect, b.toCollect, "December row matches")

        // owner status before the due day
        let early = Ledger.floorMonth(d, d.floor("f1")!, dec, today: dec.date(day: 3))
        eq(early.status, .due, "1st only due before the 5th")
    }

    static func meterTests() {
        var d = building()
        let f3 = d.floor("f3")!
        var m = Ledger.floorMonth(d, f3, dec, today: today).meter
        eq(m.previous, 4120, "previous = starting reading")
        eq(m.current, 4512, "current reading")
        eq(m.meterUnits, 392, "units from the meter")
        eq(m.verdict, .matches, "bill units match the meter")

        let bi = d.bills.firstIndex { $0.floorID == "f3" }!
        d.bills[bi].units = 420
        m = Ledger.floorMonth(d, f3, dec, today: today).meter
        eq(m.verdict, .unitsDiffer(28), "units differ by 28")

        d.bills[bi].units = nil
        d.settings.ratePerUnit = 800
        m = Ledger.floorMonth(d, f3, dec, today: today).meter
        eq(m.estimate, 313_600, "estimate 392 × ₹8")
        eq(m.verdict, .matches, "₹3,240 bill close enough to ₹3,136")
        d.bills[bi].amount = 500_000
        m = Ledger.floorMonth(d, f3, dec, today: today).meter
        eq(m.verdict, .amountDiffers(500_000 - 313_600), "₹5,000 bill flagged")

        // the next month's previous reading is this month's reading
        d.readings.append(Reading(floorID: "f3", month: dec.next, value: 4800))
        m = Ledger.floorMonth(d, f3, dec.next, today: today).meter
        eq(m.previous, 4512, "previous from last month")
        eq(m.meterUnits, 288, "January units")
    }

    static let electricityBill = [
        "BANGALORE ELECTRICITY SUPPLY COMPANY LIMITED (BESCOM)",
        "Bill Date: 02/12/2026",
        "Account ID | 1234509876",
        "Previous Reading | Present Reading | Units Consumed",
        "4120 | 4512 | 392",
        "Energy Charges | Rs 2,744.00",
        "Fixed Charges | Rs 220.00",
        "Tax | Rs 276.00",
        "Net Amount Payable | 3,240.00",
        "Due Date | 16-12-2026",
        "Amount payable after due date | 3,290.00",
    ]

    static func readerTests() {
        let e = BillReader.read(electricityBill, meters: ["f3": "1234509876", "g": "5550001111"])
        eq(e.category, .electricity, "electricity bill")
        eq(e.amount, 324_000, "net amount payable, not the late amount")
        eq(e.vendor, "BESCOM", "vendor")
        eq(e.billDate, BillReader.make(2026, 12, 2), "bill date")
        eq(e.previous, 4120, "previous reading from the table")
        eq(e.present, 4512, "present reading from the table")
        eq(e.units, 392, "units from the table")
        eq(e.meterMatch, "f3", "account number names the floor")

        let w = BillReader.read([
            "BWSSB",
            "Water Supply and Sewerage Board",
            "Bill dt. 28-Nov-2026",
            "Consumption (KL) | 18",
            "Water charges | 1,980.00",
            "Sanitary charges | 420.00",
            "Total Due | Rs. 2,400.00",
        ])
        eq(w.category, .water, "water bill")
        eq(w.amount, 240_000, "water total due")
        eq(w.billDate, BillReader.make(2026, 11, 28), "water bill date with month name")

        let n = BillReader.read([
            "ACT Fibernet",
            "Invoice Date 01 Dec 2026",
            "Plan: 150 Mbps Unlimited",
            "Total Amount | ₹1,179.82",
        ])
        eq(n.category, .wifi, "broadband bill")
        eq(n.amount, 117_982, "broadband total with paise")
        eq(n.vendor, "ACT Fibernet", "broadband vendor")
        eq(n.billDate, BillReader.make(2026, 12, 1), "invoice date")

        let m = BillReader.read([
            "Green Meadows Residents Association",
            "Receipt",
            "Maintenance charges for November 2026",
            "Amount Rs. 3000/-",
        ])
        eq(m.category, .maintenance, "maintenance receipt")
        eq(m.amount, 300_000, "Rs. 3000/-")
        eq(m.vendor, "Green Meadows Residents Association", "receipt vendor")
        eq(m.billDate, nil, "no date on the receipt")

        let one = BillReader.read(["Net Amount Payable Rs.3,240.00 Due 16-12-2026"])
        eq(one.amount, 324_000, "amount on one line next to a date")

        let loose = BillReader.read(["Thank you", "Rs. 450", "Rs 1,200.50"])
        eq(loose.amount, 120_050, "largest marked amount when nothing is labelled")
        let none = BillReader.read(["hello there"])
        check(none.amount == nil && none.category == nil && none.billDate == nil, "nothing found in plain words")

        eq(BillReader.money(in: "rs 12,450.00 on 02/12/2026 at 10:30, 18%"), [1_245_000], "dates, times and percents skipped")
        eq(BillReader.firstDate("due on 5 Jan 27"), BillReader.make(2027, 1, 5), "two-digit year")
        eq(BillReader.firstDate("31/02/2026"), nil, "impossible date")

        // the iPhone (iOS 16.5) read the sample bill's "3,240.00" as "3.240.00" (2026-12-04)
        let phone = BillReader.read([
            "CITY ELECTRICITY SUPPLY COMPANY", "Electricity bill (sample)", "Bill Date: 02/12/2026",
            "Account ID | 1234509876", "Previous Reading | Present Reading | Units Consumed", "4120 | 4512 | 392",
            "Energy Charges | Rs 2,744.00", "Fixed Charges | Rs 220.00", "Tax | Rs 276.00",
            "Net Amount Payable | 3.240.00", "Due Date | 16-12-2026", "Pay online or at any counter. Thank you.",
        ])
        eq(phone.amount, 324_000, "amount read with full stops for commas")
        eq(phone.present, 4512, "readings still read on that bill")
        eq(BillReader.money(in: "rs.3.240.00"), [324_000], "rs. then a dotted amount")
        eq(BillReader.money(in: "total 1.23.456.50"), [12_345_650], "Indian grouping read with full stops")
        eq(BillReader.money(in: "total 3,240,00"), [324_000], "decimal point read as a comma")
        eq(BillReader.money(in: "rs 3.240"), [324_000], "a full stop before three digits groups thousands")
        eq(BillReader.money(in: "bill date 02.12.2026 amount 3.240.00"), [324_000], "dotted date still skipped")
        eq(BillReader.separators("16.12.26 1.12.26 02.12.2026 10.30"), "16.12.26 1.12.26 02.12.2026 10.30", "dates never regrouped")
        eq(BillReader.money(in: "rs 1,00,000 and rs 2,744.00"), [10_000_000, 274_400], "correct amounts unchanged")
        eq(BillReader.separators("2026.12.02 v1.2.3 192.168.1.1 4512.000 0.500 12.5"),
           "2026.12.02 v1.2.3 192.168.1.1 4512.000 0.500 12.5", "dates, versions, addresses, long decimals, 0. left alone")
        eq(BillReader.firstNumber("4.512"), 4.512, "a reading keeps a lone full stop")
        eq(BillReader.firstNumber("4.512.00"), 4512, "a reading whose comma was read as a full stop")
    }

    static func rowTests() {
        let rows = TextRows.join([
            TextBox(text: "3,240.00", x: 0.7, y: 0.505, w: 0.1, h: 0.02),
            TextBox(text: "Net Amount Payable", x: 0.1, y: 0.50, w: 0.3, h: 0.02),
            TextBox(text: "Due Date", x: 0.1, y: 0.55, w: 0.2, h: 0.02),
            TextBox(text: "BESCOM", x: 0.3, y: 0.1, w: 0.3, h: 0.04),
        ])
        eq(rows, ["BESCOM", "Net Amount Payable | 3,240.00", "Due Date"], "boxes joined into rows")
    }

    static func codableTests() {
        let d = building()
        guard let data = try? GrihaData.encoder.encode(d),
              let back = try? GrihaData.decoder.decode(GrihaData.self, from: data) else {
            check(false, "round trip"); return
        }
        eq(back.bills.count, d.bills.count, "bills survive a round trip")
        eq(back.floors, d.floors, "floors survive a round trip")
        eq(Ledger.building(back, dec, today: today), Ledger.building(d, dec, today: today), "same totals after reload")

        // an old or damaged file: missing fields get defaults, a broken bill is dropped, unknown categories become Other
        let json = """
        {"floors":[{"id":"g","level":0},{"id":"f1"}],
         "bills":[{"id":"a","month":"2026-12","amount":100,"category":"solar"},{"id":"b","month":"bad"},{"month":"2026-12"}],
         "notes":[{"text":"Hi","tags":["g"]}],
         "settings":{"faceID":true}}
        """
        guard let old = try? GrihaData.decoder.decode(GrihaData.self, from: Data(json.utf8)) else {
            check(false, "tolerant decode"); return
        }
        eq(old.floors.count, 2, "floors kept")
        eq(old.floors[1].level, 0, "missing level defaults")
        eq(old.bills.count, 1, "damaged bills dropped")
        eq(old.bills.first?.category, .other, "unknown category becomes Other")
        eq(old.notes.first?.tags, ["g"], "note tags")
        eq(old.settings.faceID, true, "settings kept")
        eq(old.settings.ratePerUnit, 0, "missing setting defaults")
    }

    static func zipTest() {
        let url = URL(fileURLWithPath: "build-tests/test.zip")
        guard let z = ZipWriter(url: url) else { check(false, "zip opens"); return }
        z.add("griha.json", Data("{\"version\":1}".utf8))
        z.add("Bills/abc/p1.jpg", Data((0..<5000).map { UInt8($0 % 251) }))
        z.finish()
        check(FileManager.default.fileExists(atPath: url.path), "zip written (run.sh checks it with unzip -t)")
        eq(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926, "CRC-32 check value")
    }
}
