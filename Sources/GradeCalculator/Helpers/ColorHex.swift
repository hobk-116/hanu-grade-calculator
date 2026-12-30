import SwiftUI
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

private func parseHexRGB(_ hex: String) -> (r: Double, g: Double, b: Double) {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var int: UInt64 = 0
    Scanner(string: cleaned).scanHexInt64(&int)
    let r, g, b: UInt64
    switch cleaned.count {
    case 6:
        r = (int >> 16) & 0xFF
        g = (int >> 8) & 0xFF
        b = int & 0xFF
    default:
        r = 128; g = 128; b = 128
    }
    return (Double(r) / 255.0, Double(g) / 255.0, Double(b) / 255.0)
}

extension Color {
    init(hex: String) {
        let rgb = parseHexRGB(hex)
        self.init(
            .sRGB,
            red: rgb.r,
            green: rgb.g,
            blue: rgb.b,
            opacity: 1.0
        )
    }

    func toHexString() -> String {
        #if canImport(AppKit)
        let nsColor = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.gray
        let r = Int(round(nsColor.redComponent * 255))
        let g = Int(round(nsColor.greenComponent * 255))
        let b = Int(round(nsColor.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
        #elseif canImport(UIKit)
        var r: CGFloat = 0.5
        var g: CGFloat = 0.5
        var b: CGFloat = 0.5
        var a: CGFloat = 1.0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(
            format: "#%02X%02X%02X",
            Int(round(min(1, max(0, r)) * 255)),
            Int(round(min(1, max(0, g)) * 255)),
            Int(round(min(1, max(0, b)) * 255))
        )
        #else
        return "#808080"
        #endif
    }
}

#if canImport(AppKit)
extension NSColor {
    convenience init(hex: String) {
        let rgb = parseHexRGB(hex)
        self.init(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
    }
}
#elseif canImport(UIKit)
extension UIColor {
    convenience init(hex: String) {
        let rgb = parseHexRGB(hex)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
    }
}
#endif
