import UIKit

/// A floor's month as a message or an A4 PDF (with the month's bills after it), and single bills as PDF.
enum Statement {
    /// "split equally between 4 floors", naming any bill this floor shares with fewer: "(Wi-Fi between 3)".
    static func splitNote(_ fm: FloorMonth, _ b: BuildingMonth) -> String {
        var s = "split equally between \(b.sharing) floors"
        let other = b.shared.filter { line in
            line.shares.count != b.sharing && fm.lines.contains { $0.kind == .shared(line.category) }
        }
        if !other.isEmpty {
            s += " (" + other.map { "\($0.category.title) between \($0.shares.count)" }.joined(separator: ", ") + ")"
        }
        return s
    }

    static func text(_ fm: FloorMonth, building b: BuildingMonth) -> String {
        var s = "\(fm.floor.title) · \(fm.month.title)\n"
        if !fm.floor.tenant.isEmpty && !fm.floor.isOwner { s += "\(fm.floor.tenant)\n" }
        s += "\n"
        for l in fm.lines {
            if l.kind == .electricity && l.amount == 0 { s += "Electricity: bill awaited\n"; continue }
            if l.amount == 0 && l.kind != .rent { continue }
            s += "\(l.label): \(Money.format(l.amount))\n"
        }
        s += "\nTotal: \(Money.format(fm.total))"
        if fm.received > 0 {
            s += "\nReceived: \(Money.format(fm.received))"
            s += fm.balance > 0 ? "\nBalance: \(Money.format(fm.balance))" : "\nFully paid, thank you."
        } else if fm.floor.collects {
            s += "\nDue by \(Dates.medium(fm.month.date(day: fm.floor.dueDay)))"
        }
        if fm.shared != 0 {
            s += "\n\nShared bills are " + splitNote(fm, b)
            s += (fm.lines.contains { $0.detail.hasSuffix(", rounded") }) ? ", rounded to the rupee." : "."
        }
        return s
    }

    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)   // A4 in points

    static func pdf(_ fm: FloorMonth, bills: [Bill], store: Store) -> URL? {
        let name = "Griha \(fm.floor.title) \(fm.month.shortTitle).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let fmt = UIGraphicsPDFRendererFormat()
        fmt.documentInfo = [kCGPDFContextTitle as String: "\(fm.floor.title) · \(fm.month.title)",
                            kCGPDFContextCreator as String: "Griha"]
        let r = UIGraphicsPDFRenderer(bounds: page, format: fmt)
        let bm = store.building(fm.month)
        do {
            try r.writePDF(to: url) { ctx in
                ctx.beginPage()
                drawStatement(fm, building: bm, settings: store.data.settings, hasBills: !bills.isEmpty)
                for b in bills {
                    for (i, p) in b.pages.enumerated() {
                        guard let img = store.pageImage(b, p) else { continue }
                        ctx.beginPage()
                        let caption = "\(b.displayTitle) · \(b.category.title) · \(Money.format(b.amount))" +
                            (b.pages.count > 1 ? " · page \(i + 1) of \(b.pages.count)" : "")
                        drawImage(img, caption: caption)
                    }
                }
            }
            return url
        } catch {
            return nil
        }
    }

    static func billPDF(_ b: Bill, store: Store) -> URL? {
        let safe = b.displayTitle.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe) \(b.month.shortTitle).pdf")
        let r = UIGraphicsPDFRenderer(bounds: page)
        do {
            try r.writePDF(to: url) { ctx in
                let imgs = b.pages.compactMap { store.pageImage(b, $0) }
                if imgs.isEmpty {
                    ctx.beginPage()
                    drawBillSummary(b, store: store)
                }
                for img in imgs {
                    ctx.beginPage()
                    drawImage(img, caption: "\(b.displayTitle) · \(b.category.title) · \(Money.format(b.amount)) · \(b.month.title)")
                }
            }
            return url
        } catch {
            return nil
        }
    }

    // MARK: drawing

    static let gold = UIColor(red: 0.72, green: 0.53, blue: 0.23, alpha: 1)
    static let ink = UIColor(white: 0.1, alpha: 1)
    static let grey = UIColor(white: 0.45, alpha: 1)
    static let rule = UIColor(white: 0.85, alpha: 1)

    static func font(_ size: CGFloat, _ w: UIFont.Weight = .regular) -> UIFont { UIFont.systemFont(ofSize: size, weight: w).rounded }

    @discardableResult
    static func draw(_ s: String, _ x: CGFloat, _ y: CGFloat, _ f: UIFont, _ c: UIColor,
                     width: CGFloat = 0, right: Bool = false) -> CGFloat {
        let para = NSMutableParagraphStyle()
        para.alignment = right ? .right : .left
        para.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: c, .paragraphStyle: para]
        let w = width > 0 ? width : 500
        let ns = s as NSString
        let size = ns.boundingRect(with: CGSize(width: w, height: 1000), options: .usesLineFragmentOrigin, attributes: attrs, context: nil)
        ns.draw(in: CGRect(x: right ? x - w : x, y: y, width: w, height: ceil(size.height)), withAttributes: attrs)
        return ceil(size.height)
    }

    static func line(_ y: CGFloat, _ c: UIColor = rule, _ w: CGFloat = 0.6) {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: 48, y: y))
        p.addLine(to: CGPoint(x: page.width - 48, y: y))
        c.setStroke()
        p.lineWidth = w
        p.stroke()
    }

    static func drawHeader(_ title: String, _ subtitle: String, settings: Settings) {
        UIColor.black.setFill()
        UIRectFill(CGRect(x: 0, y: 0, width: page.width, height: 118))
        let name = settings.buildingName.isEmpty ? "GRIHA" : settings.buildingName.uppercased()
        draw(name, 48, 34, font(12, .bold), UIColor(red: 0.91, green: 0.78, blue: 0.48, alpha: 1))
        draw(title, 48, 54, font(24, .bold), .white)
        draw(subtitle, 48, 86, font(12), UIColor(white: 0.75, alpha: 1))
    }

    static func drawStatement(_ fm: FloorMonth, building bm: BuildingMonth, settings: Settings, hasBills: Bool) {
        let f = fm.floor
        drawHeader(f.isOwner ? "Your costs" : "Rent statement", "\(fm.month.title) · \(f.title) · \(f.kind)", settings: settings)
        var y: CGFloat = 146
        let right = page.width - 48
        if f.collects {
            draw("Billed to", 48, y, font(10, .semibold), grey)
            draw("Due by", right, y, font(10, .semibold), grey, width: 200, right: true)
            y += 14
            draw(f.tenant.isEmpty ? "Tenant, \(f.title)" : f.tenant, 48, y, font(15, .semibold), ink)
            draw(Dates.long(fm.month.date(day: f.dueDay)), right, y, font(15, .semibold), ink, width: 200, right: true)
            y += 34
        }
        draw("ITEM", 48, y, font(9, .bold), grey)
        draw("DETAILS", 250, y, font(9, .bold), grey)
        draw("AMOUNT", right, y, font(9, .bold), grey, width: 120, right: true)
        y += 16
        line(y)
        y += 10
        for l in fm.lines {
            let h = draw(l.label, 48, y, font(12, .medium), ink, width: 190)
            draw(l.kind == .electricity && l.amount == 0 ? "Bill awaited" : l.detail, 250, y, font(11), grey, width: 170)
            draw(Money.format(l.amount, decimals: true), right, y, font(12, .medium), ink, width: 140, right: true)
            y += max(h, 16) + 9
        }
        line(y, gold, 1.2)
        y += 12
        draw(f.isOwner ? "Your share" : "Total due", 48, y, font(15, .bold), ink)
        draw(Money.format(fm.total, decimals: true), right, y, font(18, .bold), ink, width: 200, right: true)
        y += 40
        if !fm.payments.isEmpty {
            draw("RECEIVED", 48, y, font(9, .bold), grey)
            y += 16
            line(y)
            y += 10
            for p in fm.payments {
                draw("\(Dates.medium(p.date)) · \(p.mode.title)" + (p.note.isEmpty ? "" : " · \(p.note)"), 48, y, font(12), ink, width: 360)
                draw(Money.format(p.amount, decimals: true), right, y, font(12, .medium), ink, width: 140, right: true)
                y += 24
            }
            line(y)
            y += 10
            draw(fm.balance > 0 ? "Balance" : "Fully paid", 48, y, font(14, .bold), ink)
            draw(Money.format(max(0, fm.balance), decimals: true), right, y, font(14, .bold), ink, width: 200, right: true)
            y += 36
        }
        var foot: [String] = []
        if fm.shared != 0 {
            foot.append("Shared bills are " + splitNote(fm, bm)
                        + ((fm.lines.contains { $0.detail.hasSuffix(", rounded") }) ? ", rounded to the rupee." : "."))
        }
        if !fm.electricityBilled && f.collects { foot.append("This month's electricity bill has not come yet; it will be added when it does.") }
        if hasBills { foot.append("Copies of this month's bills follow.") }
        for t in foot {
            y += draw(t, 48, y, font(10), grey, width: page.width - 96) + 6
        }
        draw("Made with Griha · \(Dates.long(Date()))", 48, page.height - 40, font(9), grey)
    }

    static func drawBillSummary(_ b: Bill, store: Store) {
        drawHeader(b.displayTitle, "\(b.category.title) · \(b.month.title)", settings: store.data.settings)
        var y: CGFloat = 150
        for (k, v) in [("Amount", Money.format(b.amount, decimals: true)), ("Charged to", store.payerName(b)),
                       ("Bill date", b.billDate.map { Dates.long($0) } ?? "—"), ("Note", b.note.isEmpty ? "—" : b.note)] {
            draw(k, 48, y, font(11), grey)
            y += draw(v, 180, y, font(13, .medium), ink, width: 360) + 12
        }
    }

    static func drawImage(_ img: UIImage, caption: String) {
        let box = CGRect(x: 30, y: 30, width: page.width - 60, height: page.height - 80)
        let s = min(box.width / img.size.width, box.height / img.size.height)
        let w = img.size.width * s, h = img.size.height * s
        img.draw(in: CGRect(x: box.midX - w / 2, y: box.minY + (box.height - h) / 2, width: w, height: h))
        draw(caption, 30, page.height - 38, font(9), grey, width: page.width - 60)
    }
}

enum Share {
    static func present(_ items: [Any]) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var top = root
        while let p = top.presentedViewController { top = p }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        top.present(vc, animated: true)
    }
}
