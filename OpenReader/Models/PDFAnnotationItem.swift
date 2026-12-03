import Foundation
import CoreGraphics

/// Resolution-independent rectangle in top-left normalized page coordinates `[0, 1]`.
nonisolated struct NormalizedRect: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = min(max(x, 0), 1)
        self.y = min(max(y, 0), 1)
        self.width = max(0, min(width, 1 - self.x))
        self.height = max(0, min(height, 1 - self.y))
    }

    func rect(in size: CGSize) -> CGRect {
        CGRect(
            x: x * size.width,
            y: y * size.height,
            width: width * size.width,
            height: height * size.height
        )
    }
}

nonisolated struct PDFAnnotationItem: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let bookID: UUID
    let pageIndex: Int
    var rects: [NormalizedRect]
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
        pageIndex: Int,
        rects: [NormalizedRect],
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
        self.pageIndex = pageIndex
        self.rects = rects
        self.quote = quote
        self.color = color
        self.style = style
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = (trimmed?.isEmpty == false) ? trimmed : nil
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

struct PDFActiveSelection: Equatable {
    let pageIndex: Int
    let startPoint: CGPoint // normalized [0, 1] top-left
    let endPoint: CGPoint   // normalized [0, 1] top-left
    let rects: [NormalizedRect]
    let quote: String
}
