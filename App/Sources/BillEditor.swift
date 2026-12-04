import SwiftUI

/// Details of a bill: what it is, who it is charged to, the month it counts towards and its amount.
/// For a new scan the text is read on the phone and fills in what it can; nothing is saved until "Save bill".
struct BillEditorView: View {
    enum Mode {
        case new(pages: [UIImage], preset: Bill, lockCategory: Bool)
        case edit(Bill)
    }

    enum Payer: Hashable {
        case shared, floor(String), record
    }

    let mode: Mode
    var onClose: () -> Void
    @EnvironmentObject var store: Store

    @State private var bill: Bill
    @State private var pages: [UIImage]
    @State private var payer: Payer
    @State private var amountText: String
    @State private var unitsText: String
    @State private var hasDate: Bool
    @State private var date: Date
    @State private var reading = false
    @State private var guess: BillGuess?
    @State private var saveReading = true
    @State private var userPickedCategory: Bool
    @State private var userPickedPayer: Bool
    @State private var error: String?

    init(mode: Mode, onClose: @escaping () -> Void) {
        self.mode = mode
        self.onClose = onClose
        let b: Bill
        var imgs: [UIImage] = []
        var locked = false
        switch mode {
        case .new(let p, let preset, let lock): b = preset; imgs = p; locked = lock
        case .edit(let existing): b = existing
        }
        _bill = State(initialValue: b)
        _pages = State(initialValue: imgs)
        _payer = State(initialValue: !b.charge ? .record : (b.floorID.map { Payer.floor($0) } ?? .shared))
        _amountText = State(initialValue: Money.plain(b.amount))
        _unitsText = State(initialValue: b.units.map { Money.units($0).replacingOccurrences(of: ",", with: "") } ?? "")
        _hasDate = State(initialValue: b.billDate != nil)
        _date = State(initialValue: b.billDate ?? Date())
        let isEdit: Bool
        if case .edit = mode { isEdit = true } else { isEdit = false }
        _userPickedCategory = State(initialValue: isEdit || locked || b.category != .other)
        _userPickedPayer = State(initialValue: isEdit || locked || b.floorID != nil)
    }

