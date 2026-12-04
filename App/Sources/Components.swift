import SwiftUI

struct Card<Content: View>: View {
    var padding: CGFloat
    var stroke: Color
    let content: Content

    init(padding: CGFloat = 16, stroke: Color = Theme.hairline, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.stroke = stroke
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(stroke, lineWidth: 1))
    }
}

/// A large SF Symbol in a tinted disc: the app's "HD glyph" look.
struct Glyph: View {
    let symbol: String
    var color: Color = Theme.gold
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.16))
            Circle().stroke(color.opacity(0.38), lineWidth: 0.75)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

struct FloorBadge: View {
    let floor: Floor
    var size: CGFloat = 46

    var body: some View {
        let c = Theme.color(floor)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(c.opacity(0.16))
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(c.opacity(0.5), lineWidth: 1)
            if floor.isOwner {
                Image(systemName: "house.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(c)
            } else {
                Text(floor.short).font(Theme.num(size * 0.46, .bold)).foregroundStyle(c)
            }
        }
        .frame(width: size, height: size)
    }
}

struct StatusChip: View {
    let status: PayStatus

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.glyph).font(.system(size: 11, weight: .bold))
            Text(status.label).font(.system(size: 12, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(status.color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(status.color.opacity(0.14)))
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Theme.dim)
            Spacer()
            if let t = trailing {
                Text(t).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(Theme.faint)
            }
        }
    }
}

struct MonthSwitcher: View {
    @Binding var month: Month
    var compact = false

    private var choices: [Month] {
        let now = Month.current()
        return (-24...3).map { now.adding($0) }.reversed()
    }

    var body: some View {
        HStack(spacing: 8) {
            arrow("chevron.left") { month = month.previous }
            Spacer(minLength: 0)
            Menu {
                ForEach(choices) { m in
                    Button(m.title) { month = m }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(month.title).font(Theme.num(compact ? 15 : 17))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.faint)
                }
                .foregroundStyle(Theme.text)
            }
            Spacer(minLength: 0)
            arrow("chevron.right") { month = month.next }
        }
    }

    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.gold)
                .frame(width: compact ? 32 : 38, height: compact ? 32 : 38)
                .background(Circle().fill(Theme.raised))
        }
        .buttonStyle(.plain)
    }
}

struct Chip: View {
    let label: String
    var symbol: String? = nil
    var color: Color = Theme.gold
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let s = symbol { Image(systemName: s).font(.system(size: 12, weight: .semibold)) }
                Text(label).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Color.black : color)
            .background(Capsule().fill(selected ? color : color.opacity(0.12)))
            .overlay(Capsule().stroke(color.opacity(selected ? 0 : 0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct GoldButton: View {
    let title: String
    var symbol: String? = nil
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.black) }
                else if let s = symbol { Image(systemName: s).font(.system(size: 16, weight: .semibold)) }
                Text(title)
            }
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(Capsule().fill(Theme.goldFill))
        }
        .buttonStyle(.plain)
    }
}

struct GhostLabel: View {
    let title: String
    var symbol: String? = nil
    var color: Color = Theme.gold

    var body: some View {
        HStack(spacing: 7) {
            if let s = symbol { Image(systemName: s).font(.system(size: 15, weight: .semibold)) }
            Text(title).lineLimit(1)
        }
        .font(.system(size: 15, weight: .semibold, design: .rounded))
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(Capsule().stroke(color.opacity(0.3), lineWidth: 1))
    }
}

struct GhostButton: View {
    let title: String
    var symbol: String? = nil
    var color: Color = Theme.gold
    let action: () -> Void

    var body: some View {
        Button(action: action) { GhostLabel(title: title, symbol: symbol, color: color) }.buttonStyle(.plain)
    }
}

struct FieldBox<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.dim)
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
        }
    }
}

struct AmountField: View {
    let title: String
    @Binding var text: String
    var placeholder = "0"

    var body: some View {
        FieldBox(title) {
            HStack(spacing: 6) {
                Text("₹").font(Theme.num(20)).foregroundStyle(Theme.gold)
                TextField(placeholder, text: $text)
                    .keyboardType(.decimalPad)
                    .font(Theme.num(20))
                    .foregroundStyle(Theme.text)
            }
        }
    }
}

struct InputField: View {
    let title: String
    @Binding var text: String
    var placeholder = ""
    var keyboard: UIKeyboardType = .default

    var body: some View {
        FieldBox(title) {
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .font(.system(size: 17))
                .foregroundStyle(Theme.text)
        }
    }
}

struct Row: View {
    let label: String
    var detail: String? = nil
    let value: String
    var symbol: String? = nil
    var color: Color = Theme.gold
    var strong = false

    var body: some View {
        HStack(spacing: 12) {
            if let s = symbol { Glyph(symbol: s, color: color, size: 34) }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 15, weight: strong ? .semibold : .regular)).foregroundStyle(Theme.text)
                if let d = detail, !d.isEmpty {
                    Text(d).font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
            Spacer(minLength: 8)
            Text(value)
                .font(Theme.num(strong ? 17 : 15, strong ? .bold : .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

struct Thumb: View {
    @EnvironmentObject var store: Store
    let bill: Bill
    var width: CGFloat = 46
    var height: CGFloat = 58
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.raised)
            if let img = image {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Image(systemName: bill.category.glyph)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(bill.category.color)
            }
        }
        .frame(width: width, height: height)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
        .task(id: bill.pages.first ?? bill.id) {
            image = await store.thumbnail(bill)
        }
    }
}

/// Keyboard "Done" for number pads, which have no return key.
struct KeyboardDone: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { hideKeyboard() }.foregroundStyle(Theme.gold)
            }
        }
    }
}

/// The bottom of a screen, for the simulator screenshots: GRIHA_SCROLL=end scrolls there once the screen shows.
struct ShotsEnd: View {
    var body: some View { Color.clear.frame(height: 1).id("griha-end") }
}

extension View {
    func shotsScroll(_ proxy: ScrollViewProxy) -> some View {
        onAppear {
            guard ProcessInfo.processInfo.environment["GRIHA_SCROLL"] == "end" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { proxy.scrollTo("griha-end", anchor: .bottom) }
        }
    }

    func keyboardDone() -> some View { modifier(KeyboardDone()) }

    func screen() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
    }
}
