import Foundation
import Observation
import PDFKit
import UniformTypeIdentifiers

@Observable
@MainActor
final class LibraryStore {
    private(set) var books: [ReaderBook] = []
    private(set) var storageError: String?

    private let documentsURL: URL
    private let coversURL: URL
    private let indexURL: URL
    private let fileManager = FileManager.default

    init(rootURL: URL? = nil) {
        let base = rootURL ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenReader", isDirectory: true)
        documentsURL = base.appendingPathComponent("Documents", isDirectory: true)
        coversURL = base.appendingPathComponent("Covers", isDirectory: true)
        indexURL = base.appendingPathComponent("library.json", isDirectory: false)

        do {
            try fileManager.createDirectory(at: documentsURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: coversURL, withIntermediateDirectories: true)
            try loadIndex()
        } catch {
            storageError = error.localizedDescription
        }
    }

    func fileURL(for book: ReaderBook) -> URL {
        documentsURL.appendingPathComponent(book.fileName, isDirectory: false)
    }

    func coverURL(for book: ReaderBook) -> URL? {
        let url = coversURL.appendingPathComponent("\(book.id.uuidString).jpg")
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func importFile(from sourceURL: URL) async throws -> ReaderBook {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let format = try Self.format(for: sourceURL)
        let values = try? sourceURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        if values?.isRegularFile == false {
            throw LibraryError.notAFile
        }

        let id = UUID()
        let sourceExtension = sourceURL.pathExtension.lowercased()
        let fileExtension = sourceExtension.isEmpty
            ? (format == .pdf ? "pdf" : "txt")
            : sourceExtension
        let storedName = "\(id.uuidString).\(fileExtension)"
        let destination = documentsURL.appendingPathComponent(storedName, isDirectory: false)
        let destinationFolder = documentsURL

        let size: Int64 = try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)
            let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
            return (attributes[.size] as? NSNumber)?.int64Value ?? 0
        }.value

        var title = sourceURL.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty {
            title = format == .pdf ? "未命名 PDF" : "未命名文本"
        }

        if format == .pdf {
            let destinationURL = destination
            let metadataTitle: String? = await Task.detached(priority: .utility) { () -> String? in
                guard let pdf = PDFDocument(url: destinationURL),
                      let value = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
                else {
                    return nil
                }
                return value
            }.value

            if let metadataTitle {
                let cleaned = metadataTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if cleaned.count >= 2 && cleaned.count <= 80 {
                    title = cleaned
                }
            }
        }

        let book = ReaderBook(
            id: id,
            title: title,
            fileName: storedName,
            format: format,
            fileSize: size,
            importedAt: .now,
            lastOpenedAt: nil,
            location: .start
        )

        if format == .pdf {
            let coverURL = coversURL.appendingPathComponent("\(id.uuidString).jpg")
            await PDFDocumentRenderer.writeCover(from: destination, to: coverURL)
        }

        books.append(book)
        sortBooks()
        persist()
        return book
    }

    func markOpened(_ bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].lastOpenedAt = .now
        sortBooks()
        persist()
    }

    func updateProgress(
        bookID: UUID,
        pageIndex: Int,
        characterOffset: Int,
        fraction: Double
    ) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        let clampedFraction = min(max(fraction, 0), 1)
        let newLocation = ReadingLocation(
            pageIndex: max(0, pageIndex),
            characterOffset: max(0, characterOffset),
            fraction: clampedFraction
        )
        guard books[index].location != newLocation else { return }
        books[index].location = newLocation
        persist()
    }

    func delete(_ book: ReaderBook) {
        try? fileManager.removeItem(at: fileURL(for: book))
        if let coverURL = coverURL(for: book) {
            try? fileManager.removeItem(at: coverURL)
        }
        books.removeAll { $0.id == book.id }
        persist()
    }

    func clearError() {
        storageError = nil
    }

    private static func format(for url: URL) throws -> BookFormat {
        switch url.pathExtension.lowercased() {
        case "pdf":
            return .pdf
        case "txt", "text":
            return .text
        default:
            let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
            if type?.conforms(to: .pdf) == true {
                return .pdf
            }
            if type?.conforms(to: .plainText) == true {
                return .text
            }
            throw LibraryError.unsupportedType
        }
    }

    private func loadIndex() throws {
        guard fileManager.fileExists(atPath: indexURL.path) else { return }
        let data = try Data(contentsOf: indexURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        books = try decoder.decode([ReaderBook].self, from: data)
        sortBooks()
    }

    private func persist() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(books)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            storageError = error.localizedDescription
        }
    }

    private func sortBooks() {
        books.sort { lhs, rhs in
            if lhs.activityDate != rhs.activityDate {
                return lhs.activityDate > rhs.activityDate
            }
            return lhs.importedAt > rhs.importedAt
        }
    }
}

enum LibraryError: LocalizedError {
    case unsupportedType
    case notAFile
    case emptyDocument

    var errorDescription: String? {
        switch self {
        case .unsupportedType: "请选择 TXT 或 PDF 文件。"
        case .notAFile: "这个项目不是可读取的文件。"
        case .emptyDocument: "文档内容为空。"
        }
    }
}
