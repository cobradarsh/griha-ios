import UIKit

/// Made-up building for the simulator screenshots (GRIHA_DEMO=1 keeps it in Documents/Demo). Never real people.
enum DemoData {
    static func make(_ store: Store) -> GrihaData {
        let now = Month.current()
        let start = now.adding(-2)
        var d = GrihaData.fresh()
        for i in d.floors.indices { d.floors[i].since = start }
        func set(_ id: String, tenant: String, phone: String, rent: Paise, start reading: Double, meter: String) {
            guard let i = d.floors.firstIndex(where: { $0.id == id }) else { return }
            d.floors[i].tenant = tenant
            d.floors[i].phone = phone
            d.floors[i].rent = [AmountStep(from: start, amount: rent)]
            d.floors[i].startReading = reading
            d.floors[i].meterID = meter
            d.floors[i].deposit = rent * 3
        }
        set("f3", tenant: "Ravi & Anita", phone: "+91 90000 00003", rent: 2_350_000, start: 3870, meter: "1234509876")
        set("f1", tenant: "Kiran Rao", phone: "+91 90000 00001", rent: 2_100_000, start: 5120, meter: "5550001111")
        set("g", tenant: "Sana Iyer", phone: "", rent: 1_400_000, start: 2210, meter: "5550002222")
        if let i = d.floors.firstIndex(where: { $0.id == "f2" }) { d.floors[i].startReading = 6900 }

        d.settings.fixed = [
            BillCategory.wifi.rawValue: [AmountStep(from: start, amount: 119_900)],
            BillCategory.garbage.rawValue: [AmountStep(from: start, amount: 40_000)],
            BillCategory.maintenance.rawValue: [AmountStep(from: start, amount: 300_000)],
        ]
        d.settings.ratePerUnit = 800

        let units: [String: [Double]] = ["f3": [312, 298, 392], "f1": [401, 377, 455], "g": [150, 141, 162], "f2": [356, 340, 371]]
        for (k, m) in [start, start.next, now].enumerated() {
            for (id, list) in units {
                let u = list[k]
                let prev = (d.floors.first { $0.id == id }?.startReading ?? 0) + list.prefix(k).reduce(0, +)
                d.readings.append(Reading(floorID: id, month: m, value: prev + u, date: m.date(day: 2)))
                let isNow = m == now
                if isNow && id == "f1" { continue }          // the 1st floor's bill hasn't come yet
                d.bills.append(Bill(category: .electricity, floorID: id, month: m, amount: Int(u * 800) + 22_000 + (id == "f3" && isNow ? 4_400 : 0),
                                    title: "City Electricity", billDate: m.date(day: 2), units: u))
            }
            d.bills.append(Bill(category: .water, month: m, amount: [210_000, 236_000, 240_000][k], title: "Water board", billDate: m.date(day: 6)))
            d.bills.append(Bill(category: .commonPower, month: m, amount: [61_000, 58_500, 64_250][k], title: "Common meter", billDate: m.date(day: 2)))
            for (id, rent) in [("f3", 2_350_000), ("f1", 2_100_000), ("g", 1_400_000)] where m != now {
                let b = Ledger.floorMonth(d, d.floor(id)!, m, today: Date(), withEarlier: false)
                d.payments.append(Payment(floorID: id, month: m, amount: b.total, date: m.date(day: 4), mode: id == "g" ? .cash : .upi))
                _ = rent
            }
        }
        let f3now = Ledger.floorMonth(d, d.floor("f3")!, now, today: Date(), withEarlier: false)
        d.payments.append(Payment(floorID: "f3", month: now, amount: f3now.total, date: now.date(day: 3), mode: .upi, note: "UPI 4471"))
        d.payments.append(Payment(floorID: "g", month: now, amount: 1_000_000, date: now.date(day: 5), mode: .cash))

        // scanned pages for this month's 3rd floor electricity bill and the water bill
        for i in d.bills.indices where d.bills[i].month == now && (d.bills[i].floorID == "f3" || d.bills[i].category == .water) {
            let water = d.bills[i].category == .water
            let page = SampleBill.paper(title: water ? "CITY WATER BOARD" : "CITY ELECTRICITY SUPPLY COMPANY",
                                        tint: water ? UIColor(red: 0.05, green: 0.45, blue: 0.6, alpha: 1)
                                                    : UIColor(red: 0.1, green: 0.32, blue: 0.62, alpha: 1))
            let dir = store.billsDir.appendingPathComponent(d.bills[i].id, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let jpg = page.jpegData(compressionQuality: 0.8) {
                try? jpg.write(to: dir.appendingPathComponent("p1.jpg"))
                d.bills[i].pages = ["p1.jpg"]
            }
        }

        d.notes = [
            Note(text: "Geyser repair\nPlumber promised to come before the 15th. Kiran says the 1st floor geyser trips the switch.",
                 tags: ["f1"], pinned: true, created: now.date(day: 3), updated: now.date(day: 3)),
            Note(text: "Deposit\n3 months' rent held for each floor. Receipt copies are in the steel cupboard.",
                 tags: ["g", "f1", "f3"], created: start.date(day: 1), updated: start.date(day: 1)),
            Note(text: "Terrace water tank cleaning\nDue in March. Split like the other shared bills.",
                 tags: [Note.buildingTag], created: now.date(day: 1), updated: now.date(day: 1)),
            Note(text: "Ravi asked for a second parking slot\nSaid we'd talk after Diwali.",
                 tags: ["f3"], created: start.next.date(day: 12), updated: start.next.date(day: 12)),
        ]
        return d
    }
}
