import SwiftUI
import UIKit

enum Theme {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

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
