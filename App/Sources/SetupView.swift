import SwiftUI

struct SetupView: View {
    @EnvironmentObject var store: Store
    @State private var exporting = false

    var body: some View {
        NavigationStack(path: $store.setupPath) {
            ScrollView {
                VStack(spacing: 18) {
                    floors
                    shared
                    meter
                    privacy
                    backup
                    Text("Griha \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .screen()
            .navigationTitle("Setup")
            .navigationDestination(for: SetupRoute.self) { r in
                switch r {
                case .floor(let id): FloorEditor(floorID: id)
                case .fixed(let c): FixedChargeEditor(category: c)
                case .meter: MeterSettings()
                case .about: EmptyView()
                }
            }
        }
    }

    private var floors: some View {
        Card {
            SectionTitle(text: "Floors")
            ForEach(store.data.floorsTopDown) { f in
                NavigationLink(value: SetupRoute.floor(f.id)) {
                    HStack(spacing: 12) {
                        FloorBadge(floor: f, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(f.title) · \(f.kind)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                            Text(subtitle(f)).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                        }
                        Spacer()
                        if f.collects {
                            Text(Money.format(f.rent(at: store.month))).font(Theme.num(15)).monospacedDigit().foregroundStyle(Theme.text)
                        }
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func subtitle(_ f: Floor) -> String {
        if f.isOwner { return "You live here" }
        if f.vacant { return "Vacant" }
        if f.tenant.isEmpty { return "Tap to add the tenant and rent" }
        return f.tenant + (f.rent(at: store.month) == 0 ? " · rent not set" : "")
    }

    private var shared: some View {
        Card {
            SectionTitle(text: "Shared bills", trailing: "split \(Ledger.sharingFloors(store.data).count) ways")
            Text("Set a fixed monthly amount for bills that don't change. A bill you add for a month replaces it for that month.")
                .font(.system(size: 12)).foregroundStyle(Theme.faint)
            ForEach(BillCategory.shared) { c in
                NavigationLink(value: SetupRoute.fixed(c)) {
                    HStack(spacing: 12) {
                        Glyph(symbol: c.glyph, color: c.color, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title).font(.system(size: 15)).foregroundStyle(Theme.text)
                            let own = Ledger.sharingFloors(store.data).filter { !$0.shares(c) }
                            if !own.isEmpty {
                                Text("Split \(Ledger.sharingFloors(store.data, for: c).count) ways · \(own.map { $0.title }.joined(separator: ", ")) \(own.count == 1 ? "has its" : "have their") own")
                                    .font(.system(size: 12)).foregroundStyle(Theme.faint)
                            }
                        }
                        Spacer()
                        let v = (store.data.settings.fixed[c.rawValue] ?? []).value(at: store.month)
                        Text(v == 0 ? "From bills" : "\(Money.format(v))/month")
                            .font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(v == 0 ? Theme.faint : Theme.text)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var meter: some View {
        Card {
            SectionTitle(text: "Electricity")
            NavigationLink(value: SetupRoute.meter) {
                HStack(spacing: 12) {
                    Glyph(symbol: "gauge", color: BillCategory.electricity.color, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Meter check").font(.system(size: 15)).foregroundStyle(Theme.text)
                        let s = store.data.settings
                        Text(s.ratePerUnit == 0 ? "Compares bill units with your readings" : "₹\(Money.plain(s.ratePerUnit)) a unit")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var privacy: some View {
        Card {
            SectionTitle(text: "Privacy")
            Toggle(isOn: Binding(get: { store.data.settings.faceID }, set: { on in
                var s = store.data.settings
                s.faceID = on
                store.saveSettings(s)
            })) {
                HStack(spacing: 12) {
                    Glyph(symbol: "faceid", color: Theme.green, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lock with Face ID").font(.system(size: 15)).foregroundStyle(Theme.text)
                        Text("Asked when Griha opens or comes back.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                }
            }
            .tint(Theme.gold)
        }
    }

    private var backup: some View {
        Card {
            SectionTitle(text: "Your data")
            HStack(alignment: .top, spacing: 12) {
                Glyph(symbol: "folder.fill", color: Color(hex: 0x6EA8FF), size: 34)
                Text("Everything stays on this iPhone, in Files › On My iPhone › Griha: griha.json and the Bills folder.")
                    .font(.system(size: 13)).foregroundStyle(Theme.dim)
            }
            GhostButton(title: exporting ? "Packing…" : "Export a backup (.zip)", symbol: "archivebox.fill") {
                exporting = true
                DispatchQueue.global(qos: .userInitiated).async {
                    let url = store.exportBackup()
                    DispatchQueue.main.async {
                        exporting = false
                        if let u = url { Share.present([u]) } else { store.problem = "Couldn't make the backup." }
                    }
                }
            }
        }
    }
}

struct FloorEditor: View {
    let floorID: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var f: Floor = Floor(id: "", level: 0, since: Month.current())
    @State private var rentText = ""
    @State private var rentFrom = Month.current()
    @State private var depositText = ""
    @State private var readingText = ""
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    FloorBadge(floor: f, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title).font(Theme.num(22, .bold)).foregroundStyle(Theme.text)
                        Text(f.isOwner ? "\(f.kind) · your home" : f.kind).font(.system(size: 15)).foregroundStyle(Theme.dim)
                    }
                }
                Card {
                    Stepper(value: $f.bhk, in: 1...6) {
                        Text("Size · \(f.bhk)BHK").foregroundStyle(Theme.text)
                    }
                    Toggle("You live here", isOn: $f.isOwner).tint(Theme.gold).foregroundStyle(Theme.text)
                    if !f.isOwner {
                        Toggle("Vacant", isOn: $f.vacant).tint(Theme.gold).foregroundStyle(Theme.text)
                    }
                    Toggle("Takes a share of shared bills", isOn: $f.sharesCommon).tint(Theme.gold).foregroundStyle(Theme.text)
                }
                if f.sharesCommon {
                    Card {
                        SectionTitle(text: "Shares these bills")
                        ForEach(BillCategory.shared) { c in
                            Toggle(isOn: shareBinding(c)) {
                                HStack(spacing: 10) {
                                    Glyph(symbol: c.glyph, color: c.color, size: 30)
                                    Text(c.title).font(.system(size: 15)).foregroundStyle(Theme.text)
                                }
                            }
                            .tint(Theme.gold)
                        }
                        Text("Turn one off when this floor has its own, like its own Wi-Fi: that bill is then split between the other floors.")
                            .font(.system(size: 12)).foregroundStyle(Theme.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !f.isOwner {
                    InputField(title: "Tenant", text: $f.tenant, placeholder: "Name")
                    InputField(title: "Phone", text: $f.phone, placeholder: "For calls and messages", keyboard: .phonePad)
                    Card {
                        SectionTitle(text: "Base rent")
                        AmountField(title: "Every month", text: $rentText)
                        Text("Starting from").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.dim)
                        MonthSwitcher(month: $rentFrom, compact: true)
                        if f.rent.count > 0 {
                            Hairline()
                            ForEach(f.rent.sorted { $0.from > $1.from }, id: \.from) { s in
                                HStack {
                                    Text("From \(s.from.title)").font(.system(size: 13)).foregroundStyle(Theme.faint)
                                    Spacer()
                                    Text(Money.format(s.amount)).font(Theme.num(14)).foregroundStyle(Theme.dim)
                                }
                            }
                        }
                    }
                    Stepper(value: $f.dueDay, in: 1...28) {
                        Text("Due by the \(Floor.ordinal(f.dueDay))").font(.system(size: 15)).foregroundStyle(Theme.text)
                    }
                    .padding(.horizontal, 4)
                    AmountField(title: "Deposit held", text: $depositText)
                }
                Card {
                    SectionTitle(text: "Meter")
                    InputField(title: "Account / RR number", text: $f.meterID, placeholder: "Found on the bill; picks this floor when scanned")
                    InputField(title: "Reading before tracking began", text: $readingText, placeholder: "Optional", keyboard: .decimalPad)
                }
                Card {
                    SectionTitle(text: "Tracking from")
                    MonthSwitcher(month: $f.since, compact: true)
                    Text("Months before this are not counted, so earlier dues start here.")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
                GoldButton(title: "Save", symbol: "checkmark") { save() }
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .screen()
        .navigationTitle(f.title)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDone()
        .onAppear(perform: load)
    }

    private func shareBinding(_ c: BillCategory) -> Binding<Bool> {
        Binding(get: { !f.skips.contains(c) },
                set: { on in
                    f.skips.removeAll { $0 == c }
                    if !on { f.skips.append(c) }
                })
    }

    private func load() {
        guard !loaded, let fl = store.floor(floorID) else { return }
        loaded = true
        f = fl
        let current = fl.rent.value(at: store.month)
        rentText = Money.plain(current)
        rentFrom = fl.rent.isEmpty ? max(fl.since, store.month) : store.month
        depositText = Money.plain(fl.deposit)
        readingText = fl.startReading.map { Money.units($0).replacingOccurrences(of: ",", with: "") } ?? ""
    }

    private func save() {
        hideKeyboard()
        var out = f
        out.tenant = out.tenant.trimmingCharacters(in: .whitespacesAndNewlines)
        out.phone = out.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        out.meterID = out.meterID.trimmingCharacters(in: .whitespacesAndNewlines)
        out.deposit = Money.parse(depositText) ?? 0
        out.startReading = Money.number(readingText)
        if let r = Money.parse(rentText), r != out.rent.value(at: rentFrom) {
            out.rent.set(r, from: rentFrom)
            if rentFrom < out.since { out.since = rentFrom }
        }
        store.saveFloor(out)
        store.flash("\(out.title) saved")
        dismiss()
    }
}

struct FixedChargeEditor: View {
    let category: BillCategory
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var from = Month.current()
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Glyph(symbol: category.glyph, color: category.color, size: 56)
                    Text(category.title).font(Theme.num(22, .bold)).foregroundStyle(Theme.text)
                }
                AmountField(title: "Fixed amount every month", text: $amount)
                Text("Starting from").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.dim)
                MonthSwitcher(month: $from, compact: true)
                Text("Used for any month without a \(category == .wifi ? category.title : category.title.lowercased()) bill, split equally between \(Ledger.sharingFloors(store.data, for: category).count) floors. Leave it empty to use bills only.")
                    .font(.system(size: 13)).foregroundStyle(Theme.faint)
                GoldButton(title: "Save", symbol: "checkmark") {
                    store.setFixed(category, Money.parse(amount) ?? 0, from: from)
                    dismiss()
                }
                if !(store.data.settings.fixed[category.rawValue] ?? []).isEmpty {
                    GhostButton(title: "Stop using a fixed amount", symbol: "xmark", color: Theme.red) {
                        store.clearFixed(category)
                        dismiss()
                    }
                    Text("This removes the amount from every month, earlier ones too.")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
            .padding(16)
        }
        .screen()
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDone()
        .onAppear {
            guard !loaded else { return }
            loaded = true
            amount = Money.plain((store.data.settings.fixed[category.rawValue] ?? []).value(at: store.month))
            from = store.month
        }
    }
}

struct MeterSettings: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var rate = ""
    @State private var fixed = ""
    @State private var common = ""
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Each floor pays its own bill's amount. Your meter readings check it: Griha compares the units on the bill with the units your readings show, and if the bill has no units, the amount with units × rate.")
                    .font(.system(size: 13)).foregroundStyle(Theme.dim)
                AmountField(title: "Rate per unit (optional)", text: $rate, placeholder: "8.15")
                AmountField(title: "Fixed charge on each bill (optional)", text: $fixed)
                InputField(title: "Common meter account / RR number", text: $common, placeholder: "Picks Common electricity when scanned")
                GoldButton(title: "Save", symbol: "checkmark") {
                    var s = store.data.settings
                    s.ratePerUnit = Money.parse(rate) ?? 0
                    s.fixedPerMonth = Money.parse(fixed) ?? 0
                    s.commonMeterID = common.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.saveSettings(s)
                    dismiss()
                }
            }
            .padding(16)
        }
        .screen()
        .navigationTitle("Meter check")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDone()
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let s = store.data.settings
            rate = Money.plain(s.ratePerUnit)
            fixed = Money.plain(s.fixedPerMonth)
            common = s.commonMeterID
        }
    }
}
