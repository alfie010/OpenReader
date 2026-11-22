import SwiftUI

enum ReaderTheme: String, CaseIterable, Identifiable, Hashable {
    case paper
    case sage
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: "纸张"
        case .sage: "青笺"
        case .night: "夜色"
        }
    }

    var page: RGB {
        switch self {
        case .paper: RGB(0xF8F3E8)
        case .sage: RGB(0xEFF3E7)
        case .night: RGB(0x171915)
        }
    }

    var background: RGB {
        switch self {
        case .paper: RGB(0xEFE6D6)
        case .sage: RGB(0xE1E6D9)
        case .night: RGB(0x0D0F0D)
        }
    }

    var ink: RGB {
        switch self {
        case .paper: RGB(0x2F2A22)
        case .sage: RGB(0x293027)
        case .night: RGB(0xD8D2C4)
        }
    }

    var secondaryInk: RGB {
        switch self {
        case .paper: RGB(0x8A8172)
        case .sage: RGB(0x7C8577)
        case .night: RGB(0x989287)
        }
    }

    var accent: RGB {
        switch self {
        case .paper: RGB(0xA45E3C)
        case .sage: RGB(0x55715B)
        case .night: RGB(0xC28E5D)
        }
    }

    var pageColor: Color { page.color() }
    var backgroundColor: Color { background.color() }
    var inkColor: Color { ink.color() }
    var secondaryInkColor: Color { secondaryInk.color() }
    var accentColor: Color { accent.color() }
    var inkPlatformColor: ReaderColor { ink.platformColor }
    var accentPlatformColor: ReaderColor { accent.platformColor }

    var preferredColorScheme: ColorScheme {
        self == .night ? .dark : .light
    }
}

enum ReaderLineSpacing: String, CaseIterable, Identifiable {
    case compact
    case normal
    case relaxed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "紧凑"
        case .normal: "标准"
        case .relaxed: "宽松"
        }
    }

    var factor: CGFloat {
        switch self {
        case .compact: 0.30
        case .normal: 0.47
        case .relaxed: 0.66
        }
    }
}

enum ReaderSettingsKeys {
    static let fontSize = "reader.fontSize"
    static let theme = "reader.theme"
    static let lineSpacing = "reader.lineSpacing"
}

enum ReaderFonts {
    static func body(size: CGFloat) -> ReaderFont {
        #if canImport(UIKit)
        let system = UIFont.systemFont(ofSize: size, weight: .regular)
        if let descriptor = system.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return system
        #elseif canImport(AppKit)
        let system = NSFont.systemFont(ofSize: size, weight: .regular)
        if let descriptor = system.fontDescriptor.withDesign(.serif) {
            return NSFont(descriptor: descriptor, size: size) ?? system
        }
        return system
        #endif
    }
}
