import SwiftUI

#if canImport(UIKit)
import UIKit
typealias ReaderFont = UIFont
typealias ReaderColor = UIColor
typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias ReaderFont = NSFont
typealias ReaderColor = NSColor
typealias PlatformImage = NSImage
#endif

extension Color {
    nonisolated init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// RGB components shared between SwiftUI and the platform text engines.
struct RGB: Hashable {
    let red: Double
    let green: Double
    let blue: Double

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    func color(opacity: Double = 1) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }

    var platformColor: ReaderColor {
        #if canImport(UIKit)
        UIColor(red: red, green: green, blue: blue, alpha: 1)
        #else
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        #endif
    }
}
