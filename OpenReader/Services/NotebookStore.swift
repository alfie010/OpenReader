import Foundation
import Observation

@Observable
@MainActor
final class NotebookStore {
    private struct PageKey: Hashable {
        let notebookID: UUID
        let pageIndex: Int
    }

    private(set) var notebooks: [ReaderNotebook] = []
    private(set) var revision = 0
    private(set) var drawingRevision = 0
    private(set) var markdownRevision = 0

    private let directoryURL: URL
    private let indexURL: URL
    private let fileManager = FileManager.default
    private var loadedPages: Set<PageKey> = []
    private var pkDataByPage: [PageKey: Data] = [:]
    private var portableStrokesByPage: [PageKey: [PortableInkStroke]] = [:]
    private var markdownByPage: [PageKey: String] = [:]
    private var onIndexMutation: (() -> Void)?

    init(directoryURL: URL) {
        self.directoryURL = directoryURL
        self.indexURL = directoryURL.appendingPathComponent("notes.json", isDirectory: false)
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        loadIndex()
    }

    func attachMutationHandler(_ handler: @escaping () -> Void) {
        onIndexMutation = handler
    }

    func reloadAllFromDisk() {
        loadedPages.removeAll()
        pkDataByPage.removeAll()
        portableStrokesByPage.removeAll()
        markdownByPage.removeAll()
        notebooks = []
        loadIndex()
        revision += 1
        drawingRevision += 1
        markdownRevision += 1
    }

    func notebook(id: UUID) -> ReaderNotebook? {
        notebooks.first(where: { $0.id == id })
    }

    @discardableResult
    func createNotebook(
        title: String,
        paperTemplate: NotePaperTemplate = .lined,
        paperTone: NotePaperTone = .warmCream,
        categoryIDs: [UUID] = []
    ) -> ReaderNotebook {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleaned.isEmpty ? defaultNotebookTitle() : cleaned
        let now = Date()
        let notebook = ReaderNotebook(
            title: resolvedTitle,
            paperTemplate: paperTemplate,
            paperTone: paperTone,
            pageCount: 1,
            categoryIDs: categoryIDs,
            createdAt: now,
            updatedAt: now,
            lastOpenedAt: now
        )
        notebooks.insert(notebook, at: 0)
        sortNotebooks()
        revision += 1
        persistIndex()
        return notebook
    }

    func renameNotebook(_ id: UUID, title: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let idx = notebooks.firstIndex(where: { $0.id == id }),
              notebooks[idx].title != cleaned
        else { return }
        notebooks[idx].title = cleaned
        notebooks[idx].updatedAt = .now
        revision += 1
        persistIndex()
    }

    func updatePaper(_ id: UUID, template: NotePaperTemplate? = nil, tone: NotePaperTone? = nil) {
        guard let idx = notebooks.firstIndex(where: { $0.id == id }) else { return }
        var changed = false
        if let template, notebooks[idx].paperTemplate != template {
            notebooks[idx].paperTemplate = template
            changed = true
        }
        if let tone, notebooks[idx].paperTone != tone {
            notebooks[idx].paperTone = tone
            changed = true
        }
        guard changed else { return }
        notebooks[idx].updatedAt = .now
        revision += 1
        persistIndex()
    }

    @discardableResult
    func addPage(to id: UUID) -> Int? {
        guard let idx = notebooks.firstIndex(where: { $0.id == id }) else { return nil }
        notebooks[idx].pageCount += 1
        notebooks[idx].updatedAt = .now
        let newPageIndex = notebooks[idx].pageCount - 1
        revision += 1
        persistIndex()
        return newPageIndex
    }

    func markOpened(_ id: UUID) {
        guard let idx = notebooks.firstIndex(where: { $0.id == id }) else { return }
        notebooks[idx].lastOpenedAt = .now
        sortNotebooks()
        revision += 1
        persistIndex()
    }

