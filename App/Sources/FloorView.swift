import SwiftUI

enum FloorSheet: Identifiable {
    case payment(Payment?)
    case reading
    case adjustment(Adjustment?)
    case note(Note)

    var id: String {
        switch self {
        case .payment(let p): return "pay-" + (p?.id ?? "new")
        case .reading: return "reading"
        case .adjustment(let a): return "adj-" + (a?.id ?? "new")
        case .note(let n): return "note-" + n.id
        }
    }
}

struct FloorView: View {
    let floorID: String
    @EnvironmentObject var store: Store
    @State private var sheet: FloorSheet?
    @State private var sharing = false

    var body: some View {
        Group {
            if let fm = store.floorMonth(floorID, store.month) {
                content(fm)
            } else {
                Text("This floor is no longer in Setup.").foregroundStyle(Theme.dim)
            }
        }
        .screen()
        .navigationTitle(store.floor(floorID)?.title ?? "Floor")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet) { s in sheetView(s) }
    }

    @ViewBuilder
    private func content(_ fm: FloorMonth) -> some View {
        ScrollViewReader { proxy in content(fm, proxy) }
    }

    private func content(_ fm: FloorMonth, _ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                FloorHeader(fm: fm)
                MonthSwitcher(month: $store.month)
                if fm.status == .notTracked {
                    Card {
                        Text("Before tracking began").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("Griha tracks this floor from \(fm.floor.since.title). Change it in Setup to add earlier months.")
                            .font(.system(size: 14)).foregroundStyle(Theme.dim)
                    }
                } else {
                    if fm.earlierDue > 0 { earlierCard(fm) }
                    breakdown(fm)
                    if fm.floor.collects { payments(fm) }
                    MeterCard(fm: fm) { sheet = .reading }
                    actions(fm)
                    billsStrip(fm)
                    notes(fm)
                }
                ShotsEnd()
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .shotsScroll(proxy)
    }

    private func earlierCard(_ fm: FloorMonth) -> some View {
        Card(stroke: Theme.red.opacity(0.4)) {
            HStack(spacing: 12) {
                Glyph(symbol: "exclamationmark.triangle.fill", color: Theme.red, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Money.format(fm.earlierDue)) unpaid from earlier months")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("Not included in this month's total.").font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
        }
    }

    private func breakdown(_ fm: FloorMonth) -> some View {
        Card {
            SectionTitle(text: fm.floor.isOwner ? "Your costs · \(fm.month.shortTitle)" : "This month · \(fm.month.shortTitle)")
            ForEach(fm.lines) { l in lineButton(l) }
            Hairline()
            HStack {
                Text(fm.floor.isOwner ? "Your share" : "Total due").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text(Money.format(fm.total)).font(Theme.num(26, .bold)).monospacedDigit().foregroundStyle(Theme.goldFill)
            }
            if fm.floor.collects {
                Button { sheet = .adjustment(nil) } label: {
                    Label("Add a charge or discount", systemImage: "plus.circle.fill")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.gold)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func lineButton(_ l: Line) -> some View {
        if let a = adjustment(for: l) {
            Button { sheet = .adjustment(a) } label: { lineRow(l) }.buttonStyle(.plain)
        } else {
            lineRow(l)
        }
    }

    private func adjustment(for l: Line) -> Adjustment? {
        guard case .adjustment = l.kind else { return nil }
        return store.data.adjustments.first { "a-" + $0.id == l.id }
    }

    private func lineRow(_ l: Line) -> some View {
        let (symbol, color) = style(l.kind)
        return Row(label: l.label, detail: l.detail, value: Money.format(l.amount), symbol: symbol, color: color)
            .opacity(l.kind == .electricity && l.amount == 0 ? 0.6 : 1)
            .contentShape(Rectangle())
    }

    private func style(_ k: Line.Kind) -> (String, Color) {
        switch k {
        case .rent: return ("key.fill", Theme.gold)
        case .electricity: return (BillCategory.electricity.glyph, BillCategory.electricity.color)
        case .shared(let c), .bill(let c): return (c.glyph, c.color)
        case .adjustment: return ("plusminus", Theme.dim)
        }
    }

    private func payments(_ fm: FloorMonth) -> some View {
        Card {
            SectionTitle(text: "Received", trailing: fm.payments.isEmpty ? nil : "\(fm.payments.count) payment\(fm.payments.count == 1 ? "" : "s")")
            ForEach(fm.payments) { p in
                Button { sheet = .payment(p) } label: {
                    Row(label: p.mode.title, detail: Dates.medium(p.date) + (p.note.isEmpty ? "" : " · " + p.note),
                        value: Money.format(p.amount), symbol: p.mode.glyph, color: Theme.green)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !fm.payments.isEmpty { Hairline() }
            HStack {
                Text(fm.balance > 0 ? "Still to come" : (fm.balance < 0 ? "Paid extra" : "Settled"))
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.dim)
                Spacer()
                StatusChip(status: fm.status)
                Text(Money.format(abs(fm.balance))).font(Theme.num(18, .bold)).monospacedDigit()
                    .foregroundStyle(fm.balance > 0 ? Theme.amber : Theme.green)
            }
            if fm.balance > 0 {
                GoldButton(title: "Record payment", symbol: "indianrupeesign.circle.fill") { sheet = .payment(nil) }
            } else {
                GhostButton(title: fm.payments.isEmpty ? "Record a payment" : "Record another payment", symbol: "plus") {
                    sheet = .payment(nil)
                }
            }
        }
    }

    private func actions(_ fm: FloorMonth) -> some View {
        HStack(spacing: 10) {
            Menu {
                Button { share(fm, .text) } label: { Label("Message (WhatsApp, SMS)", systemImage: "text.bubble") }
                Button { share(fm, .pdf(true)) } label: { Label("PDF with this month's bills", systemImage: "doc.richtext") }
                Button { share(fm, .pdf(false)) } label: { Label("PDF, statement only", systemImage: "doc.text") }
            } label: {
                GhostLabel(title: fm.floor.isOwner ? "Share" : "Statement", symbol: "square.and.arrow.up")
            }
            Button {
                store.scan = ScanRequest(source: .camera, preset: store.newBill(category: .electricity, floorID: fm.floor.id),
                                         lockCategory: true)
            } label: {
                GhostLabel(title: "Scan its bill", symbol: "doc.viewfinder")
            }
            .buttonStyle(.plain)
        }
    }

    private enum ShareKind { case text, pdf(Bool) }

    private func share(_ fm: FloorMonth, _ kind: ShareKind) {
        switch kind {
        case .text:
            Share.present([Statement.text(fm, sharing: store.building(fm.month).sharing)])
        case .pdf(let withBills):
            let bills = withBills ? store.bills(for: fm) : []
            if let url = Statement.pdf(fm, bills: bills, store: store) { Share.present([url]) }
        }
    }

    @ViewBuilder
    private func billsStrip(_ fm: FloorMonth) -> some View {
        let bills = store.bills(for: fm)
        if !bills.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Bills behind it", trailing: "\(bills.count)")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(bills) { b in
                            NavigationLink(value: Route.bill(b.id)) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Thumb(bill: b, width: 92, height: 116)
                                    Text(b.displayTitle).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                    Text(Money.format(b.amount)).font(Theme.num(12)).foregroundStyle(Theme.dim)
                                }
                                .frame(width: 92)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func notes(_ fm: FloorMonth) -> some View {
        let list = store.notes(tagged: fm.floor.id)
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Notes", trailing: list.isEmpty ? nil : "\(list.count)")
            ForEach(list) { n in
                Button { sheet = .note(n) } label: { NoteCard(note: n) }.buttonStyle(.plain)
            }
            GhostButton(title: "Add a note", symbol: "square.and.pencil") { sheet = .note(Note(tags: [fm.floor.id])) }
        }
    }

    @ViewBuilder
    private func sheetView(_ s: FloorSheet) -> some View {
        if let fm = store.floorMonth(floorID, store.month) {
            switch s {
            case .payment(let p): PaymentSheet(fm: fm, existing: p)
            case .reading: ReadingSheet(fm: fm)
            case .adjustment(let a): AdjustmentSheet(fm: fm, existing: a)
            case .note(let n): NoteEditor(note: n, isNew: !store.data.notes.contains { $0.id == n.id })
            }
        }
    }
}

private struct FloorHeader: View {
    let fm: FloorMonth

    var body: some View {
        let f = fm.floor
        HStack(spacing: 14) {
            FloorBadge(floor: f, size: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text(f.title).font(Theme.num(24, .bold)).foregroundStyle(Theme.text)
                Text(f.isOwner ? "\(f.kind) · your home" : (f.vacant ? "\(f.kind) · vacant" : "\(f.kind) · \(f.tenant.isEmpty ? "no tenant set" : f.tenant)"))
                    .font(.system(size: 14)).foregroundStyle(Theme.dim).lineLimit(1)
            }
            Spacer()
            if !f.phone.isEmpty {
                contact("phone.fill", "tel:")
                contact("message.fill", "sms:")
            }
        }
    }

    private func contact(_ symbol: String, _ scheme: String) -> some View {
        let digits = fm.floor.phone.filter { $0.isNumber || $0 == "+" }
        return Button {
            if let url = URL(string: scheme + digits) { UIApplication.shared.open(url) }
        } label: {
            Glyph(symbol: symbol, color: Theme.green, size: 40)
        }
        .buttonStyle(.plain)
    }
}

private struct MeterCard: View {
    let fm: FloorMonth
    let enter: () -> Void

    var body: some View {
        let m = fm.meter
        Card {
            SectionTitle(text: "Meter check")
            HStack(spacing: 0) {
                cell("Previous", m.previous.map { Money.units($0) } ?? "—")
                arrow
                cell("This month", m.current.map { Money.units($0) } ?? "—")
                arrow
                cell("Units", m.meterUnits.map { Money.units($0) } ?? "—", strong: true)
            }
            verdict(m)
            GhostButton(title: m.current == nil ? "Enter this month's reading" : "Change reading", symbol: "gauge") { enter() }
        }
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
            .frame(width: 22)
    }

    private func cell(_ title: String, _ value: String, strong: Bool = false) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.faint)
            Text(value).font(Theme.num(strong ? 20 : 17, strong ? .bold : .semibold)).monospacedDigit()
                .foregroundStyle(strong ? Theme.gold : Theme.text)
                .frame(height: 26)          // same height in every cell, so the three labels line up
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func verdict(_ m: MeterCheck) -> some View {
        switch m.verdict {
        case .matches:
            label("checkmark.seal.fill", Theme.green, "The bill matches the meter.")
        case .unitsDiffer(let d):
            label("exclamationmark.triangle.fill", Theme.amber,
                  "The bill shows \(Money.units(abs(d))) units \(d > 0 ? "more" : "fewer") than the meter.")
        case .amountDiffers(let d):
            label("exclamationmark.triangle.fill", Theme.amber,
                  "The bill is \(Money.format(abs(d))) \(d > 0 ? "more" : "less") than the meter suggests (\(Money.format(m.estimate ?? 0))).")
        case .none:
            if m.billed == nil && m.meterUnits != nil {
                label("clock", Theme.dim, m.estimate.map { "No bill yet. The meter suggests about \(Money.format($0))." } ?? "No bill yet.")
            } else if m.billed != nil && m.meterUnits == nil {
                label("gauge", Theme.dim, "Add this month's reading to check the bill.")
            }
        }
    }

    private func label(_ symbol: String, _ c: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(c)
            Text(text).foregroundStyle(Theme.dim)
        }
        .font(.system(size: 13))
    }
}

// MARK: - sheets

struct PaymentSheet: View {
    let fm: FloorMonth
    let existing: Payment?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amount: String
    @State private var date: Date
    @State private var mode: PayMode
    @State private var note: String
    @State private var error: String?
    @State private var confirmDelete = false

    init(fm: FloorMonth, existing: Payment?) {
        self.fm = fm
        self.existing = existing
        _amount = State(initialValue: Money.plain(existing?.amount ?? max(0, fm.balance)))
        _date = State(initialValue: existing?.date ?? Date())
        _mode = State(initialValue: existing?.mode ?? .upi)
        _note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("\(fm.floor.title) · \(fm.month.title)").font(.system(size: 14)).foregroundStyle(Theme.dim)
                    AmountField(title: "Amount received", text: $amount)
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "How")
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(PayMode.allCases) { m in
                                Chip(label: m.title, symbol: m.glyph, color: Theme.green, selected: mode == m) { mode = m }
                            }
                        }
                    }
                    FieldBox("Date") { DatePicker("", selection: $date, displayedComponents: .date).labelsHidden() }
                    InputField(title: "Note", text: $note, placeholder: "UPI ref, cheque no. (optional)")
                    if let e = error { Text(e).font(.system(size: 14)).foregroundStyle(Theme.red) }
                    GoldButton(title: "Save payment", symbol: "checkmark") { save() }
                    if existing != nil {
                        GhostButton(title: "Delete payment", symbol: "trash", color: Theme.red) { confirmDelete = true }
                    }
                }
                .padding(16)
            }
            .screen()
            .navigationTitle(existing == nil ? "Record payment" : "Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Theme.gold) } }
            .keyboardDone()
            .confirmationDialog("Delete this payment?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete payment", role: .destructive) {
                    if let p = existing { store.deletePayment(p.id) }
                    dismiss()
                }
            } message: { Text("\(Money.format(existing?.amount ?? 0)) will no longer count as received.") }
        }
        .presentationDetents([.large])
    }

    private func save() {
        guard let a = Money.parse(amount), a > 0 else { error = "Enter the amount received."; return }
        var p = existing ?? Payment(floorID: fm.floor.id, month: fm.month, amount: a)
        p.amount = a
        p.date = date
        p.mode = mode
        p.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        store.savePayment(p)
        store.flash("Payment saved")
        dismiss()
    }
}

