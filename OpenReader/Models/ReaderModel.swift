import Foundation
import CoreGraphics
import Observation

@Observable
@MainActor
final class ReaderModel {
    let book: ReaderBook

    private(set) var isLoading = true
    private(set) var loadError: String?
    private(set) var cachedText: CachedTextContent?
    private(set) var hasReadableContent = false
    private(set) var pagination: TextPagination?
    private(set) var pdfRenderer: PDFDocumentRenderer?
    private(set) var pdfTextLocator: PDFTextLocator?
    private(set) var pdfPageSizes: [CGSize] = []
    private(set) var contentRevision = 0

    var currentTextOffset: Int
    private var didLoad = false
    private var lastTextLayoutKey: TextLayoutKey?
    private var currentThemeColor: ReaderColor?
    private var pendingCompleted: (pagination: TextPagination, key: TextLayoutKey)?

    init(book: ReaderBook) {
        self.book = book
        currentTextOffset = book.location.characterOffset
    }

    var isText: Bool { book.format == .text }

    var chapters: [TextChapter] {
        cachedText?.chapters ?? []
    }

    func currentChapter(forOffset offset: Int) -> TextChapter? {
        let list = chapters
        guard !list.isEmpty else { return nil }
        var low = 0
        var high = list.count
        while low < high {
            let mid = (low + high) / 2
            if list[mid].characterOffset > offset {
                high = mid
            } else {
                low = mid + 1
            }
        }
        let idx = max(0, low - 1)
        return list[idx]
    }

    var isTextPaginationIncomplete: Bool {
        isText && pagination?.isComplete == false
    }

    var hasPendingCompletedPagination: Bool {
        pendingCompleted != nil
    }

    var pageCount: Int {
        if isText {
            return pagination?.pageCount ?? 1
        }
        return max(pdfPageSizes.count, 1)
    }

    func load(from url: URL, cache: TextBookCache) async {
        guard !didLoad else { return }
        didLoad = true
        loadError = nil

        do {
            switch book.format {
            case .text:
                // Instant synchronous hit when returning to a recently opened book.
                if let memoryHit = cache.cachedTextSync(bookID: book.id, sourceURL: url) {
                    cachedText = memoryHit
                    hasReadableContent = memoryHit.hasReadableContent
                    contentRevision += 1
                    isLoading = false
                    return
                }

                isLoading = true
                let bookID = book.id
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try cache.loadText(bookID: bookID, sourceURL: url)
                }.value
                cachedText = loaded
                hasReadableContent = loaded.hasReadableContent
            case .pdf:
                isLoading = true
                let renderer = try await Task.detached(priority: .userInitiated) {
                    try PDFDocumentRenderer(url: url)
                }.value
                pdfRenderer = renderer
                pdfTextLocator = PDFTextLocator(url: url)
                pdfPageSizes = renderer.pageSizes
                hasReadableContent = !renderer.pageSizes.isEmpty
            }
            contentRevision += 1
        } catch {
            loadError = error.localizedDescription
            hasReadableContent = false
        }

