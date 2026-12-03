import SwiftUI
import UIKit

enum Theme {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    /// Main app background: light blue, or dark navy in dark mode.
    static let background = adaptive(
        light: UIColor(red: 0.839, green: 0.910, blue: 0.980, alpha: 1),
        dark: UIColor(red: 0.05, green: 0.09, blue: 0.15, alpha: 1))

    /// Muted blue-gray for hints and footers.
    static let hint = adaptive(
        light: UIColor(red: 0.29, green: 0.42, blue: 0.54, alpha: 1),
        dark: UIColor(red: 0.62, green: 0.71, blue: 0.80, alpha: 1))

    static let openText = adaptive(
        light: UIColor(red: 0.70, green: 0.11, blue: 0.11, alpha: 1),
        dark: UIColor(red: 1.00, green: 0.62, blue: 0.60, alpha: 1))

    static let closedText = adaptive(
        light: UIColor(red: 0.08, green: 0.45, blue: 0.20, alpha: 1),
        dark: UIColor(red: 0.56, green: 0.90, blue: 0.62, alpha: 1))

    static let openFill = Color.red.opacity(0.16)
    static let openBorder = Color.red.opacity(0.45)
    static let closedFill = Color.green.opacity(0.16)
    static let closedBorder = Color.green.opacity(0.45)
    static let unknownFill = Color.gray.opacity(0.14)
    static let unknownBorder = Color.gray.opacity(0.35)
}

extension Color {
    /// "RRGGBB" hex string to Color.
    init?(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    /// Color to "RRGGBB" hex string.
    func hexString() -> String? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return String(format: "%02X%02X%02X",
                      Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}
