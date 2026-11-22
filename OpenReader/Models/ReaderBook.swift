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

    static let start = ReadingLocation()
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
