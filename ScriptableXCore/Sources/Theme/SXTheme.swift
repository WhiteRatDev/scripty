import SwiftUI
import UIKit

public extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }

    static func sx(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    convenience init?(sxHex string: String, alpha: CGFloat = 1) {
        var value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        guard !value.isEmpty else {
            return nil
        }
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        var hexValue: UInt64 = 0
        guard Scanner(string: value).scanHexInt64(&hexValue) else {
            return nil
        }
        if value.count == 8 {
            let rgb = UInt32((hexValue >> 8) & 0xFFFFFF)
            let alphaValue = CGFloat(hexValue & 0xFF) / 255
            self.init(hex: rgb, alpha: alphaValue * alpha)
        } else if value.count == 6 {
            self.init(hex: UInt32(hexValue), alpha: alpha)
        } else {
            return nil
        }
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    init?(sxHex string: String, opacity: Double = 1) {
        guard let color = UIColor(sxHex: string) else {
            return nil
        }
        self.init(uiColor: color.withAlphaComponent(opacity))
    }
}

/// Design tokens shared by the app and the widget renderer.
public enum SXTheme {
    public static let accent = Color(hex: 0x8B7CFF)
    public static let success = Color(hex: 0x50D890)
    public static let error = Color(hex: 0xFF5C70)
    public static let warning = Color(hex: 0xFFC65C)

    public static let background = Color(uiColor: .sx(light: 0xF6F7FB, dark: 0x0D0F14))
    public static let secondaryBackground = Color(uiColor: .sx(light: 0xFFFFFF, dark: 0x171A21))
    public static let elevatedBackground = Color(uiColor: .sx(light: 0xFFFFFF, dark: 0x1F232C))
    public static let codeBackground = Color(uiColor: .sx(light: 0xFBFBFD, dark: 0x0A0C10))
    public static let textPrimary = Color(uiColor: .sx(light: 0x12141A, dark: 0xFFFFFF))
    public static let textSecondary = Color(uiColor: .sx(light: 0x5C6270, dark: 0x9298A5))
    public static let textTertiary = Color(uiColor: .sx(light: 0x8A90A0, dark: 0x666D7C))
    public static let separator = Color(uiColor: .sx(light: 0xE4E6EC, dark: 0x262A33))
    public static let fill = Color(uiColor: .sx(light: 0xEEF0F6, dark: 0x1B1F27))

    public static let accentSoft = Color(hex: 0x8B7CFF, alpha: 0.16)
    public static let successSoft = Color(hex: 0x50D890, alpha: 0.16)
    public static let errorSoft = Color(hex: 0xFF5C70, alpha: 0.16)
    public static let warningSoft = Color(hex: 0xFFC65C, alpha: 0.16)

    public static let syntaxKeyword = Color(hex: 0x8B7CFF)
    public static let syntaxString = Color(hex: 0x50D890)
    public static let syntaxComment = Color(uiColor: .sx(light: 0x8A90A0, dark: 0x5E6675))
    public static let syntaxNumber = Color(hex: 0xFFB86C)
    public static let syntaxFunction = Color(hex: 0x6FB3FF)
    public static let syntaxType = Color(hex: 0x56D4DD)
    public static let syntaxProperty = Color(hex: 0xC792EA)
    public static let syntaxConstant = Color(hex: 0xFFC65C)
    public static let syntaxPunctuation = Color(uiColor: .sx(light: 0x5C6270, dark: 0x9298A5))
    public static let syntaxVariable = Color(uiColor: .sx(light: 0x1B1E26, dark: 0xE6E8EE))

    public static let cornerRadius: CGFloat = 16
    public static let smallCornerRadius: CGFloat = 10
    public static let cardPadding: CGFloat = 16
}

public enum SXFont {
    public static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    public static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    public static func rounded(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    public static func headline(_ size: CGFloat = 17) -> Font {
        .system(size: size, weight: .semibold)
    }
}

public enum SXUIFont {
    public static func mono(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        UIFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    public static func weight(named name: String) -> UIFont.Weight {
        switch name.lowercased() {
        case "ultralight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return .regular
        }
    }

    public static func fontWeight(named name: String) -> Font.Weight {
        switch name.lowercased() {
        case "ultralight": return .ultraLight
        case "thin": return .thin
        case "light": return .light
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        case "heavy": return .heavy
        case "black": return .black
        default: return .regular
        }
    }
}
