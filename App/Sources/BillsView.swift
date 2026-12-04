import SwiftUI
import PhotosUI

struct BillGroup: Identifiable {
    var month: Month
    var bills: [Bill]
    var id: String { month.key }
    var total: Paise { bills.reduce(0) { $0 + $1.amount } }
}

extension Store {
    func billGroups(category: BillCategory?, payer: String?, query: String, month: Month? = nil) -> [BillGroup] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = data.bills.filter { b in
            if let c = category, b.category != c && !(c == .commonPower && b.category == .electricity && b.floorID == nil) { return false }
            if let m = month, b.month != m { return false }
            switch payer {
            case nil: break
            case "shared"?: if b.floorID != nil || !b.charge { return false }
            case let id?: if b.floorID != id { return false }
            }
            if !q.isEmpty {
                let hay = [b.title, b.note, b.category.title, payerName(b), Money.plain(b.amount), b.month.title].joined(separator: " ").lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
        let grouped = Dictionary(grouping: list) { $0.month }
        return grouped.keys.sorted(by: >).map { m in
            BillGroup(month: m, bills: grouped[m]!.sorted { ($0.billDate ?? $0.added) > ($1.billDate ?? $1.added) })
        }
    }
}

struct BillsView: View {
    @EnvironmentObject var store: Store
    @State private var category: BillCategory? = nil
    @State private var payer: String? = nil
    @State private var query = ""
    @State private var picked: [PhotosPickerItem] = []
    @State private var loadingPhotos = false

    var body: some View {
        NavigationStack(path: $store.billsPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    scanPanel
                    filters
                    list
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .screen()
            .navigationTitle("Bills")
            .searchable(text: $query, prompt: "Search bills")
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
            .onChange(of: picked) { items in load(items) }
        }
    }

