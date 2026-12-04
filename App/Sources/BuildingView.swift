import SwiftUI

struct BuildingView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack(path: $store.homePath) {
            ScrollViewReader { proxy in
                ScrollView {
                    let b = store.building(store.month)
                    VStack(spacing: 18) {
                        if store.isNew { GetStarted() }
                        MonthSwitcher(month: $store.month)
                        HeroCard(b: b)
                        BuildingStack(b: b)
                        SharedCard(b: b)
                        ShotsEnd()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
                .shotsScroll(proxy)
            }
            .screen()
            .navigationTitle(store.data.settings.buildingName.isEmpty ? "Griha" : store.data.settings.buildingName)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink(value: Route.year) {
                        Image(systemName: "chart.bar.xaxis").font(.system(size: 16, weight: .semibold))
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { store.scan = ScanRequest(source: .camera, preset: store.newBill()) } label: {
                        Image(systemName: "doc.viewfinder").font(.system(size: 17, weight: .semibold))
                    }
                }
            }
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .floor(let id): FloorView(floorID: id)
        case .category(let c): CategoryBillsView(category: c)
        case .year: YearView()
        case .bill(let id): BillDetailView(billID: id)
        }
    }
}

/// Shown until the first tenant, rent or bill is added.
private struct GetStarted: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Card(padding: 18, stroke: Theme.gold.opacity(0.35)) {
            HStack(spacing: 14) {
                Glyph(symbol: "building.2.fill", color: Theme.gold, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Set up your building").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("Add each floor's tenant and rent, then the shared bills that stay the same every month.")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            GoldButton(title: "Open Setup", symbol: "slider.horizontal.3") { store.tab = .setup }
        }
    }
}

private struct HeroCard: View {
    let b: BuildingMonth

    private var fraction: Double {
        b.toCollect > 0 ? min(1, Double(b.received) / Double(b.toCollect)) : 0
    }

    var body: some View {
        Card(padding: 20, stroke: Theme.gold.opacity(0.22)) {
            HStack {
                SectionTitle(text: "To collect · \(b.month.name)")
                Spacer()
                Text("\(b.collecting.count) rented").font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.faint)
            }
            Text(Money.format(b.toCollect))
                .font(Theme.num(44, .bold))
                .foregroundStyle(Theme.goldFill)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Capsule().fill(Theme.raised).frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule().fill(Theme.green).frame(width: max(0, g.size.width * fraction))
                    }
                }
            HStack {
                legend(Theme.green, "Received", b.received)
                Spacer()
                legend(Theme.amber, "Pending", b.pending)
            }
            Hairline()
            HStack(alignment: .top) {
                stat("Bills you pay", b.outgoing, "arrow.up.forward.circle.fill", Theme.red)
                Spacer()
                stat("Net to you", b.net, "indianrupeesign.circle.fill", Theme.gold)
            }
        }
    }

    private func legend(_ c: Color, _ title: String, _ v: Paise) -> some View {
        HStack(spacing: 7) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.dim)
            Text(Money.format(v)).font(Theme.num(15)).monospacedDigit().foregroundStyle(Theme.text)
        }
    }

    private func stat(_ title: String, _ v: Paise, _ symbol: String, _ c: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22)).symbolRenderingMode(.hierarchical).foregroundStyle(c)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12)).foregroundStyle(Theme.faint)
                Text(Money.format(v)).font(Theme.num(17)).monospacedDigit().foregroundStyle(Theme.text)
            }
        }
    }
}

/// The building drawn top floor first under a roof line, standing on a gold ground line.
private struct BuildingStack: View {
    let b: BuildingMonth

    var body: some View {
        VStack(spacing: 0) {
            Roof()
                .stroke(Theme.goldFill, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(height: 30)
                .padding(.horizontal, 30)
            VStack(spacing: 10) {
                ForEach(b.floors) { fm in
                    NavigationLink(value: Route.floor(fm.floor.id)) { FloorCard(fm: fm) }
                        .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.white.opacity(0.02)))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Theme.gold.opacity(0.28), lineWidth: 1))
            Capsule().fill(Theme.goldFill).frame(height: 3).padding(.horizontal, -6).padding(.top, 8)
        }
    }
}

private struct Roof: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        return p
    }
}

struct FloorCard: View {
    let fm: FloorMonth

    private var subtitle: String {
        let f = fm.floor
        if fm.status == .notTracked { return "Before tracking began" }
        if f.isOwner { return "Your home" }
        if f.vacant { return "Vacant · its share is yours" }
        if f.tenant.isEmpty { return "Add the tenant in Setup" }
        return f.tenant
    }

