import Runestone
import ScriptableXCore
import UIKit

/// Runestone theme built from the Scriptable X design tokens.
final class EditorTheme: Theme {
    let fontSize: CGFloat
    let dark: Bool

    init(fontSize: CGFloat, dark: Bool = true) {
        self.fontSize = fontSize
        self.dark = dark
    }

    var font: UIFont {
        UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }

    var textColor: UIColor {
        color(light: 0x1B1E26, dark: 0xE6E8EE)
    }

    var gutterBackgroundColor: UIColor {
        color(light: 0xF4F5F9, dark: 0x12151B)
    }

    var gutterHairlineColor: UIColor {
        color(light: 0xE4E6EC, dark: 0x262A33)
    }

    var lineNumberColor: UIColor {
        color(light: 0x8A90A0, dark: 0x666D7C)
    }

    var lineNumberFont: UIFont {
        UIFont.monospacedSystemFont(ofSize: max(9, fontSize - 2), weight: .regular)
    }

    var selectedLineBackgroundColor: UIColor {
        color(light: 0xEEF0F6, dark: 0x1B1F27)
    }

    var selectedLinesLineNumberColor: UIColor {
        color(light: 0x5C6270, dark: 0xC8CBD4)
    }

    var selectedLinesGutterBackgroundColor: UIColor {
        color(light: 0xE8EAF2, dark: 0x181C24)
    }

    var invisibleCharactersColor: UIColor {
        color(light: 0xB5BAC6, dark: 0x454B58)
    }

    var pageGuideHairlineColor: UIColor {
        color(light: 0xE4E6EC, dark: 0x262A33)
    }

    var pageGuideBackgroundColor: UIColor {
        color(light: 0xF1F2F7, dark: 0x151920)
    }

    var markedTextBackgroundColor: UIColor {
        UIColor(hex: 0x8B7CFF, alpha: 0.2)
    }

    func textColor(for highlightName: String) -> UIColor? {
        let name = highlightName.lowercased()
        if name.hasPrefix("comment") {
            return color(light: 0x8A90A0, dark: 0x5E6675)
        }
        if name.hasPrefix("string") || name.hasPrefix("escape") || name.hasPrefix("char") {
            return UIColor(hex: 0x50D890)
        }
        if name.hasPrefix("number") || name.hasPrefix("float")
            || name.hasPrefix("boolean") || name.hasPrefix("constant") {
            return UIColor(hex: 0xFFC65C)
        }
        if name.hasPrefix("keyword") || name.hasPrefix("conditional")
            || name.hasPrefix("repeat") || name.hasPrefix("include")
            || name.hasPrefix("exception") || name.hasPrefix("operator") {
            return UIColor(hex: 0x8B7CFF)
        }
        if name.hasPrefix("function") || name.hasPrefix("method") {
            return UIColor(hex: 0x6FB3FF)
        }
        if name.hasPrefix("type") || name.hasPrefix("class")
            || name.hasPrefix("constructor") || name.hasPrefix("namespace") {
            return UIColor(hex: 0x56D4DD)
        }
        if name.hasPrefix("property") || name.hasPrefix("field") || name.hasPrefix("attribute") {
            return UIColor(hex: 0xC792EA)
        }
        if name.hasPrefix("variable") || name.hasPrefix("parameter") || name.hasPrefix("identifier") {
            return color(light: 0x1B1E26, dark: 0xE6E8EE)
        }
        if name.hasPrefix("punctuation") || name.hasPrefix("bracket") || name.hasPrefix("delimiter") {
            return color(light: 0x5C6270, dark: 0x9298A5)
        }
        if name.hasPrefix("tag") {
            return UIColor(hex: 0x8B7CFF)
        }
        return nil
    }

    private func color(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }
}
