import Foundation
import CoreGraphics
import Observation

nonisolated enum HandwritingToolKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case pen
    case marker
    case eraser

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: L10n.tr("钢笔")
        case .marker: L10n.tr("荧光笔")
        case .eraser: L10n.tr("橡皮")
        }
    }

    var systemImage: String {
        switch self {
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .eraser: "eraser"
        }
    }
}

nonisolated enum HandwritingInkColor: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case ink
    case crimson
    case cobalt
    case forest
    case amber

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ink: L10n.tr("墨黑")
        case .crimson: L10n.tr("朱红")
        case .cobalt: L10n.tr("靛蓝")
        case .forest: L10n.tr("松绿")
        case .amber: L10n.tr("琥珀")
        }
    }

    var hex: UInt32 {
        switch self {
        case .ink: 0x1E222B
        case .crimson: 0xCF3C34
        case .cobalt: 0x2667B8
        case .forest: 0x2B7A4B
        case .amber: 0xE6AD2E
        }
    }
}

nonisolated enum HandwritingStrokeWeight: String, CaseIterable, Identifiable, Hashable, Sendable {
    case fine
    case medium
    case bold

    var id: String { rawValue }

    var penWidth: CGFloat {
        switch self {
        case .fine: 1.8
        case .medium: 3.2
        case .bold: 5.5
        }
    }

    var markerWidth: CGFloat {
        switch self {
        case .fine: 10
        case .medium: 16
        case .bold: 24
        }
    }

    var dotDiameter: CGFloat {
        switch self {
        case .fine: 5
        case .medium: 8
        case .bold: 11
        }
    }
}

nonisolated struct NormalizedPoint: Codable, Hashable, Sendable {
    let x: Double
    let y: Double
}

nonisolated struct PortableInkStroke: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let tool: HandwritingToolKind
    let color: HandwritingInkColor
    let widthRatio: Double // stroke width divided by page width
    var points: [NormalizedPoint]

    init(
        id: UUID = UUID(),
        tool: HandwritingToolKind,
        color: HandwritingInkColor,
        widthRatio: Double,
        points: [NormalizedPoint]
    ) {
        self.id = id
        self.tool = tool
        self.color = color
        self.widthRatio = widthRatio
        self.points = points
    }
}

@Observable
@MainActor
final class PDFDrawingStore {
    private struct PageKey: Hashable {
        let bookID: UUID
        let pageIndex: Int
    }

    private let directoryURL: URL
    private var loadedPages: Set<PageKey> = []
    private var pkDataByPage: [PageKey: Data] = [:]
    private var portableStrokesByPage: [PageKey: [PortableInkStroke]] = [:]
    private(set) var revision = 0

    init(directoryURL: URL) {
        self.directoryURL = directoryURL
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    // MARK: - PencilKit Binary Data (iOS / iPadOS)

    func pkDrawingData(bookID: UUID, pageIndex: Int) -> Data? {
        let key = PageKey(bookID: bookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        return pkDataByPage[key]
    }

    func savePKDrawingData(_ data: Data?, bookID: UUID, pageIndex: Int) {
        let key = PageKey(bookID: bookID, pageIndex: pageIndex)
        loadedPages.insert(key)
        if let data, !data.isEmpty {
            if pkDataByPage[key] == data { return }
            pkDataByPage[key] = data
        } else {
            guard pkDataByPage[key] != nil else { return }
            pkDataByPage.removeValue(forKey: key)
        }
        revision += 1

        let url = pkFileURL(for: key)
        let bookDir = bookDirectory(for: bookID)
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if let data, !data.isEmpty {
                try? fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            } else {
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: - Portable Vector Strokes (macOS)

    func portableStrokes(bookID: UUID, pageIndex: Int) -> [PortableInkStroke] {
        let key = PageKey(bookID: bookID, pageIndex: pageIndex)
        if !loadedPages.contains(key) {
            loadPageSync(key: key)
        }
        return portableStrokesByPage[key] ?? []
    }

    func savePortableStrokes(_ strokes: [PortableInkStroke], bookID: UUID, pageIndex: Int) {
        let key = PageKey(bookID: bookID, pageIndex: pageIndex)
        loadedPages.insert(key)
        if strokes.isEmpty {
            portableStrokesByPage.removeValue(forKey: key)
        } else {
            portableStrokesByPage[key] = strokes
        }
        revision += 1

        let url = strokesFileURL(for: key)
        let bookDir = bookDirectory(for: bookID)
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            if strokes.isEmpty {
                try? fm.removeItem(at: url)
            } else {
                try? fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
                if let data = try? JSONEncoder().encode(strokes) {
                    try? data.write(to: url, options: .atomic)
                }
            }
        }
    }

    func removeAll(for bookID: UUID) {
        loadedPages = loadedPages.filter { $0.bookID != bookID }
        pkDataByPage = pkDataByPage.filter { $0.key.bookID != bookID }
        portableStrokesByPage = portableStrokesByPage.filter { $0.key.bookID != bookID }
        revision += 1

        let dir = bookDirectory(for: bookID)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func reloadAllFromDisk() {
        loadedPages.removeAll()
        pkDataByPage.removeAll()
        portableStrokesByPage.removeAll()
        revision += 1
    }

    private func loadPageSync(key: PageKey) {
        loadedPages.insert(key)
        let pkURL = pkFileURL(for: key)
        if let data = try? Data(contentsOf: pkURL), !data.isEmpty {
            pkDataByPage[key] = data
        }
        let strokesURL = strokesFileURL(for: key)
        if let data = try? Data(contentsOf: strokesURL),
           let strokes = try? JSONDecoder().decode([PortableInkStroke].self, from: data),
           !strokes.isEmpty {
            portableStrokesByPage[key] = strokes
        }
    }

    private func bookDirectory(for bookID: UUID) -> URL {
        directoryURL.appendingPathComponent(bookID.uuidString, isDirectory: true)
    }

    private func pkFileURL(for key: PageKey) -> URL {
        bookDirectory(for: key.bookID)
            .appendingPathComponent("page_\(key.pageIndex).pkdrawing", isDirectory: false)
    }

    private func strokesFileURL(for key: PageKey) -> URL {
        bookDirectory(for: key.bookID)
            .appendingPathComponent("page_\(key.pageIndex).strokes.json", isDirectory: false)
    }
}
