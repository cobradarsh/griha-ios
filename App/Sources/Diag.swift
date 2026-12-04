import UIKit

/// Made-up bills drawn on the phone, for the self-test and the simulator screenshots. Nothing here is real.
enum SampleBill {
    static let lines: [(String, String?, String?)] = [
        ("Bill Date: 02/12/2026", nil, nil),
        ("Account ID", "1234509876", nil),
        ("Previous Reading", "Present Reading", "Units Consumed"),
        ("4120", "4512", "392"),
        ("Energy Charges", "Rs 2,744.00", nil),
        ("Fixed Charges", "Rs 220.00", nil),
        ("Tax", "Rs 276.00", nil),
        ("Net Amount Payable", "3,240.00", nil),
        ("Due Date", "16-12-2026", nil),
    ]

    /// A flat A4 electricity bill (made up), 1240 × 1754 px.
    static func paper(title: String = "CITY ELECTRICITY SUPPLY COMPANY", tint: UIColor = UIColor(red: 0.1, green: 0.32, blue: 0.62, alpha: 1)) -> UIImage {
        let size = CGSize(width: 1240, height: 1754)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            UIColor(white: 0.98, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            tint.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 170))
            text(title, 80, 52, 44, .bold, .white)
            text("Electricity bill (sample)", 80, 112, 28, .regular, UIColor(white: 1, alpha: 0.85))
            var y: CGFloat = 260
            for (a, b, c) in lines {
                text(a, 80, y, 34, .medium, .black)
                if let b = b { text(b, 560, y, 34, .medium, .black) }
                if let c = c { text(c, 920, y, 34, .medium, .black) }
                y += 92
                UIColor(white: 0.85, alpha: 1).setFill()
                ctx.fill(CGRect(x: 80, y: y - 30, width: size.width - 160, height: 2))
            }
            text("Pay online or at any counter. Thank you.", 80, size.height - 140, 26, .regular, .darkGray)
        }
    }

    private static func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ w: UIFont.Weight, _ c: UIColor) {
        (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: w), .foregroundColor: c])
    }

    /// The paper photographed at an angle on a dark table; returns the photo and where its corners really are.
    /// The corners come from a pinhole camera (focal length 0.8 × the long side, looking through the middle)
    /// over an A4 page tilted 18° away at the top and turned 8°, so the page's real shape can be recovered.
    static func photo() -> (image: UIImage, truth: Quad) {
        let W: CGFloat = 1500, H: CGFloat = 2000
        let f = 0.8 * Double(H), cx = Double(W) / 2, cy = Double(H) / 2
        let pw = 0.210, ph = 0.297, dist = 0.43
        let ax = 18.0 * Double.pi / 180, ay = 8.0 * Double.pi / 180
        func project(_ x: Double, _ y: Double) -> CGPoint {
            let y1 = y * cos(ax), z1 = -y * sin(ax)                  // tilt: the top edge farther away
            let x2 = x * cos(ay) + z1 * sin(ay)                      // turn
            let z2 = -x * sin(ay) + z1 * cos(ay)
            let z = dist + z2
            return CGPoint(x: cx + f * x2 / z, y: cy + f * y1 / z)
        }
        let truth = Quad(tl: project(-pw / 2, -ph / 2), tr: project(pw / 2, -ph / 2),
                         br: project(pw / 2, ph / 2), bl: project(-pw / 2, ph / 2))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        let table = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: fmt).image { ctx in
            let colors = [UIColor(red: 0.20, green: 0.14, blue: 0.10, alpha: 1).cgColor,
                          UIColor(red: 0.10, green: 0.07, blue: 0.05, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: W, y: H), options: [])
            }
            for i in stride(from: 0, to: Int(W), by: 37) {   // wood grain
                UIColor(white: 0, alpha: 0.08 + 0.05 * Double(i % 3)).setFill()
                ctx.fill(CGRect(x: CGFloat(i), y: 0, width: 9, height: H))
            }
        }
        guard let paperCG = paper().cgImage, let tableCG = table.cgImage else { return (table, truth) }
        func v(_ p: CGPoint) -> CIVector { CIVector(x: p.x, y: H - p.y) }
        let warped = CIImage(cgImage: paperCG).applyingFilter("CIPerspectiveTransform", parameters: [
            "inputTopLeft": v(truth.tl), "inputTopRight": v(truth.tr),
            "inputBottomRight": v(truth.br), "inputBottomLeft": v(truth.bl),
        ])
        let out = warped.composited(over: CIImage(cgImage: tableCG))
        guard let cg = EdgeDetector.context.createCGImage(out, from: CGRect(x: 0, y: 0, width: W, height: H)) else { return (table, truth) }
        return (UIImage(cgImage: cg), truth)
    }
}