    var body: some View {
        let f = fm.floor
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 12) {
                FloorBadge(floor: f)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(f.title) · \(f.kind)")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.dim).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(Money.format(fm.total))
                        .font(Theme.num(19, .bold))
                        .monospacedDigit()
                        .foregroundStyle(f.isOwner ? Theme.gold : Theme.text)
                    StatusChip(status: fm.status)
                }
            }
            if fm.status != .notTracked {
                HStack(spacing: 6) {
                    if f.collects { mini("key.fill", "Rent", Money.short(fm.rent), Theme.gold) }
                    mini("bolt.fill", "Power", fm.electricityBilled ? Money.short(fm.electricity) : "no bill",
                         BillCategory.electricity.color, dim: !fm.electricityBilled)
                    mini("person.2.fill", "Shared", Money.short(fm.shared), BillCategory.water.color)
                    if fm.extras != 0 { mini("plusminus", "Extra", Money.short(fm.extras), Theme.dim) }
                }
                if fm.status == .partial {
                    note("\(Money.format(fm.balance)) still to come", Theme.amber)
                }
                if fm.earlierDue > 0 {
                    note("\(Money.format(fm.earlierDue)) unpaid from earlier months", Theme.red)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.color(f).opacity(0.24), lineWidth: 1))
        .contentShape(Rectangle())
    }

    private func mini(_ symbol: String, _ label: String, _ value: String, _ c: Color, dim: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(c)
            Text(label).foregroundStyle(Theme.faint)
            Text(value).foregroundStyle(dim ? Theme.faint : Theme.text).monospacedDigit()
        }
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.raised))
        .lineLimit(1)
    }

    private func note(_ text: String, _ c: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12))
            Text(text).font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(c)
    }
}

private struct SharedCard: View {
    let b: BuildingMonth

    var body: some View {
        Card {
            SectionTitle(text: "Shared bills", trailing: "split \(b.sharing) ways")
            ForEach(b.shared) { s in
                NavigationLink(value: Route.category(s.category)) { row(s) }.buttonStyle(.plain)
            }
            Hairline()
            ForEach(shareGroups, id: \.self) { g in
                HStack {
                    Text(g.label).font(.system(size: 14)).foregroundStyle(Theme.dim)
                    Spacer()
                    Text(Money.format(g.amount)).font(Theme.num(16)).monospacedDigit().foregroundStyle(Theme.text)
                }
            }
            if b.shared.contains(where: { $0.rounded }) {
                Text("Tenants' shares are rounded to whole rupees; your floor's share takes the difference.")
                    .font(.system(size: 12)).foregroundStyle(Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ s: SharedLine) -> some View {
        HStack(spacing: 12) {
            Glyph(symbol: s.category.glyph, color: s.category.color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.category.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
                Text(source(s)).font(.system(size: 12)).foregroundStyle(s.total == 0 ? Theme.amber : Theme.faint)
                if !s.skipped.isEmpty {
                    Text("Split \(s.shares.count) ways · \(names(s.skipped)) \(s.skipped.count == 1 ? "has its" : "have their") own")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.format(s.total)).font(Theme.num(15)).monospacedDigit().foregroundStyle(Theme.text)
                if s.total != 0 {
                    Text("\(Money.format(s.each)) each").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.faint)
                }
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
        }
        .contentShape(Rectangle())
    }

    private struct ShareGroup: Hashable {
        let label: String
        let amount: Paise
    }

    /// What a rented floor pays towards the shared bills: one line when every rented floor pays the same, else one
    /// line per amount (the 3rd floor, with its own Wi-Fi, pays less).
    private var shareGroups: [ShareGroup] {
        let rented = b.floors.filter { $0.floor.collects && $0.floor.sharesCommon && $0.status != .notTracked }
        let byAmount = Dictionary(grouping: rented, by: { $0.shared })
        guard byAmount.count > 1 else {
            return [ShareGroup(label: "A rented floor's share", amount: rented.first?.shared ?? b.shared.reduce(0) { $0 + $1.each })]
        }
        return byAmount.keys.sorted(by: >).map { v in
            let names = byAmount[v, default: []].sorted { $0.floor.level < $1.floor.level }.map { $0.floor.name }
            let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
            return ShareGroup(label: names.count == 1 ? "\(list) floor's share" : "\(list) floors, each", amount: v)
        }
    }

    private func names(_ ids: [String]) -> String {
        ids.compactMap { id in b.floors.first { $0.floor.id == id }?.floor.title }.joined(separator: ", ")
    }

    private func source(_ s: SharedLine) -> String {
        if s.billCount > 0 { return s.billCount == 1 ? "From 1 bill" : "From \(s.billCount) bills" }
        if s.fromFixed { return "Fixed monthly amount" }
        return "Not added yet"
    }
}