struct ReadingSheet: View {
    let fm: FloorMonth
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var value: String
    @State private var date = Date()
    @State private var error: String?

    init(fm: FloorMonth) {
        self.fm = fm
        _value = State(initialValue: fm.meter.current.map { Money.units($0).replacingOccurrences(of: ",", with: "") } ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("\(fm.floor.title) · \(fm.month.title)").font(.system(size: 14)).foregroundStyle(Theme.dim)
                FieldBox("Meter reading") {
                    HStack {
                        TextField("0", text: $value).keyboardType(.decimalPad).font(Theme.num(22)).foregroundStyle(Theme.text)
                        Text("kWh").foregroundStyle(Theme.faint)
                    }
                }
                if let p = fm.meter.previous {
                    Text("Previous reading: \(Money.units(p))").font(.system(size: 13)).foregroundStyle(Theme.faint)
                } else {
                    Text("No earlier reading yet. Set the starting reading in Setup to count this month's units.")
                        .font(.system(size: 13)).foregroundStyle(Theme.faint)
                }
                FieldBox("Read on") { DatePicker("", selection: $date, displayedComponents: .date).labelsHidden() }
                if let e = error { Text(e).font(.system(size: 14)).foregroundStyle(Theme.red) }
                GoldButton(title: "Save reading", symbol: "gauge") { save() }
                if fm.meter.current != nil {
                    GhostButton(title: "Remove reading", symbol: "trash", color: Theme.red) {
                        store.deleteReading(fm.floor.id, fm.month)
                        dismiss()
                    }
                }
                Spacer()
            }
            .padding(16)
            .screen()
            .navigationTitle("Meter reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Theme.gold) } }
            .keyboardDone()
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard let v = Money.number(value) else { error = "Enter the number on the meter."; return }
        if let p = fm.meter.previous, v < p {
            error = "That's lower than the previous reading (\(Money.units(p)))."
            return
        }
        store.setReading(fm.floor.id, fm.month, v, date: date)
        dismiss()
    }
}

struct AdjustmentSheet: View {
    let fm: FloorMonth
    let existing: Adjustment?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var label: String
    @State private var amount: String
    @State private var discount: Bool
    @State private var error: String?

