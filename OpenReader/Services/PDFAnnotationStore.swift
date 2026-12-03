import Foundation
import Observation

@Observable
@MainActor
final class PDFAnnotationStore {
    private let directoryURL: URL
    private var loadedBooks: Set<UUID> = []
    private var itemsByBook: [UUID: [PDFAnnotationItem]] = [:]
    private(set) var revision = 0

    init(directoryURL: URL) {
        self.directoryURL = directoryURL
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    func annotations(for bookID: UUID) -> [PDFAnnotationItem] {
        itemsByBook[bookID] ?? []
    }

    func reloadAllFromDisk() {
        let previouslyLoaded = loadedBooks
        loadedBooks.removeAll()
        itemsByBook.removeAll()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for bookID in previouslyLoaded {
            let url = fileURL(for: bookID)
            if FileManager.default.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url),
               let decoded = try? decoder.decode([PDFAnnotationItem].self, from: data) {
                itemsByBook[bookID] = Self.sorted(decoded)
            }
            loadedBooks.insert(bookID)
        }
        revision += 1
    }

    func annotations(for bookID: UUID, pageIndex: Int) -> [PDFAnnotationItem] {
        (itemsByBook[bookID] ?? []).filter { $0.pageIndex == pageIndex }
    }

    func annotation(id: UUID, bookID: UUID) -> PDFAnnotationItem? {
        itemsByBook[bookID]?.first(where: { $0.id == id })
    }

    func loadIfNeeded(for bookID: UUID) async {
        guard !loadedBooks.contains(bookID) else { return }
        let url = fileURL(for: bookID)
        let decoded: [PDFAnnotationItem] = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url)
            else {
                return []
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([PDFAnnotationItem].self, from: data)) ?? []
        }.value

        guard !loadedBooks.contains(bookID) else { return }
        loadedBooks.insert(bookID)
        itemsByBook[bookID] = Self.sorted(decoded)
        revision += 1
    }

    @discardableResult
    func add(
        bookID: UUID,
        pageIndex: Int,
        rects: [NormalizedRect],
        quote: String,
        color: AnnotationColor,
        style: AnnotationStyle,
        note: String? = nil,
        linkedNotebookID: UUID? = nil
    ) -> PDFAnnotationItem {
        loadedBooks.insert(bookID)
        var list = itemsByBook[bookID] ?? []
        let item = PDFAnnotationItem(
            bookID: bookID,
            pageIndex: pageIndex,
            rects: rects,
            quote: quote,
            color: color,
            style: style,
            note: note,
            linkedNotebookID: linkedNotebookID
        )
        list.append(item)
        let sorted = Self.sorted(list)
        itemsByBook[bookID] = sorted
        revision += 1
        persist(list: sorted, bookID: bookID)
        return item
    }

    func update(
        id: UUID,
        bookID: UUID,
        color: AnnotationColor? = nil,
        style: AnnotationStyle? = nil,
        note: String?? = nil,
        linkedNotebookID: UUID?? = nil
    ) -> PDFAnnotationItem? {
        guard var list = itemsByBook[bookID],
              let idx = list.firstIndex(where: { $0.id == id })
        else {
            return nil
        }
        if let color { list[idx].color = color }
        if let style { list[idx].style = style }
        if let noteUpdate = note {
            let trimmed = noteUpdate?.trimmingCharacters(in: .whitespacesAndNewlines)
            list[idx].note = (trimmed?.isEmpty == false) ? trimmed : nil
        }
        if let linkedUpdate = linkedNotebookID {
            list[idx].linkedNotebookID = linkedUpdate
        }
        list[idx].updatedAt = .now
        let updated = list[idx]
        itemsByBook[bookID] = list
        revision += 1
        persist(list: list, bookID: bookID)
        return updated
    }

    func clearLinkedNotebook(_ notebookID: UUID) {
        var anyChanged = false
        for (bookID, var list) in itemsByBook {
            var bookChanged = false
            for idx in list.indices where list[idx].linkedNotebookID == notebookID {
                list[idx].linkedNotebookID = nil
                list[idx].updatedAt = .now
                bookChanged = true
            }
            if bookChanged {
                itemsByBook[bookID] = list
                persist(list: list, bookID: bookID)
                anyChanged = true
            }
        }
        if anyChanged {
            revision += 1
        }
    }

    func delete(id: UUID, bookID: UUID) {
        guard var list = itemsByBook[bookID] else { return }
        let before = list.count
        list.removeAll { $0.id == id }
        guard list.count != before else { return }
        itemsByBook[bookID] = list
        revision += 1
        persist(list: list, bookID: bookID)
    }

    func removeAll(for bookID: UUID) {
        loadedBooks.remove(bookID)
        itemsByBook.removeValue(forKey: bookID)
        revision += 1
        let url = fileURL(for: bookID)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func fileURL(for bookID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(bookID.uuidString).json", isDirectory: false)
    }

    private func persist(list: [PDFAnnotationItem], bookID: UUID) {
        let url = fileURL(for: bookID)
        let dir = directoryURL
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if list.isEmpty {
                try? fm.removeItem(at: url)
                return
            }
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(list) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private nonisolated static func sorted(_ list: [PDFAnnotationItem]) -> [PDFAnnotationItem] {
        list.sorted { lhs, rhs in
            if lhs.pageIndex != rhs.pageIndex {
                return lhs.pageIndex < rhs.pageIndex
            }
            let lhsY = lhs.rects.first?.y ?? 0
            let rhsY = rhs.rects.first?.y ?? 0
            if abs(lhsY - rhsY) > 0.005 {
                return lhsY < rhsY
            }
            return lhs.createdAt < rhs.createdAt
        }
    }
}
