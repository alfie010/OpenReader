import Foundation
import SwiftUI

nonisolated enum NotePaperTemplate: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case blank
    case lined
    case grid
    case dotGrid
    case cornell

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blank: L10n.tr("空白纸")
        case .lined: L10n.tr("横线纸")
        case .grid: L10n.tr("方格纸")
        case .dotGrid: L10n.tr("点阵纸")
        case .cornell: L10n.tr("康奈尔")
        }
    }

    var subtitle: String {
        switch self {
        case .blank: L10n.tr("自由涂写与草图")
        case .lined: L10n.tr("适合长文与摘录")
        case .grid: L10n.tr("公式推导与图表")
        case .dotGrid: L10n.tr("轻盈对齐与手账")
        case .cornell: L10n.tr("线索、笔记与总结")
        }
    }

    var systemImage: String {
        switch self {
        case .blank: "doc"
        case .lined: "line.3.horizontal"
        case .grid: "grid"
        case .dotGrid: "circle.grid.3x3"
        case .cornell: "rectangle.split.2x2"
        }
    }
}

nonisolated enum NotePaperTone: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case ivory
    case warmCream
    case kraft
    case sage
    case nightSlate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ivory: L10n.tr("素白")
        case .warmCream: L10n.tr("暖米")
        case .kraft: L10n.tr("牛皮")
        case .sage: L10n.tr("青笺")
        case .nightSlate: L10n.tr("夜墨")
        }
    }

    var isDark: Bool {
        self == .nightSlate
    }

    var backgroundHex: UInt32 {
        switch self {
        case .ivory: 0xFAF9F6
        case .warmCream: 0xF5EFE2
        case .kraft: 0xE6D7BE
        case .sage: 0xEBF1E9
        case .nightSlate: 0x1D2026
        }
    }

    var ruleLineHex: UInt32 {
        switch self {
        case .ivory: 0xC9CFD8
        case .warmCream: 0xD2C6B2
        case .kraft: 0xB8A17E
        case .sage: 0xB7C7B5
        case .nightSlate: 0x353B47
        }
    }

    var marginAccentHex: UInt32 {
        switch self {
        case .ivory: 0xD9827C
        case .warmCream: 0xCB7E6A
        case .kraft: 0xA6674C
        case .sage: 0x6F9678
        case .nightSlate: 0x6C7A96
        }
    }

    var inkHex: UInt32 {
        switch self {
        case .ivory: 0x22252A
        case .warmCream: 0x2B2620
        case .kraft: 0x352B20
        case .sage: 0x222D25
        case .nightSlate: 0xE6E9F0
        }
    }

    var backgroundColor: Color { Color(hex: backgroundHex) }
    var ruleLineColor: Color { Color(hex: ruleLineHex) }
    var marginAccentColor: Color { Color(hex: marginAccentHex) }
    var inkColor: Color { Color(hex: inkHex) }
}

nonisolated struct ReaderNotebook: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var paperTemplate: NotePaperTemplate
    var paperTone: NotePaperTone
    var pageCount: Int
    var categoryIDs: [UUID]
    var createdAt: Date
    var updatedAt: Date
    var lastOpenedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        paperTemplate: NotePaperTemplate = .lined,
        paperTone: NotePaperTone = .warmCream,
        pageCount: Int = 1,
        categoryIDs: [UUID] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now,
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.paperTemplate = paperTemplate
        self.paperTone = paperTone
        self.pageCount = max(1, pageCount)
        self.categoryIDs = categoryIDs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, paperTemplate, paperTone, pageCount, categoryIDs, createdAt, updatedAt, lastOpenedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        paperTemplate = try container.decodeIfPresent(NotePaperTemplate.self, forKey: .paperTemplate) ?? .lined
        paperTone = try container.decodeIfPresent(NotePaperTone.self, forKey: .paperTone) ?? .warmCream
        pageCount = max(1, try container.decodeIfPresent(Int.self, forKey: .pageCount) ?? 1)
        categoryIDs = try container.decodeIfPresent([UUID].self, forKey: .categoryIDs) ?? []
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
    }

    var activityDate: Date {
        max(lastOpenedAt ?? createdAt, updatedAt)
    }
}

/// An image (photo, file, or reader screenshot) placed on a notebook page in canonical `0...1` coordinates.
nonisolated struct NotebookImageItem: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    /// Relative filename inside `Notes/<notebookID>/images/<fileName>`.
    let fileName: String
    /// Normalized top-left X in canonical page coordinates (`0...1`).
    var x: Double
    /// Normalized top-left Y in canonical page coordinates (`0...1`).
    var y: Double
    /// Normalized width in canonical page coordinates (`0...1`).
    var width: Double
    /// Normalized height in canonical page coordinates (`0...1`).
    var height: Double
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        fileName: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.fileName = fileName
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

enum NotebookCanvasMetrics {
    /// Canonical 3:4 aspect canvas so strokes align identically between floating card and standalone full-screen editor.
    static let canonicalSize = CGSize(width: 1000, height: 1333)
    static let aspectRatio: CGFloat = canonicalSize.width / canonicalSize.height
}

enum LibraryDestination: Hashable {
    case book(ReaderBook)
    case notebook(UUID)
    case rssFeed(UUID)
    case webBrowser(String)
}