    private var isNew: Bool { if case .new = mode { return true } else { return false } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !pages.isEmpty { pageStrip }
                    if reading || guess != nil { readCard }
                    if !isNew && !bill.pages.isEmpty && !reading && guess == nil {
                        GhostButton(title: "Read the bill again", symbol: "text.viewfinder") { Task { await reread() } }
                    }
                    categoryGrid
                    payerPicker
                    Card {
                        SectionTitle(text: "Counts towards")
                        MonthSwitcher(month: $bill.month, compact: true)
                    }
                    AmountField(title: "Amount", text: $amountText)
                    InputField(title: "Company or name", text: $bill.title, placeholder: bill.category.title)
                    if bill.category == .electricity { unitsField }
                    dateField
                    if let rd = suggestedReading { readingToggle(rd) }
                    InputField(title: "Note", text: $bill.note, placeholder: "Optional")
                    if let e = error {
                        Label(e, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 14)).foregroundStyle(Theme.red)
                    }
                    GoldButton(title: "Save bill", symbol: "tray.and.arrow.down.fill") { save() }
                        .padding(.top, 4)
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .screen()
            .navigationTitle(isNew ? "New bill" : "Edit bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onClose).foregroundStyle(Theme.gold) }
            }
            .keyboardDone()
        }
        .task { await readPages() }
    }

    // MARK: sections

    private var pageStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(pages.enumerated()), id: \.offset) { _, img in
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: 96, height: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
                }
            }
        }
    }

    private var readCard: some View {
        Card(stroke: Theme.gold.opacity(0.35)) {
            HStack(spacing: 12) {
                Glyph(symbol: "text.viewfinder", size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    if reading {
                        Text("Reading the bill…").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("On this iPhone; nothing leaves it.").font(.system(size: 12)).foregroundStyle(Theme.faint)
                    } else if let g = guess, !g.isEmpty {
                        Text("Read from the bill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(summary(g)).font(.system(size: 13)).foregroundStyle(Theme.dim)
                        if let a = g.amount, let cur = Money.parse(amountText), cur != a {
                            let note: String = "The amount below is " + Money.format(cur) + "; the bill seems to say " + Money.format(a) + "."
                            Text(note).font(.system(size: 12)).foregroundStyle(Theme.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Check it before saving.").font(.system(size: 12)).foregroundStyle(Theme.faint)
                    } else {
                        Text("Couldn't read this bill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                        Text("Type the amount below.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                }
                Spacer()
                if reading { ProgressView().tint(Theme.gold) }
            }
        }
    }

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "What is it")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(BillCategory.allCases) { c in
                    Button {
                        userPickedCategory = true
                        setCategory(c)
                    } label: {
                        VStack(spacing: 6) {
                            Glyph(symbol: c.glyph, color: c.color, size: 42)
                            Text(c.shortTitle).font(.system(size: 11, weight: .medium)).lineLimit(2)
                                .multilineTextAlignment(.center).foregroundStyle(bill.category == c ? Theme.text : Theme.dim)
                                .frame(height: 28, alignment: .top)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(bill.category == c ? c.color.opacity(0.14) : Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(bill.category == c ? c.color.opacity(0.7) : Theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var payerPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: bill.category == .electricity ? "Whose meter" : "Charged to")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if bill.category != .electricity {
                        Chip(label: "Shared · split \(Ledger.sharingFloors(store.data, for: bill.category).count) ways", symbol: "person.2.fill",
                             selected: payer == .shared) { pick(.shared) }
                    }
                    ForEach(store.data.floorsTopDown) { f in
                        Chip(label: f.isOwner ? "\(f.name) (you)" : f.name, color: Theme.color(f),
                             selected: payer == .floor(f.id)) { pick(.floor(f.id)) }
                    }
                    if bill.category == .electricity {
                        Chip(label: "Common meter", symbol: "lightbulb.fill", color: BillCategory.commonPower.color,
                             selected: false) {
                            userPickedCategory = true
                            setCategory(.commonPower)
                            pick(.shared)
                        }
                    }
                    Chip(label: "Record only", symbol: "archivebox.fill", color: Theme.dim, selected: payer == .record) { pick(.record) }
                }
            }
            Text(payerHint).font(.system(size: 12)).foregroundStyle(Theme.faint)
        }
    }

    private var payerHint: String {
        switch payer {
        case .shared:
            if bill.category == .electricity { return "Pick the floor whose meter this is." }
            return "Split equally between the floors that share bills; your floor takes its share too."
        case .floor(let id):
            guard let f = store.floor(id) else { return "" }
            if f.isOwner { return "Your own bill: counted as your cost, not collected." }
            return bill.category == .electricity ? "\(f.title) pays this bill's amount." : "Added to \(f.title)'s month."
        case .record: return "Kept with your bills; not charged to anyone."
        }
    }

    private var unitsField: some View {
        FieldBox("Units on the bill") {
            HStack {
                TextField("Optional", text: $unitsText).keyboardType(.decimalPad).font(Theme.num(18)).foregroundStyle(Theme.text)
                Text("units").foregroundStyle(Theme.faint)
            }
        }
    }

    private var dateField: some View {
        FieldBox("Bill date") {
            HStack {
                Toggle(isOn: $hasDate) { Text(hasDate ? "" : "Not set").foregroundStyle(Theme.faint) }
                    .labelsHidden()
                    .tint(Theme.gold)
                if hasDate {
                    DatePicker("", selection: $date, displayedComponents: .date).labelsHidden()
                } else {
                    Text("Not set").foregroundStyle(Theme.faint)
                }
                Spacer()
            }
        }
    }

    private var suggestedReading: (floor: Floor, value: Double)? {
        guard bill.category == .electricity, let v = guess?.present, case .floor(let id) = payer, let f = store.floor(id) else { return nil }
        return (f, v)
    }

    private func readingToggle(_ r: (floor: Floor, value: Double)) -> some View {
        Card {
            Toggle(isOn: $saveReading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Save meter reading \(Money.units(r.value))").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    let after: String = guess?.previous.map { ", after " + Money.units($0) } ?? ""
                    Text("As \(r.floor.title)'s reading for \(bill.month.title)\(after), to check the bill.")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
            .tint(Theme.gold)
        }
    }

    // MARK: actions

    private func summary(_ g: BillGuess) -> String {
        var parts: [String] = []
        if let a = g.amount { parts.append(Money.format(a)) }
        if let v = g.vendor { parts.append(v) }
        if let c = g.category { parts.append(c.title) }
        if let u = g.units { parts.append("\(Money.units(u)) units") }
        if let d = g.billDate { parts.append(Dates.medium(d)) }
        return parts.joined(separator: " · ")
    }

    private func setCategory(_ c: BillCategory) {
        bill.category = c
        // An electricity bill belongs to one floor's meter: with "Shared" picked, no floor chip is lit until one is chosen.
        if c == .electricity && payer == .shared { userPickedPayer = false }
    }

    private func pick(_ p: Payer) {
        userPickedPayer = true
        payer = p
    }

    private func readPages() async {
        guard isNew, !pages.isEmpty, guess == nil, !reading else { return }
        reading = true
        let imgs = pages
        let meters = store.meterIDs
        let (g, _) = await Task.detached(priority: .userInitiated) { TextReader.read(imgs, meters: meters) }.value
        reading = false
        guess = g
        apply(g)
    }

    /// A saved bill's pages read again (after a reader fix): what the bill says replaces the units, date and company
    /// shown here, and its reading is offered again. An amount already saved stays (the card says when the bill seems
    /// to say another). Nothing is kept until "Save bill".
    private func reread() async {
        guard !reading else { return }
        let b = bill
        let imgs = b.pages.compactMap { store.pageImage(b, $0) }
        guard !imgs.isEmpty else { error = "This bill's pages couldn't be opened."; return }
        reading = true
        let meters = store.meterIDs
        let (g, _) = await Task.detached(priority: .userInitiated) { TextReader.read(imgs, meters: meters) }.value
        reading = false
        guess = g
        saveReading = true
        if amountText.isEmpty, let a = g.amount { amountText = Money.plain(a) }
        if let v = g.vendor, !bill.title.localizedCaseInsensitiveContains(v) { bill.title = v }
        if let d = g.billDate { hasDate = true; date = d }
        if let u = g.units { unitsText = Money.units(u).replacingOccurrences(of: ",", with: "") }
    }

    private func apply(_ g: BillGuess) {
        if amountText.isEmpty, let a = g.amount { amountText = Money.plain(a) }
        if bill.title.isEmpty, let v = g.vendor { bill.title = v }
        if !hasDate, let d = g.billDate { hasDate = true; date = d }
        if unitsText.isEmpty, let u = g.units { unitsText = Money.units(u).replacingOccurrences(of: ",", with: "") }
        if !userPickedCategory, let c = g.category { bill.category = c }
        if !userPickedPayer, let m = g.meterMatch {
            if m == "common" {
                if !userPickedCategory { bill.category = .commonPower }
                payer = .shared
            } else if store.floor(m) != nil {
                payer = .floor(m)
            }
        }
    }

    private func save() {
        hideKeyboard()
        guard let amount = Money.parse(amountText), amount > 0 else {
            error = "Enter the bill's amount."
            return
        }
        var b = bill
        b.amount = amount
        b.title = b.title.trimmingCharacters(in: .whitespacesAndNewlines)
        b.billDate = hasDate ? date : nil
        b.units = b.category == .electricity ? Money.number(unitsText) : nil
        switch payer {
        case .shared: b.floorID = nil; b.charge = true
        case .floor(let id): b.floorID = id; b.charge = true
        case .record: b.floorID = nil; b.charge = false
        }
        if b.category == .electricity && b.charge && b.floorID == nil {
            error = "Pick the floor whose meter this bill is for, or Common meter."
            return
        }
        store.saveBill(b, images: pages)
        if let r = suggestedReading, saveReading, b.floorID == r.floor.id {
            store.setReading(r.floor.id, b.month, r.value, date: b.billDate ?? Date())
            if let prev = guess?.previous, prev <= r.value { store.startMeter(r.floor.id, before: b.month, at: prev) }
        }
        store.flash(isNew ? "Bill saved" : "Bill updated")
        onClose()
    }
}