    init(fm: FloorMonth, existing: Adjustment?) {
        self.fm = fm
        self.existing = existing
        _label = State(initialValue: existing?.label ?? "")
        _amount = State(initialValue: Money.plain(abs(existing?.amount ?? 0)))
        _discount = State(initialValue: (existing?.amount ?? 0) < 0)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("\(fm.floor.title) · \(fm.month.title)").font(.system(size: 14)).foregroundStyle(Theme.dim)
                HStack(spacing: 8) {
                    Chip(label: "Extra charge", symbol: "plus", selected: !discount) { discount = false }
                    Chip(label: "Discount", symbol: "minus", color: Theme.green, selected: discount) { discount = true }
                }
                InputField(title: "What for", text: $label, placeholder: discount ? "Repair they paid for" : "Plumber, painting")
                AmountField(title: "Amount", text: $amount)
                if let e = error { Text(e).font(.system(size: 14)).foregroundStyle(Theme.red) }
                GoldButton(title: "Save", symbol: "checkmark") { save() }
                if let a = existing {
                    GhostButton(title: "Remove", symbol: "trash", color: Theme.red) {
                        store.deleteAdjustment(a.id)
                        dismiss()
                    }
                }
                Spacer()
            }
            .padding(16)
            .screen()
            .navigationTitle(existing == nil ? "Charge or discount" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Theme.gold) } }
            .keyboardDone()
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard let a = Money.parse(amount), a > 0 else { error = "Enter an amount."; return }
        var adj = existing ?? Adjustment(floorID: fm.floor.id, month: fm.month, amount: 0)
        adj.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        adj.amount = discount ? -a : a
        store.saveAdjustment(adj)
        dismiss()
    }
}
