import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension Color {
    /// One colour in light mode, another in dark mode.
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(rgb: isDark ? dark : light)
        })
        #else
        Color(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #endif
    }
}

#if os(macOS)
private extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }
}
#else
private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }
}
#endif

extension Status {
    /// Pin, lot circle and capsule colour: on market orange-red, in contract purple, building blue,
    /// approved green, in review amber, done grey.
    var color: Color {
        switch self {
        case .onMarket: .adaptive(light: 0xE8461E, dark: 0xFF6B3D)
        case .inContract: .adaptive(light: 0x8E44C9, dark: 0xB57BEB)
        case .underConstruction: .adaptive(light: 0x1F6FDB, dark: 0x4D94FF)
        case .approved: .adaptive(light: 0x1E9A50, dark: 0x34C470)
        case .inReview: .adaptive(light: 0xE09A00, dark: 0xFFB729)
        case .completed: .adaptive(light: 0x7C828B, dark: 0x9BA1AA)
        }
    }

    /// Text on a tinted background: darker than `color` (lighter in dark mode) for contrast.
    var textColor: Color {
        switch self {
        case .onMarket: .adaptive(light: 0xB8330F, dark: 0xFF8A63)
        case .inContract: .adaptive(light: 0x6B2C9E, dark: 0xD2A8F7)
        case .underConstruction: .adaptive(light: 0x1555B0, dark: 0x7AB0FF)
        case .approved: .adaptive(light: 0x13753A, dark: 0x5BD68D)
        case .inReview: .adaptive(light: 0x8F5F00, dark: 0xFFCB5C)
        case .completed: .adaptive(light: 0x555B63, dark: 0xBCC1C8)
        }
    }

    /// Icon colour inside a pin; white is unreadable on amber.
    var glyphColor: Color {
        self == .inReview ? .adaptive(light: 0x3D2A00, dark: 0x3D2A00) : .white
    }
}

/// Colours of the caution box.
enum CautionStyle {
    static let tint = Color.adaptive(light: 0xC2410C, dark: 0xFF9F5A)
    static let background = Color.adaptive(light: 0xFFF1E6, dark: 0x3A2414)
    static let border = Color.adaptive(light: 0xF6B98C, dark: 0x7A4320)
}

enum Clipboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

extension View {
    /// A link-looking button on macOS; iOS has no `.link` style.
    func linkButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.link)
        #else
        buttonStyle(.borderless)
        #endif
    }
}
