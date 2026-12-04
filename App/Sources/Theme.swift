import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// True black with champagne gold, one colour per floor, SF Symbols drawn large and hierarchical.
enum Theme {
    static let bg = Color.black
    static let card = Color(hex: 0x111113)
    static let raised = Color(hex: 0x1B1B1F)
    static let hairline = Color.white.opacity(0.08)
    static let text = Color.white
    static let dim = Color.white.opacity(0.62)
    static let faint = Color.white.opacity(0.36)
    static let gold = Color(hex: 0xE8C77A)
    static let goldLight = Color(hex: 0xF8E6B0)
    static let goldDeep = Color(hex: 0xB8873B)
    static let green = Color(hex: 0x3DDC97)
    static let amber = Color(hex: 0xFFB547)
    static let red = Color(hex: 0xFF6B6B)

    static var goldFill: LinearGradient {
        LinearGradient(colors: [goldLight, gold, goldDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func num(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static let floorColors: [Color] = [Color(hex: 0xF5A54A), Color(hex: 0x3FD5C0), Color(hex: 0xE8C77A),
                                       Color(hex: 0xA78BFA), Color(hex: 0xFF7EB6), Color(hex: 0x6EA8FF)]

    static func color(_ f: Floor) -> Color { floorColors[max(0, f.level) % floorColors.count] }

    static func applyAppearance() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .black
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 17, weight: .semibold).rounded]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 34, weight: .bold).rounded]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = UIColor(gold)

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor(white: 0.03, alpha: 1)
        tab.shadowColor = UIColor(white: 1, alpha: 0.08)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        UITextView.appearance().backgroundColor = .clear
    }
}

extension UIFont {
    var rounded: UIFont {
        guard let d = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }
}

extension BillCategory {
    var glyph: String {
        switch self {
        case .electricity: return "bolt.fill"
        case .water: return "drop.fill"
        case .commonPower: return "lightbulb.fill"
        case .wifi: return "wifi"
        case .garbage: return "trash.fill"
        case .maintenance: return "wrench.and.screwdriver.fill"
        case .other: return "doc.text.fill"
        }
    }

    var color: Color {
        switch self {
        case .electricity: return Color(hex: 0xFFD60A)
        case .water: return Color(hex: 0x5AC8FA)
        case .commonPower: return Color(hex: 0xFF9F0A)
        case .wifi: return Color(hex: 0xBF5AF2)
        case .garbage: return Color(hex: 0x30D158)
        case .maintenance: return Color(hex: 0xFF6482)
        case .other: return Color(hex: 0x98989D)
        }
    }
}

extension PayStatus {
    var label: String {
        switch self {
        case .paid: return "Paid"
        case .partial: return "Part paid"
        case .due: return "Due"
        case .overdue: return "Overdue"
        case .vacant: return "Vacant"
        case .owner: return "You"
        case .notTracked: return "Not tracked"
        case .nothingDue: return "Nothing due"
        }
    }

    var color: Color {
        switch self {
        case .paid: return Theme.green
        case .partial: return Theme.amber
        case .due: return Theme.dim
        case .overdue: return Theme.red
        case .vacant: return Theme.faint
        case .owner: return Theme.gold
        case .notTracked: return Theme.faint
        case .nothingDue: return Theme.faint
        }
    }

    var glyph: String {
        switch self {
        case .paid: return "checkmark.seal.fill"
        case .partial: return "hourglass"
        case .due: return "clock"
        case .overdue: return "exclamationmark.circle.fill"
        case .vacant: return "moon.fill"
        case .owner: return "house.fill"
        case .notTracked: return "minus.circle"
        case .nothingDue: return "checkmark.circle"
        }
    }
}

extension PayMode {
    var glyph: String {
        switch self {
        case .upi: return "iphone"
        case .cash: return "banknote"
        case .bank: return "building.columns"
        case .cheque: return "signature"
        }
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
