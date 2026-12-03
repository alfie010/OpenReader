import Foundation
import Observation

@Observable
@MainActor
final class BibTeXStore {
    private let directoryURL: URL
    private var entriesByBook: [UUID: BibEntry] = [:]
    private var loadedBooks: Set<UUID> = []
    private(set) var revision = 0

    init(directoryURL: URL) {
        self.directoryURL = directoryURL
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    func entry(for bookID: UUID) -> BibEntry? {
        entriesByBook[bookID]
    }

    func reloadAllFromDisk() {
        let previouslyLoaded = loadedBooks
        loadedBooks.removeAll()
        entriesByBook.removeAll()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for bookID in previouslyLoaded {
            let url = fileURL(for: bookID)
            if FileManager.default.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url),
               let decoded = try? decoder.decode(BibEntry.self, from: data) {
                entriesByBook[bookID] = decoded
            }
            loadedBooks.insert(bookID)
        }
        revision += 1
    }

    func loadIfNeeded(for bookID: UUID) async -> BibEntry? {
        if loadedBooks.contains(bookID) {
            return entriesByBook[bookID]
        }
        let url = fileURL(for: bookID)
        let decoded: BibEntry? = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url)
            else {
                return nil
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try? decoder.decode(BibEntry.self, from: data)
        }.value

        loadedBooks.insert(bookID)
        if let decoded {
            entriesByBook[bookID] = decoded
            revision += 1
        }
        return entriesByBook[bookID]
    }

    func save(_ entry: BibEntry, for bookID: UUID) {
        var updated = entry
        updated.updatedAt = .now
        if updated.citationKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.citationKey = updated.resolvedCitationKey
        }
        loadedBooks.insert(bookID)
        entriesByBook[bookID] = updated
        revision += 1
        persist(updated, for: bookID)
    }

    func removeAll(for bookID: UUID) {
        loadedBooks.remove(bookID)
        entriesByBook.removeValue(forKey: bookID)
        revision += 1
        let url = fileURL(for: bookID)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Exports all stored BibTeX entries across the given books as a single `.bib` string.
    func exportCombinedBibTeX(for bookIDs: [UUID]) async -> String {
        var blocks: [String] = []
        for id in bookIDs {
            if let entry = await loadIfNeeded(for: id) {
                blocks.append(entry.renderedBibTeX)
            }
        }
        return blocks.joined(separator: "\n\n")
    }

    private func fileURL(for bookID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(bookID.uuidString).json", isDirectory: false)
    }

    private func persist(_ entry: BibEntry, for bookID: UUID) {
        let url = fileURL(for: bookID)
        let dir = directoryURL
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(entry) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