    func toggleCategory(_ categoryID: UUID, for notebookID: UUID) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }) else { return }
        if let existing = notebooks[idx].categoryIDs.firstIndex(of: categoryID) {
            notebooks[idx].categoryIDs.remove(at: existing)
        } else {
            notebooks[idx].categoryIDs.append(categoryID)
        }
        notebooks[idx].updatedAt = .now
        revision += 1
        persistIndex()
    }

    func removeCategoryFromAll(_ categoryID: UUID) {
        var changed = false
        for i in notebooks.indices {
            let before = notebooks[i].categoryIDs.count
            notebooks[i].categoryIDs.removeAll { $0 == categoryID }
            if notebooks[i].categoryIDs.count != before {
                notebooks[i].updatedAt = .now
                changed = true
            }
        }
        if changed {
            revision += 1
            persistIndex()
        }
    }

    func deleteNotebook(_ id: UUID) {
        let before = notebooks.count
        notebooks.removeAll { $0.id == id }
        guard notebooks.count != before else { return }

        loadedPages = loadedPages.filter { $0.notebookID != id }
        pkDataByPage = pkDataByPage.filter { $0.key.notebookID != id }
        portableStrokesByPage = portableStrokesByPage.filter { $0.key.notebookID != id }
        markdownByPage = markdownByPage.filter { $0.key.notebookID != id }

        let dir = notebookDirectory(for: id)
        let notify = onIndexMutation
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: dir)
            await MainActor.run {
                notify?()
            }
        }

        revision += 1
        drawingRevision += 1
        markdownRevision += 1
        persistIndex()
    }

    // MARK: - PencilKit Binary Data (iOS / iPadOS)

    func pkDrawingData(notebookID: UUID, pageIndex: Int) -> Data? {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        return pkDataByPage[key]
    }

    func savePKDrawingData(
        _ data: Data?,
        portableStrokes: [PortableInkStroke]? = nil,
        notebookID: UUID,
        pageIndex: Int
    ) {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        loadedPages.insert(key)
        var changed = false

        if let data, !data.isEmpty {
            if pkDataByPage[key] != data {
                pkDataByPage[key] = data
                changed = true
            }
        } else if pkDataByPage[key] != nil {
            pkDataByPage.removeValue(forKey: key)
            changed = true
        }

        if let portableStrokes {
            if portableStrokes.isEmpty {
                if portableStrokesByPage[key] != nil {
                    portableStrokesByPage.removeValue(forKey: key)
                    changed = true
                }
            } else if portableStrokesByPage[key] != portableStrokes {
                portableStrokesByPage[key] = portableStrokes
                changed = true
            }
        }

        guard changed else { return }

        touchUpdatedAt(notebookID)
        drawingRevision += 1

        let pkURL = pkFileURL(for: key)
        let portableURL = portableFileURL(for: key)
        let dir = notebookDirectory(for: notebookID)
        let notify = onIndexMutation
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if let data, !data.isEmpty {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                try? data.write(to: pkURL, options: .atomic)
            } else {
                try? fm.removeItem(at: pkURL)
            }
            if let portableStrokes {
                if portableStrokes.isEmpty {
                    try? fm.removeItem(at: portableURL)
                } else {
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.sortedKeys]
                    if let encoded = try? encoder.encode(portableStrokes) {
                        try? encoded.write(to: portableURL, options: .atomic)
                    }
                }
            }
            await MainActor.run {
                notify?()
            }
        }
    }

    // MARK: - Portable Vector Strokes (macOS & Cross-Platform Sync)

    func portableStrokes(notebookID: UUID, pageIndex: Int) -> [PortableInkStroke] {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        return portableStrokesByPage[key] ?? []
    }

    func savePortableStrokes(_ strokes: [PortableInkStroke], notebookID: UUID, pageIndex: Int) {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        loadedPages.insert(key)
        if strokes.isEmpty {
            if portableStrokesByPage[key] == nil && pkDataByPage[key] == nil { return }
            portableStrokesByPage.removeValue(forKey: key)
        } else {
            if portableStrokesByPage[key] == strokes { return }
            portableStrokesByPage[key] = strokes
        }
        // Clear any stale iPad PKDrawing so iPadOS reconstructs updated strokes after iCloud sync.
        pkDataByPage.removeValue(forKey: key)

        touchUpdatedAt(notebookID)
        drawingRevision += 1

        let url = portableFileURL(for: key)
        let stalePKURL = pkFileURL(for: key)
        let dir = notebookDirectory(for: notebookID)
        let notify = onIndexMutation
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            try? fm.removeItem(at: stalePKURL)
            if strokes.isEmpty {
                try? fm.removeItem(at: url)
            } else {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                if let data = try? encoder.encode(strokes) {
                    try? data.write(to: url, options: .atomic)
                }
            }
            await MainActor.run {
                notify?()
            }
        }
    }

    // MARK: - Per-Page Markdown Notes (Cross-Platform & iCloud Synced)

    func markdownText(notebookID: UUID, pageIndex: Int) -> String {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        return markdownByPage[key] ?? ""
    }

    func hasMarkdown(notebookID: UUID, pageIndex: Int) -> Bool {
        !markdownText(notebookID: notebookID, pageIndex: pageIndex)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    func hasHandwriting(notebookID: UUID, pageIndex: Int) -> Bool {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        if let pk = pkDataByPage[key], !pk.isEmpty {
            return true
        }
        if let strokes = portableStrokesByPage[key], !strokes.isEmpty {
            return true
        }
        return false
    }

    func saveMarkdownText(_ text: String, notebookID: UUID, pageIndex: Int) {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        loadedPages.insert(key)

        let existing = markdownByPage[key] ?? ""
        guard existing != text else { return }

        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            markdownByPage.removeValue(forKey: key)
        } else {
            markdownByPage[key] = text
        }

        touchUpdatedAt(notebookID)
        markdownRevision += 1

        let url = markdownFileURL(for: key)
        let dir = notebookDirectory(for: notebookID)
        let notify = onIndexMutation
        let isEmptyContent = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if isEmptyContent {
                try? fm.removeItem(at: url)
            } else {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                try? Data(text.utf8).write(to: url, options: .atomic)
            }
            await MainActor.run {
                notify?()
            }
        }
    }

    // MARK: - Private

    private func touchUpdatedAt(_ id: UUID) {
        guard let idx = notebooks.firstIndex(where: { $0.id == id }) else { return }
        notebooks[idx].updatedAt = .now
        persistIndex()
    }

    private func defaultNotebookTitle() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日"
        let base = "笔记 \(formatter.string(from: .now))"
        if !notebooks.contains(where: { $0.title == base }) {
            return base
        }
        var n = 2
        while notebooks.contains(where: { $0.title == "\(base) (\(n))" }) {
            n += 1
        }
        return "\(base) (\(n))"
    }

    private func loadIndex() {
        guard fileManager.fileExists(atPath: indexURL.path),
              let data = try? Data(contentsOf: indexURL)
        else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([ReaderNotebook].self, from: data) {
            notebooks = decoded
            sortNotebooks()
        }
    }

    private func persistIndex() {
        let snapshot = notebooks
        let url = indexURL
        let dir = directoryURL
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: .atomic)
            onIndexMutation?()
        } catch {
            // Silently ignore write failures on transient paths
        }
    }

    private func sortNotebooks() {
        notebooks.sort { lhs, rhs in
            if lhs.activityDate != rhs.activityDate {
                return lhs.activityDate > rhs.activityDate
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func loadPageSync(key: PageKey) {
        loadedPages.insert(key)
        let pkURL = pkFileURL(for: key)
        if fileManager.fileExists(atPath: pkURL.path),
           let data = try? Data(contentsOf: pkURL),
           !data.isEmpty {
            pkDataByPage[key] = data
        }
        let portableURL = portableFileURL(for: key)
        if fileManager.fileExists(atPath: portableURL.path),
           let data = try? Data(contentsOf: portableURL),
           let strokes = try? JSONDecoder().decode([PortableInkStroke].self, from: data),
           !strokes.isEmpty {
            portableStrokesByPage[key] = strokes
        }
        let mdURL = markdownFileURL(for: key)
        if fileManager.fileExists(atPath: mdURL.path),
           let text = try? String(contentsOf: mdURL, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            markdownByPage[key] = text
        }
    }

    private func notebookDirectory(for notebookID: UUID) -> URL {
        directoryURL.appendingPathComponent(notebookID.uuidString, isDirectory: true)
    }

    private func pkFileURL(for key: PageKey) -> URL {
        notebookDirectory(for: key.notebookID)
            .appendingPathComponent("page_\(key.pageIndex).pkdrawing", isDirectory: false)
    }

    private func portableFileURL(for key: PageKey) -> URL {
        notebookDirectory(for: key.notebookID)
            .appendingPathComponent("page_\(key.pageIndex).strokes.json", isDirectory: false)
    }

    private func markdownFileURL(for key: PageKey) -> URL {
        notebookDirectory(for: key.notebookID)
            .appendingPathComponent("page_\(key.pageIndex).md", isDirectory: false)
    }
}
