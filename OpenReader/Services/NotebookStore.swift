import Foundation
import Observation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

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
    private(set) var imageRevision = 0

    private let directoryURL: URL
    private let indexURL: URL
    private let fileManager = FileManager.default
    private var loadedPages: Set<PageKey> = []
    private var pkDataByPage: [PageKey: Data] = [:]
    private var portableStrokesByPage: [PageKey: [PortableInkStroke]] = [:]
    private var markdownByPage: [PageKey: String] = [:]
    private var imagesByPage: [PageKey: [NotebookImageItem]] = [:]
    private var decodedImageCache: [String: PlatformImage] = [:]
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
        imagesByPage.removeAll()
        decodedImageCache.removeAll()
        notebooks = []
        loadIndex()
        revision += 1
        drawingRevision += 1
        markdownRevision += 1
        imageRevision += 1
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
        imagesByPage = imagesByPage.filter { $0.key.notebookID != id }
        let prefix = id.uuidString + "/"
        decodedImageCache = decodedImageCache.filter { !$0.key.hasPrefix(prefix) }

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
        imageRevision += 1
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

    // MARK: - Per-Page Inserted Images (Cross-Platform & iCloud Synced)

    func images(notebookID: UUID, pageIndex: Int) -> [NotebookImageItem] {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        return imagesByPage[key] ?? []
    }

    func imageFileURL(notebookID: UUID, fileName: String) -> URL {
        notebookImagesDirectory(for: notebookID).appendingPathComponent(fileName, isDirectory: false)
    }

    func cachedPlatformImage(notebookID: UUID, fileName: String) -> PlatformImage? {
        let cacheKey = "\(notebookID.uuidString)/\(fileName)"
        if let hit = decodedImageCache[cacheKey] {
            return hit
        }
        let url = imageFileURL(notebookID: notebookID, fileName: fileName)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        #if canImport(UIKit)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        #elseif canImport(AppKit)
        guard let img = NSImage(contentsOf: url) else { return nil }
        #endif
        if decodedImageCache.count > 64 {
            decodedImageCache.removeAll()
        }
        decodedImageCache[cacheKey] = img
        return img
    }

    @discardableResult
    func addImage(
        cgImage: CGImage,
        notebookID: UUID,
        pageIndex: Int
    ) -> NotebookImageItem? {
        guard let jpegData = Self.encodeJPEG(cgImage: cgImage, quality: 0.88) else {
            return nil
        }
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        return addImage(data: jpegData, pixelSize: size, preferredExtension: "jpg", notebookID: notebookID, pageIndex: pageIndex)
    }

    @discardableResult
    func addImage(
        data rawData: Data,
        pixelSize: CGSize? = nil,
        preferredExtension: String? = nil,
        notebookID: UUID,
        pageIndex: Int
    ) -> NotebookImageItem? {
        guard !rawData.isEmpty else { return nil }
        let prepared = Self.prepareImageForStorage(rawData: rawData, fallbackSize: pixelSize, preferredExtension: preferredExtension)
        guard let prepared else { return nil }

        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        var current = imagesByPage[key] ?? []

        // Compute balanced default placement in canonical 3:4 page coordinates (`0...1`).
        let pageW = NotebookCanvasMetrics.canonicalSize.width
        let pageH = NotebookCanvasMetrics.canonicalSize.height
        let imgAspect = max(0.15, min(6.0, prepared.size.width / max(prepared.size.height, 1)))
        var normW: Double = 0.58
        var normH: Double = (normW * pageW / imgAspect) / pageH
        if normH > 0.48 {
            normH = 0.48
            normW = min(0.82, (normH * pageH * imgAspect) / pageW)
        }
        if normW < 0.22 {
            normW = 0.22
            normH = min(0.55, (normW * pageW / imgAspect) / pageH)
        }

        // Gently stagger consecutive images vertically so multiple screenshots never hide each other.
        let stagger = Double(current.count % 5) * 0.055
        let placedX = min(max(0.5 - normW * 0.5 + (stagger * 0.35 - 0.04), 0.05), max(0.05, 0.95 - normW))
        let placedY = min(max(0.12 + stagger, 0.05), max(0.05, 0.94 - normH))

        let id = UUID()
        let fileName = "\(id.uuidString).\(prepared.fileExtension)"
        let item = NotebookImageItem(
            id: id,
            fileName: fileName,
            x: placedX,
            y: placedY,
            width: normW,
            height: normH
        )

        // Write image binary synchronously so the canvas renders it on Frame 0 with zero delay.
        let imgDir = notebookImagesDirectory(for: notebookID)
        let imgURL = imgDir.appendingPathComponent(fileName, isDirectory: false)
        try? fileManager.createDirectory(at: imgDir, withIntermediateDirectories: true)
        try? prepared.data.write(to: imgURL, options: .atomic)

        if let decoded = Self.decodePlatformImage(from: prepared.data) {
            decodedImageCache["\(notebookID.uuidString)/\(fileName)"] = decoded
        }

        current.append(item)
        imagesByPage[key] = current
        touchUpdatedAt(notebookID)
        imageRevision += 1
        persistImagesMetadata(current, for: key)
        return item
    }

    func updateImage(_ updated: NotebookImageItem, notebookID: UUID, pageIndex: Int) {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        guard var current = imagesByPage[key],
              let idx = current.firstIndex(where: { $0.id == updated.id })
        else { return }

        var next = updated
        next.updatedAt = .now
        current[idx] = next
        imagesByPage[key] = current
        touchUpdatedAt(notebookID)
        imageRevision += 1
        persistImagesMetadata(current, for: key)
    }

    func deleteImage(id: UUID, notebookID: UUID, pageIndex: Int) {
        let key = PageKey(notebookID: notebookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        guard var current = imagesByPage[key],
              let idx = current.firstIndex(where: { $0.id == id })
        else { return }

        let removed = current.remove(at: idx)
        if current.isEmpty {
            imagesByPage.removeValue(forKey: key)
        } else {
            imagesByPage[key] = current
        }
        decodedImageCache.removeValue(forKey: "\(notebookID.uuidString)/\(removed.fileName)")

        let imgURL = imageFileURL(notebookID: notebookID, fileName: removed.fileName)
        let notify = onIndexMutation
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: imgURL)
            await MainActor.run {
                notify?()
            }
        }

        touchUpdatedAt(notebookID)
        imageRevision += 1
        persistImagesMetadata(current, for: key)
    }

    private func persistImagesMetadata(_ items: [NotebookImageItem], for key: PageKey) {
        let url = imagesMetaFileURL(for: key)
        let dir = notebookDirectory(for: key.notebookID)
        let notify = onIndexMutation
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if items.isEmpty {
                try? fm.removeItem(at: url)
            } else {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                encoder.dateEncodingStrategy = .iso8601
                if let encoded = try? encoder.encode(items) {
                    try? encoded.write(to: url, options: .atomic)
                }
            }
            await MainActor.run {
                notify?()
            }
        }
    }

    private static func prepareImageForStorage(
        rawData: Data,
        fallbackSize: CGSize?,
        preferredExtension: String?
    ) -> (data: Data, size: CGSize, fileExtension: String)? {
        guard let source = CGImageSourceCreateWithData(rawData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            if let fallbackSize, fallbackSize.width > 0, fallbackSize.height > 0 {
                return (rawData, fallbackSize, preferredExtension ?? "jpg")
            }
            return nil
        }

        let maxDim: CGFloat = 2200
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let finalImage: CGImage
        if max(w, h) > maxDim {
            let scale = maxDim / max(w, h)
            let newW = max(1, Int((w * scale).rounded()))
            let newH = max(1, Int((h * scale).rounded()))
            let cs = CGColorSpaceCreateDeviceRGB()
            if let ctx = CGContext(
                data: nil,
                width: newW,
                height: newH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.interpolationQuality = .high
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: newW, height: newH))
                finalImage = ctx.makeImage() ?? cgImage
            } else {
                finalImage = cgImage
            }
        } else {
            finalImage = cgImage
        }

        let finalSize = CGSize(width: finalImage.width, height: finalImage.height)
        let hasAlpha: Bool = {
            switch finalImage.alphaInfo {
            case .first, .last, .premultipliedFirst, .premultipliedLast:
                return true
            default:
                return false
            }
        }()

        if hasAlpha, preferredExtension == "png", let png = encodePNG(cgImage: finalImage) {
            return (png, finalSize, "png")
        }
        if let jpg = encodeJPEG(cgImage: finalImage, quality: 0.88) {
            return (jpg, finalSize, "jpg")
        }
        if let png = encodePNG(cgImage: finalImage) {
            return (png, finalSize, "png")
        }
        return (rawData, finalSize, preferredExtension ?? "jpg")
    }

    private static func encodeJPEG(cgImage: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let opts = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(dest, cgImage, opts)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func encodePNG(cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func decodePlatformImage(from data: Data) -> PlatformImage? {
        #if canImport(UIKit)
        return UIImage(data: data)
        #elseif canImport(AppKit)
        return NSImage(data: data)
        #else
        return nil
        #endif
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
        let imagesURL = imagesMetaFileURL(for: key)
        if fileManager.fileExists(atPath: imagesURL.path),
           let data = try? Data(contentsOf: imagesURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode([NotebookImageItem].self, from: data),
               !decoded.isEmpty {
                imagesByPage[key] = decoded
            }
        }
    }

    private func notebookDirectory(for notebookID: UUID) -> URL {
        directoryURL.appendingPathComponent(notebookID.uuidString, isDirectory: true)
    }

    private func notebookImagesDirectory(for notebookID: UUID) -> URL {
        notebookDirectory(for: notebookID).appendingPathComponent("images", isDirectory: true)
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

    private func imagesMetaFileURL(for key: PageKey) -> URL {
        notebookDirectory(for: key.notebookID)
            .appendingPathComponent("page_\(key.pageIndex).images.json", isDirectory: false)
    }
}
