import Foundation
import Observation

@Observable
@MainActor
final class AnnotationStore {
    private let annotationsDirectory: URL
    private var loadedBooks: Set<UUID> = []
    private var annotationsByBook: [UUID: [TextAnnotation]] = [:]
    private(set) var revision = 0

    init(directoryURL: URL) {
        annotationsDirectory = directoryURL
        try? FileManager.default.createDirectory(at: annotationsDirectory, withIntermediateDirectories: true)
    }

    func annotations(for bookID: UUID) -> [TextAnnotation] {
        annotationsByBook[bookID] ?? []
    }

    func reloadAllFromDisk() {
        let previouslyLoaded = loadedBooks
        loadedBooks.removeAll()
        annotationsByBook.removeAll()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for bookID in previouslyLoaded {
            let url = fileURL(for: bookID)
            if FileManager.default.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url),
               let decoded = try? decoder.decode([TextAnnotation].self, from: data) {
                annotationsByBook[bookID] = Self.sorted(decoded)
            }
            loadedBooks.insert(bookID)
        }
        revision += 1
    }

    func loadIfNeeded(for bookID: UUID) async {
        guard !loadedBooks.contains(bookID) else { return }
        let fileURL = fileURL(for: bookID)

        let decoded: [TextAnnotation] = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let data = try? Data(contentsOf: fileURL)
            else {
                return []
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([TextAnnotation].self, from: data)) ?? []
        }.value

        guard !loadedBooks.contains(bookID) else { return }
        loadedBooks.insert(bookID)
        annotationsByBook[bookID] = Self.sorted(decoded)
        revision += 1
    }

    /// Returns all annotations intersecting `pageRange` in O(log N + k).
    func annotations(for bookID: UUID, intersecting pageRange: NSRange) -> [TextAnnotation] {
        guard pageRange.length > 0,
              let list = annotationsByBook[bookID],
              !list.isEmpty
        else {
            return []
        }

        let pageEnd = NSMaxRange(pageRange)
        // Binary search for the first annotation whose start >= pageEnd.
        var low = 0
        var high = list.count
        while low < high {
            let mid = (low + high) / 2
            if list[mid].range.location >= pageEnd {
                high = mid
            } else {
                low = mid + 1
            }
        }
        let upperBound = low

        var result: [TextAnnotation] = []
        for i in 0..<upperBound {
            if list[i].range.intersects(pageRange) {
                result.append(list[i])
            }
        }
        return result
    }

    @discardableResult
    func upsert(
        bookID: UUID,
        range: TextRange,
        quote: String,
        color: AnnotationColor,
        style: AnnotationStyle,
        note: String? = nil,
        linkedNotebookID: UUID? = nil
    ) -> TextAnnotation {
        loadedBooks.insert(bookID)
        var list = annotationsByBook[bookID] ?? []

        if let existingIndex = list.firstIndex(where: { $0.range == range }) {
            var existing = list[existingIndex]
            existing.color = color
            existing.style = style
            if let note {
                let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                existing.note = trimmed.isEmpty ? nil : trimmed
            }
            if let linkedNotebookID {
                existing.linkedNotebookID = linkedNotebookID
            }
            existing.updatedAt = .now
            list[existingIndex] = existing
            annotationsByBook[bookID] = Self.sorted(list)
            revision += 1
            persist(list: annotationsByBook[bookID] ?? [], bookID: bookID)
            return existing
        }

        let annotation = TextAnnotation(
            bookID: bookID,
            range: range,
            quote: quote,
            color: color,
            style: style,
            note: note,
            linkedNotebookID: linkedNotebookID
        )
        list.append(annotation)
        let sortedList = Self.sorted(list)
        annotationsByBook[bookID] = sortedList
        revision += 1
        persist(list: sortedList, bookID: bookID)
        return annotation
    }

    func update(
        id: UUID,
        bookID: UUID,
        color: AnnotationColor? = nil,
        style: AnnotationStyle? = nil,
        note: String?? = nil,
        linkedNotebookID: UUID?? = nil
    ) -> TextAnnotation? {
        guard var list = annotationsByBook[bookID],
              let index = list.firstIndex(where: { $0.id == id })
        else {
            return nil
        }

        if let color {
            list[index].color = color
        }
        if let style {
            list[index].style = style
        }
        if let noteUpdate = note {
            let trimmed = noteUpdate?.trimmingCharacters(in: .whitespacesAndNewlines)
            list[index].note = (trimmed?.isEmpty == false) ? trimmed : nil
        }
        if let linkedUpdate = linkedNotebookID {
            list[index].linkedNotebookID = linkedUpdate
        }
        list[index].updatedAt = .now
        let updated = list[index]
        annotationsByBook[bookID] = list
        revision += 1
        persist(list: list, bookID: bookID)
        return updated
    }

    func clearLinkedNotebook(_ notebookID: UUID) {
        var anyChanged = false
        for (bookID, var list) in annotationsByBook {
            var bookChanged = false
            for idx in list.indices where list[idx].linkedNotebookID == notebookID {
                list[idx].linkedNotebookID = nil
                list[idx].updatedAt = .now
                bookChanged = true
            }
            if bookChanged {
                annotationsByBook[bookID] = list
                persist(list: list, bookID: bookID)
                anyChanged = true
            }
        }
        if anyChanged {
            revision += 1
        }
    }

    func delete(id: UUID, bookID: UUID) {
        guard var list = annotationsByBook[bookID] else { return }
        let before = list.count
        list.removeAll { $0.id == id }
        guard list.count != before else { return }
        annotationsByBook[bookID] = list
        revision += 1
        persist(list: list, bookID: bookID)
    }

    func removeAll(for bookID: UUID) {
        loadedBooks.remove(bookID)
        annotationsByBook.removeValue(forKey: bookID)
        revision += 1
        let url = fileURL(for: bookID)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func annotation(id: UUID, bookID: UUID) -> TextAnnotation? {
        annotationsByBook[bookID]?.first(where: { $0.id == id })
    }

    private func fileURL(for bookID: UUID) -> URL {
        annotationsDirectory.appendingPathComponent("\(bookID.uuidString).json", isDirectory: false)
    }

    private func persist(list: [TextAnnotation], bookID: UUID) {
        let url = fileURL(for: bookID)
        let directory = annotationsDirectory
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if list.isEmpty {
                try? fm.removeItem(at: url)
                return
            }
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(list) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private nonisolated static func sorted(_ list: [TextAnnotation]) -> [TextAnnotation] {
        list.sorted { lhs, rhs in
            if lhs.range.location != rhs.range.location {
                return lhs.range.location < rhs.range.location
            }
            if lhs.range.length != rhs.range.length {
                return lhs.range.length < rhs.range.length
            }
            return lhs.createdAt < rhs.createdAt
        }
    }
}