/// Test hooks. On the phone they run only while Library/Caches/griha-diag exists; in the simulator
/// GRIHA_SELFTEST=1 runs the self-test. Results go to Library/Caches/griha-selftest.log.
enum Diag {
    static var caches: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }
    static var enabled: Bool { FileManager.default.fileExists(atPath: caches.appendingPathComponent("griha-diag").path) }

    static func startIfAsked(_ store: Store) {
        if ProcessInfo.processInfo.environment["GRIHA_SELFTEST"] == "1" { selfTest(store) }
    }

    static func handle(_ parts: [String], store: Store) {
        guard enabled else { return }
        switch parts.first ?? "" {
        case "selftest": selfTest(store)
        case "state":
            let d = store.data
            write("state.log", "floors=\(d.floors.count) bills=\(d.bills.count) payments=\(d.payments.count) readings=\(d.readings.count) notes=\(d.notes.count) month=\(store.month.key) own=\(d.floors.filter { !$0.skips.isEmpty }.map { $0.id + ":" + $0.skips.map { $0.rawValue }.joined(separator: "+") }.joined(separator: ","))\n")
        case "snapshot":
            let name = String((parts.count > 1 ? parts[1] : "screen").filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(40))
            // Pictures of the screen would show the owner's records: only a building with nothing entered, or the demo.
            let d = store.data
            let empty = d.bills.isEmpty && d.payments.isEmpty && d.readings.isEmpty && d.adjustments.isEmpty && d.notes.isEmpty
                && d.floors.allSatisfy { $0.tenant.isEmpty && $0.phone.isEmpty && $0.meterID.isEmpty && ($0.rent.latest?.amount ?? 0) == 0 }
            guard empty || store.demo else {
                append("griha-snap.log", "\(name) refused: the app holds the owner's records\n")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { snapshot(name.isEmpty ? "screen" : name) }
        case "readbill":
            // A saved bill's pages read again, logging what the recogniser sees and what the reader makes of it.
            // Nothing is changed; `phone.sh pass` takes the log off the phone and deletes it here.
            let id = String((parts.count > 1 ? parts[1] : "").filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(40))
            guard !id.isEmpty, let b = store.data.bills.first(where: { $0.id == id }) else {
                if !id.isEmpty { write("griha-read-\(id).log", "no such bill\nREAD DONE\n") }
                return
            }
            let imgs = b.pages.compactMap { store.pageImage(b, $0) }
            let meters = store.meterIDs
            Task.detached(priority: .userInitiated) {
                var out = "Griha read \(id): \(imgs.count) page(s)\n"
                var lines: [String] = []
                for (n, img) in imgs.enumerated() {
                    let boxes = TextReader.boxes(img)
                    out += "page \(n + 1): \(Int(img.size.width))x\(Int(img.size.height)), tilt \(String(format: "%.4f", TextRows.skew(boxes))), \(boxes.count) boxes\n"
                    for bx in boxes {
                        let sl = bx.slope.map { String(format: "%.4f", $0) } ?? "-"
                        out += "  box x \(String(format: "%.3f", bx.x)) y \(String(format: "%.4f", bx.y)) w \(String(format: "%.3f", bx.w)) h \(String(format: "%.4f", bx.h)) slope \(sl) | \(bx.text)\n"
                    }
                    let rows = TextRows.join(boxes)
                    for r in rows { out += "  row \(r)\n" }
                    lines += rows
                }
                let g = BillReader.read(lines, meters: meters)
                out += "guess amount \(g.amount.map { Money.format($0) } ?? "-") present \(g.present.map { Money.units($0) } ?? "-")"
                out += " previous \(g.previous.map { Money.units($0) } ?? "-") units \(g.units.map { Money.units($0) } ?? "-")"
                out += " date \(g.billDate.map { Dates.medium($0) } ?? "-") vendor \(g.vendor ?? "-")"
                out += " category \(g.category?.rawValue ?? "-") meter \(g.meterMatch ?? "-")\n"
                out += "READ DONE\n"
                write("griha-read-\(id).log", out)
            }
        default: break
        }
    }

    /// The app's window as Library/Caches/griha-snap-<name>.png.
    static func snapshot(_ name: String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else {
            append("griha-snap.log", "\(name) failed: no window\n")
            return
        }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let img = UIGraphicsImageRenderer(bounds: window.bounds, format: fmt).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = caches.appendingPathComponent("griha-snap-\(name).png")
        let ok = (try? img.pngData()?.write(to: url)) != nil
        append("griha-snap.log", "\(name) \(ok ? "saved" : "failed")\n")
    }

    static func append(_ name: String, _ text: String) {
        let url = caches.appendingPathComponent(name)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static func write(_ name: String, _ text: String) {
        try? text.write(to: caches.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    static func selfTest(_ store: Store) {
        let demo = store.demo
        let meters = store.meterIDs
        let data = store.data
        DispatchQueue.global(qos: .userInitiated).async {
            var log = "Griha self-test \(Dates.stamp(Date())) iOS \(UIDevice.current.systemVersion)\n"
            var pass = 0, fail = 0
            func check(_ ok: Bool, _ what: String) {
                if ok { pass += 1 } else { fail += 1 }
                log += (ok ? "ok   " : "FAIL ") + what + "\n"
            }

            // 1. every SF Symbol the app uses exists on this iOS
            if let path = Bundle.main.path(forResource: "symbols", ofType: "txt"),
               let list = try? String(contentsOfFile: path, encoding: .utf8) {
                let names = list.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
                let missing = names.filter { UIImage(systemName: $0) == nil }
                check(missing.isEmpty, "\(names.count) symbols, missing: \(missing.joined(separator: ", "))")
            } else {
                check(false, "symbols.txt not in the app")
            }

            // 2. edges of a bill photographed at an angle
            let (photo, truth) = SampleBill.photo()
            let t0 = Date()
            let found = EdgeDetector.detect(photo)
            let err = found.map { $0.quad.error(to: truth, in: photo.size) } ?? 1
            check(found != nil && err < 0.03,
                  "edges found by \(found?.method ?? "nothing") conf \(String(format: "%.2f", found?.confidence ?? 0)), corner error \(String(format: "%.3f", err)) of the diagonal, \(Int(Date().timeIntervalSince(t0) * 1000)) ms")

            // 3. flatten it and read it
            let flat = EdgeDetector.crop(photo, quad: found?.quad ?? truth, filter: .clean)
            let shape = (found?.quad ?? truth).pageShape(in: photo.size)
            let ratio = flat.size.width / flat.size.height
            check(abs(ratio - 1240.0 / 1754.0) < 0.03,
                  "flattened page \(Int(flat.size.width))x\(Int(flat.size.height)) (\(String(format: "%.3f", ratio)), A4 is 0.707) "
                  + "shaped \(shape.perspective ? "from the perspective" : "from the sides") (the sides alone say \(String(format: "%.3f", shape.sides)))")
            if let jpg = flat.jpegData(compressionQuality: 0.8) { try? jpg.write(to: caches.appendingPathComponent("selftest-flat.jpg")) }
            let t1 = Date()
            let (g, rows) = TextReader.read([flat], meters: ["f3": "1234509876"])
            log += "  rows read: \(rows.count), \(Int(Date().timeIntervalSince(t1) * 1000)) ms\n"
            for r in rows { log += "    | \(r)\n" }
            check(g.amount == 324_000, "amount \(g.amount.map { Money.format($0) } ?? "none")")
            check(g.category == .electricity, "category \(g.category?.title ?? "none")")
            check(g.present == 4512 && g.previous == 4120, "readings \(g.previous.map { Money.units($0) } ?? "-") -> \(g.present.map { Money.units($0) } ?? "-")")
            check(g.units == 392, "units \(g.units.map { Money.units($0) } ?? "none")")
            check(g.meterMatch == "f3", "account number picks the floor (\(g.meterMatch ?? "none"))")
            check(g.billDate == BillReader.make(2026, 12, 2), "bill date \(g.billDate.map { Dates.medium($0) } ?? "none")")

            // 4. statement PDF (demo data only: never render the user's real tenants)
            if demo, let fm = Ledger.building(data, Month.current(), today: Date()).floors.first(where: { $0.floor.collects }) {
                DispatchQueue.main.sync {
                    let bills = store.bills(for: fm)
                    if let url = Statement.pdf(fm, bills: bills, store: store), let doc = CGPDFDocument(url as CFURL) {
                        check(doc.numberOfPages >= 1, "statement PDF has \(doc.numberOfPages) pages")
                        if let png = render(doc, 1) { try? png.write(to: caches.appendingPathComponent("statement-p1.png")) }
                        if doc.numberOfPages > 1, let png = render(doc, 2) { try? png.write(to: caches.appendingPathComponent("statement-p2.png")) }
                    } else {
                        check(false, "statement PDF")
                    }
                }
            }
            _ = meters
            log += "SELFTEST DONE pass=\(pass) fail=\(fail)\n"
            write("griha-selftest.log", log)
        }
    }

    static func render(_ doc: CGPDFDocument, _ n: Int) -> Data? {
        guard let page = doc.page(at: n) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let img = UIGraphicsImageRenderer(size: box.size, format: fmt).image { ctx in
            UIColor.white.setFill()
            ctx.fill(box)
            ctx.cgContext.translateBy(x: 0, y: box.height)
            ctx.cgContext.scaleBy(x: 1, y: -1)
            ctx.cgContext.drawPDFPage(page)
        }
        return img.pngData()
    }
}
