import Foundation

enum BookFormat: String, Codable, Hashable, Sendable {
    case text
    case pdf

    var title: String {
        switch self {
        case .text: "TXT"
        case .pdf: "PDF"
        }
    }
}

struct ReadingLocation: Codable, Hashable, Sendable {
    var pageIndex: Int = 0
    var characterOffset: Int = 0
    var fraction: Double = 0
    var pdfZoomScale: Double = 1.0
    var pdfPanX: Double = 0.0
    var pdfPanY: Double = 0.0

    static let start = ReadingLocation()

    init(
        pageIndex: Int = 0,
        characterOffset: Int = 0,
        fraction: Double = 0,
        pdfZoomScale: Double = 1.0,
        pdfPanX: Double = 0.0,
        pdfPanY: Double = 0.0
    ) {
        self.pageIndex = pageIndex
        self.characterOffset = characterOffset
        self.fraction = fraction
        self.pdfZoomScale = pdfZoomScale
        self.pdfPanX = pdfPanX
        self.pdfPanY = pdfPanY
    }

    private enum CodingKeys: String, CodingKey {
        case pageIndex, characterOffset, fraction, pdfZoomScale, pdfPanX, pdfPanY
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pageIndex = try container.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        characterOffset = try container.decodeIfPresent(Int.self, forKey: .characterOffset) ?? 0
        fraction = try container.decodeIfPresent(Double.self, forKey: .fraction) ?? 0
        pdfZoomScale = try container.decodeIfPresent(Double.self, forKey: .pdfZoomScale) ?? 1.0
        pdfPanX = try container.decodeIfPresent(Double.self, forKey: .pdfPanX) ?? 0.0
        pdfPanY = try container.decodeIfPresent(Double.self, forKey: .pdfPanY) ?? 0.0
    }
}

struct ReaderCategory: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var colorHex: UInt32
    var createdAt: Date

    static let paletteHexes: [UInt32] = [
        0xA45E3C, // Terracotta
        0x55715B, // Sage
        0x3D5A73, // Slate Blue
        0x7D5372, // Plum
        0xB8842E, // Ochre
        0x5C574F  // Charcoal
    ]

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: UInt32 = 0xA45E3C,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}

struct ReaderBook: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var fileName: String
    var format: BookFormat
    var fileSize: Int64
    var importedAt: Date
    var lastOpenedAt: Date?
    var location: ReadingLocation
    var categoryIDs: [UUID]
    var linkedNotebookID: UUID?

    init(
        id: UUID,
        title: String,
        fileName: String,
        format: BookFormat,
        fileSize: Int64,
        importedAt: Date,
        lastOpenedAt: Date?,
        location: ReadingLocation,
        categoryIDs: [UUID] = [],
        linkedNotebookID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.format = format
        self.fileSize = fileSize
        self.importedAt = importedAt
        self.lastOpenedAt = lastOpenedAt
        self.location = location
        self.categoryIDs = categoryIDs
        self.linkedNotebookID = linkedNotebookID
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, fileName, format, fileSize, importedAt, lastOpenedAt, location, categoryIDs, linkedNotebookID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        fileName = try container.decode(String.self, forKey: .fileName)
        format = try container.decode(BookFormat.self, forKey: .format)
        fileSize = try container.decode(Int64.self, forKey: .fileSize)
        importedAt = try container.decode(Date.self, forKey: .importedAt)
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        location = try container.decodeIfPresent(ReadingLocation.self, forKey: .location) ?? .start
        categoryIDs = try container.decodeIfPresent([UUID].self, forKey: .categoryIDs) ?? []
        linkedNotebookID = try container.decodeIfPresent(UUID.self, forKey: .linkedNotebookID)
    }

    var progress: Double {
        min(max(location.fraction, 0), 1)
    }

    var wasOpened: Bool {
        lastOpenedAt != nil
    }

    var activityDate: Date {
        lastOpenedAt ?? importedAt
    }

}
