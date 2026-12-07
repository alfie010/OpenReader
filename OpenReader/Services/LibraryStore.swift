import Foundation
import Observation
import PDFKit
import UniformTypeIdentifiers

@Observable
@MainActor
final class LibraryStore {
    private(set) var books: [ReaderBook] = []
    private(set) var categories: [ReaderCategory] = []
    private(set) var storageError: String?

    let rootDirectoryURL: URL
    private let documentsURL: URL
    private let coversURL: URL
    private let indexURL: URL
    private let categoriesURL: URL
    private let fileManager = FileManager.default
    let textCache: TextBookCache
    let annotationStore: AnnotationStore
    let pdfAnnotationStore: PDFAnnotationStore
    let pdfDrawingStore: PDFDrawingStore
    let bibTeXStore: BibTeXStore
    let aiStore: AIStore
    let notebookStore: NotebookStore
    let rssStore: RSSStore
    let syncEngine: ICloudGitSyncEngine

    init(rootURL: URL? = nil) {
        let base = rootURL ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenReader", isDirectory: true)
        rootDirectoryURL = base
        documentsURL = base.appendingPathComponent("Documents", isDirectory: true)
        coversURL = base.appendingPathComponent("Covers", isDirectory: true)
        indexURL = base.appendingPathComponent("library.json", isDirectory: false)
        categoriesURL = base.appendingPathComponent("categories.json", isDirectory: false)
        textCache = TextBookCache(cacheRootURL: base.appendingPathComponent("Cache", isDirectory: true))
        annotationStore = AnnotationStore(directoryURL: base.appendingPathComponent("Annotations", isDirectory: true))
        pdfAnnotationStore = PDFAnnotationStore(directoryURL: base.appendingPathComponent("PDFAnnotations", isDirectory: true))
        pdfDrawingStore = PDFDrawingStore(directoryURL: base.appendingPathComponent("Drawings", isDirectory: true))
        bibTeXStore = BibTeXStore(directoryURL: base.appendingPathComponent("BibTeX", isDirectory: true))
        aiStore = AIStore(directoryURL: base.appendingPathComponent("AI", isDirectory: true))
        notebookStore = NotebookStore(directoryURL: base.appendingPathComponent("Notes", isDirectory: true))
        rssStore = RSSStore(directoryURL: base.appendingPathComponent("RSS", isDirectory: true))
        syncEngine = ICloudGitSyncEngine(localRootURL: base)

        do {
            try fileManager.createDirectory(at: documentsURL, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: coversURL, withIntermediateDirectories: true)
            try loadCategories()
            try loadIndex()
        } catch {
            storageError = error.localizedDescription
        }

        notebookStore.attachMutationHandler { [weak self] in
            self?.syncEngine.scheduleAutoIncrementalSync()
        }
        rssStore.attachMutationHandler { [weak self] in
            self?.syncEngine.scheduleAutoIncrementalSync()
        }

        syncEngine.attachReloadHandler { [weak self] in
            self?.reloadAllFromDisk()
        }
    }

    func reloadAllFromDisk() {
        do {
            categories = []
            try loadCategories()
            books = []
            try loadIndex()
        } catch {
            storageError = error.localizedDescription
        }
        annotationStore.reloadAllFromDisk()
        pdfAnnotationStore.reloadAllFromDisk()
        pdfDrawingStore.reloadAllFromDisk()
        bibTeXStore.reloadAllFromDisk()
        aiStore.reloadAllFromDisk()
        notebookStore.reloadAllFromDisk()
        rssStore.reloadAllFromDisk()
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
            if format == .text {
                // Decode and normalize once on import so future opens read clean UTF-8 directly.
                let loaded = try TextFileLoader.loadDocument(from: sourceURL)
                if loaded.wasAlreadyNormalizedUTF8 {
                    try FileManager.default.copyItem(at: sourceURL, to: destination)
                } else {
                    let utf8Data = Data(loaded.text.utf8)
                    try utf8Data.write(to: destination, options: .atomic)
                }
            } else {
                try FileManager.default.copyItem(at: sourceURL, to: destination)
            }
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

        // Automatically enrich BibTeX metadata in the background on PDF import (Zotero-style).
        if format == .pdf {
            let pdfURL = destination
            let importedBookID = id
            let fallbackTitle = title
            Task { [weak self] in
                guard let self else { return }
                let (entry, warning) = await BibTeXLookupService.lookup(
                    pdfURL: pdfURL,
                    fallbackTitle: fallbackTitle
                )
                self.bibTeXStore.save(entry, for: importedBookID)
                if warning == nil,
                   !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let cleanTitle = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cleanTitle.count >= 4 && cleanTitle.count <= 140 {
                        self.renameBook(importedBookID, title: cleanTitle)
                    }
                }
            }
        }

