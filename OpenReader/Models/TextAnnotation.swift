import Foundation
import SwiftUI
import CoreGraphics

nonisolated struct TextRange: Codable, Hashable, Sendable {
    var location: Int
    var length: Int

    init(location: Int, length: Int) {
        self.location = max(0, location)
        self.length = max(0, length)
    }

    init(_ nsRange: NSRange) {
        self.location = max(0, nsRange.location)
        self.length = max(0, nsRange.length)
    }

    var end: Int { location + length }

    var nsRange: NSRange {
        NSRange(location: location, length: length)
    }

    func intersects(_ other: NSRange) -> Bool {
        guard length > 0, other.length > 0 else { return false }
        return location < NSMaxRange(other) && end > other.location
    }

    func intersection(_ other: NSRange) -> NSRange? {
        let start = max(location, other.location)
        let stop = min(end, NSMaxRange(other))
        guard stop > start else { return nil }
        return NSRange(location: start, length: stop - start)
    }
}

nonisolated enum AnnotationStyle: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case highlight
    case underline

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highlight: L10n.tr("高亮")
        case .underline: L10n.tr("下划线")
        }
    }

    var systemImage: String {
        switch self {
        case .highlight: "highlighter"
        case .underline: "underline"
        }
    }
}

nonisolated enum AnnotationColor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case amber
    case sage
    case rose
    case sky
    case lavender

    var id: String { rawValue }

    var title: String {
        switch self {
        case .amber: L10n.tr("琥珀")
        case .sage: L10n.tr("青绿")
        case .rose: L10n.tr("朱砂")
        case .sky: L10n.tr("晴蓝")
        case .lavender: L10n.tr("浅紫")
        }
    }

    private var swatchHex: UInt32 {
        switch self {
        case .amber: 0xE8B948
        case .sage: 0x6CA876
        case .rose: 0xDF7A73
        case .sky: 0x5EA3D6
        case .lavender: 0x9C80D4
        }
    }

    var swatchColor: Color {
        Color(hex: swatchHex)
    }

    func highlightCGColor(isDarkTheme: Bool) -> CGColor {
        let hex = swatchHex
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        let alpha: CGFloat = isDarkTheme ? 0.30 : 0.32
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    func underlineCGColor(isDarkTheme: Bool) -> CGColor {
        let hex = swatchHex
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        let alpha: CGFloat = isDarkTheme ? 0.88 : 0.85
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

nonisolated struct TextAnnotation: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let bookID: UUID
    var range: TextRange
    var quote: String
    var color: AnnotationColor
    var style: AnnotationStyle
    var note: String?
    var linkedNotebookID: UUID?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        bookID: UUID,
        range: TextRange,
        quote: String,
        color: AnnotationColor = .amber,
        style: AnnotationStyle = .highlight,
        note: String? = nil,
        linkedNotebookID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.bookID = bookID
        self.range = range
        self.quote = quote
        self.color = color
        self.style = style
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        self.linkedNotebookID = linkedNotebookID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var hasNote: Bool {
        guard let note else { return false }
        return !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasLinkedNotebook: Bool {
        linkedNotebookID != nil
    }
}
