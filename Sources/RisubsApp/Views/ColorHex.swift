import AppKit
import SwiftUI

enum ColorHex {
    static func rgb(from hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            return (0.38, 0.40, 0.95)
        }
        let r = CGFloat((value & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((value & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(value & 0x0000FF) / 255.0
        return (r, g, b)
    }

    static func color(from hex: String) -> Color {
        let c = rgb(from: hex)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    static func nsColor(from hex: String) -> NSColor {
        let c = rgb(from: hex)
        return NSColor(calibratedRed: c.r, green: c.g, blue: c.b, alpha: 1.0)
    }
}