    private var scanPanel: some View {
        Card(padding: 18, stroke: Theme.gold.opacity(0.3)) {
            HStack(spacing: 14) {
                Glyph(symbol: "doc.viewfinder", size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scan a bill").font(Theme.num(20, .bold)).foregroundStyle(Theme.text)
                    Text("Edges are found as you point the camera; pages come out flat and sharp.")
                        .font(.system(size: 13)).foregroundStyle(Theme.dim)
                }
            }
            GoldButton(title: "Camera", symbol: "camera.fill") {
                store.scan = ScanRequest(source: .camera, preset: store.newBill())
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $picked, maxSelectionCount: 8, matching: .images) {
                    GhostLabel(title: loadingPhotos ? "Loading…" : "From Photos", symbol: "photo.on.rectangle")
                }
                Button { store.scan = ScanRequest(source: .manual, preset: store.newBill()) } label: {
                    GhostLabel(title: "Type it in", symbol: "keyboard")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(label: "All", selected: category == nil) { category = nil }
                    ForEach(BillCategory.allCases) { c in
                        Chip(label: c.shortTitle, symbol: c.glyph, color: c.color, selected: category == c) {
                            category = category == c ? nil : c
                        }
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(label: "Everyone", color: Theme.dim, selected: payer == nil) { payer = nil }
                    Chip(label: "Shared", symbol: "person.2.fill", color: Theme.dim, selected: payer == "shared") {
                        payer = payer == "shared" ? nil : "shared"
                    }
                    ForEach(store.data.floorsTopDown) { f in
                        Chip(label: f.isOwner ? "\(f.name) (you)" : f.name, color: Theme.color(f), selected: payer == f.id) {
                            payer = payer == f.id ? nil : f.id
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        let groups = store.billGroups(category: category, payer: payer, query: query)
        if groups.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "tray").font(.system(size: 34)).foregroundStyle(Theme.faint)
                Text(store.data.bills.isEmpty ? "Your scanned bills will be kept here" : "No bills match")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.dim)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: g.month.title, trailing: Money.format(g.total))
                    VStack(spacing: 8) {
                        ForEach(g.bills) { b in
                            NavigationLink(value: Route.bill(b.id)) { BillRow(bill: b) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func load(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        loadingPhotos = true
        Task {
            var images: [UIImage] = []
            for it in items {
                if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                    images.append(ImageTools.normalized(img, maxSide: 3000))
                }
            }
            loadingPhotos = false
            picked = []
            if !images.isEmpty { store.scan = ScanRequest(source: .photos(images), preset: store.newBill()) }
        }
    }
}

struct BillRow: View {
    @EnvironmentObject var store: Store
    let bill: Bill

    var body: some View {
        HStack(spacing: 12) {
            Thumb(bill: bill)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: bill.category.glyph).font(.system(size: 12, weight: .semibold)).foregroundStyle(bill.category.color)
                    Text(bill.displayTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                }
                Text("\(bill.category.title) · \(store.payerName(bill))").font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                Text(bill.pages.isEmpty ? "No scan" : "\(bill.pages.count) page\(bill.pages.count == 1 ? "" : "s")" +
                     (bill.billDate.map { " · " + Dates.medium($0) } ?? ""))
                    .font(.system(size: 11)).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 6)
            Text(Money.format(bill.amount)).font(Theme.num(16)).monospacedDigit()
                .foregroundStyle(bill.charge ? Theme.text : Theme.dim)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

/// One shared bill type for the month on screen: its bills, how it splits, and a way to add one.
struct CategoryBillsView: View {
    let category: BillCategory
    @EnvironmentObject var store: Store

    var body: some View {
        let b = store.building(store.month)
        let line = b.shared.first { $0.category == category }
        let bills = store.billGroups(category: category, payer: "shared", query: "", month: store.month).first?.bills ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MonthSwitcher(month: $store.month)
                Card {
                    HStack(spacing: 14) {
                        Glyph(symbol: category.glyph, color: category.color, size: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Money.format(line?.total ?? 0)).font(Theme.num(28, .bold)).monospacedDigit().foregroundStyle(Theme.text)
                            Text(caption(line)).font(.system(size: 13)).foregroundStyle(Theme.dim)
                        }
                    }
                    if let l = line, l.total != 0 {
                        Hairline()
                        ForEach(store.data.floorsTopDown) { f in
                            if let share = l.shares[f.id] {
                                HStack {
                                    FloorBadge(floor: f, size: 28)
                                    Text(f.isOwner ? "\(f.title) (you)" : f.title).font(.system(size: 14)).foregroundStyle(Theme.text)
                                    Spacer()
                                    Text(Money.format(share)).font(Theme.num(15)).monospacedDigit().foregroundStyle(Theme.text)
                                }
                            }
                        }
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        store.scan = ScanRequest(source: .camera, preset: store.newBill(category: category), lockCategory: true)
                    } label: { GhostLabel(title: "Scan bill", symbol: "doc.viewfinder") }
                    .buttonStyle(.plain)
                    Button {
                        store.scan = ScanRequest(source: .manual, preset: store.newBill(category: category), lockCategory: true)
                    } label: { GhostLabel(title: "Type amount", symbol: "keyboard") }
                    .buttonStyle(.plain)
                }
                if !bills.isEmpty {
                    SectionTitle(text: "Bills this month")
                    ForEach(bills) { bill in
                        NavigationLink(value: Route.bill(bill.id)) { BillRow(bill: bill) }.buttonStyle(.plain)
                    }
                }
                Text(fixedHint).font(.system(size: 12)).foregroundStyle(Theme.faint)
            }
            .padding(16)
        }
        .screen()
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func caption(_ l: SharedLine?) -> String {
        guard let l = l else { return "" }
        if l.billCount > 0 { return "\(store.month.title) · from \(l.billCount) bill\(l.billCount == 1 ? "" : "s")" }
        if l.fromFixed { return "\(store.month.title) · fixed monthly amount" }
        return "\(store.month.title) · not added yet"
    }

    private var fixedHint: String {
        "When the same amount comes every month, set it once in Setup › Shared bills; a bill added for a month replaces it for that month."
    }
}

struct BillDetailView: View {
    let billID: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var page = 0

    var body: some View {
        Group {
            if let b = store.bill(billID) {
                content(b)
            } else {
                Text("This bill was deleted.").foregroundStyle(Theme.dim)
            }
        }
        .screen()
        .navigationTitle(store.bill(billID)?.displayTitle ?? "Bill")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func content(_ b: Bill) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !b.pages.isEmpty {
                    TabView(selection: $page) {
                        ForEach(Array(b.pages.enumerated()), id: \.offset) { i, p in
                            ZoomImage(image: store.pageImage(b, p))
                                .tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: b.pages.count > 1 ? .always : .never))
                    .frame(height: 480)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                Card {
                    HStack(spacing: 14) {
                        Glyph(symbol: b.category.glyph, color: b.category.color, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Money.format(b.amount)).font(Theme.num(28, .bold)).monospacedDigit().foregroundStyle(Theme.text)
                            Text("\(b.category.title) · \(store.payerName(b))").font(.system(size: 13)).foregroundStyle(Theme.dim)
                        }
                    }
                    Hairline()
                    info("Counts towards", b.month.title)
                    if let d = b.billDate { info("Bill date", Dates.long(d)) }
                    if let u = b.units { info("Units", Money.units(u)) }
                    if !b.charge { info("Charged to", "Nobody (record only)") }
                    if !b.note.isEmpty { info("Note", b.note) }
                    info("Added", Dates.medium(b.added))
                }
                HStack(spacing: 10) {
                    Menu {
                        Button { sharePDF(b) } label: { Label("As PDF", systemImage: "doc.richtext") }
                        if !b.pages.isEmpty {
                            Button { shareImages(b) } label: { Label("As pictures", systemImage: "photo.on.rectangle") }
                        }
                    } label: { GhostLabel(title: "Share", symbol: "square.and.arrow.up") }
                    Button { editing = true } label: { GhostLabel(title: "Edit", symbol: "pencil") }.buttonStyle(.plain)
                }
                GhostButton(title: "Delete bill", symbol: "trash", color: Theme.red) { confirmDelete = true }
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .sheet(isPresented: $editing) {
            BillEditorView(mode: .edit(b), onClose: { editing = false })
        }
        .confirmationDialog("Delete this bill?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete bill", role: .destructive) {
                dismiss()
                store.deleteBill(b.id)
            }
        } message: {
            Text("\(b.displayTitle), \(Money.format(b.amount)), and its scanned pages are removed from this iPhone. This can't be undone.")
        }
    }

    private func info(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).font(.system(size: 14)).foregroundStyle(Theme.faint)
            Spacer()
            Text(v).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
        }
    }

    private func sharePDF(_ b: Bill) {
        if let url = Statement.billPDF(b, store: store) { Share.present([url]) }
    }

    private func shareImages(_ b: Bill) {
        let imgs = b.pages.compactMap { store.pageImage(b, $0) }
        if !imgs.isEmpty { Share.present(imgs) }
    }
}

/// Pinch and double-tap zoom for a scanned page.
struct ZoomImage: UIViewRepresentable {
    let image: UIImage?

    func makeUIView(context: Context) -> UIScrollView {
        let sv = UIScrollView()
        sv.minimumZoomScale = 1
        sv.maximumZoomScale = 5
        sv.showsHorizontalScrollIndicator = false
        sv.showsVerticalScrollIndicator = false
        sv.backgroundColor = .clear
        sv.delegate = context.coordinator
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.frame = sv.bounds
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sv.addSubview(iv)
        context.coordinator.imageView = iv
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        sv.addGestureRecognizer(tap)
        return sv
    }

    func updateUIView(_ sv: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let sv = g.view as? UIScrollView else { return }
            sv.setZoomScale(sv.zoomScale > 1.01 ? 1 : 2.5, animated: true)
        }
    }
}