        isLoading = false
    }

    /// Paginates text using a memory -> binary disk -> two-phase progressive pipeline.
    /// Calls `onReady(targetPage, isComplete)` immediately when pages are displayable,
    /// and `onBackgroundComplete(fullPagination)` when Phase 2 completes in the background.
    func paginateAsync(
        pageLayout: TextPageLayout,
        fontSize: CGFloat,
        lineSpacing: CGFloat,
        color: ReaderColor,
        cache: TextBookCache,
        onReady: @MainActor (Int, Bool) -> Void,
        onBackgroundComplete: @MainActor (TextPagination, TextLayoutKey) -> Void
    ) async {
        guard let cachedText else { return }
        guard pageLayout.size.width > 2, pageLayout.size.height > 2 else { return }

        currentThemeColor = color
        let safeLayout = TextPaginator.normalizedSingleColumnLayout(from: pageLayout)
        let style = TextLayoutStyle(fontSize: fontSize, lineSpacing: lineSpacing)
        let key = TextLayoutKey(layout: safeLayout, style: style)

        if key == lastTextLayoutKey,
           let pagination,
           pagination.isComplete {
            onReady(pagination.pageIndex(containingCharacter: currentTextOffset), true)
            return
        }

        let font = ReaderFonts.body(size: style.fontSize)
        let cacheKey = TextPaginationCacheKey(bookID: book.id, layout: safeLayout, style: style)
        let charCount = cachedText.characterCount
        let contentHash = cachedText.contentHash

        // 1. Synchronous in-memory pagination cache hit (0ms).
        if let memoryRanges = cache.cachedRangesSync(
            key: cacheKey,
            characterCount: charCount,
            contentHash: contentHash
        ) {
            let result = TextPagination(
                nsText: cachedText.nsText,
                ranges: memoryRanges,
                layout: safeLayout,
                style: style,
                font: font,
                color: currentThemeColor ?? color,
                isComplete: true
            )
            applyCompletedPagination(result, key: key)
            onReady(result.pageIndex(containingCharacter: currentTextOffset), true)
            return
        }

        // 2. Binary disk pagination cache hit (< 1ms).
        let diskWorker = Task.detached(priority: .userInitiated) {
            cache.loadDiskRanges(
                key: cacheKey,
                characterCount: charCount,
                contentHash: contentHash
            )
        }
        let diskRanges = await withTaskCancellationHandler {
            await diskWorker.value
        } onCancel: {
            diskWorker.cancel()
        }

        guard !Task.isCancelled else { return }

        if let diskRanges {
            let result = TextPagination(
                nsText: cachedText.nsText,
                ranges: diskRanges,
                layout: safeLayout,
                style: style,
                font: font,
                color: currentThemeColor ?? color,
                isComplete: true
            )
            applyCompletedPagination(result, key: key)
            onReady(result.pageIndex(containingCharacter: currentTextOffset), true)
            return
        }

        let nsText = cachedText.nsText
        let chapters = cachedText.chapters
        let targetOffset = currentTextOffset

        // 3. Small/medium book: single fast full pass.
        if charCount <= TextPaginator.progressiveThreshold {
            let fullWorker = Task.detached(priority: .userInitiated) {
                guard let result = TextPaginator.paginateFull(
                    nsText: nsText,
                    chapters: chapters,
                    layout: safeLayout,
                    style: style,
                    font: font,
                    color: color
                ) else {
                    return nil as TextPagination?
                }
                cache.storeRanges(
                    key: cacheKey,
                    characterCount: charCount,
                    contentHash: contentHash,
                    ranges: result.ranges
                )
                return result
            }
            let fullResult = await withTaskCancellationHandler {
                await fullWorker.value
            } onCancel: {
                fullWorker.cancel()
            }

            guard !Task.isCancelled, let fullResult else { return }
            let colored = applyCurrentThemeColor(to: fullResult)
            applyCompletedPagination(colored, key: key)
            onReady(colored.pageIndex(containingCharacter: currentTextOffset), true)
            return
        }

        // 4a. Large book Phase 1: fast local window / current chapter around reading position.
        let windowWorker = Task.detached(priority: .userInitiated) {
            TextPaginator.paginateWindow(
                nsText: nsText,
                targetOffset: targetOffset,
                chapters: chapters,
                layout: safeLayout,
                style: style,
                font: font,
                color: color
            )
        }
        let windowResult = await withTaskCancellationHandler {
            await windowWorker.value
        } onCancel: {
            windowWorker.cancel()
        }

        guard !Task.isCancelled, let windowResult else { return }
        let coloredWindow = applyCurrentThemeColor(to: windowResult)
        if coloredWindow.isComplete {
            let rangesToStore = coloredWindow.ranges
            Task.detached(priority: .utility) {
                cache.storeRanges(
                    key: cacheKey,
                    characterCount: charCount,
                    contentHash: contentHash,
                    ranges: rangesToStore
                )
            }
            applyCompletedPagination(coloredWindow, key: key)
            onReady(coloredWindow.pageIndex(containingCharacter: currentTextOffset), true)
            return
        }

        pendingCompleted = nil
        pagination = coloredWindow
        onReady(coloredWindow.pageIndex(containingCharacter: currentTextOffset), false)

        // 4b. Large book Phase 2: multi-core parallel chapter pagination (or sliding-window fallback).
        let prefixRanges = chapters.isEmpty ? coloredWindow.ranges : []
        let bgWorker = Task.detached(priority: .utility) {
            guard let fullResult = TextPaginator.paginateFull(
                nsText: nsText,
                chapters: chapters,
                layout: safeLayout,
                style: style,
                font: font,
                color: color,
                reusablePrefixRanges: prefixRanges
            ) else {
                return nil as TextPagination?
            }
            cache.storeRanges(
                key: cacheKey,
                characterCount: charCount,
                contentHash: contentHash,
                ranges: fullResult.ranges
            )
            return fullResult
        }
        let fullResult = await withTaskCancellationHandler {
            await bgWorker.value
        } onCancel: {
            bgWorker.cancel()
        }

        guard !Task.isCancelled, let fullResult else { return }
        let coloredFull = applyCurrentThemeColor(to: fullResult)
        onBackgroundComplete(coloredFull, key)
    }

    func applyCompletedPagination(_ result: TextPagination, key: TextLayoutKey) {
        pendingCompleted = nil
        lastTextLayoutKey = key
        pagination = applyCurrentThemeColor(to: result)
    }

    func stageCompletedPagination(_ result: TextPagination, key: TextLayoutKey) {
        pendingCompleted = (applyCurrentThemeColor(to: result), key)
    }

    func flushPendingCompletedPagination() -> Int? {
        guard let pending = pendingCompleted else { return nil }
        applyCompletedPagination(pending.pagination, key: pending.key)
        return pagination?.pageIndex(containingCharacter: currentTextOffset)
    }

    func recolorPagination(theme: ReaderTheme) {
        let color = theme.inkPlatformColor
        currentThemeColor = color
        if let pagination {
            self.pagination = pagination.recolored(color)
        }
        if let pending = pendingCompleted {
            pendingCompleted = (pending.pagination.recolored(color), pending.key)
        }
    }

    func updateTextOffset(forPage index: Int) {
        guard let pagination else { return }
        currentTextOffset = pagination.characterOffset(forPage: index)
    }

    func progress(forPage index: Int) -> Double {
        if isText, let pagination {
            return pagination.fraction(forPage: index)
        }
        guard pageCount > 1 else { return 1 }
        return Double(index) / Double(pageCount - 1)
    }

    func restoredPDFPage() -> Int {
        min(max(book.location.pageIndex, 0), max(pageCount - 1, 0))
    }

    private func applyCurrentThemeColor(to pagination: TextPagination) -> TextPagination {
        guard let currentThemeColor else { return pagination }
        if pagination.color == currentThemeColor {
            return pagination
        }
        return pagination.recolored(currentThemeColor)
    }
}

struct TextLayoutKey: Hashable {
    let layout: TextPageLayout
    let style: TextLayoutStyle
}
