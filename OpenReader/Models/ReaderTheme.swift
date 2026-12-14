import SwiftUI

enum ReaderTheme: String, CaseIterable, Identifiable, Hashable {
    case paper
    case sage
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: L10n.tr("纸张")
        case .sage: L10n.tr("青笺")
        case .night: L10n.tr("夜色")
        }
    }

    var page: RGB {
        switch self {
        case .paper: RGB(0xF8F3E8)
        case .sage: RGB(0xEFF3E7)
        case .night: RGB(0x171915)
        }
    }

    var pageBackside: RGB {
        switch self {
        case .paper: RGB(0xEEE6D6)
        case .sage: RGB(0xE2E8D9)
        case .night: RGB(0x121410)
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
    var pageBacksidePlatformColor: ReaderColor { pageBackside.platformColor }

    var preferredColorScheme: ColorScheme {
        self == .night ? .dark : .light
    }
}

enum ReaderTypographyPreset: String, CaseIterable, Identifiable {
    case compact
    case snug
    case normal
    case comfortable
    case relaxed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: L10n.tr("紧凑")
        case .snug: L10n.tr("偏小")
        case .normal: L10n.tr("标准")
        case .comfortable: L10n.tr("舒适")
        case .relaxed: L10n.tr("宽松")
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .compact: 17.5
        case .snug: 20.5
        case .normal: 23.5
        case .comfortable: 26.5
        case .relaxed: 29.5
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .compact: 7.5
        case .snug: 10.5
        case .normal: 14
        case .comfortable: 17.5
        case .relaxed: 21.5
        }
    }
}

enum TextLandscapeLayoutMode: String, CaseIterable, Identifiable {
    /// Current mode: splits a single canonical portrait page into left/right halves in landscape.
    case splitSinglePage
    /// Dual full pages: displays two complete vertical pages side by side (left = page N, right = page N+1).
    case dualFullPages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .splitSinglePage: L10n.tr("单页分栏")
        case .dualFullPages: L10n.tr("双页竖排")
        }
    }

    var subtitle: String {
        switch self {
        case .splitSinglePage: L10n.tr("单页拆分左右两栏")
        case .dualFullPages: L10n.tr("左右各一页完整竖向")
        }
    }

    var systemImage: String {
        switch self {
        case .splitSinglePage: "rectangle.split.2x1"
        case .dualFullPages: "book.pages"
        }
    }
}

enum ReaderSettingsKeys {
    static let theme = "reader.theme"
    static let typographyPreset = "reader.lineSpacing"
    static let textLandscapeLayout = "reader.textLandscapeLayout"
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
