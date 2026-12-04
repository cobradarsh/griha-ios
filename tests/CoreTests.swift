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
        // the base case: every floor shares every bill (the 3rd floor's own Wi-Fi is tested on its own)
        if let i = d.floors.firstIndex(where: { $0.id == "f3" }) { d.floors[i].skips = [] }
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

        // the user's building: the 3rd floor has its own Wi-Fi, so the building's Wi-Fi splits 3 ways
        var d7 = d
        let i7 = d7.floors.firstIndex { $0.id == "f3" }!
        d7.floors[i7].skips = [.wifi]
        let b7 = Ledger.building(d7, dec, today: today)
        let wifi7 = b7.shared.first { $0.category == .wifi }!
        eq(wifi7.shares.count, 3, "Wi-Fi split 3 ways")
        eq(wifi7.shares["f3"], nil, "3rd takes no Wi-Fi share")
        eq(wifi7.shares["g"], 40_000, "₹1,199 ÷ 3 -> ₹400 for a tenant")
        eq(wifi7.shares["f2"], 39_900, "landlord takes the rounding: ₹399")
        eq(wifi7.skipped, ["f3"], "3rd floor listed as having its own")
        eq(wifi7.detail(for: "g"), "₹1,199 ÷ 3, rounded", "line detail shows 3 ways")
        let f3w = b7.floors.first { $0.floor.id == "f3" }!
        eq(f3w.shared, 60_000 + 75_000, "3rd shares water and maintenance only")
        check(!f3w.lines.contains { $0.kind == .shared(.wifi) }, "no Wi-Fi line on the 3rd floor")
        eq(b7.floors.first { $0.floor.id == "g" }!.shared, 60_000 + 40_000 + 75_000, "ground's Wi-Fi share is ₹400")
        eq(b7.shared.first { $0.category == .water }!.shares.count, 4, "water still split 4 ways")
        eq(b7.sharing, 4, "the building still shares 4 ways")
        eq(Ledger.sharingFloors(d7, for: .wifi).map { $0.id }, ["g", "f1", "f2"], "Wi-Fi floors")
        eq(Ledger.ownNote(ways: 3, own: ["3rd floor"]), "Split 3 ways · 3rd floor has its own", "note for one floor")
        eq(Ledger.ownNote(ways: 2, own: ["1st floor", "3rd floor"]), "Split 2 ways · 1st floor, 3rd floor have their own",
           "note for two floors")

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

        // A BESCOM slip as the phone reads it (made-up numbers; the Kannada comes out as noise; "t" read as "l"):
        // readings and units from their own rows, not "Units chargeable" (after Gruha Jyothi's free units), and
        // the reading date, not the GJS registration date.
        let slip = BillReader.read([
            "Gnww dowa xoe0w",
            "aswa wow / ELECTRICITY BILL",
            "GSTN No: 29AACCB1412G1Z5",
            "O/o.AEE(Ele.) S99-SAMPLE NAGAR",
            "Accounl Details",
            "Wo/GJS Reg Date | 15/06/2025",
            "/Entitlement Unils | 42.0",
            "Bwa/Bill Period | 02/11/2026 - 02/12/2026",
            "Rdng. Dale | 02/12/2026",
            "Pres. Rdg. | 4812",
            "Prev. Rdg. | 4650",
            "Constanl | 1",
            "Consumplion(Unils) | 162",
            "Recorded MD | 1.0 KW",
            "Eligible for subsidy | 42.0",
            "Units chargeable | 120.0",
            "Energy Charges (Unit, Rate, Amount)",
            "162.0 | 5.8 | 939.60",
            "Net Payable | ₹ 1,234.00",
            "Due Date | 18/12/2026",
        ])
        eq(slip.present, 4812, "BESCOM present reading")
        eq(slip.previous, 4650, "BESCOM previous reading")
        eq(slip.units, 162, "consumption, not units chargeable")
        eq(slip.amount, 123_400, "net payable")
        eq(slip.billDate, BillReader.make(2026, 12, 2), "reading date, not the GJS registration date")
        eq(slip.vendor, "BESCOM", "BESCOM known by its GSTIN")
        eq(slip.category, .electricity, "electricity")

        // the same slip when the rows still come apart, each value on a row of its own above its label: the
        // readings are the pair whose difference is the stated consumption
        let apart = BillReader.read(["ELECTRICITY BILL", "4812", "Pres. Rdg.", "4650", "Prev. Rdg.", "1", "Constant",
                                     "162", "Consumption(Units)", "1.0 KW", "Recorded MD"])
        eq(apart.present, 4812, "present reading from the row above its label")
        eq(apart.previous, 4650, "previous reading from the row above its label")
        eq(apart.units, 162, "units agree with the readings, not the next row's 1.0 KW")
        let noUnits = BillReader.read(["4812", "Pres. Rdg.", "4650", "Prev. Rdg.", "1", "Constant"])
        check(noUnits.present == 4812 && noUnits.previous == 4650 && noUnits.units == 162, "without a stated consumption: the closest pair")
        check(BillReader.find("pres rdg", in: "x/pres.rdg.") != nil && BillReader.find("units", in: "unils") != nil,
              "labels found through misreads")

        // BESCOM slips as the iPhone read them (2026-12-04, made-up numbers): "Net" read as "Nel" or "Nol", the rupee
        // sign as a digit, the faded top of a 9 as 0 (the receipt line at the foot has the amount right), and the
        // previous reading off by one digit (the stated consumption puts it right)
        let s1 = BillReader.read([
            "ELECTRICITY BILL",
            "Pres. Rdg. | 5531",
            "Prev. Rdg. | 4316",
            "Conslant",
            "Consumption(Uniis) | 215",
            "Sub-Tolal-1 | 1210.40",
            "Bill Amount(1-2) | 312.40",
            "Cur.Demand Payable | 7812.40",
            "Nol Payable | 3 085.00",
            "Due Date | 18/12/2026",
            "ASD to be paid:Rs.1800 (ignore if paid)",
            "1234509876#985 | 94/12/2026 | 12",
        ])
        eq(s1.amount, 98_500, "the receipt line's amount when the payable one is misread")
        eq(s1.present, 5531, "present reading kept")
        eq(s1.previous, 5316, "previous reading put right by the consumption")
        eq(s1.units, 215, "consumption")
        let s2 = BillReader.read(["Nel Payable | 7 1840.00", "Due Date | 18/12/2026", "4.12345098761840"])
        eq(s2.amount, 184_000, "a rupee sign read as a 7")
        eq(BillReader.money(in: "3 085.00"), [], "a misread 9 is not ₹85")
        eq(BillReader.money(in: "bill amount(1-2)"), [], "no amount in (1-2)")
        eq(BillReader.money(in: "7 1,840.00"), [184_000], "rupee sign read as a digit, with a comma")
        check(BillReader.oneDigitOff(5316, 4316) && !BillReader.oneDigitOff(5316, 4317) && !BillReader.oneDigitOff(5316, 15316),
              "one digit off")
    }

    static func rowTests() {
        let rows = TextRows.join([
            TextBox(text: "3,240.00", x: 0.7, y: 0.505, w: 0.1, h: 0.02),
            TextBox(text: "Net Amount Payable", x: 0.1, y: 0.50, w: 0.3, h: 0.02),
            TextBox(text: "Due Date", x: 0.1, y: 0.55, w: 0.2, h: 0.02),
            TextBox(text: "BESCOM", x: 0.3, y: 0.1, w: 0.3, h: 0.04),
        ])
        eq(rows, ["BESCOM", "Net Amount Payable | 3,240.00", "Due Date"], "boxes joined into rows")

        // a slip photographed a little turned: each value sits 40% of a line above its label (made-up numbers)
        let labels = ["Rdng. Date", "Pres. Rdg.", "Prev. Rdg.", "Constant", "Consumption(Units)", "Recorded MD", "Net Payable"]
        let values = ["02/12/2026", "4812", "4650", "1", "162", "1.0 KW", "₹ 1,234.00"]
        var turned: [TextBox] = []
        for i in labels.indices {
            let y = 0.30 + Double(i) * 0.02
            turned.append(TextBox(text: labels[i], x: 0.05, y: y, w: 0.40, h: 0.01))
            turned.append(TextBox(text: values[i], x: 0.80, y: y - 0.008, w: 0.15, h: 0.01))
        }
        check(abs(TextRows.skew(turned) + 0.0128) < 0.001, "tilt measured from labels and their values")
        let level = TextRows.join(turned)
        eq(level.count, labels.count, "every value back on its label's row")
        eq(level[1], "Pres. Rdg. | 4812", "levelled row")
        let tg = BillReader.read(level)
        check(tg.present == 4812 && tg.previous == 4650 && tg.units == 162 && tg.amount == 123_400, "turned slip read")
        // the recogniser's own line angles, when it gives them, are used instead
        let tilted = turned.map { b -> TextBox in var c = b; c.slope = -0.0128; return c }
        eq(TextRows.join(tilted).count, labels.count, "levelled by the line angles")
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

        // a version 1 file gets the 3rd floor's own Wi-Fi once (the user's word, 2026-12-04); later files keep the choice
        let v1 = """
        {"floors":[{"id":"g","level":0},{"id":"f1","level":1},{"id":"f2","level":2,"isOwner":true},{"id":"f3","level":3}]}
        """
        let m1 = try? GrihaData.decoder.decode(GrihaData.self, from: Data(v1.utf8))
        eq(m1?.floors.first { $0.id == "f3" }?.skips, [.wifi], "version 1: the 3rd floor has its own Wi-Fi")
        eq(m1?.floors.first { $0.id == "g" }?.skips, [], "other floors share Wi-Fi")
        eq(m1?.version, 2, "now version 2")
        let v2 = """
        {"version":2,"floors":[{"id":"f3","level":3,"skips":[]}]}
        """
        let m2 = try? GrihaData.decoder.decode(GrihaData.self, from: Data(v2.utf8))
        eq(m2?.floors.first?.skips, [], "version 2 keeps the user's choice")
        eq(GrihaData.fresh(today).floors.first { $0.id == "f3" }?.skips, [.wifi], "a new building: the 3rd floor's own Wi-Fi")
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