        return book
    }

    func renameBook(_ bookID: UUID, title: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let index = books.firstIndex(where: { $0.id == bookID }),
              books[index].title != cleaned
        else {
            return
        }
        books[index].title = cleaned
        persist()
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
        fraction: Double,
        pdfZoomScale: Double = 1.0,
        pdfPanX: Double = 0.0,
        pdfPanY: Double = 0.0
    ) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        let clampedFraction = min(max(fraction, 0), 1)
        let clampedZoom = min(max(pdfZoomScale, 1.0), 4.0)
        let newLocation = ReadingLocation(
            pageIndex: max(0, pageIndex),
            characterOffset: max(0, characterOffset),
            fraction: clampedFraction,
            pdfZoomScale: clampedZoom,
            pdfPanX: clampedZoom > 1.01 ? pdfPanX : 0.0,
            pdfPanY: clampedZoom > 1.01 ? pdfPanY : 0.0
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
        textCache.removeAll(for: book.id)
        annotationStore.removeAll(for: book.id)
        pdfAnnotationStore.removeAll(for: book.id)
        pdfDrawingStore.removeAll(for: book.id)
        bibTeXStore.removeAll(for: book.id)
        aiStore.removeAll(for: book.id)
        books.removeAll { $0.id == book.id }
        persist()
    }

    func updateLinkedNotebook(bookID: UUID, notebookID: UUID?) {
        guard let index = books.firstIndex(where: { $0.id == bookID }),
              books[index].linkedNotebookID != notebookID
        else { return }
        books[index].linkedNotebookID = notebookID
        persist()
    }

    func deleteNotebook(_ notebookID: UUID) {
        var booksChanged = false
        for idx in books.indices where books[idx].linkedNotebookID == notebookID {
            books[idx].linkedNotebookID = nil
            booksChanged = true
        }
        if booksChanged {
            persist()
        }
        annotationStore.clearLinkedNotebook(notebookID)
        pdfAnnotationStore.clearLinkedNotebook(notebookID)
        notebookStore.deleteNotebook(notebookID)
    }

    func deleteRSSFeed(_ feedID: UUID) {
        aiStore.removeAll(for: feedID)
        rssStore.deleteFeed(feedID)
    }

    func booksLinked(to notebookID: UUID) -> [ReaderBook] {
        books.filter { $0.linkedNotebookID == notebookID }
    }

    func clearError() {
        storageError = nil
    }

    // MARK: - Categories (Multi-Category Support for Both PDF & TXT)

    @discardableResult
    func createCategory(name: String, colorHex: UInt32? = nil) -> ReaderCategory? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = categories.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let palette = ReaderCategory.paletteHexes
        let resolvedColor = colorHex ?? palette[categories.count % palette.count]
        let category = ReaderCategory(name: trimmed, colorHex: resolvedColor)
        categories.append(category)
        persistCategories()
        return category
    }

    func updateCategory(_ id: UUID, name: String, colorHex: UInt32? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = categories.firstIndex(where: { $0.id == id })
        else {
            return
        }
        let duplicate = categories.contains {
            $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        guard !duplicate else { return }
        categories[index].name = trimmed
        if let colorHex {
            categories[index].colorHex = colorHex
        }
        persistCategories()
    }

    func deleteCategory(_ id: UUID) {
        let before = categories.count
        categories.removeAll { $0.id == id }
        guard categories.count != before else { return }
        persistCategories()

        var booksChanged = false
        for i in books.indices {
            let countBefore = books[i].categoryIDs.count
            books[i].categoryIDs.removeAll { $0 == id }
            if books[i].categoryIDs.count != countBefore {
                booksChanged = true
            }
        }
        if booksChanged {
            persist()
        }
        notebookStore.removeCategoryFromAll(id)
        rssStore.removeCategoryFromAll(id)
    }

    func toggleCategory(_ categoryID: UUID, for bookID: UUID) {
        guard categories.contains(where: { $0.id == categoryID }),
              let index = books.firstIndex(where: { $0.id == bookID })
        else {
            return
        }
        if let existingIdx = books[index].categoryIDs.firstIndex(of: categoryID) {
            books[index].categoryIDs.remove(at: existingIdx)
        } else {
            books[index].categoryIDs.append(categoryID)
        }
        persist()
    }

    func addCategory(_ categoryID: UUID, to bookID: UUID) {
        guard categories.contains(where: { $0.id == categoryID }),
              let index = books.firstIndex(where: { $0.id == bookID }),
              !books[index].categoryIDs.contains(categoryID)
        else {
            return
        }
        books[index].categoryIDs.append(categoryID)
        persist()
    }

    func categories(for book: ReaderBook) -> [ReaderCategory] {
        guard !book.categoryIDs.isEmpty else { return [] }
        let idSet = Set(book.categoryIDs)
        return categories.filter { idSet.contains($0.id) }
    }

    func categories(for notebook: ReaderNotebook) -> [ReaderCategory] {
        guard !notebook.categoryIDs.isEmpty else { return [] }
        let idSet = Set(notebook.categoryIDs)
        return categories.filter { idSet.contains($0.id) }
    }

    func categories(for feed: RSSFeed) -> [ReaderCategory] {
        guard !feed.categoryIDs.isEmpty else { return [] }
        let idSet = Set(feed.categoryIDs)
        return categories.filter { idSet.contains($0.id) }
    }

    func bookCount(in categoryID: UUID) -> Int {
        books.filter { $0.categoryIDs.contains(categoryID) }.count
            + notebookStore.notebooks.filter { $0.categoryIDs.contains(categoryID) }.count
            + rssStore.feeds.filter { $0.categoryIDs.contains(categoryID) }.count
    }

    func uncategorizedBookCount() -> Int {
        let validIDs = Set(categories.map(\.id))
        let uncatBooks = books.filter { book in
            !book.categoryIDs.contains(where: { validIDs.contains($0) })
        }.count
        let uncatNotes = notebookStore.notebooks.filter { note in
            !note.categoryIDs.contains(where: { validIDs.contains($0) })
        }.count
        let uncatFeeds = rssStore.feeds.filter { feed in
            !feed.categoryIDs.contains(where: { validIDs.contains($0) })
        }.count
        return uncatBooks + uncatNotes + uncatFeeds
    }

    private func loadCategories() throws {
        guard fileManager.fileExists(atPath: categoriesURL.path) else { return }
        let data = try Data(contentsOf: categoriesURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        categories = try decoder.decode([ReaderCategory].self, from: data)
    }

    private func persistCategories() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(categories)
            try data.write(to: categoriesURL, options: .atomic)
            syncEngine.scheduleAutoIncrementalSync()
        } catch {
            storageError = error.localizedDescription
        }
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
            syncEngine.scheduleAutoIncrementalSync()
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
        case .unsupportedType: L10n.tr("请选择 TXT 或 PDF 文件。")
        case .notAFile: L10n.tr("这个项目不是可读取的文件。")
        case .emptyDocument: L10n.tr("文档内容为空。")
        }
    }
}
