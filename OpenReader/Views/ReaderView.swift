import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ReaderView: View {
    let book: ReaderBook
    let onSelectBook: ((ReaderBook) -> Void)?
    let onSelectNotebook: ((UUID) -> Void)?
    let onSelectFeed: ((UUID) -> Void)?

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue
    @AppStorage(ReaderSettingsKeys.typographyPreset) private var typographyPresetRawValue: String = ReaderTypographyPreset.normal.rawValue
    @AppStorage(ReaderSettingsKeys.textLandscapeLayout) private var textLandscapeLayoutRawValue: String = TextLandscapeLayoutMode.splitSinglePage.rawValue
    @AppStorage("reader.annotationColor") private var preferredAnnotationColorRawValue: String = AnnotationColor.amber.rawValue
    @AppStorage("reader.annotationStyle") private var preferredAnnotationStyleRawValue: String = AnnotationStyle.highlight.rawValue

    @State private var model: ReaderModel
    @State private var pager = PagerController()
    @State private var isChromeVisible = true
    @State private var isSettingsPresented = false
    @State private var isAnnotationsListPresented = false
    @State private var isChaptersListPresented = false
    @State private var isBibTeXSheetPresented = false
    @State private var isPDFAnnotationsListPresented = false
    @State private var isPageJumpPresented = false
    @State private var isBookAIQAPresented = false
    @State private var selectionAIQAContext: AISelectionQAContext?
    @State private var selectionTranslationState: SelectionTranslationState?
    @State private var translationTask: Task<Void, Never>?
    @State private var isPDFSearchPresented = false
    @State private var isPDFSearchListExpanded = false
    @State private var pdfSearchQuery = ""
    @State private var pdfSearchMatches: [PDFSearchMatch] = []
    @State private var activePDFSearchIndex: Int?
    @State private var isPDFSearching = false
    @State private var pdfSearchTask: Task<Void, Never>?
    @FocusState private var isPDFSearchFocused: Bool
    @State private var isHandwritingMode = false
    @State private var handwritingController = HandwritingToolController()
    @State private var pdfViewport = PDFViewportState()
    @State private var latestReaderMetrics: ReaderMetrics?
    @State private var hasRestoredPDFViewport = false
    @State private var isTextPaginating = false
    @State private var canonicalTextLayout: TextPageLayout?
    @State private var isDualTextSpreadActive = false
    @State private var saveTask: Task<Void, Never>?
    @State private var activeSelection: TextRange?
    @State private var selectionDragAnchor: Int?
    @State private var focusedAnnotationID: UUID?
    @State private var activePDFSelection: PDFActiveSelection?
    @State private var pdfSelectionDragAnchor: CGPoint?
    @State private var focusedPDFAnnotationID: UUID?
    @State private var isDraggingTextSelection = false
    @State private var jumpHighlightAnnotationID: UUID?
    @State private var jumpHighlightTask: Task<Void, Never>?
    @State private var jumpBackStack: [JumpOrigin] = []
    @State private var noteEditorContext: NoteEditorContext?
    @State private var pdfNoteEditorContext: PDFNoteEditorContext?
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var isLandscapeSidebarMode = false
    @State private var isLeftLibrarySidebarPresented = false
    @State private var latestOuterWidth: CGFloat = 0
    @State private var activeFloatingNotebookID: UUID?
    @State private var floatingNoteContext: FloatingNoteContextBadge = .wholeBook
    @State private var activeFloatingAnnotationID: UUID?
    @State private var floatingNotebookPageIndex = 0
    @State private var isFloatingNotebookDockedAsSidebar = false
    @State private var isCapturingNoteScreenshot = false
    @State private var bindNoteTarget: BindNoteTarget?
    @State private var isEndOfBookAlertPresented = false
    @FocusState private var isKeyboardFocused: Bool
    #if os(macOS)
    @State private var macKeyMonitor: Any?
    #endif

    init(
        book: ReaderBook,
        onSelectBook: ((ReaderBook) -> Void)? = nil,
        onSelectNotebook: ((UUID) -> Void)? = nil,
        onSelectFeed: ((UUID) -> Void)? = nil
    ) {
        self.book = book
        self.onSelectBook = onSelectBook
        self.onSelectNotebook = onSelectNotebook
        self.onSelectFeed = onSelectFeed
        _model = State(initialValue: ReaderModel(book: book))
        #if os(macOS)
        _isLeftLibrarySidebarPresented = State(initialValue: book.format == .pdf)
        #else
        _isLeftLibrarySidebarPresented = State(initialValue: false)
        #endif
    }

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private var typographyPreset: ReaderTypographyPreset {
        ReaderTypographyPreset(rawValue: typographyPresetRawValue) ?? .normal
    }

    private var textLandscapeLayout: TextLandscapeLayoutMode {
        TextLandscapeLayoutMode(rawValue: textLandscapeLayoutRawValue) ?? .splitSinglePage
    }

    private var preferredAnnotationColor: AnnotationColor {
        AnnotationColor(rawValue: preferredAnnotationColorRawValue) ?? .amber
    }

    private var preferredAnnotationStyle: AnnotationStyle {
        AnnotationStyle(rawValue: preferredAnnotationStyleRawValue) ?? .highlight
    }

    private var hasAnnotationOverlay: Bool {
        activeSelection != nil ||
            focusedAnnotationID != nil ||
            activePDFSelection != nil ||
            focusedPDFAnnotationID != nil ||
            selectionTranslationState != nil
    }

    private var currentBook: ReaderBook {
        library.books.first(where: { $0.id == book.id }) ?? book
    }

    private var currentBookTitle: String {
        currentBook.title
    }

    private var bookAnnotations: [TextAnnotation] {
        _ = library.annotationStore.revision
        return library.annotationStore.annotations(for: book.id)
    }

    private var pdfBookAnnotations: [PDFAnnotationItem] {
        _ = library.pdfAnnotationStore.revision
        return library.pdfAnnotationStore.annotations(for: book.id)
    }

    private var hasBibTeXEntry: Bool {
        _ = library.bibTeXStore.revision
        return library.bibTeXStore.entry(for: book.id) != nil
    }

    private var hasActiveRightSidebarPanel: Bool {
        isBookAIQAPresented ||
            selectionAIQAContext != nil ||
            isAnnotationsListPresented ||
            isPDFAnnotationsListPresented ||
            noteEditorContext != nil ||
            pdfNoteEditorContext != nil
    }

    private var hasValidFloatingNotebook: Bool {
        guard let id = activeFloatingNotebookID else { return false }
        let _ = library.notebookStore.revision
        return library.notebookStore.notebook(id: id) != nil
    }

    private var isShowingRightSidebar: Bool {
        (isLandscapeSidebarMode && hasActiveRightSidebarPanel)
            || (isFloatingNotebookDockedAsSidebar && hasValidFloatingNotebook && latestOuterWidth >= 640)
    }

    private func closeAllSidebarPanels() {
        isBookAIQAPresented = false
        selectionAIQAContext = nil
        isAnnotationsListPresented = false
        isPDFAnnotationsListPresented = false
        noteEditorContext = nil
        pdfNoteEditorContext = nil
    }

    private func portraitSheetBinding(_ source: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { !isLandscapeSidebarMode && source.wrappedValue },
            set: { newValue in
                if !newValue && !isLandscapeSidebarMode {
                    source.wrappedValue = false
                }
            }
        )
    }

    private func portraitItemBinding<T>(_ source: Binding<T?>) -> Binding<T?> {
        Binding(
            get: { isLandscapeSidebarMode ? nil : source.wrappedValue },
            set: { newValue in
                if newValue == nil && !isLandscapeSidebarMode {
                    source.wrappedValue = nil
                }
            }
        )
    }

    var body: some View {
        DuoAdaptiveShell(
            railVisible: isChromeVisible && !isCapturingNoteScreenshot,
            background: { readerBackground },
            content: { duo in
        GeometryReader { outerProxy in
            let sidebarEligible = outerProxy.size.width > outerProxy.size.height && outerProxy.size.width >= 760
            let notebookSidebarEligible = outerProxy.size.width > outerProxy.size.height && outerProxy.size.width >= 640
            let showDockedNotebookSidebar = notebookSidebarEligible
                && isFloatingNotebookDockedAsSidebar
                && hasValidFloatingNotebook
            let showDockedLeftSidebar = sidebarEligible && isLeftLibrarySidebarPresented
            let showSidebar = (sidebarEligible && hasActiveRightSidebarPanel) || showDockedNotebookSidebar
            let hasDockedSidePanel = showDockedLeftSidebar || showSidebar
            let leftSidebarWidth: CGFloat = duo.isActive
                ? min(max(outerProxy.size.width * 0.34, 260), 300)
                : min(max(outerProxy.size.width * 0.27, 276), 320)
            let sidebarWidth: CGFloat = {
                if duo.isActive {
                    // Fold-aligned split on iPhone Duo: right panel occupies the right half (~48%)
                    // while the reading page stays crisp on the left half.
                    return min(max(outerProxy.size.width * 0.48, 340), 392)
                }
                return sidebarEligible
                    ? min(max(outerProxy.size.width * 0.36, 360), 440)
                    : min(max(outerProxy.size.width * 0.44, 320), 380)
            }()

            ZStack {
                HStack(spacing: 0) {
                    if showDockedLeftSidebar {
                        leftLibrarySidebarView
                            .frame(width: leftSidebarWidth)
                            .padding(.top, 10)
                            .padding(.leading, 10)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    GeometryReader { proxy in
                        let metrics = ReaderMetrics(
                            size: proxy.size,
                            fullWindowSize: outerProxy.size,
                            isDuoRailActive: duo.isActive,
                            isTopBarBesideStatus: duo.isTopBarBesideStatus,
                            hasDockedSidePanel: hasDockedSidePanel,
                            textLandscapeLayout: textLandscapeLayout
                        )

                        ZStack {
                            readerContent(metrics: metrics)

                #if !canImport(UIKit)
                if isHandwritingMode, pager.isReady {
                    if model.isText {
                        if let pagination = model.pagination, let canonicalTextLayout, metrics.isDualFullTextSpread {
                            let targets = visibleTextPageTargets(
                                forSlot: pager.currentPage,
                                metrics: metrics,
                                canonical: canonicalTextLayout,
                                pagination: pagination
                            )
                            let halfW = metrics.size.width * 0.5
                            let halfSize = CGSize(width: halfW, height: metrics.size.height)
                            HStack(spacing: 0) {
                                if let left = targets.first {
                                    TXTHandwritingLiveCanvas(
                                        bookID: book.id,
                                        pageIndex: left.pageIndex,
                                        displaySize: halfSize,
                                        handwritingMap: txtHandwritingMap(for: left, pagination: pagination),
                                        store: library.pdfDrawingStore,
                                        toolController: handwritingController
                                    )
                                    .frame(width: halfW, height: metrics.size.height)
                                }
                                if targets.count > 1 {
                                    let right = targets[1]
                                    let shiftedRight = TextPageHitTarget(
                                        pageIndex: right.pageIndex,
                                        renderLayout: right.renderLayout,
                                        canvasOrigin: CGPoint(x: right.canvasOrigin.x - halfW, y: right.canvasOrigin.y)
                                    )
                                    TXTHandwritingLiveCanvas(
                                        bookID: book.id,
                                        pageIndex: right.pageIndex,
                                        displaySize: halfSize,
                                        handwritingMap: txtHandwritingMap(for: shiftedRight, pagination: pagination),
                                        store: library.pdfDrawingStore,
                                        toolController: handwritingController
                                    )
                                    .frame(width: halfW, height: metrics.size.height)
                                } else {
                                    Color.clear.frame(width: halfW, height: metrics.size.height)
                                }
                            }
                            .frame(width: metrics.size.width, height: metrics.size.height)
                        } else {
                            TXTHandwritingLiveCanvas(
                                bookID: book.id,
                                pageIndex: canonicalPage(forPagerSlot: pager.currentPage),
                                displaySize: metrics.size,
                                handwritingMap: txtHandwritingMap(for: canonicalPage(forPagerSlot: pager.currentPage), metrics: metrics),
                                store: library.pdfDrawingStore,
                                toolController: handwritingController
                            )
                        }
                    } else {
                        pdfHandwritingLiveLayer(metrics: metrics)
                    }
                }
                #endif

                if model.isText, hasAnnotationOverlay, !isDraggingTextSelection {
                    annotationOverlayLayer(metrics: metrics)
                } else if !model.isText, hasAnnotationOverlay, !isDraggingTextSelection {
                    pdfAnnotationOverlayLayer(metrics: metrics)
                }

                if !isCapturingNoteScreenshot {
                    chrome(metrics: metrics, duo: duo)
                }

                if isCapturingNoteScreenshot {
                    ReaderScreenshotCropOverlay(
                        stageSize: metrics.size,
                        theme: theme,
                        onCaptureRect: { rect in
                            captureReaderScreenshot(cropRect: rect, metrics: metrics)
                        },
                        onCaptureFullPage: {
                            captureReaderScreenshot(cropRect: nil, metrics: metrics)
                        },
                        onCancel: {
                            withAnimation(.snappy(duration: 0.18)) {
                                isCapturingNoteScreenshot = false
                            }
                        }
                    )
                    .zIndex(30)
                    .transition(.opacity)
                }

                if !model.isText, isPDFSearchPresented, pager.isReady {
                    pdfSearchOverlay(metrics: metrics)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if isHandwritingMode, pager.isReady {
                    VStack {
                        Spacer()
                        HandwritingToolbar(
                            controller: handwritingController,
                            theme: theme,
                            onDone: {
                                withAnimation(.snappy(duration: 0.2)) {
                                    isHandwritingMode = false
                                }
                            }
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, isChromeVisible ? (metrics.isSleekChrome ? 54 : 74) : 18)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                if !isChromeVisible && !hasAnnotationOverlay && !isHandwritingMode {
                    pageWhisper
                        .transition(.opacity)
                }

                if !model.isText, !isChromeVisible, !isHandwritingMode, !hasAnnotationOverlay, pdfViewport.isZoomed {
                    VStack {
                        Spacer()
                        HStack {
                            Button {
                                pdfViewport.reset(animated: true)
                                scheduleProgressSave()
                            } label: {
                                Text("\(pdfViewport.percentLabel) · 重置")
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.inkColor.opacity(0.88))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 18)
                            .padding(.bottom, 14)

                            Spacer()
                        }
                    }
                    .transition(.opacity)
                }

                if let translation = selectionTranslationState {
                    VStack {
                        Spacer()
                        TranslationFloatingCard(
                            state: translation,
                            theme: theme,
                            onRetry: {
                                retryActiveTranslation()
                            },
                            onCopy: { translated in
                                copyPlainText(translated)
                            },
                            onSaveAsAnnotation: { translated in
                                saveTranslationAsAnnotation(translated)
                            },
                            onDismiss: {
                                dismissTranslationCard()
                            }
                        )
                        .padding(.horizontal, 18)
                        .padding(.bottom, isChromeVisible ? (metrics.isSleekChrome ? 60 : 82) : 26)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .zIndex(5)
                }

                if let toastMessage {
                    toastBanner(toastMessage, topPadding: duo.isTopBarBesideStatus ? 76 : 18)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .contentShape(Rectangle())
            .focusable()
            .focusEffectDisabled()
            .focused($isKeyboardFocused)
            .onKeyPress(.leftArrow) {
                guard !isTextPaginating, !hasAnnotationOverlay else { return .handled }
                stepPage(by: -1)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                guard !isTextPaginating, !hasAnnotationOverlay else { return .handled }
                stepPage(by: 1)
                return .handled
            }
            .onKeyPress(.space) {
                guard !isTextPaginating, !hasAnnotationOverlay, !isHandwritingMode else { return .handled }
                stepPage(by: 1)
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "+=")) { _ in
                guard !model.isText, !hasAnnotationOverlay else { return .ignored }
                let base = pdfPagePlacement(at: pager.currentPage, metrics: metrics, applyViewport: false)
                pdfViewport.stepZoom(
                    by: 0.25,
                    baseCenter: base.center,
                    basePageSize: base.baseSize,
                    viewportSize: metrics.size,
                    contentHeight: metrics.contentHeight
                )
                scheduleProgressSave()
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "-")) { _ in
                guard !model.isText, !hasAnnotationOverlay else { return .ignored }
                let base = pdfPagePlacement(at: pager.currentPage, metrics: metrics, applyViewport: false)
                pdfViewport.stepZoom(
                    by: -0.25,
                    baseCenter: base.center,
                    basePageSize: base.baseSize,
                    viewportSize: metrics.size,
                    contentHeight: metrics.contentHeight
                )
                scheduleProgressSave()
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "0")) { _ in
                guard !model.isText, !hasAnnotationOverlay, pdfViewport.isZoomed else { return .ignored }
                pdfViewport.reset(animated: true)
                scheduleProgressSave()
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "cC")) { press in
                guard press.modifiers.contains(.command), copyCurrentSelectionOrAnnotation() else {
                    return .ignored
                }
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "gG")) { press in
                guard press.modifiers.contains(.command), canJumpToPage else {
                    return .ignored
                }
                clearAnnotationInteraction()
                if !isChromeVisible {
                    isChromeVisible = true
                }
                isPageJumpPresented = true
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "fF")) { press in
                guard press.modifiers.contains(.command), !model.isText, pager.isReady else {
                    return .ignored
                }
                openPDFSearch()
                return .handled
            }
            .onKeyPress(.escape) {
                if isCapturingNoteScreenshot {
                    withAnimation(.snappy(duration: 0.18)) {
                        isCapturingNoteScreenshot = false
                    }
                } else if isPDFSearchPresented {
                    closePDFSearch()
                } else if isLeftLibrarySidebarPresented {
                    withAnimation(.snappy(duration: 0.24)) {
                        isLeftLibrarySidebarPresented = false
                    }
                } else if isShowingRightSidebar {
                    withAnimation(.snappy(duration: 0.24)) {
                        closeAllSidebarPanels()
                    }
                } else if hasAnnotationOverlay {
                    clearAnnotationInteraction()
                } else if isHandwritingMode {
                    isHandwritingMode = false
                } else if !model.isText && pdfViewport.isZoomed {
                    pdfViewport.reset(animated: true)
                    scheduleProgressSave()
                } else {
                    dismiss()
                }
                return .handled
            }
            .task(id: book.id) {
                let isTextBook = model.isText
                let annotationStore = library.annotationStore
                let pdfAnnotationStore = library.pdfAnnotationStore
                let bibTeXStore = library.bibTeXStore
                let aiStore = library.aiStore
                let bookID = book.id
                async let auxLoadTask: Void = {
                    if isTextBook {
                        await annotationStore.loadIfNeeded(for: bookID)
                    } else {
                        await pdfAnnotationStore.loadIfNeeded(for: bookID)
                        _ = await bibTeXStore.loadIfNeeded(for: bookID)
                    }
                    await aiStore.loadConversationIfNeeded(for: bookID)
                }()
                await model.load(from: library.fileURL(for: book), cache: library.textCache)
                await auxLoadTask

                if model.loadError == nil {
                    library.markOpened(book.id)
                    if !model.isText {
                        pager.configure(
                            pageCount: model.pageCount,
                            page: model.restoredPDFPage(),
                            isReady: model.hasReadableContent
                        )
                        restorePDFViewportIfNeeded(metrics: latestReaderMetrics ?? metrics)
                    }
                }
                isKeyboardFocused = true
            }
            .task(id: textLayoutTaskKey) {
                await paginateTextIfNeeded()
            }
            .onChange(of: pager.isInteracting) { _, interacting in
                if !interacting, model.hasPendingCompletedPagination {
                    applyPendingCompletedPagination()
                }
            }
            .onChange(of: pager.currentPage) { _, newPage in
                if activeSelection != nil {
                    activeSelection = nil
                    selectionDragAnchor = nil
                }
                if activePDFSelection != nil || focusedPDFAnnotationID != nil {
                    activePDFSelection = nil
                    pdfSelectionDragAnchor = nil
                    focusedPDFAnnotationID = nil
                }
                // Preserve PDF zoom & pan across page turns, smoothly clamping only if the
                // new page has different physical dimensions (e.g. mixed portrait/landscape).
                if !model.isText, pdfViewport.isZoomed, let m = latestReaderMetrics {
                    let base = pdfPagePlacement(at: newPage, metrics: m, applyViewport: false)
                    pdfViewport.panOffset = pdfViewport.clampedPan(
                        pdfViewport.panOffset,
                        scale: pdfViewport.scale,
                        basePageSize: base.baseSize,
                        viewportSize: m.size,
                        contentHeight: m.contentHeight
                    )
                    scheduleProgressSave()
                }
            }
            .onChange(of: proxy.size, initial: true) { _, newSize in
                guard newSize.width > 2, newSize.height > 2 else { return }
                let updatedMetrics = ReaderMetrics(
                    size: newSize,
                    fullWindowSize: outerProxy.size,
                    isDuoRailActive: duo.isActive,
                    isTopBarBesideStatus: duo.isTopBarBesideStatus,
                    hasDockedSidePanel: hasDockedSidePanel,
                    textLandscapeLayout: textLandscapeLayout
                )
                latestReaderMetrics = updatedMetrics
                syncDualSpreadStateIfNeeded(metrics: updatedMetrics)
                if !model.isText, pager.isReady, !hasRestoredPDFViewport {
                    restorePDFViewportIfNeeded(metrics: updatedMetrics)
                }
            }
            .onChange(of: hasDockedSidePanel) { _, isPanelOpen in
                let updatedMetrics = ReaderMetrics(
                    size: proxy.size,
                    fullWindowSize: outerProxy.size,
                    isDuoRailActive: duo.isActive,
                    isTopBarBesideStatus: duo.isTopBarBesideStatus,
                    hasDockedSidePanel: isPanelOpen,
                    textLandscapeLayout: textLandscapeLayout
                )
                latestReaderMetrics = updatedMetrics
                syncDualSpreadStateIfNeeded(metrics: updatedMetrics)
            }
            .onChange(of: textLandscapeLayoutRawValue) { _, _ in
                let updatedMetrics = ReaderMetrics(
                    size: proxy.size,
                    fullWindowSize: outerProxy.size,
                    isDuoRailActive: duo.isActive,
                    isTopBarBesideStatus: duo.isTopBarBesideStatus,
                    hasDockedSidePanel: hasDockedSidePanel,
                    textLandscapeLayout: textLandscapeLayout
                )
                latestReaderMetrics = updatedMetrics
                refreshCanonicalTextLayout(
                    outerSize: outerProxy.size,
                    safeAreaInsets: outerProxy.safeAreaInsets,
                    duo: duo
                )
                syncDualSpreadStateIfNeeded(metrics: updatedMetrics)
            }
            .onChange(of: themeRawValue) { _, _ in
                model.recolorPagination(theme: theme)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase != .active {
                    saveTask?.cancel()
                    saveProgress()
                }
            }
            .onChange(of: isSettingsPresented) { _, presented in
                if presented {
                    clearAnnotationInteraction()
                } else {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: isAnnotationsListPresented) { _, presented in
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: isChaptersListPresented) { _, presented in
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: isBibTeXSheetPresented) { _, presented in
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: isPDFAnnotationsListPresented) { _, presented in
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: isPageJumpPresented) { _, presented in
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: isBookAIQAPresented) { _, presented in
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onChange(of: selectionAIQAContext) { _, context in
                if context == nil {
                    isKeyboardFocused = true
                }
            }
            .onAppear {
                isKeyboardFocused = true
                #if os(macOS)
                installMacArrowKeyMonitor()
                #endif
            }
            .onDisappear {
                #if os(macOS)
                removeMacArrowKeyMonitor()
                #endif
                saveTask?.cancel()
                toastTask?.cancel()
                jumpHighlightTask?.cancel()
                pdfSearchTask?.cancel()
                translationTask?.cancel()
                saveProgress()
            }
                    }
                    .ignoresSafeArea(.keyboard)

                    if showSidebar {
                        rightSidebarPanel
                            .frame(width: sidebarWidth)
                            .padding(.top, 10)
                            .padding(.trailing, 10)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.snappy(duration: 0.28, extraBounce: 0.02), value: showSidebar)
                .animation(.snappy(duration: 0.26, extraBounce: 0.02), value: showDockedLeftSidebar)

                if let floatingID = activeFloatingNotebookID,
                   library.notebookStore.notebook(id: floatingID) != nil,
                   !showDockedNotebookSidebar,
                   !isCapturingNoteScreenshot {
                    FloatingNotebookOverlay(
                        notebookID: floatingID,
                        contextBadge: floatingNoteContext,
                        pageIndex: $floatingNotebookPageIndex,
                        containerSize: outerProxy.size,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        theme: theme,
                        onRequestScreenshot: {
                            startNoteScreenshotCapture()
                        },
                        onDockToRightSidebar: notebookSidebarEligible ? {
                            withAnimation(.snappy(duration: 0.28, extraBounce: 0.02)) {
                                closeAllSidebarPanels()
                                if latestOuterWidth < 1240 {
                                    isLeftLibrarySidebarPresented = false
                                }
                                isFloatingNotebookDockedAsSidebar = true
                            }
                        } : nil,
                        onOpenStandalone: {
                            saveTask?.cancel()
                            saveProgress()
                            onSelectNotebook?(floatingID)
                        },
                        onChangeBinding: {
                            openChangeBindingForActiveFloatingNote()
                        },
                        onClose: {
                            withAnimation(.snappy(duration: 0.22)) {
                                activeFloatingNotebookID = nil
                                activeFloatingAnnotationID = nil
                                isFloatingNotebookDockedAsSidebar = false
                            }
                        }
                    )
                    .zIndex(12)
                }

                if !sidebarEligible && isLeftLibrarySidebarPresented {
                    ZStack(alignment: .leading) {
                        Color.black.opacity(theme == .night ? 0.45 : 0.22)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.snappy(duration: 0.24)) {
                                    isLeftLibrarySidebarPresented = false
                                }
                            }
                            .transition(.opacity)

                        leftLibrarySidebarView
                            .frame(width: min(outerProxy.size.width * 0.78, 320))
                            .padding(.top, duo.isTopBarBesideStatus ? 20 : 10)
                            .padding(.leading, 10)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    .zIndex(20)
                }
            }
            .coordinateSpace(name: "floatingNoteSpace")
            .animation(.snappy(duration: 0.26, extraBounce: 0.02), value: isLeftLibrarySidebarPresented)
            .onChange(of: outerProxy.size, initial: true) { _, newSize in
                guard newSize.width > 2, newSize.height > 2 else { return }
                latestOuterWidth = newSize.width
                let eligible = newSize.width > newSize.height && newSize.width >= 760
                if isLandscapeSidebarMode != eligible {
                    isLandscapeSidebarMode = eligible
                }
                let canDockNote = newSize.width > newSize.height && newSize.width >= 640
                if !canDockNote && isFloatingNotebookDockedAsSidebar {
                    isFloatingNotebookDockedAsSidebar = false
                }
                refreshCanonicalTextLayout(
                    outerSize: newSize,
                    safeAreaInsets: outerProxy.safeAreaInsets,
                    duo: duo
                )
            }
        }
            },
            rightRail: { _ in
                duoReaderRightRail
            }
        )
        .ignoresSafeArea(.keyboard)
        .background(theme.pageColor.ignoresSafeArea())
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .readerHiddenNavigationBar()
        #if os(macOS)
        .navigationBarBackButtonHidden(true)
        .navigationTitle(currentBookTitle)
        .toolbar {
            macReaderToolbarContent
        }
        .macWindowToolbarTheme(backgroundColor: theme.pageColor, colorScheme: theme.preferredColorScheme)
        #endif
        .sheet(isPresented: $isSettingsPresented) {
            ReaderSettingsView()
                .readerSettingsSheetPresentation()
        }
        .sheet(isPresented: $isChaptersListPresented) {
            ChaptersSheetView(
                bookTitle: currentBookTitle,
                chapters: model.chapters,
                currentChapterID: model.currentChapter(forOffset: model.currentTextOffset)?.id,
                totalCharacterCount: model.pagination?.characterCount ?? model.cachedText?.characterCount ?? 0,
                theme: theme,
                onSelect: { chapter in
                    jumpToChapter(chapter)
                }
            )
        }
        .sheet(isPresented: portraitSheetBinding($isAnnotationsListPresented)) {
            annotationsPanelView(isSidebar: false)
        }
        .sheet(isPresented: portraitSheetBinding($isPDFAnnotationsListPresented)) {
            pdfAnnotationsPanelView(isSidebar: false)
        }
        .sheet(isPresented: $isBibTeXSheetPresented) {
            BibTeXSheetView(
                book: currentBook,
                pdfURL: library.fileURL(for: book),
                bibStore: library.bibTeXStore,
                theme: theme,
                onApplyTitleToBook: { newTitle in
                    library.renameBook(book.id, title: newTitle)
                    showToast(L10n.tr("已同步标题到书库"))
                }
            )
        }
        .sheet(isPresented: portraitSheetBinding($isBookAIQAPresented)) {
            bookAIQAPanelView(isSidebar: false)
                #if os(macOS)
                .frame(minWidth: 520, minHeight: 580)
                #endif
        }
        .sheet(item: portraitItemBinding($selectionAIQAContext)) { context in
            selectionAIQAPanelView(context: context, isSidebar: false)
                #if os(macOS)
                .frame(minWidth: 480, minHeight: 520)
                #endif
        }
        .sheet(item: portraitItemBinding($noteEditorContext)) { context in
            noteEditorPanelView(context: context, isSidebar: false)
        }
        .sheet(item: portraitItemBinding($pdfNoteEditorContext)) { context in
            pdfNoteEditorPanelView(context: context, isSidebar: false)
        }
        .sheet(item: $bindNoteTarget) { target in
            bindNotePickerSheet(for: target)
        }
        .alert(L10n.tr("已到最后一页"), isPresented: $isEndOfBookAlertPresented) {
            Button(L10n.tr("返回书库")) {
                saveTask?.cancel()
                saveProgress()
                dismiss()
            }
            Button(L10n.tr("留在本页"), role: .cancel) {}
        } message: {
            Text(L10n.fmt("你已经读完《%@》的最后一页。", currentBookTitle))
        }
    }

    private var leftLibrarySidebarView: some View {
        ReaderLibrarySidebarView(
            currentBookID: book.id,
            theme: theme,
            onSelectBook: { nextBook in
                withAnimation(.snappy(duration: 0.22)) {
                    isLeftLibrarySidebarPresented = false
                }
                guard nextBook.id != book.id else { return }
                saveTask?.cancel()
                saveProgress()
                onSelectBook?(nextBook)
            },
            onSelectNotebook: { notebookID in
                withAnimation(.snappy(duration: 0.22)) {
                    isLeftLibrarySidebarPresented = false
                }
                saveTask?.cancel()
                saveProgress()
                onSelectNotebook?(notebookID)
            },
            onSelectFeed: { feedID in
                withAnimation(.snappy(duration: 0.22)) {
                    isLeftLibrarySidebarPresented = false
                }
                saveTask?.cancel()
                saveProgress()
                onSelectFeed?(feedID)
            },
            onClose: {
                withAnimation(.snappy(duration: 0.24)) {
                    isLeftLibrarySidebarPresented = false
                }
            }
        )
    }

    @ViewBuilder
    private var rightSidebarPanel: some View {
        if let context = noteEditorContext {
            noteEditorPanelView(context: context, isSidebar: true)
        } else if let context = pdfNoteEditorContext {
            pdfNoteEditorPanelView(context: context, isSidebar: true)
        } else if let context = selectionAIQAContext {
            selectionAIQAPanelView(context: context, isSidebar: true)
        } else if isBookAIQAPresented {
            bookAIQAPanelView(isSidebar: true)
        } else if isAnnotationsListPresented {
            annotationsPanelView(isSidebar: true)
        } else if isPDFAnnotationsListPresented {
            pdfAnnotationsPanelView(isSidebar: true)
        } else if isFloatingNotebookDockedAsSidebar,
                  let floatingID = activeFloatingNotebookID,
                  library.notebookStore.notebook(id: floatingID) != nil {
            DockedNotebookSidebarView(
                notebookID: floatingID,
                contextBadge: floatingNoteContext,
                pageIndex: $floatingNotebookPageIndex,
                theme: theme,
                onRequestScreenshot: {
                    startNoteScreenshotCapture()
                },
                onSwitchToFloating: {
                    withAnimation(.snappy(duration: 0.26, extraBounce: 0.02)) {
                        isFloatingNotebookDockedAsSidebar = false
                    }
                },
                onOpenStandalone: {
                    saveTask?.cancel()
                    saveProgress()
                    onSelectNotebook?(floatingID)
                },
                onChangeBinding: {
                    openChangeBindingForActiveFloatingNote()
                },
                onClose: {
                    withAnimation(.snappy(duration: 0.24)) {
                        isFloatingNotebookDockedAsSidebar = false
                        activeFloatingNotebookID = nil
                        activeFloatingAnnotationID = nil
                    }
                }
            )
        }
    }

    private func annotationsPanelView(isSidebar: Bool) -> some View {
        AnnotationsSheetView(
            bookTitle: currentBookTitle,
            annotations: bookAnnotations,
            totalCharacterCount: model.pagination?.characterCount ?? model.cachedText?.characterCount ?? 0,
            theme: theme,
            onJump: { annotation in
                jumpToAnnotation(annotation)
            },
            onEdit: { annotation in
                if isSidebar {
                    withAnimation(.snappy(duration: 0.22)) {
                        isAnnotationsListPresented = false
                        openNoteEditor(for: annotation)
                    }
                } else {
                    isAnnotationsListPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        openNoteEditor(for: annotation)
                    }
                }
            },
            onDelete: { annotation in
                library.annotationStore.delete(id: annotation.id, bookID: book.id)
                if focusedAnnotationID == annotation.id {
                    focusedAnnotationID = nil
                }
            },
            onOpenLinkedNote: { annotation in
                if !isSidebar {
                    isAnnotationsListPresented = false
                }
                openOrBindNotebook(forTXTAnnotation: annotation)
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    isAnnotationsListPresented = false
                }
            } : nil
        )
    }

    private func pdfAnnotationsPanelView(isSidebar: Bool) -> some View {
        PDFAnnotationsSheetView(
            bookTitle: currentBookTitle,
            annotations: pdfBookAnnotations,
            theme: theme,
            onJump: { item in
                jumpToPDFAnnotation(item)
            },
            onEdit: { item in
                if isSidebar {
                    withAnimation(.snappy(duration: 0.22)) {
                        isPDFAnnotationsListPresented = false
                        openPDFNoteEditor(for: item)
                    }
                } else {
                    isPDFAnnotationsListPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        openPDFNoteEditor(for: item)
                    }
                }
            },
            onDelete: { item in
                library.pdfAnnotationStore.delete(id: item.id, bookID: book.id)
                if focusedPDFAnnotationID == item.id {
                    focusedPDFAnnotationID = nil
                }
            },
            onOpenLinkedNote: { item in
                if !isSidebar {
                    isPDFAnnotationsListPresented = false
                }
                openOrBindNotebook(forPDFAnnotation: item)
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    isPDFAnnotationsListPresented = false
                }
            } : nil
        )
    }

    private func bookAIQAPanelView(isSidebar: Bool) -> some View {
        BookAIQASheetView(
            book: currentBook,
            bookTitle: currentBookTitle,
            isPDF: !model.isText,
            pdfFileURL: model.isText ? nil : library.fileURL(for: book),
            pageCount: max(1, model.isText ? model.pageCount : pager.pageCount),
            currentPage: model.isText ? canonicalPage(forPagerSlot: pager.currentPage) : pager.currentPage,
            theme: theme,
            buildContext: { question, scope in
                await buildWholeDocumentAIContext(for: question, scope: scope)
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    isBookAIQAPresented = false
                }
            } : nil
        )
    }

    private func selectionAIQAPanelView(context: AISelectionQAContext, isSidebar: Bool) -> some View {
        SelectionAIQASheetView(
            context: context,
            bookTitle: currentBookTitle,
            theme: theme,
            highlightColor: preferredAnnotationColor,
            onSaveToAnnotation: { combinedNote, existingID in
                saveSelectionAIQAToAnnotation(
                    context: context,
                    combinedNote: combinedNote,
                    existingID: existingID
                )
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    selectionAIQAContext = nil
                }
            } : nil
        )
    }

    private func noteEditorPanelView(context: NoteEditorContext, isSidebar: Bool) -> some View {
        AnnotationNoteEditorView(
            quote: context.quote,
            initialNote: context.initialNote,
            initialColor: context.color,
            initialStyle: context.style,
            theme: theme,
            canDelete: context.existingAnnotationID != nil,
            onSave: { noteText, color, style in
                saveNoteFromEditor(
                    context: context,
                    noteText: noteText,
                    color: color,
                    style: style
                )
            },
            onDelete: context.existingAnnotationID.map { existingID in
                {
                    library.annotationStore.delete(id: existingID, bookID: book.id)
                    if focusedAnnotationID == existingID {
                        focusedAnnotationID = nil
                    }
                    activeSelection = nil
                }
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    noteEditorContext = nil
                }
            } : nil
        )
    }

    private func pdfNoteEditorPanelView(context: PDFNoteEditorContext, isSidebar: Bool) -> some View {
        AnnotationNoteEditorView(
            quote: context.quote,
            initialNote: context.initialNote,
            initialColor: context.color,
            initialStyle: context.style,
            theme: theme,
            canDelete: context.existingAnnotationID != nil,
            onSave: { noteText, color, style in
                savePDFNoteFromEditor(
                    context: context,
                    noteText: noteText,
                    color: color,
                    style: style
                )
            },
            onDelete: context.existingAnnotationID.map { existingID in
                {
                    library.pdfAnnotationStore.delete(id: existingID, bookID: book.id)
                    if focusedPDFAnnotationID == existingID {
                        focusedPDFAnnotationID = nil
                    }
                    activePDFSelection = nil
                }
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    pdfNoteEditorContext = nil
                }
            } : nil
        )
    }

    private var readerBackground: some View {
        pagePaperSurface
            .ignoresSafeArea()
    }

    private var pagePaperSurface: some View {
        ZStack {
            theme.pageColor

            RadialGradient(
                colors: [theme.background.color(opacity: 0.22), .clear],
                center: .top,
                startRadius: 20,
                endRadius: 620
            )

            LinearGradient(
                colors: [.clear, theme.background.color(opacity: 0.16)],
                startPoint: .center,
                endPoint: .bottom
            )
        }
    }

    @ViewBuilder
    private func readerContent(metrics: ReaderMetrics) -> some View {
        if let error = model.loadError {
            errorState(message: error)
        } else if model.isLoading {
            loadingState(title: book.format == .pdf ? "正在打开 PDF…" : "正在打开…")
        } else if model.isText {
            textContent(metrics: metrics)
        } else {
            pdfContent(metrics: metrics)
        }
    }

    @ViewBuilder
    private func textContent(metrics: ReaderMetrics) -> some View {
        if !model.hasReadableContent {
            emptyDocumentState
        } else if model.pagination == nil || !pager.isReady {
            loadingState(title: "正在排版…")
        } else {
            InteractivePager(
                controller: pager,
                isInteractionEnabled: {
                    #if canImport(UIKit)
                    !isTextPaginating && !hasAnnotationOverlay
                    #else
                    !isTextPaginating
                    #endif
                }(),
                usesCenterSpine: metrics.usesTwoColumns,
                pageBacksideColor: theme.pageBacksidePlatformColor,
                tapTopInset: metrics.chromeTopClearance,
                tapBottomInset: metrics.chromeBottomClearance,
                handwritingBookID: book.id,
                drawingStore: library.pdfDrawingStore,
                handwritingController: handwritingController,
                txtHandwritingMapProvider: { slotIndex in
                    txtHandwritingMap(for: canonicalPage(forPagerSlot: slotIndex), metrics: metrics)
                },
                txtSpreadHandwritingProvider: { slotIndex in
                    txtSpreadHandwritingDescriptor(forSlot: slotIndex, metrics: metrics)
                },
                isHandwritingMode: isHandwritingMode,
                onPencilDrawingStarted: {
                    handlePencilDrawingStarted()
                },
                onTapIntercept: { tapPoint in
                    handleTextPageTapIntercept(at: tapPoint, metrics: metrics)
                },
                onLongPressSelection: { phase, readerPoint in
                    handleNativeLongPressSelection(
                        phase: phase,
                        at: readerPoint,
                        metrics: metrics
                    )
                },
                isPointOverSelectableText: { readerPoint in
                    #if !canImport(UIKit)
                    isPointOverSelectableTXT(at: readerPoint, metrics: metrics)
                    #else
                    false
                    #endif
                },
                onMacClick: { readerPoint, clickCount in
                    #if !canImport(UIKit)
                    handleMacTXTClick(at: readerPoint, clickCount: clickCount, metrics: metrics)
                    #else
                    false
                    #endif
                },
                onMacDragSelection: { phase, readerPoint in
                    #if !canImport(UIKit)
                    handleMacTXTDragSelection(phase: phase, at: readerPoint, metrics: metrics)
                    #endif
                },
                onCenterTap: toggleChrome,
                onPageCommitted: handlePageCommitted,
                onReachEnd: notifyTXTReachedEnd
            ) { pageIndex in
                textPage(at: pageIndex, metrics: metrics)
            }
        }
    }

    @ViewBuilder
    private func textPage(at slotIndex: Int, metrics: ReaderMetrics) -> some View {
        if let pagination = model.pagination,
           let canonicalTextLayout {
            let targets = visibleTextPageTargets(
                forSlot: slotIndex,
                metrics: metrics,
                canonical: canonicalTextLayout,
                pagination: pagination
            )
            let _ = library.annotationStore.revision
            let drawingRevision = library.pdfDrawingStore.revision
            let isCurrentSlot = (slotIndex == pager.currentPage)

            ZStack {
                pagePaperSurface

                ForEach(targets, id: \.pageIndex) { target in
                    let pageRange = pagination.range(at: target.pageIndex)
                    let pageAnnotations = library.annotationStore.annotations(
                        for: book.id,
                        intersecting: pageRange
                    )

                    TextPageCanvas(
                        pagination: pagination,
                        pageIndex: target.pageIndex,
                        renderLayout: target.renderLayout,
                        annotations: pageAnnotations,
                        activeSelection: isCurrentSlot ? activeSelection : nil,
                        focusedAnnotationID: isCurrentSlot ? (focusedAnnotationID ?? jumpHighlightAnnotationID) : nil,
                        isDarkTheme: theme == .night,
                        accentColor: theme.accentPlatformColor
                    )
                    .frame(
                        width: target.renderLayout.size.width,
                        height: target.renderLayout.size.height
                    )
                    .clipped()
                    .position(
                        x: target.canvasOrigin.x + target.renderLayout.size.width / 2,
                        y: target.canvasOrigin.y + target.renderLayout.size.height / 2
                    )

                    // Saved TXT handwriting strokes: curl seamlessly with each book page.
                    let pageHandwritingMap = txtHandwritingMap(for: target, pagination: pagination)
                    #if canImport(PencilKit) && canImport(UIKit)
                    if !isCurrentSlot || pager.isInteracting {
                        TXTHandwritingStaticOverlay(
                            drawingData: library.pdfDrawingStore.pkDrawingData(bookID: book.id, pageIndex: target.pageIndex),
                            displaySize: metrics.size,
                            handwritingMap: pageHandwritingMap,
                            revision: drawingRevision
                        )
                    }
                    #else
                    let _ = drawingRevision
                    if !(isCurrentSlot && isHandwritingMode) {
                        TXTHandwritingStaticOverlay(
                            strokes: library.pdfDrawingStore.portableStrokes(bookID: book.id, pageIndex: target.pageIndex),
                            displaySize: metrics.size,
                            handwritingMap: pageHandwritingMap
                        )
                    }
                    #endif
                }
            }
            .frame(width: metrics.size.width, height: metrics.size.height)
        } else {
            Color.clear
        }
    }

    private func handleNativeLongPressSelection(
        phase: PageLongPressPhase,
        at readerPoint: CGPoint,
        metrics: ReaderMetrics
    ) {
        guard let pagination = model.pagination,
              let canonicalTextLayout,
              !isTextPaginating,
              let target = resolveTextHitTarget(
                  at: readerPoint,
                  forSlot: pager.currentPage,
                  metrics: metrics,
                  canonical: canonicalTextLayout,
                  pagination: pagination
              )
        else {
            return
        }

        let localPoint = CGPoint(
            x: readerPoint.x - target.canvasOrigin.x,
            y: readerPoint.y - target.canvasOrigin.y
        )
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: target.pageIndex,
            renderLayout: target.renderLayout
        )

        switch phase {
        case .began:
            guard CGRect(origin: .zero, size: target.renderLayout.size).insetBy(dx: -12, dy: -12).contains(localPoint) else {
                return
            }
            beginSelection(at: localPoint, geometry: geometry, pagination: pagination)
        case .changed:
            extendSelection(to: localPoint, geometry: geometry, pagination: pagination)
        case .ended:
            selectionDragAnchor = nil
        }
    }

    #if !canImport(UIKit)
    private func isPointOverSelectableTXT(at readerPoint: CGPoint, metrics: ReaderMetrics) -> Bool {
        guard !isHandwritingMode,
              !isTextPaginating,
              let pagination = model.pagination,
              let canonicalTextLayout,
              let target = resolveTextHitTarget(
                  at: readerPoint,
                  forSlot: pager.currentPage,
                  metrics: metrics,
                  canonical: canonicalTextLayout,
                  pagination: pagination
              )
        else {
            return false
        }
        let localPoint = CGPoint(
            x: readerPoint.x - target.canvasOrigin.x,
            y: readerPoint.y - target.canvasOrigin.y
        )
        guard CGRect(origin: .zero, size: target.renderLayout.size).contains(localPoint) else {
            return false
        }
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: target.pageIndex,
            renderLayout: target.renderLayout
        )
        return geometry.characterOffset(at: localPoint, strict: true) != nil
    }

    private func handleMacTXTClick(
        at readerPoint: CGPoint,
        clickCount: Int,
        metrics: ReaderMetrics
    ) -> Bool {
        guard !isHandwritingMode,
              !isTextPaginating,
              let pagination = model.pagination,
              let canonicalTextLayout,
              let target = resolveTextHitTarget(
                  at: readerPoint,
                  forSlot: pager.currentPage,
                  metrics: metrics,
                  canonical: canonicalTextLayout,
                  pagination: pagination
              )
        else {
            return false
        }

        let localPoint = CGPoint(
            x: readerPoint.x - target.canvasOrigin.x,
            y: readerPoint.y - target.canvasOrigin.y
        )
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: target.pageIndex,
            renderLayout: target.renderLayout
        )

        // 1. Clicking a saved annotation opens its edit/note popover.
        if CGRect(origin: .zero, size: target.renderLayout.size).insetBy(dx: -8, dy: -8).contains(localPoint) {
            let pageRange = pagination.range(at: target.pageIndex)
            let pageAnnotations = library.annotationStore.annotations(for: book.id, intersecting: pageRange)
            if !pageAnnotations.isEmpty,
               let tapped = geometry.hitTestAnnotation(at: localPoint, annotations: pageAnnotations),
               tapped.id != focusedAnnotationID {
                focusedAnnotationID = tapped.id
                activeSelection = nil
                if isChromeVisible {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isChromeVisible = false
                    }
                }
                return true
            }
        }

        // 2. If a selection or annotation popover is currently open, single click dismisses it.
        if hasAnnotationOverlay && clickCount == 1 {
            clearAnnotationInteraction()
            return true
        }

        // 3. Clicking directly on text selects a word (single click) or line (double click).
        guard let offset = geometry.characterOffset(at: localPoint, strict: true) else {
            return false
        }
        let selectedRange: TextRange? = clickCount >= 2
            ? (geometry.lineRange(at: localPoint) ?? geometry.wordRange(containing: offset, in: pagination.nsText))
            : geometry.wordRange(containing: offset, in: pagination.nsText)
        guard let selectedRange else { return false }

        focusedAnnotationID = nil
        activeSelection = selectedRange
        if isChromeVisible {
            withAnimation(.easeInOut(duration: 0.18)) {
                isChromeVisible = false
            }
        }
        return true
    }

    private func handleMacTXTDragSelection(
        phase: PageLongPressPhase,
        at readerPoint: CGPoint,
        metrics: ReaderMetrics
    ) {
        guard !isHandwritingMode,
              !isTextPaginating,
              let pagination = model.pagination,
              let canonicalTextLayout,
              let target = resolveTextHitTarget(
                  at: readerPoint,
                  forSlot: pager.currentPage,
                  metrics: metrics,
                  canonical: canonicalTextLayout,
                  pagination: pagination
              )
        else {
            if phase == .ended {
                isDraggingTextSelection = false
                selectionDragAnchor = nil
            }
            return
        }

        let localPoint = CGPoint(
            x: readerPoint.x - target.canvasOrigin.x,
            y: readerPoint.y - target.canvasOrigin.y
        )
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: target.pageIndex,
            renderLayout: target.renderLayout
        )

        switch phase {
        case .began:
            guard CGRect(origin: .zero, size: target.renderLayout.size).insetBy(dx: -18, dy: -18).contains(localPoint),
                  let anchorOffset = geometry.characterOffset(at: localPoint, strict: false)
            else {
                selectionDragAnchor = nil
                isDraggingTextSelection = false
                return
            }
            focusedAnnotationID = nil
            activeSelection = nil
            selectionDragAnchor = anchorOffset
            isDraggingTextSelection = true

        case .changed:
            guard isDraggingTextSelection else { return }
            extendSelection(to: localPoint, geometry: geometry, pagination: pagination)

        case .ended:
            isDraggingTextSelection = false
            selectionDragAnchor = nil
            if activeSelection != nil, isChromeVisible {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isChromeVisible = false
                }
            }
        }
    }
    #endif

    private func beginSelection(
        at localPoint: CGPoint,
        geometry: CoreTextPageGeometry,
        pagination: TextPagination
    ) {
        guard let offset = geometry.characterOffset(at: localPoint, strict: false),
              let initialRange = geometry.wordRange(containing: offset, in: pagination.nsText)
        else {
            return
        }

        triggerSelectionHaptic()
        focusedAnnotationID = nil
        selectionDragAnchor = initialRange.location
        activeSelection = initialRange
        if isChromeVisible {
            withAnimation(.easeInOut(duration: 0.18)) {
                isChromeVisible = false
            }
        }
    }

    private func extendSelection(
        to localPoint: CGPoint,
        geometry: CoreTextPageGeometry,
        pagination: TextPagination
    ) {
        guard let anchor = selectionDragAnchor,
              let currentOffset = geometry.characterOffset(at: localPoint, strict: false)
        else {
            return
        }

        let pageStart = geometry.pageRange.location
        let pageEnd = NSMaxRange(geometry.pageRange)
        let clampedOffset = min(max(currentOffset, pageStart), pageEnd)
        let start = min(anchor, clampedOffset)
        let end = max(anchor, clampedOffset)
        let minEnd = min(pageEnd, max(end, start + 1))
        guard minEnd > start else { return }
        activeSelection = TextRange(location: start, length: minEnd - start)
    }

    private func handleTextPageTapIntercept(at readerPoint: CGPoint, metrics: ReaderMetrics) -> Bool {
        if hasAnnotationOverlay {
            clearAnnotationInteraction()
            return true
        }

        guard let pagination = model.pagination,
              let canonicalTextLayout,
              let target = resolveTextHitTarget(
                  at: readerPoint,
                  forSlot: pager.currentPage,
                  metrics: metrics,
                  canonical: canonicalTextLayout,
                  pagination: pagination
              )
        else {
            return false
        }

        let localPoint = CGPoint(
            x: readerPoint.x - target.canvasOrigin.x,
            y: readerPoint.y - target.canvasOrigin.y
        )
        guard CGRect(origin: .zero, size: target.renderLayout.size).insetBy(dx: -8, dy: -8).contains(localPoint) else {
            return false
        }

        let pageRange = pagination.range(at: target.pageIndex)
        let pageAnnotations = library.annotationStore.annotations(for: book.id, intersecting: pageRange)
        guard !pageAnnotations.isEmpty else { return false }

        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: target.pageIndex,
            renderLayout: target.renderLayout
        )
        guard let tappedAnnotation = geometry.hitTestAnnotation(at: localPoint, annotations: pageAnnotations) else {
            return false
        }

        focusedAnnotationID = tappedAnnotation.id
        activeSelection = nil
        if isChromeVisible {
            withAnimation(.easeInOut(duration: 0.18)) {
                isChromeVisible = false
            }
        }
        return true
    }

    @ViewBuilder
    private func annotationOverlayLayer(metrics: ReaderMetrics) -> some View {
        if let pagination = model.pagination,
           let canonicalTextLayout {
            let focusedAnnotation = focusedAnnotationID.flatMap {
                library.annotationStore.annotation(id: $0, bookID: book.id)
            }
            let targetRange = activeSelection ?? focusedAnnotation?.range
            let visibleTargets = visibleTextPageTargets(
                forSlot: pager.currentPage,
                metrics: metrics,
                canonical: canonicalTextLayout,
                pagination: pagination
            )
            let resolvedTarget: TextPageHitTarget? = {
                guard let targetRange else { return visibleTargets.first }
                return visibleTargets.first(where: {
                    NSIntersectionRange(pagination.range(at: $0.pageIndex), targetRange.nsRange).length > 0
                }) ?? visibleTargets.first
            }()

            if let targetRange, let resolvedTarget {
                let canvasOrigin = resolvedTarget.canvasOrigin
                let geometry = CoreTextPageGeometry.geometry(
                    for: pagination,
                    pageIndex: resolvedTarget.pageIndex,
                    renderLayout: resolvedTarget.renderLayout
                )
                let localRects = geometry.viewRects(for: targetRange)
                let viewRects = localRects.map { $0.offsetBy(dx: canvasOrigin.x, dy: canvasOrigin.y) }

                ZStack {
                    #if canImport(UIKit)
                    // Background tap catcher to dismiss selection/popover on iOS/iPadOS.
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture {
                            clearAnnotationInteraction()
                        }
                    #endif

                    // Draggable start & end handles when actively selecting text.
                    if let selection = activeSelection,
                       let firstRect = viewRects.first,
                       let lastRect = viewRects.last {
                        SelectionHandleView(
                            edge: .start,
                            lineHeight: firstRect.height,
                            color: theme.accentColor
                        )
                        .position(x: firstRect.minX, y: firstRect.midY - 5)
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("readerRoot"))
                                .onChanged { value in
                                    let localPt = CGPoint(
                                        x: value.location.x - canvasOrigin.x,
                                        y: value.location.y - canvasOrigin.y
                                    )
                                    updateSelectionStart(
                                        to: localPt,
                                        currentSelection: selection,
                                        geometry: geometry
                                    )
                                }
                        )

                        SelectionHandleView(
                            edge: .end,
                            lineHeight: lastRect.height,
                            color: theme.accentColor
                        )
                        .position(x: lastRect.maxX, y: lastRect.midY + 5)
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("readerRoot"))
                                .onChanged { value in
                                    let localPt = CGPoint(
                                        x: value.location.x - canvasOrigin.x,
                                        y: value.location.y - canvasOrigin.y
                                    )
                                    updateSelectionEnd(
                                        to: localPt,
                                        currentSelection: selection,
                                        geometry: geometry
                                    )
                                }
                        )
                    }

                    // Floating Annotation Action Bar positioned above or below the passage.
                    if let bounds = unionRect(viewRects) {
                        let toolbarPoint = floatingToolbarPosition(
                            for: bounds,
                            hasNotePreview: focusedAnnotation?.hasNote == true,
                            in: metrics.size
                        )
                        let currentColor = focusedAnnotation?.color ?? preferredAnnotationColor
                        let currentStyle = focusedAnnotation?.style ?? preferredAnnotationStyle

                        AnnotationActionBar(
                            theme: theme,
                            activeColor: currentColor,
                            activeStyle: currentStyle,
                            isExisting: focusedAnnotation != nil,
                            existingNote: focusedAnnotation?.note,
                            onSelectColor: { color in
                                applyAnnotationColor(color, style: currentStyle, range: targetRange, existing: focusedAnnotation, pagination: pagination)
                            },
                            onToggleStyle: { newStyle in
                                applyAnnotationStyle(newStyle, color: currentColor, range: targetRange, existing: focusedAnnotation, pagination: pagination)
                            },
                            onEditNote: {
                                openNoteEditor(forRange: targetRange, existing: focusedAnnotation, pagination: pagination)
                            },
                            hasLinkedNote: focusedAnnotation?.hasLinkedNotebook == true,
                            onBindNote: {
                                handleTXTBindNote(forRange: targetRange, existing: focusedAnnotation, pagination: pagination)
                            },
                            onTranslate: {
                                openTXTSelectionTranslation(forRange: targetRange, existing: focusedAnnotation, pagination: pagination)
                            },
                            onAskAI: {
                                openTXTSelectionAIQA(forRange: targetRange, existing: focusedAnnotation, pagination: pagination)
                            },
                            onCopy: {
                                copyRangeText(targetRange, pagination: pagination)
                            },
                            onDelete: focusedAnnotation.map { existing in
                                {
                                    library.annotationStore.delete(id: existing.id, bookID: book.id)
                                    clearAnnotationInteraction()
                                }
                            }
                        )
                        .position(toolbarPoint)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .coordinateSpace(name: "readerRoot")
                .animation(.snappy(duration: 0.18), value: focusedAnnotationID)
            }
        }
    }

    private func updateSelectionStart(
        to localPoint: CGPoint,
        currentSelection: TextRange,
        geometry: CoreTextPageGeometry
    ) {
        guard let offset = geometry.characterOffset(at: localPoint, strict: false) else { return }
        let pageStart = geometry.pageRange.location
        let fixedEnd = currentSelection.end
        let clampedStart = min(max(offset, pageStart), max(pageStart, fixedEnd - 1))
        guard fixedEnd > clampedStart else { return }
        activeSelection = TextRange(location: clampedStart, length: fixedEnd - clampedStart)
    }

    private func updateSelectionEnd(
        to localPoint: CGPoint,
        currentSelection: TextRange,
        geometry: CoreTextPageGeometry
    ) {
        guard let offset = geometry.characterOffset(at: localPoint, strict: false) else { return }
        let pageEnd = NSMaxRange(geometry.pageRange)
        let fixedStart = currentSelection.location
        let clampedEnd = max(min(offset, pageEnd), min(pageEnd, fixedStart + 1))
        guard clampedEnd > fixedStart else { return }
        activeSelection = TextRange(location: fixedStart, length: clampedEnd - fixedStart)
    }

    private func applyAnnotationColor(
        _ color: AnnotationColor,
        style: AnnotationStyle,
        range: TextRange,
        existing: TextAnnotation?,
        pagination: TextPagination
    ) {
        preferredAnnotationColorRawValue = color.rawValue
        if let existing {
            _ = library.annotationStore.update(id: existing.id, bookID: book.id, color: color)
            focusedAnnotationID = existing.id
            activeSelection = nil
        } else {
            let quote = extractQuote(for: range, in: pagination.nsText)
            let saved = library.annotationStore.upsert(
                bookID: book.id,
                range: range,
                quote: quote,
                color: color,
                style: style
            )
            focusedAnnotationID = saved.id
            activeSelection = nil
        }
    }

    private func applyAnnotationStyle(
        _ style: AnnotationStyle,
        color: AnnotationColor,
        range: TextRange,
        existing: TextAnnotation?,
        pagination: TextPagination
    ) {
        preferredAnnotationStyleRawValue = style.rawValue
        if let existing {
            _ = library.annotationStore.update(id: existing.id, bookID: book.id, style: style)
            focusedAnnotationID = existing.id
            activeSelection = nil
        } else {
            let quote = extractQuote(for: range, in: pagination.nsText)
            let saved = library.annotationStore.upsert(
                bookID: book.id,
                range: range,
                quote: quote,
                color: color,
                style: style
            )
            focusedAnnotationID = saved.id
            activeSelection = nil
        }
    }

    private func openNoteEditor(
        forRange range: TextRange,
        existing: TextAnnotation?,
        pagination: TextPagination
    ) {
        let quote = existing?.quote ?? extractQuote(for: range, in: pagination.nsText)
        let context = NoteEditorContext(
            existingAnnotationID: existing?.id,
            range: existing?.range ?? range,
            quote: quote,
            initialNote: existing?.note,
            color: existing?.color ?? preferredAnnotationColor,
            style: existing?.style ?? preferredAnnotationStyle
        )
        if isLandscapeSidebarMode {
            withAnimation(.snappy(duration: 0.24)) {
                closeAllSidebarPanels()
                noteEditorContext = context
            }
        } else {
            noteEditorContext = context
        }
    }

    private func openNoteEditor(for annotation: TextAnnotation) {
        let context = NoteEditorContext(
            existingAnnotationID: annotation.id,
            range: annotation.range,
            quote: annotation.quote,
            initialNote: annotation.note,
            color: annotation.color,
            style: annotation.style
        )
        if isLandscapeSidebarMode {
            withAnimation(.snappy(duration: 0.24)) {
                closeAllSidebarPanels()
                noteEditorContext = context
            }
        } else {
            noteEditorContext = context
        }
    }

    private func saveNoteFromEditor(
        context: NoteEditorContext,
        noteText: String,
        color: AnnotationColor,
        style: AnnotationStyle
    ) {
        preferredAnnotationColorRawValue = color.rawValue
        preferredAnnotationStyleRawValue = style.rawValue

        if let existingID = context.existingAnnotationID {
            _ = library.annotationStore.update(
                id: existingID,
                bookID: book.id,
                color: color,
                style: style,
                note: .some(noteText)
            )
            focusedAnnotationID = existingID
        } else {
            let created = library.annotationStore.upsert(
                bookID: book.id,
                range: context.range,
                quote: context.quote,
                color: color,
                style: style,
                note: noteText
            )
            focusedAnnotationID = created.id
        }
        activeSelection = nil
    }

    private func copyRangeText(_ range: TextRange, pagination: TextPagination) {
        let text = extractQuote(for: range, in: pagination.nsText)
        guard !text.isEmpty else { return }
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        clearAnnotationInteraction()
        showToast(L10n.tr("已复制"))
    }

    private func jumpToChapter(_ chapter: TextChapter) {
        clearAnnotationInteraction()
        jumpHighlightTask?.cancel()
        jumpHighlightAnnotationID = nil

        guard let pagination = model.pagination else {
            model.currentTextOffset = chapter.characterOffset
            return
        }

        let previousPage = canonicalPage(forPagerSlot: pager.currentPage)
        let previousOffset = model.currentTextOffset
        let targetPage = pagination.pageIndex(containingCharacter: chapter.characterOffset)

        if targetPage != previousPage {
            jumpBackStack.append(
                JumpOrigin(
                    pageIndex: previousPage,
                    characterOffset: previousOffset
                )
            )
            if jumpBackStack.count > 10 {
                jumpBackStack.removeFirst(jumpBackStack.count - 10)
            }
        }

        model.currentTextOffset = chapter.characterOffset
        configurePagerWithoutAnimation(page: targetPage)
        scheduleProgressSave()
        isChromeVisible = true
    }

    private func jumpToAnnotation(_ annotation: TextAnnotation) {
        clearAnnotationInteraction()
        guard let pagination = model.pagination else {
            model.currentTextOffset = annotation.range.location
            return
        }

        let previousPage = canonicalPage(forPagerSlot: pager.currentPage)
        let previousOffset = model.currentTextOffset
        let targetPage = pagination.pageIndex(containingCharacter: annotation.range.location)

        if targetPage != previousPage {
            jumpBackStack.append(
                JumpOrigin(
                    pageIndex: previousPage,
                    characterOffset: previousOffset
                )
            )
            if jumpBackStack.count > 10 {
                jumpBackStack.removeFirst(jumpBackStack.count - 10)
            }
        }

        model.currentTextOffset = annotation.range.location
        configurePagerWithoutAnimation(page: targetPage)
        scheduleProgressSave()

        // Keep top/bottom chrome visible so the user retains full navigation & jump-back controls,
        // and briefly pulse-outline the target annotation without blocking reading gestures.
        isChromeVisible = true
        flashJumpHighlight(for: annotation.id)
    }

    private func jumpBackToPreviousLocation() {
        guard let origin = jumpBackStack.popLast() else { return }
        clearAnnotationInteraction()
        jumpHighlightTask?.cancel()
        jumpHighlightAnnotationID = nil

        if model.isText {
            model.currentTextOffset = origin.characterOffset
            let targetPage: Int
            if let pagination = model.pagination {
                targetPage = pagination.pageIndex(containingCharacter: origin.characterOffset)
            } else {
                targetPage = origin.pageIndex
            }
            configurePagerWithoutAnimation(page: targetPage)
        } else {
            let clamped = min(max(origin.pageIndex, 0), max(pager.pageCount - 1, 0))
            configurePagerWithoutAnimation(page: clamped)
        }
        scheduleProgressSave()
    }

    private func flashJumpHighlight(for annotationID: UUID) {
        jumpHighlightTask?.cancel()
        jumpHighlightAnnotationID = annotationID
        jumpHighlightTask = Task {
            try? await Task.sleep(for: .milliseconds(2600))
            guard !Task.isCancelled else { return }
            if jumpHighlightAnnotationID == annotationID {
                jumpHighlightAnnotationID = nil
            }
        }
    }

    private func clearAnnotationInteraction() {
        isDraggingTextSelection = false
        activeSelection = nil
        selectionDragAnchor = nil
        focusedAnnotationID = nil
        activePDFSelection = nil
        pdfSelectionDragAnchor = nil
        focusedPDFAnnotationID = nil
        dismissTranslationCard()
        if !pager.isInteracting, model.hasPendingCompletedPagination {
            applyPendingCompletedPagination()
        }
    }

    private func copyCurrentSelectionOrAnnotation() -> Bool {
        if model.isText {
            if let selection = activeSelection, let pagination = model.pagination {
                copyRangeText(selection, pagination: pagination)
                return true
            }
            if let focusedID = focusedAnnotationID,
               let item = library.annotationStore.annotation(id: focusedID, bookID: book.id),
               !item.quote.isEmpty {
                copyPlainText(item.quote)
                return true
            }
            return false
        } else {
            if let selection = activePDFSelection, !selection.quote.isEmpty {
                copyPlainText(selection.quote)
                return true
            }
            if let focusedID = focusedPDFAnnotationID,
               let item = library.pdfAnnotationStore.annotation(id: focusedID, bookID: book.id),
               !item.quote.isEmpty {
                copyPlainText(item.quote)
                return true
            }
            return false
        }
    }

    private func notifyTXTReachedEnd() {
        guard model.isText,
              pager.isReady,
              !isTextPaginating,
              !model.isTextPaginationIncomplete,
              !isEndOfBookAlertPresented
        else {
            return
        }
        clearAnnotationInteraction()
        isEndOfBookAlertPresented = true
    }

    private func stepPage(by delta: Int) {
        guard pager.isReady, pager.pageCount > 0 else { return }
        if !model.isText {
            if delta < 0 {
                pager.requestPrevious()
            } else if delta > 0 {
                pager.requestNext()
            }
            return
        }
        if delta > 0 && pager.isLastPage {
            notifyTXTReachedEnd()
            return
        }
        #if canImport(UIKit)
        let bypassCurl = isHandwritingMode && handwritingController.allowFingerDrawing
        #else
        let bypassCurl = isHandwritingMode
        #endif
        if bypassCurl {
            let nextSlot = min(max(pager.currentPage + delta, 0), pager.pageCount - 1)
            guard nextSlot != pager.currentPage else { return }
            configurePagerWithoutAnimation(page: canonicalPage(forPagerSlot: nextSlot))
            handlePageCommitted(nextSlot)
        } else if delta < 0 {
            pager.requestPrevious()
        } else if delta > 0 {
            pager.requestNext()
        }
    }

    private func extractQuote(for range: TextRange, in nsText: NSString) -> String {
        let start = min(max(range.location, 0), nsText.length)
        let length = min(max(range.length, 0), nsText.length - start)
        guard length > 0 else { return "" }
        return nsText.substring(with: NSRange(location: start, length: length))
    }

    private func txtHandwritingMap(for pageIndex: Int, metrics: ReaderMetrics) -> TXTPageHandwritingMap? {
        guard let pagination = model.pagination, let canonicalTextLayout else { return nil }
        let renderLayout = metrics.renderTextLayout(canonical: canonicalTextLayout)
        let origin = textCanvasOrigin(renderLayout: renderLayout, metrics: metrics)
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: pageIndex,
            renderLayout: renderLayout
        )
        return geometry.handwritingMap(canvasOrigin: origin)
    }

    private func txtHandwritingMap(
        for target: TextPageHitTarget,
        pagination: TextPagination
    ) -> TXTPageHandwritingMap {
        let geometry = CoreTextPageGeometry.geometry(
            for: pagination,
            pageIndex: target.pageIndex,
            renderLayout: target.renderLayout
        )
        return geometry.handwritingMap(canvasOrigin: target.canvasOrigin)
    }

    private func txtSpreadHandwritingDescriptor(
        forSlot slotIndex: Int,
        metrics: ReaderMetrics
    ) -> TXTSpreadHandwritingDescriptor? {
        guard let pagination = model.pagination, let canonicalTextLayout else { return nil }
        let targets = visibleTextPageTargets(
            forSlot: slotIndex,
            metrics: metrics,
            canonical: canonicalTextLayout,
            pagination: pagination
        )
        guard let primary = targets.first else { return nil }
        let primaryMap = txtHandwritingMap(for: primary, pagination: pagination)
        let secondary = targets.count > 1 ? targets[1] : nil
        let secondaryMap = secondary.map { txtHandwritingMap(for: $0, pagination: pagination) }
        return TXTSpreadHandwritingDescriptor(
            primaryPageIndex: primary.pageIndex,
            primaryMap: primaryMap,
            secondaryPageIndex: secondary?.pageIndex,
            secondaryMap: secondaryMap,
            spineScreenX: metrics.size.width * 0.5
        )
    }

    private func visibleTextPageTargets(
        forSlot slotIndex: Int,
        metrics: ReaderMetrics,
        canonical: TextPageLayout,
        pagination: TextPagination
    ) -> [TextPageHitTarget] {
        let total = max(1, pagination.pageCount)
        if metrics.isDualFullTextSpread {
            let placement = metrics.dualFullPortraitPlacement(canonical: canonical)
            let leftIndex = min(max(slotIndex * 2, 0), total - 1)
            var targets = [
                TextPageHitTarget(
                    pageIndex: leftIndex,
                    renderLayout: placement.pageLayout,
                    canvasOrigin: placement.leftOrigin
                )
            ]
            let rightIndex = leftIndex + 1
            if rightIndex < total {
                targets.append(
                    TextPageHitTarget(
                        pageIndex: rightIndex,
                        renderLayout: placement.pageLayout,
                        canvasOrigin: placement.rightOrigin
                    )
                )
            }
            return targets
        }

        let pageIndex = min(max(canonicalPage(forPagerSlot: slotIndex), 0), total - 1)
        let renderLayout = metrics.renderTextLayout(canonical: canonical)
        let origin = textCanvasOrigin(renderLayout: renderLayout, metrics: metrics)
        return [
            TextPageHitTarget(
                pageIndex: pageIndex,
                renderLayout: renderLayout,
                canvasOrigin: origin
            )
        ]
    }

    private func resolveTextHitTarget(
        at readerPoint: CGPoint,
        forSlot slotIndex: Int,
        metrics: ReaderMetrics,
        canonical: TextPageLayout,
        pagination: TextPagination
    ) -> TextPageHitTarget? {
        let targets = visibleTextPageTargets(
            forSlot: slotIndex,
            metrics: metrics,
            canonical: canonical,
            pagination: pagination
        )
        guard targets.count > 1 else { return targets.first }
        if readerPoint.x >= metrics.size.width * 0.5 {
            return targets[1]
        }
        return targets[0]
    }

    private func pagerSlotCount(forCanonicalCount count: Int) -> Int {
        guard model.isText, isDualTextSpreadActive else { return max(1, count) }
        return max(1, (count + 1) / 2)
    }

    private func pagerSlot(forCanonicalPage page: Int) -> Int {
        guard model.isText, isDualTextSpreadActive else { return max(0, page) }
        return max(0, page / 2)
    }

    private func canonicalPage(forPagerSlot slot: Int) -> Int {
        guard model.isText, isDualTextSpreadActive else { return max(0, slot) }
        let total = max(1, model.pageCount)
        return min(max(0, slot * 2), total - 1)
    }

    private func textCanvasOrigin(renderLayout: TextPageLayout, metrics: ReaderMetrics) -> CGPoint {
        CGPoint(
            x: (metrics.size.width - renderLayout.size.width) / 2,
            y: metrics.txtContentTop
        )
    }

    private func unionRect(_ rects: [CGRect]) -> CGRect? {
        guard var result = rects.first else { return nil }
        for rect in rects.dropFirst() {
            result = result.union(rect)
        }
        return result
    }

    private func floatingToolbarPosition(
        for selectionBounds: CGRect,
        hasNotePreview: Bool,
        in containerSize: CGSize
    ) -> CGPoint {
        let halfToolbarWidth: CGFloat = 165
        let clampedX = min(
            max(selectionBounds.midX, halfToolbarWidth + 12),
            max(halfToolbarWidth + 12, containerSize.width - halfToolbarWidth - 12)
        )
        let extraNoteHeight: CGFloat = hasNotePreview ? 52 : 0
        let preferredAboveY = selectionBounds.minY - 46 - extraNoteHeight / 2
        if preferredAboveY >= 64 {
            return CGPoint(x: clampedX, y: preferredAboveY)
        }
        let belowY = min(
            containerSize.height - 56 - extraNoteHeight / 2,
            selectionBounds.maxY + 46 + extraNoteHeight / 2
        )
        return CGPoint(x: clampedX, y: max(64, belowY))
    }

    private func triggerSelectionHaptic() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        #endif
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }

    private func toastBanner(_ message: String, topPadding: CGFloat = 18) -> some View {
        VStack {
            Text(message)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.inkColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.28))
                .padding(.top, topPadding)

            Spacer()
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func pdfContent(metrics: ReaderMetrics) -> some View {
        if let renderer = model.pdfRenderer, model.hasReadableContent {
            let base = pdfPagePlacement(at: pager.currentPage, metrics: metrics, applyViewport: false)
            PDFSlidePager(
                bookID: book.id,
                controller: pager,
                viewport: pdfViewport,
                isInteractionEnabled: {
                    #if canImport(UIKit)
                    !hasAnnotationOverlay
                    #else
                    true
                    #endif
                }(),
                isHandwritingMode: isHandwritingMode,
                drawingStore: library.pdfDrawingStore,
                handwritingController: handwritingController,
                canonicalPageSize: base.canonicalSize,
                basePageSize: base.baseSize,
                basePageCenter: base.center,
                contentHeight: metrics.contentHeight,
                tapTopInset: metrics.chromeTopClearance,
                tapBottomInset: metrics.chromeBottomClearance,
                onTapIntercept: { tapPoint in
                    handlePDFPageTapIntercept(at: tapPoint, metrics: metrics)
                },
                canBeginLongPressSelection: { readerPoint in
                    canBeginPDFTextSelection(at: readerPoint, metrics: metrics)
                },
                onLongPressSelection: { phase, readerPoint in
                    handlePDFNativeLongPressSelection(
                        phase: phase,
                        at: readerPoint,
                        metrics: metrics
                    )
                },
                isPointOverSelectableText: { readerPoint in
                    #if !canImport(UIKit)
                    isPointOverSelectablePDF(at: readerPoint, metrics: metrics)
                    #else
                    false
                    #endif
                },
                onMacClick: { readerPoint, clickCount in
                    #if !canImport(UIKit)
                    handleMacPDFClick(at: readerPoint, clickCount: clickCount, metrics: metrics)
                    #else
                    false
                    #endif
                },
                onMacDragSelection: { phase, readerPoint in
                    #if !canImport(UIKit)
                    handleMacPDFDragSelection(phase: phase, at: readerPoint, metrics: metrics)
                    #endif
                },
                onPencilDrawingStarted: {
                    handlePencilDrawingStarted()
                },
                onViewportChanged: {
                    scheduleProgressSave()
                },
                onCenterTap: toggleChrome,
                onPageCommitted: handlePageCommitted
            ) { pageIndex in
                pdfPage(
                    at: pageIndex,
                    renderer: renderer,
                    metrics: metrics
                )
            }
        } else if model.pdfRenderer == nil && !model.isLoading {
            emptyDocumentState
        } else {
            loadingState(title: "正在准备页面…")
        }
    }

    private func handlePencilDrawingStarted() {
        handwritingController.registerPencilDetected()
        if hasAnnotationOverlay {
            clearAnnotationInteraction()
        }
        if !isHandwritingMode {
            withAnimation(.snappy(duration: 0.2)) {
                isHandwritingMode = true
            }
        }
    }

    private func restorePDFViewportIfNeeded(metrics: ReaderMetrics) {
        guard !model.isText, pager.isReady, !hasRestoredPDFViewport else { return }
        hasRestoredPDFViewport = true
        let loc = currentBook.location
        guard loc.pdfZoomScale > 1.01 else { return }
        let base = pdfPagePlacement(at: pager.currentPage, metrics: metrics, applyViewport: false)
        pdfViewport.restore(
            scale: loc.pdfZoomScale,
            normalizedPanX: loc.pdfPanX,
            normalizedPanY: loc.pdfPanY,
            basePageSize: base.baseSize,
            viewportSize: metrics.size,
            contentHeight: metrics.contentHeight
        )
    }

    private func pdfPagePlacement(
        at pageIndex: Int,
        metrics: ReaderMetrics,
        applyViewport: Bool = true
    ) -> PDFPagePlacement {
        let pageSize: CGSize = {
            guard model.pdfPageSizes.indices.contains(pageIndex) else {
                return CGSize(width: 612, height: 792)
            }
            return model.pdfPageSizes[pageIndex]
        }()
        let aspect = pageSize.height > 0 ? pageSize.width / pageSize.height : 612.0 / 792.0
        let available = CGSize(
            width: metrics.size.width - metrics.pdfHorizontalInset * 2,
            height: metrics.contentHeight
        )
        let baseFitted = PageGeometry.fittedSize(aspectRatio: aspect, in: available)
        let baseCenter = CGPoint(
            x: metrics.size.width / 2,
            y: metrics.contentTop + metrics.contentHeight / 2
        )

        let zoom: CGFloat = applyViewport ? pdfViewport.scale : 1.0
        let pan: CGSize = {
            guard applyViewport, pdfViewport.isZoomed else { return .zero }
            return pdfViewport.clampedPan(
                pdfViewport.panOffset,
                scale: zoom,
                basePageSize: baseFitted,
                viewportSize: metrics.size,
                contentHeight: metrics.contentHeight
            )
        }()
        let scaledSize = CGSize(
            width: baseFitted.width * zoom,
            height: baseFitted.height * zoom
        )
        let center = CGPoint(
            x: baseCenter.x + pan.width,
            y: baseCenter.y + pan.height
        )
        let origin = CGPoint(
            x: center.x - scaledSize.width / 2,
            y: center.y - scaledSize.height / 2
        )
        return PDFPagePlacement(
            canonicalSize: pageSize,
            baseSize: baseFitted,
            fittedSize: scaledSize,
            center: center,
            origin: origin
        )
    }

    private func pdfPage(
        at pageIndex: Int,
        renderer: PDFDocumentRenderer,
        metrics: ReaderMetrics
    ) -> some View {
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        let _ = library.pdfAnnotationStore.revision
        let drawingRevision = library.pdfDrawingStore.revision
        let pageAnnotations = library.pdfAnnotationStore.annotations(for: book.id, pageIndex: pageIndex)
        let isCurrentPage = (pageIndex == pager.currentPage)
        // Always render neighbor pages at the active viewport zoom so page turns
        // slide in ALREADY zoomed and panned without flashing 1x first.
        let pageZoom = pdfViewport.scale
        let renderZoom = pdfViewport.settledScale
        let pageSearchRects: [NormalizedRect] = isPDFSearchPresented
            ? pdfSearchMatches
                .filter { $0.pageIndex == pageIndex }
                .flatMap(\.rects)
            : []
        let activeMatchRects: [NormalizedRect] = {
            guard isPDFSearchPresented,
                  let idx = activePDFSearchIndex,
                  pdfSearchMatches.indices.contains(idx),
                  pdfSearchMatches[idx].pageIndex == pageIndex
            else {
                return []
            }
            return pdfSearchMatches[idx].rects
        }()

        return ZStack {
            Color.clear

            PDFPageView(
                bookID: book.id,
                renderer: renderer,
                pageIndex: pageIndex,
                canonicalPageSize: placement.canonicalSize,
                displaySize: placement.baseSize,
                renderZoomScale: renderZoom,
                annotations: pageAnnotations,
                activeSelection: isCurrentPage ? activePDFSelection : nil,
                focusedAnnotationID: isCurrentPage ? (focusedPDFAnnotationID ?? jumpHighlightAnnotationID) : nil,
                searchHighlightRects: pageSearchRects,
                activeSearchRects: activeMatchRects,
                accentColor: theme.accentColor,
                drawingStore: library.pdfDrawingStore,
                showStaticHandwriting: false
            )
            .scaleEffect(pageZoom)
            .position(placement.center)

            // Unclipped margin-expanded static handwriting overlay so strokes drawn on
            // the background margins around the PDF move & zoom seamlessly with the page.
            #if canImport(PencilKit) && canImport(UIKit)
            // On iOS/iPadOS, the current page's live PKCanvasView renders ink directly;
            // neighbor pages render static ink so horizontal slides show ink immediately.
            if !isCurrentPage {
                PDFHandwritingStaticOverlay(
                    drawingData: library.pdfDrawingStore.pkDrawingData(bookID: book.id, pageIndex: pageIndex),
                    canonicalPageSize: placement.canonicalSize,
                    displaySize: placement.baseSize,
                    renderZoomScale: renderZoom,
                    revision: drawingRevision
                )
                .scaleEffect(pageZoom)
                .position(placement.center)
            }
            #else
            let _ = drawingRevision
            if !(isCurrentPage && isHandwritingMode) {
                PDFHandwritingStaticOverlay(
                    strokes: library.pdfDrawingStore.portableStrokes(bookID: book.id, pageIndex: pageIndex),
                    displaySize: placement.baseSize
                )
                .scaleEffect(pageZoom)
                .position(placement.center)
            }
            #endif
        }
        .frame(width: metrics.size.width, height: metrics.size.height)
    }

    #if !canImport(UIKit)
    @ViewBuilder
    private func pdfHandwritingLiveLayer(metrics: ReaderMetrics) -> some View {
        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        if placement.fittedSize.width > 2, placement.fittedSize.height > 2 {
            PDFHandwritingLiveCanvas(
                bookID: book.id,
                pageIndex: pageIndex,
                canonicalPageSize: placement.canonicalSize,
                displaySize: placement.fittedSize,
                store: library.pdfDrawingStore,
                toolController: handwritingController
            )
            .position(placement.center)
        }
    }
    #endif

    private func canBeginPDFTextSelection(
        at readerPoint: CGPoint,
        metrics: ReaderMetrics
    ) -> Bool {
        guard !isHandwritingMode,
              let locator = model.pdfTextLocator
        else {
            return false
        }
        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        guard placement.fittedSize.width > 1, placement.fittedSize.height > 1 else { return false }
        let localPoint = CGPoint(
            x: readerPoint.x - placement.origin.x,
            y: readerPoint.y - placement.origin.y
        )
        guard CGRect(origin: .zero, size: placement.fittedSize).contains(localPoint) else {
            return false
        }
        let normPoint = CGPoint(
            x: min(max(localPoint.x / placement.fittedSize.width, 0), 1),
            y: min(max(localPoint.y / placement.fittedSize.height, 0), 1)
        )
        return locator.wordSelection(at: normPoint, on: pageIndex) != nil
    }

    private func handlePDFNativeLongPressSelection(
        phase: PageLongPressPhase,
        at readerPoint: CGPoint,
        metrics: ReaderMetrics
    ) -> Bool {
        guard !isHandwritingMode,
              let locator = model.pdfTextLocator
        else {
            return false
        }

        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        guard placement.fittedSize.width > 1, placement.fittedSize.height > 1 else { return false }

        let localPoint = CGPoint(
            x: readerPoint.x - placement.origin.x,
            y: readerPoint.y - placement.origin.y
        )
        let normPoint = CGPoint(
            x: min(max(localPoint.x / placement.fittedSize.width, 0), 1),
            y: min(max(localPoint.y / placement.fittedSize.height, 0), 1)
        )

        switch phase {
        case .began:
            guard CGRect(origin: .zero, size: placement.fittedSize).insetBy(dx: -12, dy: -12).contains(localPoint) else {
                return false
            }
            return beginPDFSelection(at: normPoint, pageIndex: pageIndex, locator: locator)
        case .changed:
            extendPDFSelection(to: normPoint, pageIndex: pageIndex, locator: locator)
            return true
        case .ended:
            pdfSelectionDragAnchor = nil
            return true
        }
    }

    #if !canImport(UIKit)
    private func isPointOverSelectablePDF(at readerPoint: CGPoint, metrics: ReaderMetrics) -> Bool {
        guard !isHandwritingMode,
              let locator = model.pdfTextLocator
        else {
            return false
        }
        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        guard placement.fittedSize.width > 1, placement.fittedSize.height > 1 else { return false }
        let localPoint = CGPoint(
            x: readerPoint.x - placement.origin.x,
            y: readerPoint.y - placement.origin.y
        )
        guard CGRect(origin: .zero, size: placement.fittedSize).contains(localPoint) else {
            return false
        }
        let normPoint = CGPoint(
            x: localPoint.x / placement.fittedSize.width,
            y: localPoint.y / placement.fittedSize.height
        )
        return locator.hasSelectableText(at: normPoint, on: pageIndex)
    }

    private func handleMacPDFClick(
        at readerPoint: CGPoint,
        clickCount: Int,
        metrics: ReaderMetrics
    ) -> Bool {
        guard !isHandwritingMode,
              let locator = model.pdfTextLocator
        else {
            return false
        }
        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        guard placement.fittedSize.width > 1, placement.fittedSize.height > 1 else { return false }

        let localPoint = CGPoint(
            x: readerPoint.x - placement.origin.x,
            y: readerPoint.y - placement.origin.y
        )

        // 1. Clicking an existing saved PDF annotation opens its edit/note bar.
        if CGRect(origin: .zero, size: placement.fittedSize).insetBy(dx: -8, dy: -8).contains(localPoint) {
            let pageAnnotations = library.pdfAnnotationStore.annotations(for: book.id, pageIndex: pageIndex)
            if !pageAnnotations.isEmpty,
               let tapped = locator.hitTestAnnotation(
                   at: localPoint,
                   displaySize: placement.fittedSize,
                   annotations: pageAnnotations
               ),
               tapped.id != focusedPDFAnnotationID {
                focusedPDFAnnotationID = tapped.id
                activePDFSelection = nil
                if isChromeVisible {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isChromeVisible = false
                    }
                }
                return true
            }
        }

        // 2. Single-clicking anywhere while a selection/annotation popover is open dismisses it.
        if hasAnnotationOverlay && clickCount == 1 {
            clearAnnotationInteraction()
            return true
        }

        // 3. Clicking on selectable PDF text selects a word (single click) or line (double click).
        guard CGRect(origin: .zero, size: placement.fittedSize).contains(localPoint) else {
            return false
        }
        let normPoint = CGPoint(
            x: min(max(localPoint.x / placement.fittedSize.width, 0), 1),
            y: min(max(localPoint.y / placement.fittedSize.height, 0), 1)
        )
        let selection: PDFActiveSelection? = clickCount >= 2
            ? (locator.lineSelection(at: normPoint, on: pageIndex) ?? locator.wordSelection(at: normPoint, on: pageIndex))
            : locator.wordSelection(at: normPoint, on: pageIndex)
        guard let selection else { return false }

        focusedPDFAnnotationID = nil
        activePDFSelection = selection
        if isChromeVisible {
            withAnimation(.easeInOut(duration: 0.18)) {
                isChromeVisible = false
            }
        }
        return true
    }

    private func handleMacPDFDragSelection(
        phase: PageLongPressPhase,
        at readerPoint: CGPoint,
        metrics: ReaderMetrics
    ) {
        guard !isHandwritingMode,
              let locator = model.pdfTextLocator
        else {
            if phase == .ended {
                isDraggingTextSelection = false
                pdfSelectionDragAnchor = nil
            }
            return
        }

        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        guard placement.fittedSize.width > 1, placement.fittedSize.height > 1 else {
            if phase == .ended {
                isDraggingTextSelection = false
                pdfSelectionDragAnchor = nil
            }
            return
        }

        let localPoint = CGPoint(
            x: readerPoint.x - placement.origin.x,
            y: readerPoint.y - placement.origin.y
        )
        let normPoint = CGPoint(
            x: min(max(localPoint.x / placement.fittedSize.width, 0), 1),
            y: min(max(localPoint.y / placement.fittedSize.height, 0), 1)
        )

        switch phase {
        case .began:
            guard CGRect(origin: .zero, size: placement.fittedSize).insetBy(dx: -18, dy: -18).contains(localPoint) else {
                pdfSelectionDragAnchor = nil
                isDraggingTextSelection = false
                return
            }
            focusedPDFAnnotationID = nil
            activePDFSelection = nil
            pdfSelectionDragAnchor = normPoint
            isDraggingTextSelection = true

        case .changed:
            guard isDraggingTextSelection else { return }
            extendPDFSelection(to: normPoint, pageIndex: pageIndex, locator: locator)

        case .ended:
            isDraggingTextSelection = false
            pdfSelectionDragAnchor = nil
            if activePDFSelection != nil, isChromeVisible {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isChromeVisible = false
                }
            }
        }
    }
    #endif

    @discardableResult
    private func beginPDFSelection(
        at normalizedPoint: CGPoint,
        pageIndex: Int,
        locator: PDFTextLocator
    ) -> Bool {
        guard let selection = locator.wordSelection(at: normalizedPoint, on: pageIndex) else {
            return false
        }
        triggerSelectionHaptic()
        focusedPDFAnnotationID = nil
        pdfSelectionDragAnchor = normalizedPoint
        activePDFSelection = selection
        if isChromeVisible {
            withAnimation(.easeInOut(duration: 0.18)) {
                isChromeVisible = false
            }
        }
        return true
    }

    private func extendPDFSelection(
        to normalizedPoint: CGPoint,
        pageIndex: Int,
        locator: PDFTextLocator
    ) {
        guard let anchor = pdfSelectionDragAnchor else { return }
        if let selection = locator.rangeSelection(from: anchor, to: normalizedPoint, on: pageIndex) {
            activePDFSelection = selection
        }
    }

    private func handlePDFPageTapIntercept(at readerPoint: CGPoint, metrics: ReaderMetrics) -> Bool {
        if hasAnnotationOverlay {
            clearAnnotationInteraction()
            return true
        }
        guard !isHandwritingMode,
              let locator = model.pdfTextLocator
        else {
            return false
        }

        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        let localPoint = CGPoint(
            x: readerPoint.x - placement.origin.x,
            y: readerPoint.y - placement.origin.y
        )
        guard CGRect(origin: .zero, size: placement.fittedSize).insetBy(dx: -8, dy: -8).contains(localPoint) else {
            return false
        }

        let pageAnnotations = library.pdfAnnotationStore.annotations(for: book.id, pageIndex: pageIndex)
        guard !pageAnnotations.isEmpty,
              let tapped = locator.hitTestAnnotation(
                  at: localPoint,
                  displaySize: placement.fittedSize,
                  annotations: pageAnnotations
              )
        else {
            return false
        }

        focusedPDFAnnotationID = tapped.id
        activePDFSelection = nil
        if isChromeVisible {
            withAnimation(.easeInOut(duration: 0.18)) {
                isChromeVisible = false
            }
        }
        return true
    }

    @ViewBuilder
    private func pdfAnnotationOverlayLayer(metrics: ReaderMetrics) -> some View {
        let pageIndex = pager.currentPage
        let placement = pdfPagePlacement(at: pageIndex, metrics: metrics)
        let focusedItem = focusedPDFAnnotationID.flatMap {
            library.pdfAnnotationStore.annotation(id: $0, bookID: book.id)
        }
        let targetRects: [NormalizedRect]? = {
            if let selection = activePDFSelection, selection.pageIndex == pageIndex {
                return selection.rects
            }
            if let focusedItem, focusedItem.pageIndex == pageIndex {
                return focusedItem.rects
            }
            return nil
        }()

        if let targetRects, !targetRects.isEmpty {
            let viewRects = targetRects.map { normRect -> CGRect in
                normRect.rect(in: placement.fittedSize)
                    .offsetBy(dx: placement.origin.x, dy: placement.origin.y)
            }

            ZStack {
                #if canImport(UIKit)
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        clearAnnotationInteraction()
                    }
                #endif

                if let selection = activePDFSelection,
                   selection.pageIndex == pageIndex,
                   let firstRect = viewRects.first,
                   let lastRect = viewRects.last {
                    SelectionHandleView(
                        edge: .start,
                        lineHeight: firstRect.height,
                        color: theme.accentColor
                    )
                    .position(x: firstRect.minX, y: firstRect.midY - 5)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("pdfReaderRoot"))
                            .onChanged { value in
                                updatePDFSelectionStart(
                                    readerPoint: value.location,
                                    currentSelection: selection,
                                    placement: placement
                                )
                            }
                    )

                    SelectionHandleView(
                        edge: .end,
                        lineHeight: lastRect.height,
                        color: theme.accentColor
                    )
                    .position(x: lastRect.maxX, y: lastRect.midY + 5)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("pdfReaderRoot"))
                            .onChanged { value in
                                updatePDFSelectionEnd(
                                    readerPoint: value.location,
                                    currentSelection: selection,
                                    placement: placement
                                )
                            }
                    )
                }

                if let bounds = unionRect(viewRects) {
                    let toolbarPoint = floatingToolbarPosition(
                        for: bounds,
                        hasNotePreview: focusedItem?.hasNote == true,
                        in: metrics.size
                    )
                    let currentColor = focusedItem?.color ?? preferredAnnotationColor
                    let currentStyle = focusedItem?.style ?? preferredAnnotationStyle

                    AnnotationActionBar(
                        theme: theme,
                        activeColor: currentColor,
                        activeStyle: currentStyle,
                        isExisting: focusedItem != nil,
                        existingNote: focusedItem?.note,
                        onSelectColor: { color in
                            applyPDFAnnotationColor(color, style: currentStyle, existing: focusedItem)
                        },
                        onToggleStyle: { newStyle in
                            applyPDFAnnotationStyle(newStyle, color: currentColor, existing: focusedItem)
                        },
                        onEditNote: {
                            openPDFNoteEditor(existing: focusedItem)
                        },
                        hasLinkedNote: focusedItem?.hasLinkedNotebook == true,
                        onBindNote: {
                            handlePDFBindNote(existing: focusedItem)
                        },
                        onTranslate: {
                            openPDFSelectionTranslation(existing: focusedItem)
                        },
                        onAskAI: {
                            openPDFSelectionAIQA(existing: focusedItem)
                        },
                        onCopy: {
                            let quote = focusedItem?.quote ?? activePDFSelection?.quote ?? ""
                            copyPlainText(quote)
                        },
                        onDelete: focusedItem.map { existing in
                            {
                                library.pdfAnnotationStore.delete(id: existing.id, bookID: book.id)
                                clearAnnotationInteraction()
                            }
                        }
                    )
                    .position(toolbarPoint)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .coordinateSpace(name: "pdfReaderRoot")
            .animation(.snappy(duration: 0.18), value: focusedPDFAnnotationID)
        }
    }

    private func updatePDFSelectionStart(
        readerPoint: CGPoint,
        currentSelection: PDFActiveSelection,
        placement: PDFPagePlacement
    ) {
        guard let locator = model.pdfTextLocator,
              placement.fittedSize.width > 1,
              placement.fittedSize.height > 1
        else {
            return
        }
        let norm = CGPoint(
            x: min(max((readerPoint.x - placement.origin.x) / placement.fittedSize.width, 0), 1),
            y: min(max((readerPoint.y - placement.origin.y) / placement.fittedSize.height, 0), 1)
        )
        if let updated = locator.rangeSelection(
            from: norm,
            to: currentSelection.endPoint,
            on: currentSelection.pageIndex
        ) {
            activePDFSelection = updated
        }
    }

    private func updatePDFSelectionEnd(
        readerPoint: CGPoint,
        currentSelection: PDFActiveSelection,
        placement: PDFPagePlacement
    ) {
        guard let locator = model.pdfTextLocator,
              placement.fittedSize.width > 1,
              placement.fittedSize.height > 1
        else {
            return
        }
        let norm = CGPoint(
            x: min(max((readerPoint.x - placement.origin.x) / placement.fittedSize.width, 0), 1),
            y: min(max((readerPoint.y - placement.origin.y) / placement.fittedSize.height, 0), 1)
        )
        if let updated = locator.rangeSelection(
            from: currentSelection.startPoint,
            to: norm,
            on: currentSelection.pageIndex
        ) {
            activePDFSelection = updated
        }
    }

    private func applyPDFAnnotationColor(
        _ color: AnnotationColor,
        style: AnnotationStyle,
        existing: PDFAnnotationItem?
    ) {
        preferredAnnotationColorRawValue = color.rawValue
        if let existing {
            _ = library.pdfAnnotationStore.update(id: existing.id, bookID: book.id, color: color)
            focusedPDFAnnotationID = existing.id
            activePDFSelection = nil
        } else if let selection = activePDFSelection {
            let saved = library.pdfAnnotationStore.add(
                bookID: book.id,
                pageIndex: selection.pageIndex,
                rects: selection.rects,
                quote: selection.quote,
                color: color,
                style: style
            )
            focusedPDFAnnotationID = saved.id
            activePDFSelection = nil
        }
    }

    private func applyPDFAnnotationStyle(
        _ style: AnnotationStyle,
        color: AnnotationColor,
        existing: PDFAnnotationItem?
    ) {
        preferredAnnotationStyleRawValue = style.rawValue
        if let existing {
            _ = library.pdfAnnotationStore.update(id: existing.id, bookID: book.id, style: style)
            focusedPDFAnnotationID = existing.id
            activePDFSelection = nil
        } else if let selection = activePDFSelection {
            let saved = library.pdfAnnotationStore.add(
                bookID: book.id,
                pageIndex: selection.pageIndex,
                rects: selection.rects,
                quote: selection.quote,
                color: color,
                style: style
            )
            focusedPDFAnnotationID = saved.id
            activePDFSelection = nil
        }
    }

    private func openPDFNoteEditor(existing: PDFAnnotationItem?) {
        if let existing {
            openPDFNoteEditor(for: existing)
        } else if let selection = activePDFSelection {
            let context = PDFNoteEditorContext(
                existingAnnotationID: nil,
                pageIndex: selection.pageIndex,
                rects: selection.rects,
                quote: selection.quote,
                initialNote: nil,
                color: preferredAnnotationColor,
                style: preferredAnnotationStyle
            )
            if isLandscapeSidebarMode {
                withAnimation(.snappy(duration: 0.24)) {
                    closeAllSidebarPanels()
                    pdfNoteEditorContext = context
                }
            } else {
                pdfNoteEditorContext = context
            }
        }
    }

    private func openPDFNoteEditor(for item: PDFAnnotationItem) {
        let context = PDFNoteEditorContext(
            existingAnnotationID: item.id,
            pageIndex: item.pageIndex,
            rects: item.rects,
            quote: item.quote,
            initialNote: item.note,
            color: item.color,
            style: item.style
        )
        if isLandscapeSidebarMode {
            withAnimation(.snappy(duration: 0.24)) {
                closeAllSidebarPanels()
                pdfNoteEditorContext = context
            }
        } else {
            pdfNoteEditorContext = context
        }
    }

    private func savePDFNoteFromEditor(
        context: PDFNoteEditorContext,
        noteText: String,
        color: AnnotationColor,
        style: AnnotationStyle
    ) {
        preferredAnnotationColorRawValue = color.rawValue
        preferredAnnotationStyleRawValue = style.rawValue

        if let existingID = context.existingAnnotationID {
            _ = library.pdfAnnotationStore.update(
                id: existingID,
                bookID: book.id,
                color: color,
                style: style,
                note: .some(noteText)
            )
            focusedPDFAnnotationID = existingID
        } else {
            let created = library.pdfAnnotationStore.add(
                bookID: book.id,
                pageIndex: context.pageIndex,
                rects: context.rects,
                quote: context.quote,
                color: color,
                style: style,
                note: noteText
            )
            focusedPDFAnnotationID = created.id
        }
        activePDFSelection = nil
    }

    private func copyPlainText(_ text: String) {
        guard !text.isEmpty else { return }
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        clearAnnotationInteraction()
        showToast(L10n.tr("已复制"))
    }

    // MARK: - PDF Full-Text Search

    private func openPDFSearch() {
        clearAnnotationInteraction()
        withAnimation(.snappy(duration: 0.2)) {
            isPDFSearchPresented = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            isPDFSearchFocused = true
        }
    }

    private func closePDFSearch() {
        pdfSearchTask?.cancel()
        isPDFSearchFocused = false
        withAnimation(.snappy(duration: 0.2)) {
            isPDFSearchPresented = false
            isPDFSearchListExpanded = false
            pdfSearchMatches = []
            activePDFSearchIndex = nil
            isPDFSearching = false
        }
        isKeyboardFocused = true
    }

    private func schedulePDFSearch(for rawQuery: String, metrics: ReaderMetrics) {
        pdfSearchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            pdfSearchMatches = []
            activePDFSearchIndex = nil
            isPDFSearching = false
            isPDFSearchListExpanded = false
            return
        }
        guard let locator = model.pdfTextLocator else { return }

        isPDFSearching = true
        pdfSearchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let results = await locator.search(query: trimmed, limit: 250)
            guard !Task.isCancelled else { return }
            isPDFSearching = false
            pdfSearchMatches = results
            guard !results.isEmpty else {
                activePDFSearchIndex = nil
                return
            }
            let preferredIndex = results.firstIndex(where: { $0.pageIndex >= pager.currentPage }) ?? 0
            jumpToPDFSearchMatch(at: preferredIndex, metrics: metrics, recordJumpOrigin: false)
        }
    }

    private func stepPDFSearchMatch(by delta: Int, metrics: ReaderMetrics) {
        guard !pdfSearchMatches.isEmpty else { return }
        let count = pdfSearchMatches.count
        let current = activePDFSearchIndex ?? (delta >= 0 ? -1 : 0)
        let next = (current + delta + count) % count
        jumpToPDFSearchMatch(at: next, metrics: metrics, recordJumpOrigin: true)
    }

    private func jumpToPDFSearchMatch(
        at matchIndex: Int,
        metrics: ReaderMetrics,
        recordJumpOrigin: Bool
    ) {
        guard pdfSearchMatches.indices.contains(matchIndex) else { return }
        activePDFSearchIndex = matchIndex
        let match = pdfSearchMatches[matchIndex]
        let targetPage = min(max(match.pageIndex, 0), max(pager.pageCount - 1, 0))

        if targetPage != pager.currentPage {
            if recordJumpOrigin {
                jumpBackStack.append(
                    JumpOrigin(pageIndex: pager.currentPage, characterOffset: 0)
                )
                if jumpBackStack.count > 10 {
                    jumpBackStack.removeFirst(jumpBackStack.count - 10)
                }
            }
            configurePagerWithoutAnimation(page: targetPage)
            scheduleProgressSave()
        }

        if pdfViewport.isZoomed, let firstRect = match.rects.first {
            // Smoothly pan so the active match is centered inside the zoomed viewport.
            let base = pdfPagePlacement(at: targetPage, metrics: metrics, applyViewport: false)
            let normCenterX = CGFloat(firstRect.x + firstRect.width * 0.5)
            let normCenterY = CGFloat(firstRect.y + firstRect.height * 0.5)
            let offsetFromPageCenterX = (normCenterX - 0.5) * base.baseSize.width * pdfViewport.scale
            let offsetFromPageCenterY = (normCenterY - 0.5) * base.baseSize.height * pdfViewport.scale
            let desiredPan = CGSize(
                width: -offsetFromPageCenterX,
                height: -offsetFromPageCenterY
            )
            let clamped = pdfViewport.clampedPan(
                desiredPan,
                scale: pdfViewport.scale,
                basePageSize: base.baseSize,
                viewportSize: metrics.size,
                contentHeight: metrics.contentHeight
            )
            withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
                pdfViewport.panOffset = clamped
            }
            scheduleProgressSave()
        }
    }

    private func pdfSearchOverlay(metrics: ReaderMetrics) -> some View {
        let compact = metrics.isSleekChrome
        #if os(macOS)
        let topOffset: CGFloat = 10
        #else
        let topOffset: CGFloat = metrics.isTopBarBesideStatus
            ? (isChromeVisible ? 74 : 22)
            : (isChromeVisible ? (compact ? 54 : 68) : (compact ? 8 : 14))
        #endif
        let trimmed = pdfSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accentColor)

                TextField("搜索 PDF 正文…", text: $pdfSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.inkColor)
                    .focused($isPDFSearchFocused)
                    #if canImport(UIKit)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .onChange(of: pdfSearchQuery) { _, newValue in
                        schedulePDFSearch(for: newValue, metrics: metrics)
                    }
                    .onSubmit {
                        if !pdfSearchMatches.isEmpty {
                            stepPDFSearchMatch(by: 1, metrics: metrics)
                        } else {
                            schedulePDFSearch(for: pdfSearchQuery, metrics: metrics)
                        }
                    }

                if isPDFSearching {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.accentColor)
                } else if !trimmed.isEmpty {
                    let statusText: String = {
                        guard !pdfSearchMatches.isEmpty else { return L10n.tr("无匹配") }
                        let current = (activePDFSearchIndex ?? 0) + 1
                        return "\(current) / \(pdfSearchMatches.count)"
                    }()
                    Text(statusText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(
                            pdfSearchMatches.isEmpty ? theme.secondaryInkColor : theme.accentColor
                        )
                        .padding(.horizontal, 6)
                }

                if !trimmed.isEmpty {
                    Button {
                        pdfSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13.5))
                            .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空搜索词")
                }

                Rectangle()
                    .fill(theme.inkColor.opacity(0.11))
                    .frame(width: 0.7, height: 18)

                Button {
                    stepPDFSearchMatch(by: -1, metrics: metrics)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(pdfSearchMatches.isEmpty)
                .opacity(pdfSearchMatches.isEmpty ? 0.3 : 1)
                .accessibilityLabel("上一个匹配")

                Button {
                    stepPDFSearchMatch(by: 1, metrics: metrics)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(pdfSearchMatches.isEmpty)
                .opacity(pdfSearchMatches.isEmpty ? 0.3 : 1)
                .accessibilityLabel("下一个匹配")

                if !pdfSearchMatches.isEmpty {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isPDFSearchListExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isPDFSearchListExpanded ? theme.accentColor : theme.inkColor)
                            .frame(width: 28, height: 30)
                            .background {
                                if isPDFSearchListExpanded {
                                    Circle().fill(theme.accentColor.opacity(0.14))
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isPDFSearchListExpanded ? "收起搜索结果列表" : "展开搜索结果列表")
                }

                Button {
                    closePDFSearch()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 28, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭搜索")
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .frame(maxWidth: 560)
            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.26))

            if isPDFSearchListExpanded, !pdfSearchMatches.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(pdfSearchMatches.enumerated()), id: \.element.id) { idx, match in
                            let isActive = (idx == activePDFSearchIndex)
                            Button {
                                jumpToPDFSearchMatch(at: idx, metrics: metrics, recordJumpOrigin: true)
                                withAnimation(.snappy(duration: 0.18)) {
                                    isPDFSearchListExpanded = false
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text("P.\(match.pageIndex + 1)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(isActive ? .white : theme.accentColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(
                                            isActive ? theme.accentColor : theme.accentColor.opacity(0.12),
                                            in: Capsule()
                                        )

                                    Text(match.snippet)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(theme.inkColor.opacity(0.88))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    isActive ? theme.accentColor.opacity(0.10) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
                .frame(maxWidth: 560, maxHeight: min(280, metrics.size.height * 0.38))
                .liquidGlassCard(cornerRadius: 18, tint: theme.pageColor.opacity(0.38))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, topOffset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func jumpToPDFAnnotation(_ item: PDFAnnotationItem) {
        clearAnnotationInteraction()
        let previousPage = pager.currentPage
        let targetPage = min(max(item.pageIndex, 0), max(pager.pageCount - 1, 0))

        if targetPage != previousPage {
            jumpBackStack.append(
                JumpOrigin(
                    pageIndex: previousPage,
                    characterOffset: 0
                )
            )
            if jumpBackStack.count > 10 {
                jumpBackStack.removeFirst(jumpBackStack.count - 10)
            }
        }

        configurePagerWithoutAnimation(page: targetPage)
        scheduleProgressSave()
        isChromeVisible = true
        flashJumpHighlight(for: item.id)
    }

    private func chrome(metrics: ReaderMetrics, duo: DuoLayoutContext = .inactive) -> some View {
        let compact = metrics.isSleekChrome
        let isNarrowPhone = metrics.isNarrowPhone
        let barHeight: CGFloat = (compact || isNarrowPhone || duo.isTopBarBesideStatus) ? 46 : 54
        return VStack(spacing: 0) {
            #if !os(macOS)
            topBar(
                compact: compact || duo.isTopBarBesideStatus,
                isNarrowPhone: isNarrowPhone,
                isDuoRailActive: duo.isActive,
                isBesideStatus: duo.isTopBarBesideStatus
            )
            .padding(.leading, duo.isTopBarBesideStatus ? 14 : ((compact || isNarrowPhone) ? 10 : 14))
            .padding(.trailing, duo.isTopBarBesideStatus ? duo.topBarTrailingClearance : ((compact || isNarrowPhone) ? 10 : 14))
            .padding(.top, duo.isTopBarBesideStatus ? duo.topBarTopPadding(barHeight: barHeight) : ((compact || isNarrowPhone) ? 2 : 6))
            #endif

            Spacer(minLength: compact ? 0 : 12)

            if !isHandwritingMode, let origin = jumpBackStack.last {
                jumpBackPill(origin: origin)
                    .padding(.bottom, compact ? 6 : 10)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            bottomBar(metrics: metrics)
                .padding(.bottom, metrics.isDuoDevice ? 12 : (compact ? 6 : 10))
        }
        .opacity(isChromeVisible ? 1 : 0)
        .offset(y: isChromeVisible ? 0 : 8)
        .allowsHitTesting(isChromeVisible)
        .animation(.easeInOut(duration: 0.2), value: isChromeVisible)
    }

    private func jumpBackPill(origin: JumpOrigin) -> some View {
        let displayPage: Int = {
            if let pagination = model.pagination, pagination.isComplete {
                return pagination.pageIndex(containingCharacter: origin.characterOffset) + 1
            }
            return origin.pageIndex + 1
        }()

        return HStack(spacing: 4) {
            Button {
                jumpBackToPreviousLocation()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("返回第 \(displayPage) 页")
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(theme.inkColor)
                .padding(.leading, 13)
                .padding(.trailing, 8)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    jumpBackStack.removeAll()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                    .frame(width: 28, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭返回提示")
        }
        .padding(.trailing, 4)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.26), interactive: true)
    }

    private func topBar(
        compact: Bool,
        isNarrowPhone: Bool = false,
        isDuoRailActive: Bool = false,
        isBesideStatus: Bool = false
    ) -> some View {
        HStack(spacing: 0) {
            chromeButton(systemName: "chevron.left", label: "返回书库") {
                saveTask?.cancel()
                saveProgress()
                dismiss()
            }
            .frame(width: (isNarrowPhone || isBesideStatus) ? 38 : 44, height: 44)

            if !isNarrowPhone {
                Button {
                    clearAnnotationInteraction()
                    withAnimation(.snappy(duration: 0.25)) {
                        let willOpen = !isLeftLibrarySidebarPresented
                        if willOpen && isLandscapeSidebarMode && latestOuterWidth < 1240 {
                            closeAllSidebarPanels()
                        }
                        isLeftLibrarySidebarPresented = willOpen
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(isLeftLibrarySidebarPresented ? theme.accentColor : theme.inkColor)
                        .frame(width: isBesideStatus ? 36 : 38, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel(isLeftLibrarySidebarPresented ? "关闭书库列表" : "打开书库列表")
            }

            if model.isText {
                chromeButton(systemName: "list.bullet", label: "章节目录") {
                    clearAnnotationInteraction()
                    isChaptersListPresented = true
                }
                .frame(width: (isNarrowPhone || isBesideStatus) ? 36 : 40, height: 44)
            } else {
                Button {
                    clearAnnotationInteraction()
                    isBibTeXSheetPresented = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "graduationcap")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(theme.inkColor)
                            .frame(width: (isNarrowPhone || isBesideStatus) ? 36 : 40, height: 44)
                            .contentShape(Rectangle())

                        if hasBibTeXEntry {
                            Circle()
                                .fill(theme.accentColor)
                                .frame(width: 6, height: 6)
                                .offset(x: (isNarrowPhone || isBesideStatus) ? -5 : -7, y: 11)
                        }
                    }
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel("BibTeX 文献信息")
            }

            Spacer(minLength: isNarrowPhone ? 4 : 8)

            Text(currentBookTitle)
                .font(.system(size: isNarrowPhone ? 14.5 : 15, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: isNarrowPhone ? 4 : 8)

            if isDuoRailActive {
                // Keep the book title dead-center in the top capsule while action tools
                // live in the vertical iPhone Duo right rail.
                Color.clear
                    .frame(width: isNarrowPhone ? 74 : 122, height: 1)
            } else if isNarrowPhone {
                if isHandwritingMode {
                    Button {
                        clearAnnotationInteraction()
                        withAnimation(.snappy(duration: 0.2)) {
                            isHandwritingMode = false
                        }
                    } label: {
                        Image(systemName: "pencil.tip.crop.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ReaderIconButtonStyle())
                    .accessibilityLabel("退出手写模式")
                }

                aiQATopBarButton

                if model.isText {
                    chromeButton(systemName: "textformat.size", label: "阅读设置") {
                        isSettingsPresented = true
                    }
                    .frame(width: 36, height: 44)
                } else {
                    Button {
                        if isPDFSearchPresented {
                            closePDFSearch()
                        } else {
                            openPDFSearch()
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(isPDFSearchPresented ? theme.accentColor : theme.inkColor)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ReaderIconButtonStyle())
                    .accessibilityLabel(isPDFSearchPresented ? "关闭 PDF 搜索" : "搜索 PDF")
                }

                narrowPhoneReaderMoreMenu
            } else if model.isText {
                wholeBookNoteTopBarButton

                aiQATopBarButton

                Button {
                    clearAnnotationInteraction()
                    withAnimation(.snappy(duration: 0.2)) {
                        isHandwritingMode.toggle()
                        if isHandwritingMode {
                            handwritingController.applyDefaultFingerDrawingPolicy()
                            isChromeVisible = true
                        }
                    }
                } label: {
                    Image(systemName: isHandwritingMode ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isHandwritingMode ? theme.accentColor : theme.inkColor)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel(isHandwritingMode ? "退出手写模式" : "手写批注")

                Button {
                    clearAnnotationInteraction()
                    if isLandscapeSidebarMode {
                        let shouldOpen = !isAnnotationsListPresented
                        withAnimation(.snappy(duration: 0.24)) {
                            closeAllSidebarPanels()
                            if shouldOpen && latestOuterWidth < 1240 {
                                isLeftLibrarySidebarPresented = false
                            }
                            isAnnotationsListPresented = shouldOpen
                        }
                    } else {
                        isAnnotationsListPresented = true
                    }
                } label: {
                    let isAnnotationsSidebarActive = isLandscapeSidebarMode && (isAnnotationsListPresented || noteEditorContext != nil)
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "highlighter")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(isAnnotationsSidebarActive ? theme.accentColor : theme.inkColor)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())

                        if !bookAnnotations.isEmpty {
                            Circle()
                                .fill(theme.accentColor)
                                .frame(width: 6, height: 6)
                                .offset(x: -5, y: 11)
                        }
                    }
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel("标注与笔记")

                chromeButton(systemName: "textformat.size", label: "阅读设置") {
                    isSettingsPresented = true
                }
                .frame(width: isBesideStatus ? 36 : 40, height: 44)
            } else {
                wholeBookNoteTopBarButton

                aiQATopBarButton

                Button {
                    if isPDFSearchPresented {
                        closePDFSearch()
                    } else {
                        openPDFSearch()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(isPDFSearchPresented ? theme.accentColor : theme.inkColor)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel(isPDFSearchPresented ? "关闭 PDF 搜索" : "搜索 PDF")

                Button {
                    clearAnnotationInteraction()
                    withAnimation(.snappy(duration: 0.2)) {
                        isHandwritingMode.toggle()
                        if isHandwritingMode {
                            // If Apple Pencil is paired or detected, keep Pencil-only drawing so fingers
                            // always zoom & pan; otherwise enable finger drawing for Pencil-less devices.
                            handwritingController.applyDefaultFingerDrawingPolicy()
                            isChromeVisible = true
                        }
                    }
                } label: {
                    Image(systemName: isHandwritingMode ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(isHandwritingMode ? theme.accentColor : theme.inkColor)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel(isHandwritingMode ? "退出手写模式" : "手写批注")

                Button {
                    clearAnnotationInteraction()
                    if isLandscapeSidebarMode {
                        let shouldOpen = !isPDFAnnotationsListPresented
                        withAnimation(.snappy(duration: 0.24)) {
                            closeAllSidebarPanels()
                            if shouldOpen && latestOuterWidth < 1240 {
                                isLeftLibrarySidebarPresented = false
                            }
                            isPDFAnnotationsListPresented = shouldOpen
                        }
                    } else {
                        isPDFAnnotationsListPresented = true
                    }
                } label: {
                    let isPDFAnnotationsSidebarActive = isLandscapeSidebarMode && (isPDFAnnotationsListPresented || pdfNoteEditorContext != nil)
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "highlighter")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(isPDFAnnotationsSidebarActive ? theme.accentColor : theme.inkColor)
                            .frame(width: isBesideStatus ? 36 : 40, height: 44)
                            .contentShape(Rectangle())

                        if !pdfBookAnnotations.isEmpty {
                            Circle()
                                .fill(theme.accentColor)
                                .frame(width: 6, height: 6)
                                .offset(x: isBesideStatus ? -5 : -7, y: 11)
                        }
                    }
                }
                .buttonStyle(ReaderIconButtonStyle())
                .accessibilityLabel("PDF 标注与笔记")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: (compact || isNarrowPhone) ? 46 : 54)
        .frame(maxWidth: 760)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.22))
        .frame(maxWidth: .infinity)
    }

    private var duoReaderRightRail: some View {
        let linkedID = currentBook.linkedNotebookID
        let hasValidLinkedBookNote = linkedID.flatMap { library.notebookStore.notebook(id: $0) } != nil
        let isShowingBookNote = activeFloatingNotebookID != nil && activeFloatingNotebookID == linkedID
        let isAISidebarActive = isLandscapeSidebarMode && (isBookAIQAPresented || selectionAIQAContext != nil)
        let isTXTAnnotationsActive = isLandscapeSidebarMode && (isAnnotationsListPresented || noteEditorContext != nil)
        let isPDFAnnotationsActive = isLandscapeSidebarMode && (isPDFAnnotationsListPresented || pdfNoteEditorContext != nil)

        return DuoRightActionRail(tint: theme.pageColor.opacity(0.24)) {
            DuoRailButton(
                systemName: hasValidLinkedBookNote ? "note.text" : "square.and.pencil",
                label: hasValidLinkedBookNote ? "整书手写笔记" : "绑定整书手写笔记",
                foreground: isShowingBookNote ? theme.accentColor : theme.inkColor,
                badgeColor: hasValidLinkedBookNote ? theme.accentColor : nil
            ) {
                clearAnnotationInteraction()
                if let linkedID, library.notebookStore.notebook(id: linkedID) != nil {
                    withAnimation(.snappy(duration: 0.24)) {
                        if isShowingBookNote {
                            activeFloatingNotebookID = nil
                            activeFloatingAnnotationID = nil
                        } else {
                            activeFloatingNotebookID = linkedID
                            floatingNoteContext = .wholeBook
                            activeFloatingAnnotationID = nil
                        }
                    }
                } else {
                    bindNoteTarget = .wholeBook
                }
            }
            .contextMenu {
                if hasValidLinkedBookNote {
                    Button {
                        bindNoteTarget = .wholeBook
                    } label: {
                        Label("更换或解除绑定笔记", systemImage: "link")
                    }
                }
            }

            DuoRailButton(
                systemName: "sparkles",
                label: "AI 问答",
                foreground: isAISidebarActive ? theme.accentColor : theme.inkColor,
                badgeColor: library.aiStore.hasConversation(for: book.id) ? theme.accentColor : nil
            ) {
                clearAnnotationInteraction()
                if isLandscapeSidebarMode {
                    let shouldOpen = !isBookAIQAPresented
                    withAnimation(.snappy(duration: 0.24)) {
                        closeAllSidebarPanels()
                        if shouldOpen && latestOuterWidth < 1240 {
                            isLeftLibrarySidebarPresented = false
                        }
                        isBookAIQAPresented = shouldOpen
                    }
                } else {
                    isBookAIQAPresented = true
                }
            }

            if !model.isText {
                DuoRailButton(
                    systemName: "magnifyingglass",
                    label: isPDFSearchPresented ? "关闭 PDF 搜索" : "搜索 PDF",
                    foreground: isPDFSearchPresented ? theme.accentColor : theme.inkColor
                ) {
                    if isPDFSearchPresented {
                        closePDFSearch()
                    } else {
                        openPDFSearch()
                    }
                }
            }

            DuoRailButton(
                systemName: isHandwritingMode ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle",
                label: isHandwritingMode ? "退出手写模式" : "手写批注",
                foreground: isHandwritingMode ? theme.accentColor : theme.inkColor,
                iconSize: 16.5
            ) {
                clearAnnotationInteraction()
                withAnimation(.snappy(duration: 0.2)) {
                    isHandwritingMode.toggle()
                    if isHandwritingMode {
                        handwritingController.applyDefaultFingerDrawingPolicy()
                        isChromeVisible = true
                    }
                }
            }

            if model.isText {
                DuoRailButton(
                    systemName: "highlighter",
                    label: "标注与笔记",
                    foreground: isTXTAnnotationsActive ? theme.accentColor : theme.inkColor,
                    badgeColor: !bookAnnotations.isEmpty ? theme.accentColor : nil
                ) {
                    clearAnnotationInteraction()
                    if isLandscapeSidebarMode {
                        let shouldOpen = !isAnnotationsListPresented
                        withAnimation(.snappy(duration: 0.24)) {
                            closeAllSidebarPanels()
                            if shouldOpen && latestOuterWidth < 1240 {
                                isLeftLibrarySidebarPresented = false
                            }
                            isAnnotationsListPresented = shouldOpen
                        }
                    } else {
                        isAnnotationsListPresented = true
                    }
                }

                DuoRailDivider(color: theme.inkColor)

                DuoRailButton(
                    systemName: "textformat.size",
                    label: "阅读设置",
                    foreground: theme.inkColor
                ) {
                    isSettingsPresented = true
                }
            } else {
                DuoRailButton(
                    systemName: "highlighter",
                    label: "PDF 标注与笔记",
                    foreground: isPDFAnnotationsActive ? theme.accentColor : theme.inkColor,
                    badgeColor: !pdfBookAnnotations.isEmpty ? theme.accentColor : nil
                ) {
                    clearAnnotationInteraction()
                    if isLandscapeSidebarMode {
                        let shouldOpen = !isPDFAnnotationsListPresented
                        withAnimation(.snappy(duration: 0.24)) {
                            closeAllSidebarPanels()
                            if shouldOpen && latestOuterWidth < 1240 {
                                isLeftLibrarySidebarPresented = false
                            }
                            isPDFAnnotationsListPresented = shouldOpen
                        }
                    } else {
                        isPDFAnnotationsListPresented = true
                    }
                }
            }
        }
    }

    private var narrowPhoneReaderMoreMenu: some View {
        let linkedID = currentBook.linkedNotebookID
        let hasValidLinkedBookNote = linkedID.flatMap { library.notebookStore.notebook(id: $0) } != nil
        let hasAnnotations = model.isText ? !bookAnnotations.isEmpty : !pdfBookAnnotations.isEmpty

        return Menu {
            Button {
                clearAnnotationInteraction()
                withAnimation(.snappy(duration: 0.25)) {
                    isLeftLibrarySidebarPresented.toggle()
                }
            } label: {
                Label("书库列表", systemImage: "sidebar.left")
            }

            Button {
                clearAnnotationInteraction()
                if let linkedID, library.notebookStore.notebook(id: linkedID) != nil {
                    withAnimation(.snappy(duration: 0.24)) {
                        if activeFloatingNotebookID == linkedID {
                            activeFloatingNotebookID = nil
                            activeFloatingAnnotationID = nil
                        } else {
                            activeFloatingNotebookID = linkedID
                            floatingNoteContext = .wholeBook
                            activeFloatingAnnotationID = nil
                        }
                    }
                } else {
                    bindNoteTarget = .wholeBook
                }
            } label: {
                Label(
                    hasValidLinkedBookNote ? "整书手写笔记" : "绑定整书手写笔记",
                    systemImage: hasValidLinkedBookNote ? "note.text" : "square.and.pencil"
                )
            }

            Button {
                clearAnnotationInteraction()
                withAnimation(.snappy(duration: 0.2)) {
                    isHandwritingMode.toggle()
                    if isHandwritingMode {
                        handwritingController.applyDefaultFingerDrawingPolicy()
                        isChromeVisible = true
                    }
                }
            } label: {
                Label(
                    isHandwritingMode ? "退出手写模式" : "手写批注",
                    systemImage: isHandwritingMode ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
                )
            }

            Button {
                clearAnnotationInteraction()
                if model.isText {
                    isAnnotationsListPresented = true
                } else {
                    isPDFAnnotationsListPresented = true
                }
            } label: {
                Label(
                    model.isText ? "标注与笔记" : "PDF 标注与笔记",
                    systemImage: "highlighter"
                )
            }

            if !model.isText {
                Divider()
                Button {
                    isSettingsPresented = true
                } label: {
                    Label("阅读设置", systemImage: "textformat.size")
                }
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())

                if hasAnnotations || hasValidLinkedBookNote {
                    Circle()
                        .fill(theme.accentColor)
                        .frame(width: 6, height: 6)
                        .offset(x: -5, y: 11)
                }
            }
        }
        .buttonStyle(ReaderIconButtonStyle())
        .accessibilityLabel("更多阅读工具")
    }

    private var wholeBookNoteTopBarButton: some View {
        let linkedID = currentBook.linkedNotebookID
        let hasValidLinkedBookNote = linkedID.flatMap { library.notebookStore.notebook(id: $0) } != nil
        let isShowingBookNote = activeFloatingNotebookID != nil && activeFloatingNotebookID == linkedID

        return Button {
            clearAnnotationInteraction()
            if let linkedID, library.notebookStore.notebook(id: linkedID) != nil {
                withAnimation(.snappy(duration: 0.24)) {
                    if isShowingBookNote {
                        activeFloatingNotebookID = nil
                        activeFloatingAnnotationID = nil
                    } else {
                        activeFloatingNotebookID = linkedID
                        floatingNoteContext = .wholeBook
                        activeFloatingAnnotationID = nil
                    }
                }
            } else {
                bindNoteTarget = .wholeBook
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: hasValidLinkedBookNote ? "note.text" : "square.and.pencil")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(isShowingBookNote ? theme.accentColor : theme.inkColor)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())

                if hasValidLinkedBookNote {
                    Circle()
                        .fill(theme.accentColor)
                        .frame(width: 6, height: 6)
                        .offset(x: -5, y: 11)
                }
            }
        }
        .buttonStyle(ReaderIconButtonStyle())
        .contextMenu {
            if hasValidLinkedBookNote {
                Button {
                    bindNoteTarget = .wholeBook
                } label: {
                    Label("更换或解除绑定笔记", systemImage: "link")
                }
            }
        }
        .accessibilityLabel(hasValidLinkedBookNote ? "整书手写笔记" : "绑定整书手写笔记")
    }

    private func handleTXTBindNote(
        forRange range: TextRange,
        existing: TextAnnotation?,
        pagination: TextPagination
    ) {
        if let existing {
            openOrBindNotebook(forTXTAnnotation: existing)
            clearAnnotationInteraction()
        } else {
            let quote = extractQuote(for: range, in: pagination.nsText)
            clearAnnotationInteraction()
            bindNoteTarget = .txtSelection(range: range, quote: quote)
        }
    }

    private func openOrBindNotebook(forTXTAnnotation annotation: TextAnnotation) {
        if let linkedID = annotation.linkedNotebookID,
           library.notebookStore.notebook(id: linkedID) != nil {
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = linkedID
                floatingNoteContext = .annotation(quote: annotation.quote)
                activeFloatingAnnotationID = annotation.id
            }
        } else {
            bindNoteTarget = .txtAnnotation(annotation)
        }
    }

    private func handlePDFBindNote(existing: PDFAnnotationItem?) {
        if let existing {
            openOrBindNotebook(forPDFAnnotation: existing)
            clearAnnotationInteraction()
        } else if let selection = activePDFSelection {
            clearAnnotationInteraction()
            bindNoteTarget = .pdfSelection(selection)
        }
    }

    private func startNoteScreenshotCapture() {
        guard pager.isReady, activeFloatingNotebookID != nil else { return }
        clearAnnotationInteraction()
        if isHandwritingMode {
            isHandwritingMode = false
        }
        withAnimation(.snappy(duration: 0.2)) {
            isCapturingNoteScreenshot = true
        }
    }

    private func captureReaderScreenshot(cropRect: CGRect?, metrics: ReaderMetrics) {
        guard let targetNotebookID = activeFloatingNotebookID,
              let notebook = library.notebookStore.notebook(id: targetNotebookID)
        else {
            isCapturingNoteScreenshot = false
            return
        }
        let targetPageIndex = min(floatingNotebookPageIndex, max(0, notebook.pageCount - 1))
        let currentPage = pager.currentPage

        withAnimation(.snappy(duration: 0.18)) {
            isCapturingNoteScreenshot = false
        }

        if !model.isText {
            guard let renderer = model.pdfRenderer else {
                showToast(L10n.tr("无法截取当前 PDF 页面"))
                return
            }
            let placement = pdfPagePlacement(at: currentPage, metrics: metrics, applyViewport: true)
            let pdfFrame = CGRect(origin: placement.origin, size: placement.fittedSize)

            let normalizedRect: CGRect
            if let cropRect {
                let intersected = cropRect.intersection(pdfFrame)
                guard !intersected.isNull, intersected.width >= 8, intersected.height >= 8 else {
                    showToast(L10n.tr("框选区域未包含 PDF 页面内容"))
                    return
                }
                normalizedRect = CGRect(
                    x: (intersected.minX - pdfFrame.minX) / max(pdfFrame.width, 1),
                    y: (intersected.minY - pdfFrame.minY) / max(pdfFrame.height, 1),
                    width: intersected.width / max(pdfFrame.width, 1),
                    height: intersected.height / max(pdfFrame.height, 1)
                )
            } else {
                normalizedRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            }

            Task {
                if let cgImage = await renderer.croppedImage(
                    at: currentPage,
                    normalizedRect: normalizedRect,
                    maxOutputPixels: 2200
                ) {
                    library.notebookStore.addImage(
                        cgImage: cgImage,
                        notebookID: targetNotebookID,
                        pageIndex: targetPageIndex
                    )
                    showToast(L10n.tr("已截图插入到笔记"))
                } else {
                    showToast(L10n.tr("截图失败，请重试"))
                }
            }
        } else {
            // TXT page capture via SwiftUI ImageRenderer (zero OS permissions required)
            let snapshotView = textPage(at: currentPage, metrics: metrics)
                .frame(width: metrics.size.width, height: metrics.size.height)
                .environment(library)
            let renderScale: CGFloat = 2.5
            let imgRenderer = ImageRenderer(content: snapshotView)
            imgRenderer.scale = renderScale
            imgRenderer.proposedSize = ProposedViewSize(metrics.size)

            guard let fullCG = imgRenderer.cgImage else {
                showToast(L10n.tr("截图失败，请重试"))
                return
            }

            let outputCG: CGImage
            if let cropRect {
                let pixelRect = CGRect(
                    x: max(0, (cropRect.minX * renderScale).rounded(.down)),
                    y: max(0, (cropRect.minY * renderScale).rounded(.down)),
                    width: min(CGFloat(fullCG.width) - max(0, (cropRect.minX * renderScale).rounded(.down)), (cropRect.width * renderScale).rounded(.up)),
                    height: min(CGFloat(fullCG.height) - max(0, (cropRect.minY * renderScale).rounded(.down)), (cropRect.height * renderScale).rounded(.up))
                )
                guard pixelRect.width >= 10, pixelRect.height >= 10,
                      let cropped = fullCG.cropping(to: pixelRect)
                else {
                    showToast(L10n.tr("截取区域太小，请重新框选"))
                    return
                }
                outputCG = cropped
            } else {
                outputCG = fullCG
            }

            library.notebookStore.addImage(
                cgImage: outputCG,
                notebookID: targetNotebookID,
                pageIndex: targetPageIndex
            )
            showToast(L10n.tr("已截图插入到笔记"))
        }
    }

    private func openOrBindNotebook(forPDFAnnotation item: PDFAnnotationItem) {
        if let linkedID = item.linkedNotebookID,
           library.notebookStore.notebook(id: linkedID) != nil {
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = linkedID
                floatingNoteContext = .annotation(quote: item.quote)
                activeFloatingAnnotationID = item.id
            }
        } else {
            bindNoteTarget = .pdfAnnotation(item)
        }
    }

    private func openChangeBindingForActiveFloatingNote() {
        switch floatingNoteContext {
        case .wholeBook:
            bindNoteTarget = .wholeBook
        case .annotation:
            if let annID = activeFloatingAnnotationID {
                if model.isText, let ann = library.annotationStore.annotation(id: annID, bookID: book.id) {
                    bindNoteTarget = .txtAnnotation(ann)
                    return
                }
                if !model.isText, let item = library.pdfAnnotationStore.annotation(id: annID, bookID: book.id) {
                    bindNoteTarget = .pdfAnnotation(item)
                    return
                }
            }
            bindNoteTarget = .wholeBook
        }
    }

    private func bindNotePickerSheet(for target: BindNoteTarget) -> some View {
        let _ = library.notebookStore.revision
        let header: String
        let subtitle: String?
        let suggestedTitle: String
        let currentID: UUID?

        switch target {
        case .wholeBook:
            header = "绑定整书手写笔记"
            subtitle = "绑定后阅读《\(currentBookTitle)》时将始终悬浮显示此笔记，翻页不消失，可拖至边缘隐藏。"
            suggestedTitle = "\(currentBookTitle) · 读书笔记"
            currentID = currentBook.linkedNotebookID
        case .txtAnnotation(let ann):
            header = "为标注绑定手写笔记"
            subtitle = ann.quote
            suggestedTitle = String(ann.quote.prefix(16))
            currentID = ann.linkedNotebookID
        case .txtSelection(_, let quote):
            header = "为选中内容绑定手写笔记"
            subtitle = quote
            suggestedTitle = String(quote.prefix(16))
            currentID = nil
        case .pdfAnnotation(let item):
            header = "为 PDF 标注绑定手写笔记"
            subtitle = item.quote
            suggestedTitle = String(item.quote.prefix(16))
            currentID = item.linkedNotebookID
        case .pdfSelection(let sel):
            header = "为选中内容绑定手写笔记"
            subtitle = sel.quote
            suggestedTitle = String(sel.quote.prefix(16))
            currentID = nil
        }

        return BindNotePickerSheet(
            headerTitle: header,
            subtitle: subtitle,
            suggestedNewTitle: suggestedTitle,
            currentLinkedNotebookID: currentID,
            notebooks: library.notebookStore.notebooks,
            theme: theme,
            onBindExisting: { notebookID in
                applyNotebookBinding(notebookID, to: target)
            },
            onCreateAndBind: { title, template, tone in
                let created = library.notebookStore.createNotebook(
                    title: title,
                    paperTemplate: template,
                    paperTone: tone,
                    categoryIDs: currentBook.categoryIDs
                )
                applyNotebookBinding(created.id, to: target)
            },
            onUnbind: currentID != nil ? {
                unbindNotebook(from: target)
            } : nil
        )
    }

    private func applyNotebookBinding(_ notebookID: UUID, to target: BindNoteTarget) {
        switch target {
        case .wholeBook:
            library.updateLinkedNotebook(bookID: book.id, notebookID: notebookID)
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = notebookID
                floatingNoteContext = .wholeBook
                activeFloatingAnnotationID = nil
            }
            showToast(L10n.tr("已绑定整书笔记"))

        case .txtAnnotation(let ann):
            _ = library.annotationStore.update(
                id: ann.id,
                bookID: book.id,
                linkedNotebookID: .some(notebookID)
            )
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = notebookID
                floatingNoteContext = .annotation(quote: ann.quote)
                activeFloatingAnnotationID = ann.id
            }
            showToast(L10n.tr("已为标注绑定笔记"))

        case .txtSelection(let range, let quote):
            let saved = library.annotationStore.upsert(
                bookID: book.id,
                range: range,
                quote: quote,
                color: preferredAnnotationColor,
                style: preferredAnnotationStyle,
                linkedNotebookID: notebookID
            )
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = notebookID
                floatingNoteContext = .annotation(quote: saved.quote)
                activeFloatingAnnotationID = saved.id
            }
            showToast(L10n.tr("已创建标注并绑定笔记"))

        case .pdfAnnotation(let item):
            _ = library.pdfAnnotationStore.update(
                id: item.id,
                bookID: book.id,
                linkedNotebookID: .some(notebookID)
            )
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = notebookID
                floatingNoteContext = .annotation(quote: item.quote)
                activeFloatingAnnotationID = item.id
            }
            showToast(L10n.tr("已为标注绑定笔记"))

        case .pdfSelection(let sel):
            let saved = library.pdfAnnotationStore.add(
                bookID: book.id,
                pageIndex: sel.pageIndex,
                rects: sel.rects,
                quote: sel.quote,
                color: preferredAnnotationColor,
                style: preferredAnnotationStyle,
                linkedNotebookID: notebookID
            )
            withAnimation(.snappy(duration: 0.24)) {
                activeFloatingNotebookID = notebookID
                floatingNoteContext = .annotation(quote: saved.quote)
                activeFloatingAnnotationID = saved.id
            }
            showToast(L10n.tr("已创建标注并绑定笔记"))
        }
    }

    private func unbindNotebook(from target: BindNoteTarget) {
        switch target {
        case .wholeBook:
            library.updateLinkedNotebook(bookID: book.id, notebookID: nil)
            if floatingNoteContext == .wholeBook {
                withAnimation(.snappy(duration: 0.22)) {
                    activeFloatingNotebookID = nil
                }
            }
            showToast(L10n.tr("已解除整书笔记绑定"))
        case .txtAnnotation(let ann):
            _ = library.annotationStore.update(id: ann.id, bookID: book.id, linkedNotebookID: .some(nil))
            if activeFloatingAnnotationID == ann.id {
                withAnimation(.snappy(duration: 0.22)) {
                    activeFloatingNotebookID = nil
                    activeFloatingAnnotationID = nil
                }
            }
            showToast(L10n.tr("已解除标注笔记绑定"))
        case .pdfAnnotation(let item):
            _ = library.pdfAnnotationStore.update(id: item.id, bookID: book.id, linkedNotebookID: .some(nil))
            if activeFloatingAnnotationID == item.id {
                withAnimation(.snappy(duration: 0.22)) {
                    activeFloatingNotebookID = nil
                    activeFloatingAnnotationID = nil
                }
            }
            showToast(L10n.tr("已解除标注笔记绑定"))
        case .txtSelection, .pdfSelection:
            break
        }
    }

    private var aiQATopBarButton: some View {
        Button {
            clearAnnotationInteraction()
            if isLandscapeSidebarMode {
                let shouldOpen = !isBookAIQAPresented
                withAnimation(.snappy(duration: 0.24)) {
                    closeAllSidebarPanels()
                    if shouldOpen && latestOuterWidth < 1240 {
                        isLeftLibrarySidebarPresented = false
                    }
                    isBookAIQAPresented = shouldOpen
                }
            } else {
                isBookAIQAPresented = true
            }
        } label: {
            let isAISidebarActive = isLandscapeSidebarMode && (isBookAIQAPresented || selectionAIQAContext != nil)
            ZStack(alignment: .topTrailing) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(isAISidebarActive ? theme.accentColor : theme.inkColor)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())

                if library.aiStore.hasConversation(for: book.id) {
                    Circle()
                        .fill(theme.accentColor)
                        .frame(width: 6, height: 6)
                        .offset(x: -5, y: 11)
                }
            }
        }
        .buttonStyle(ReaderIconButtonStyle())
        .accessibilityLabel("AI 问答")
    }

    private func buildWholeDocumentAIContext(for question: String, scope: AIPageScope) async -> String {
        if model.isText {
            let fullText = (model.pagination?.nsText ?? model.cachedText?.nsText) as String? ?? ""
            let chapterPairs = model.chapters.map { ($0.title, $0.characterOffset) }
            return await AIDocumentContextBuilder.buildTXTContext(
                fullText: fullText,
                title: currentBookTitle,
                chapterTitles: chapterPairs,
                currentOffset: model.currentTextOffset,
                selectedPages: scope.selectedIndices,
                pageRanges: model.pagination?.ranges,
                question: question
            )
        } else {
            return await AIDocumentContextBuilder.buildPDFContext(
                fileURL: library.fileURL(for: book),
                title: currentBookTitle,
                currentPage: pager.currentPage,
                selectedPages: scope.selectedIndices,
                question: question
            )
        }
    }

    private func openTXTSelectionAIQA(
        forRange range: TextRange,
        existing: TextAnnotation?,
        pagination: TextPagination
    ) {
        let resolvedRange = existing?.range ?? range
        let quote = existing?.quote ?? extractQuote(for: resolvedRange, in: pagination.nsText)
        let surrounding = AIDocumentContextBuilder.extractTXTSurroundingText(
            fullText: pagination.nsText as String,
            range: resolvedRange
        )
        let context = AISelectionQAContext(
            target: .text(range: resolvedRange, existingAnnotationID: existing?.id),
            quote: quote,
            pageNumber: pagination.pageIndex(containingCharacter: resolvedRange.location) + 1,
            surroundingContext: surrounding,
            existingNote: existing?.note
        )
        if isLandscapeSidebarMode {
            withAnimation(.snappy(duration: 0.24)) {
                closeAllSidebarPanels()
                selectionAIQAContext = context
            }
        } else {
            selectionAIQAContext = context
        }
    }

    private func openPDFSelectionAIQA(existing: PDFAnnotationItem?) {
        let targetPage: Int
        let targetRects: [NormalizedRect]
        let quote: String
        let existingID: UUID?
        let existingNote: String?

        if let existing {
            targetPage = existing.pageIndex
            targetRects = existing.rects
            quote = existing.quote
            existingID = existing.id
            existingNote = existing.note
        } else if let selection = activePDFSelection {
            targetPage = selection.pageIndex
            targetRects = selection.rects
            quote = selection.quote
            existingID = nil
            existingNote = nil
        } else {
            return
        }

        let pdfURL = library.fileURL(for: book)
        Task {
            let surrounding = await AIDocumentContextBuilder.extractPDFPageText(
                fileURL: pdfURL,
                pageIndex: targetPage
            )
            let context = AISelectionQAContext(
                target: .pdf(pageIndex: targetPage, rects: targetRects, existingAnnotationID: existingID),
                quote: quote,
                pageNumber: targetPage + 1,
                surroundingContext: surrounding,
                existingNote: existingNote
            )
            if isLandscapeSidebarMode {
                withAnimation(.snappy(duration: 0.24)) {
                    closeAllSidebarPanels()
                    selectionAIQAContext = context
                }
            } else {
                selectionAIQAContext = context
            }
        }
    }

    private func saveSelectionAIQAToAnnotation(
        context: AISelectionQAContext,
        combinedNote: String,
        existingID: UUID?
    ) -> UUID? {
        switch context.target {
        case .text(let range, let initialExistingID):
            let resolvedID = existingID ?? initialExistingID
            if let resolvedID,
               let existing = bookAnnotations.first(where: { $0.id == resolvedID }) {
                _ = library.annotationStore.update(
                    id: existing.id,
                    bookID: book.id,
                    color: existing.color,
                    style: existing.style,
                    note: combinedNote
                )
                activeSelection = nil
                selectionDragAnchor = nil
                focusedAnnotationID = existing.id
                return existing.id
            }
            let saved = library.annotationStore.upsert(
                bookID: book.id,
                range: range,
                quote: context.quote,
                color: preferredAnnotationColor,
                style: preferredAnnotationStyle,
                note: combinedNote
            )
            activeSelection = nil
            selectionDragAnchor = nil
            focusedAnnotationID = saved.id
            return saved.id

        case .pdf(let pageIndex, let rects, let initialExistingID):
            let resolvedID = existingID ?? initialExistingID
            if let resolvedID,
               let updated = library.pdfAnnotationStore.update(
                   id: resolvedID,
                   bookID: book.id,
                   note: combinedNote
               ) {
                activePDFSelection = nil
                pdfSelectionDragAnchor = nil
                focusedPDFAnnotationID = updated.id
                return updated.id
            }
            let saved = library.pdfAnnotationStore.add(
                bookID: book.id,
                pageIndex: pageIndex,
                rects: rects,
                quote: context.quote,
                color: preferredAnnotationColor,
                style: preferredAnnotationStyle,
                note: combinedNote
            )
            activePDFSelection = nil
            pdfSelectionDragAnchor = nil
            focusedPDFAnnotationID = saved.id
            return saved.id
        }
    }

    // MARK: - Free Chinese Translation Floating Card

    private func openTXTSelectionTranslation(
        forRange range: TextRange,
        existing: TextAnnotation?,
        pagination: TextPagination
    ) {
        let resolvedRange = existing?.range ?? range
        let quote = existing?.quote ?? extractQuote(for: resolvedRange, in: pagination.nsText)
        let state = SelectionTranslationState(
            target: .text(range: resolvedRange, existingAnnotationID: existing?.id),
            sourceText: quote,
            existingNote: existing?.note
        )
        startTranslation(state)
    }

    private func openPDFSelectionTranslation(existing: PDFAnnotationItem?) {
        let target: SelectionTranslationState.Target
        let quote: String
        let existingNote: String?

        if let existing {
            target = .pdf(pageIndex: existing.pageIndex, rects: existing.rects, existingAnnotationID: existing.id)
            quote = existing.quote
            existingNote = existing.note
        } else if let selection = activePDFSelection {
            target = .pdf(pageIndex: selection.pageIndex, rects: selection.rects, existingAnnotationID: nil)
            quote = selection.quote
            existingNote = nil
        } else {
            return
        }

        let state = SelectionTranslationState(
            target: target,
            sourceText: quote,
            existingNote: existingNote
        )
        startTranslation(state)
    }

    private func startTranslation(_ initial: SelectionTranslationState) {
        translationTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            selectionTranslationState = initial
        }
        let targetID = initial.id
        let source = initial.sourceText

        translationTask = Task {
            do {
                let result = try await FreeTranslationService.shared.translateToChinese(source)
                guard !Task.isCancelled, selectionTranslationState?.id == targetID else { return }
                withAnimation(.snappy(duration: 0.18)) {
                    selectionTranslationState?.translatedText = result.translatedText
                    selectionTranslationState?.providerName = result.providerName
                    selectionTranslationState?.isLoading = false
                    selectionTranslationState?.errorMessage = nil
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, selectionTranslationState?.id == targetID else { return }
                withAnimation(.snappy(duration: 0.18)) {
                    selectionTranslationState?.isLoading = false
                    selectionTranslationState?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func retryActiveTranslation() {
        guard var current = selectionTranslationState else { return }
        current.isLoading = true
        current.errorMessage = nil
        current.translatedText = nil
        startTranslation(current)
    }

    private func saveTranslationAsAnnotation(_ translatedText: String) {
        guard let state = selectionTranslationState else { return }
        var blocks: [String] = []
        if let existing = state.existingNote?.trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            blocks.append(existing)
        }
        let providerLabel = state.providerName.map { " · \($0)" } ?? ""
        blocks.append("【中文翻译\(providerLabel)】\n\(translatedText.trimmingCharacters(in: .whitespacesAndNewlines))")
        let combinedNote = blocks.joined(separator: "\n\n")

        switch state.target {
        case .text(let range, let existingID):
            if let existingID,
               let existing = bookAnnotations.first(where: { $0.id == existingID }) {
                _ = library.annotationStore.update(
                    id: existing.id,
                    bookID: book.id,
                    color: existing.color,
                    style: existing.style,
                    note: combinedNote
                )
                focusedAnnotationID = existing.id
            } else {
                let saved = library.annotationStore.upsert(
                    bookID: book.id,
                    range: range,
                    quote: state.sourceText,
                    color: preferredAnnotationColor,
                    style: preferredAnnotationStyle,
                    note: combinedNote
                )
                activeSelection = nil
                selectionDragAnchor = nil
                focusedAnnotationID = saved.id
            }

        case .pdf(let pageIndex, let rects, let existingID):
            if let existingID,
               let updated = library.pdfAnnotationStore.update(
                   id: existingID,
                   bookID: book.id,
                   note: combinedNote
               ) {
                focusedPDFAnnotationID = updated.id
            } else {
                let saved = library.pdfAnnotationStore.add(
                    bookID: book.id,
                    pageIndex: pageIndex,
                    rects: rects,
                    quote: state.sourceText,
                    color: preferredAnnotationColor,
                    style: preferredAnnotationStyle,
                    note: combinedNote
                )
                activePDFSelection = nil
                pdfSelectionDragAnchor = nil
                focusedPDFAnnotationID = saved.id
            }
        }

        withAnimation(.snappy(duration: 0.18)) {
            selectionTranslationState?.didSaveAsAnnotation = true
        }
        showToast("译文已保存为标注")
    }

    private func dismissTranslationCard() {
        translationTask?.cancel()
        translationTask = nil
        if selectionTranslationState != nil {
            withAnimation(.snappy(duration: 0.18)) {
                selectionTranslationState = nil
            }
        }
    }

    @ViewBuilder
    private func bottomBar(metrics: ReaderMetrics) -> some View {
        let compact = metrics.isSleekChrome
        let isNarrowPhone = metrics.isNarrowPhone
        let barHeight: CGFloat = (compact || isNarrowPhone) ? 46 : 56
        if pager.isReady {
            GlassEffectContainer(spacing: isNarrowPhone ? 8 : 12) {
                HStack(spacing: isNarrowPhone ? 8 : 10) {
                    HStack(spacing: 2) {
                    chromeButton(systemName: "chevron.left", label: "上一页") {
                        stepPage(by: -1)
                    }
                    .disabled(pager.isFirstPage || isTextPaginating)
                    .opacity((pager.isFirstPage || isTextPaginating) ? 0.28 : 1)
                    .frame(width: isNarrowPhone ? 38 : 44, height: 44)

                    Button {
                        guard canJumpToPage else { return }
                        clearAnnotationInteraction()
                        isPageJumpPresented = true
                    } label: {
                        VStack(spacing: 5) {
                            HStack(spacing: 4) {
                                Text(pageCountLabel)
                                    .font(.system(size: isNarrowPhone ? 12 : 12.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.inkColor.opacity(0.88))

                                if canJumpToPage {
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(theme.secondaryInkColor.opacity(0.72))
                                }
                            }

                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(theme.inkColor.opacity(0.11))

                                    Capsule()
                                        .fill(theme.accentColor)
                                        .frame(width: proxy.size.width * displayedProgress)
                                }
                            }
                            .frame(width: isNarrowPhone ? 70 : 86, height: 2)
                        }
                        .frame(minWidth: isNarrowPhone ? 78 : 96)
                        .frame(height: (compact || isNarrowPhone) ? 40 : 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ReaderIconButtonStyle())
                    .disabled(!canJumpToPage)
                    .help("点击输入页码跳转")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(pageCountAccessibilityLabel)
                    .popover(isPresented: $isPageJumpPresented, arrowEdge: .bottom) {
                        PageJumpPopoverView(
                            currentPage: (model.isText ? canonicalPage(forPagerSlot: pager.currentPage) : pager.currentPage) + 1,
                            pageCount: max(model.isText ? model.pageCount : pager.pageCount, 1),
                            theme: theme,
                            onJump: { oneBasedPage in
                                jumpToPageNumber(oneBasedPage)
                                isPageJumpPresented = false
                            }
                        )
                    }

                    chromeButton(systemName: "chevron.right", label: "下一页") {
                        stepPage(by: 1)
                    }
                    .disabled((!model.isText && pager.isLastPage) || isTextPaginating)
                    .opacity((pager.isLastPage || isTextPaginating) ? 0.28 : 1)
                    .frame(width: isNarrowPhone ? 38 : 44, height: 44)
                }
                .padding(.horizontal, isNarrowPhone ? 4 : 6)
                .frame(height: barHeight)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.22))

                if !model.isText {
                    pdfZoomControlPill(metrics: metrics, compact: compact || isNarrowPhone)
                }
                }
            }
        }
    }

    private func pdfZoomControlPill(metrics: ReaderMetrics, compact: Bool) -> some View {
        let base = pdfPagePlacement(at: pager.currentPage, metrics: metrics, applyViewport: false)
        let canZoomOut = pdfViewport.scale > PDFViewportState.minScale + 0.01
        let canZoomIn = pdfViewport.scale < PDFViewportState.maxScale - 0.01
        let stepBtnWidth: CGFloat = metrics.isNarrowPhone ? 28 : 34

        return HStack(spacing: 0) {
            Button {
                pdfViewport.stepZoom(
                    by: -0.25,
                    baseCenter: base.center,
                    basePageSize: base.baseSize,
                    viewportSize: metrics.size,
                    contentHeight: metrics.contentHeight
                )
                scheduleProgressSave()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .frame(width: stepBtnWidth, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ReaderIconButtonStyle())
            .disabled(!canZoomOut)
            .opacity(canZoomOut ? 1 : 0.28)
            .accessibilityLabel("缩小")

            Button {
                if pdfViewport.isZoomed {
                    pdfViewport.reset(animated: true)
                } else {
                    pdfViewport.setZoom(
                        to: 1.5,
                        anchor: base.center,
                        baseCenter: base.center,
                        basePageSize: base.baseSize,
                        viewportSize: metrics.size,
                        contentHeight: metrics.contentHeight,
                        animated: true
                    )
                }
                scheduleProgressSave()
            } label: {
                Text(pdfViewport.percentLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(pdfViewport.isZoomed ? theme.accentColor : theme.inkColor.opacity(0.84))
                    .frame(minWidth: metrics.isNarrowPhone ? 40 : 44)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ReaderIconButtonStyle())
            .accessibilityLabel(pdfViewport.isZoomed ? "重置缩放至 100%" : "放大至 150%")

            Button {
                pdfViewport.stepZoom(
                    by: 0.25,
                    baseCenter: base.center,
                    basePageSize: base.baseSize,
                    viewportSize: metrics.size,
                    contentHeight: metrics.contentHeight
                )
                scheduleProgressSave()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .frame(width: stepBtnWidth, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ReaderIconButtonStyle())
            .disabled(!canZoomIn)
            .opacity(canZoomIn ? 1 : 0.28)
            .accessibilityLabel("放大")
        }
        .padding(.horizontal, 4)
        .frame(height: compact ? 46 : 56)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.22))
    }

    private var displayedProgress: Double {
        if model.isText {
            let total = max(model.pageCount, 1)
            let canonical = canonicalPage(forPagerSlot: pager.currentPage)
            let effectivePage = isDualTextSpreadActive ? min(canonical + 1, total - 1) : canonical
            return min(max(model.progress(forPage: effectivePage), 0), 1)
        }
        guard pager.pageCount > 1 else { return 1 }
        return min(max(Double(pager.currentPage) / Double(pager.pageCount - 1), 0), 1)
    }

    private var pageCountLabel: String {
        if model.isTextPaginationIncomplete {
            let percent = Int((displayedProgress * 100).rounded())
            return "\(percent)%"
        }
        if model.isText, isDualTextSpreadActive {
            let total = max(model.pageCount, 1)
            let leftOneBased = min(canonicalPage(forPagerSlot: pager.currentPage) + 1, total)
            let rightOneBased = min(leftOneBased + 1, total)
            if rightOneBased > leftOneBased {
                return "\(leftOneBased)–\(rightOneBased) / \(total)"
            }
            return "\(leftOneBased) / \(total)"
        }
        return "\(pager.currentPage + 1) / \(max(pager.pageCount, 1))"
    }

    private var canJumpToPage: Bool {
        let totalPages = model.isText ? model.pageCount : pager.pageCount
        return pager.isReady && totalPages > 1 && !model.isTextPaginationIncomplete && !isTextPaginating
    }

    private func jumpToPageNumber(_ oneBasedPage: Int) {
        guard canJumpToPage else { return }
        let totalPages = max(model.isText ? model.pageCount : pager.pageCount, 1)
        let clamped = min(max(oneBasedPage, 1), totalPages)
        let targetIndex = clamped - 1
        let currentCanonical = model.isText ? canonicalPage(forPagerSlot: pager.currentPage) : pager.currentPage
        guard targetIndex != currentCanonical else { return }

        clearAnnotationInteraction()
        jumpHighlightTask?.cancel()
        jumpHighlightAnnotationID = nil

        let previousPage = currentCanonical
        let previousOffset = model.currentTextOffset
        jumpBackStack.append(
            JumpOrigin(
                pageIndex: previousPage,
                characterOffset: previousOffset
            )
        )
        if jumpBackStack.count > 10 {
            jumpBackStack.removeFirst(jumpBackStack.count - 10)
        }

        if model.isText {
            if let pagination = model.pagination {
                model.currentTextOffset = pagination.range(at: targetIndex).location
            }
            configurePagerWithoutAnimation(page: targetIndex)
        } else {
            configurePagerWithoutAnimation(page: targetIndex)
        }
        scheduleProgressSave()
    }

    #if os(macOS)
    // MARK: - macOS Native Window Titlebar Toolbar & Arrow-Key Paging

    @ToolbarContentBuilder
    private var macReaderToolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button {
                saveTask?.cancel()
                saveProgress()
                dismiss()
            } label: {
                Label("返回书库", systemImage: "chevron.left")
            }
            .help("返回书库")

            Button {
                clearAnnotationInteraction()
                withAnimation(.snappy(duration: 0.25)) {
                    let willOpen = !isLeftLibrarySidebarPresented
                    if willOpen && isLandscapeSidebarMode && latestOuterWidth < 1240 {
                        closeAllSidebarPanels()
                    }
                    isLeftLibrarySidebarPresented = willOpen
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .foregroundStyle(isLeftLibrarySidebarPresented ? theme.accentColor : Color.primary)
            }
            .help(isLeftLibrarySidebarPresented ? "关闭左侧书库列表" : "打开左侧书库列表")

            if model.isText {
                Button {
                    clearAnnotationInteraction()
                    isChaptersListPresented = true
                } label: {
                    Image(systemName: "list.bullet")
                }
                .help("章节目录")
            } else {
                Button {
                    clearAnnotationInteraction()
                    isBibTeXSheetPresented = true
                } label: {
                    Image(systemName: hasBibTeXEntry ? "graduationcap.fill" : "graduationcap")
                        .foregroundStyle(hasBibTeXEntry ? theme.accentColor : Color.primary)
                }
                .help("BibTeX 文献信息")
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            let linkedID = currentBook.linkedNotebookID
            let hasValidLinkedBookNote = linkedID.flatMap { library.notebookStore.notebook(id: $0) } != nil
            let isShowingBookNote = activeFloatingNotebookID != nil && activeFloatingNotebookID == linkedID

            Button {
                clearAnnotationInteraction()
                if let linkedID, library.notebookStore.notebook(id: linkedID) != nil {
                    withAnimation(.snappy(duration: 0.24)) {
                        if isShowingBookNote {
                            activeFloatingNotebookID = nil
                            activeFloatingAnnotationID = nil
                        } else {
                            activeFloatingNotebookID = linkedID
                            floatingNoteContext = .wholeBook
                            activeFloatingAnnotationID = nil
                        }
                    }
                } else {
                    bindNoteTarget = .wholeBook
                }
            } label: {
                Image(systemName: hasValidLinkedBookNote ? "note.text" : "square.and.pencil")
                    .foregroundStyle(isShowingBookNote ? theme.accentColor : Color.primary)
            }
            .help(hasValidLinkedBookNote ? "整书手写笔记" : "绑定整书手写笔记")

            Button {
                clearAnnotationInteraction()
                if isLandscapeSidebarMode {
                    let shouldOpen = !isBookAIQAPresented
                    withAnimation(.snappy(duration: 0.24)) {
                        closeAllSidebarPanels()
                        if shouldOpen && latestOuterWidth < 1240 {
                            isLeftLibrarySidebarPresented = false
                        }
                        isBookAIQAPresented = shouldOpen
                    }
                } else {
                    isBookAIQAPresented = true
                }
            } label: {
                let isAISidebarActive = isLandscapeSidebarMode && (isBookAIQAPresented || selectionAIQAContext != nil)
                Image(systemName: "sparkles")
                    .foregroundStyle(isAISidebarActive ? theme.accentColor : Color.primary)
            }
            .help("AI 解读与问答")

            if !model.isText {
                Button {
                    if isPDFSearchPresented {
                        closePDFSearch()
                    } else {
                        openPDFSearch()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(isPDFSearchPresented ? theme.accentColor : Color.primary)
                }
                .help(isPDFSearchPresented ? "关闭 PDF 搜索" : "搜索 PDF (⌘F)")
            }

            Button {
                clearAnnotationInteraction()
                withAnimation(.snappy(duration: 0.2)) {
                    isHandwritingMode.toggle()
                    if isHandwritingMode {
                        handwritingController.applyDefaultFingerDrawingPolicy()
                        isChromeVisible = true
                    }
                }
            } label: {
                Image(systemName: isHandwritingMode ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                    .foregroundStyle(isHandwritingMode ? theme.accentColor : Color.primary)
            }
            .help(isHandwritingMode ? "退出手写模式" : "手写批注")

            if model.isText {
                Button {
                    clearAnnotationInteraction()
                    if isLandscapeSidebarMode {
                        let shouldOpen = !isAnnotationsListPresented
                        withAnimation(.snappy(duration: 0.24)) {
                            closeAllSidebarPanels()
                            if shouldOpen && latestOuterWidth < 1240 {
                                isLeftLibrarySidebarPresented = false
                            }
                            isAnnotationsListPresented = shouldOpen
                        }
                    } else {
                        isAnnotationsListPresented = true
                    }
                } label: {
                    let active = isLandscapeSidebarMode && (isAnnotationsListPresented || noteEditorContext != nil)
                    Image(systemName: "highlighter")
                        .foregroundStyle(active ? theme.accentColor : Color.primary)
                }
                .help("标注与笔记")

                Button {
                    isSettingsPresented = true
                } label: {
                    Image(systemName: "textformat.size")
                }
                .help("阅读设置")
            } else {
                Button {
                    clearAnnotationInteraction()
                    if isLandscapeSidebarMode {
                        let shouldOpen = !isPDFAnnotationsListPresented
                        withAnimation(.snappy(duration: 0.24)) {
                            closeAllSidebarPanels()
                            if shouldOpen && latestOuterWidth < 1240 {
                                isLeftLibrarySidebarPresented = false
                            }
                            isPDFAnnotationsListPresented = shouldOpen
                        }
                    } else {
                        isPDFAnnotationsListPresented = true
                    }
                } label: {
                    let active = isLandscapeSidebarMode && (isPDFAnnotationsListPresented || pdfNoteEditorContext != nil)
                    Image(systemName: "highlighter")
                        .foregroundStyle(active ? theme.accentColor : Color.primary)
                }
                .help("PDF 标注与笔记")
            }
        }
    }

    private func installMacArrowKeyMonitor() {
        guard macKeyMonitor == nil else { return }
        macKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Never hijack arrow/space keys when typing in a text field, search bar, Markdown editor, or AI input.
            if let responder = NSApp.keyWindow?.firstResponder,
               responder is NSTextView || responder is NSTextField {
                return event
            }
            if isCapturingNoteScreenshot {
                if event.keyCode == 53 { // Escape
                    withAnimation(.snappy(duration: 0.18)) {
                        isCapturingNoteScreenshot = false
                    }
                    return nil
                }
                return event
            }
            guard !isSettingsPresented,
                  !isChaptersListPresented,
                  !isBibTeXSheetPresented,
                  !isPageJumpPresented,
                  !isPDFSearchFocused,
                  !isTextPaginating,
                  !hasAnnotationOverlay
            else {
                return event
            }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control])
            guard modifiers.isEmpty else { return event }

            switch event.keyCode {
            case 123: // Left Arrow
                stepPage(by: -1)
                return nil
            case 124: // Right Arrow
                stepPage(by: 1)
                return nil
            case 49: // Space
                guard !isHandwritingMode else { return event }
                stepPage(by: 1)
                return nil
            default:
                return event
            }
        }
    }

    private func removeMacArrowKeyMonitor() {
        if let monitor = macKeyMonitor {
            NSEvent.removeMonitor(monitor)
            macKeyMonitor = nil
        }
    }
    #endif

    private var pageCountAccessibilityLabel: String {
        if model.isTextPaginationIncomplete {
            let percent = Int((displayedProgress * 100).rounded())
            return "已读 \(percent)%，正在计算总页数"
        }
        let displayPage = (model.isText ? canonicalPage(forPagerSlot: pager.currentPage) : pager.currentPage) + 1
        let displayTotal = max(model.isText ? model.pageCount : pager.pageCount, 1)
        return canJumpToPage
            ? L10n.fmt("第 %lld 页，共 %lld 页，点击输入页码跳转", displayPage, displayTotal)
            : "第 \(displayPage) 页，共 \(displayTotal) 页"
    }

    private func chromeButton(
        systemName: String,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.inkColor)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ReaderIconButtonStyle())
        .accessibilityLabel(label)
    }

    private var pageWhisper: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Text(
                    model.isTextPaginationIncomplete
                        ? "\(Int((displayedProgress * 100).rounded()))%"
                        : (model.isText && isDualTextSpreadActive
                            ? {
                                let total = max(model.pageCount, 1)
                                let left = min(canonicalPage(forPagerSlot: pager.currentPage) + 1, total)
                                let right = min(left + 1, total)
                                return right > left ? "\(left)–\(right)" : "\(left)"
                            }()
                            : "\(pager.currentPage + 1)")
                )
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.60))
                    .padding(.trailing, 22)
                    .padding(.bottom, 12)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isChromeVisible.toggle()
        }
    }

    private func loadingState(title: LocalizedStringKey) -> some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.regular)
                .tint(theme.accentColor)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func errorState(message: String) -> some View {
        VStack(spacing: 15) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(theme.accentColor)
                .accessibilityHidden(true)

            Text("无法打开这本书")
                .font(.system(size: 22, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)

            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInkColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            Button("返回书库") {
                dismiss()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(theme.accentColor)
            .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyDocumentState: some View {
        VStack(spacing: 13) {
            Image(systemName: "text.alignleft")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(theme.secondaryInkColor)
                .accessibilityHidden(true)
            Text("这份文档没有可阅读的文字")
                .font(.system(size: 16, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var textLayoutTaskKey: TextLayoutTaskKey {
        TextLayoutTaskKey(
            bookID: book.id,
            contentRevision: model.contentRevision,
            canonicalLayout: canonicalTextLayout,
            typographyPreset: typographyPresetRawValue
        )
    }

    private func paginateTextIfNeeded() async {
        guard let canonicalTextLayout,
              model.isText,
              !model.isLoading,
              model.loadError == nil,
              model.cachedText != nil,
              canonicalTextLayout.size.width > 2,
              canonicalTextLayout.size.height > 2
        else {
            return
        }

        if model.contentRevision == 0 { return }

        // Only debounce when repaginating an already-open book (e.g. tapping font size +/-).
        // Initial opening should start immediately with zero artificial delay.
        let isRepaginating = model.pagination != nil
        isTextPaginating = true
        defer {
            if !Task.isCancelled {
                isTextPaginating = false
            }
        }

        if isRepaginating {
            clearAnnotationInteraction()
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
        }

        await model.paginateAsync(
            pageLayout: canonicalTextLayout,
            fontSize: typographyPreset.fontSize,
            lineSpacing: typographyPreset.lineSpacing,
            color: theme.inkPlatformColor,
            cache: library.textCache,
            onReady: { targetPage, _ in
                configurePagerWithoutAnimation(page: targetPage)
                // Re-enable user interaction as soon as Phase 1 pages are visible.
                isTextPaginating = false
                if model.hasReadableContent {
                    scheduleProgressSave()
                }
            },
            onBackgroundComplete: { fullPagination, key in
                if pager.isInteracting || hasAnnotationOverlay {
                    model.stageCompletedPagination(fullPagination, key: key)
                } else {
                    model.applyCompletedPagination(fullPagination, key: key)
                    let targetPage = fullPagination.pageIndex(containingCharacter: model.currentTextOffset)
                    configurePagerWithoutAnimation(page: targetPage)
                    if model.hasReadableContent {
                        scheduleProgressSave()
                    }
                }
            }
        )
    }

    private func applyPendingCompletedPagination() {
        guard !hasAnnotationOverlay,
              let targetPage = model.flushPendingCompletedPagination()
        else {
            return
        }
        configurePagerWithoutAnimation(page: targetPage)
        if model.hasReadableContent {
            scheduleProgressSave()
        }
    }

    private func configurePagerWithoutAnimation(page: Int) {
        let resolvedCount = model.isText ? pagerSlotCount(forCanonicalCount: model.pageCount) : model.pageCount
        let resolvedPage = model.isText ? pagerSlot(forCanonicalPage: page) : page
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pager.configure(
                pageCount: resolvedCount,
                page: resolvedPage,
                isReady: model.hasReadableContent
            )
        }
    }

    private func syncDualSpreadStateIfNeeded(metrics: ReaderMetrics) {
        let shouldBeDual = model.isText && metrics.isDualFullTextSpread
        guard shouldBeDual != isDualTextSpreadActive else { return }
        isDualTextSpreadActive = shouldBeDual
        clearAnnotationInteraction()
        if let pagination = model.pagination, pager.isReady {
            let targetCanonical = pagination.pageIndex(containingCharacter: model.currentTextOffset)
            configurePagerWithoutAnimation(page: targetCanonical)
        }
    }

    private func refreshCanonicalTextLayout(
        outerSize: CGSize,
        safeAreaInsets: EdgeInsets,
        duo: DuoLayoutContext
    ) {
        guard outerSize.width > 2, outerSize.height > 2 else { return }
        #if os(iOS)
        // Always derive canonical portrait layout from the physical window bounds (`duo.fullSize`)
        // rather than orientation-dependent `safeAreaInsets` (which shift between top/bottom in
        // portrait and leading/trailing in landscape), guaranteeing bit-for-bit identical
        // `canonicalTextLayout` and exact same total page count across Portrait & Landscape.
        let physicalSize = (duo.fullSize.width > 2 && duo.fullSize.height > 2)
            ? duo.fullSize
            : CGSize(
                width: outerSize.width + safeAreaInsets.leading + safeAreaInsets.trailing,
                height: outerSize.height + safeAreaInsets.top + safeAreaInsets.bottom
            )
        #else
        let physicalSize = CGSize(
            width: outerSize.width + safeAreaInsets.leading + safeAreaInsets.trailing,
            height: outerSize.height + safeAreaInsets.top + safeAreaInsets.bottom
        )
        #endif

        let desiredLayout = makeCanonicalLayout(
            physicalSize: physicalSize,
            isDuoDevice: duo.isDuoDevice
        )
        if let existing = canonicalTextLayout {
            if abs(existing.size.width - desiredLayout.size.width) > 4 ||
                abs(existing.size.height - desiredLayout.size.height) > 4 {
                canonicalTextLayout = desiredLayout
            }
        } else {
            canonicalTextLayout = desiredLayout
        }
    }

    /// Strictly orientation-invariant canonical portrait page computed solely from `(shortSide, longSide)`.
    /// Guarantees the exact same total page count and identical line breaks across portrait,
    /// landscape split-single-page, and landscape dual-full-pages modes with zero repagination on rotation.
    private func makeCanonicalLayout(physicalSize: CGSize, isDuoDevice: Bool = false) -> TextPageLayout {
        let shortSide = min(physicalSize.width, physicalSize.height)
        let longSide = max(physicalSize.width, physicalSize.height)

        #if os(iOS)
        // Orientation-invariant vertical chrome budget (never depends on live rotation insets).
        let verticalBudget: CGFloat = {
            if isDuoDevice {
                return longSide < 720 ? 96 : 100
            }
            if shortSide >= 680 {
                // iPad: safeTop(24) + safeBottom(20) + topBar(82) + bottomBar(76)
                return 202
            }
            // Regular iPhone: safeTop + safeBottom + topBar + bottomBar above page-number pill
            return longSide < 720 ? 186 : 224
        }()
        #else
        let verticalBudget: CGFloat = longSide < 520 ? 92 : 178
        #endif
        let portraitContentHeight = max(120, longSide - verticalBudget)
        let portraitInset = min(max(shortSide * 0.065, 24), 76)
        let portraitWidth = min(max(1, shortSide - portraitInset * 2), 680)

        return TextPageLayout(
            size: CGSize(
                width: portraitWidth.rounded(.down),
                height: portraitContentHeight.rounded(.down)
            ),
            columnCount: 1
        )
    }

    private func handlePageCommitted(_ slot: Int) {
        guard pager.isReady else { return }
        if model.isText {
            model.updateTextOffset(forPage: canonicalPage(forPagerSlot: slot))
        }
        scheduleProgressSave()
    }

    private func scheduleProgressSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            saveProgress()
        }
    }

    private func saveProgress() {
        guard pager.isReady, pager.pageCount > 0 else { return }
        var zoom: Double = 1.0
        var panX: Double = 0.0
        var panY: Double = 0.0
        if !model.isText, pdfViewport.isZoomed {
            zoom = Double(pdfViewport.scale)
            if let latestReaderMetrics {
                let base = pdfPagePlacement(at: pager.currentPage, metrics: latestReaderMetrics, applyViewport: false)
                let norm = pdfViewport.normalizedPan(for: base.baseSize)
                panX = norm.x
                panY = norm.y
            }
        }
        let savedPageIndex = model.isText ? canonicalPage(forPagerSlot: pager.currentPage) : pager.currentPage
        library.updateProgress(
            bookID: book.id,
            pageIndex: savedPageIndex,
            characterOffset: model.isText ? model.currentTextOffset : 0,
            fraction: displayedProgress,
            pdfZoomScale: zoom,
            pdfPanX: panX,
            pdfPanY: panY
        )
    }
}

private struct TextPageHitTarget {
    let pageIndex: Int
    let renderLayout: TextPageLayout
    let canvasOrigin: CGPoint
}

private struct JumpOrigin: Equatable {
    let pageIndex: Int
    let characterOffset: Int
}

private struct NoteEditorContext: Identifiable {
    let id = UUID()
    let existingAnnotationID: UUID?
    let range: TextRange
    let quote: String
    let initialNote: String?
    let color: AnnotationColor
    let style: AnnotationStyle
}

private struct PDFNoteEditorContext: Identifiable {
    let id = UUID()
    let existingAnnotationID: UUID?
    let pageIndex: Int
    let rects: [NormalizedRect]
    let quote: String
    let initialNote: String?
    let color: AnnotationColor
    let style: AnnotationStyle
}

private struct PDFPagePlacement {
    let canonicalSize: CGSize
    let baseSize: CGSize
    let fittedSize: CGSize
    let center: CGPoint
    let origin: CGPoint
}

private struct ReaderMetrics {
    let size: CGSize
    let fullWindowSize: CGSize
    let isDuoRailActive: Bool
    let isTopBarBesideStatus: Bool
    let hasDockedSidePanel: Bool
    let textLandscapeLayout: TextLandscapeLayoutMode

    init(
        size: CGSize,
        fullWindowSize: CGSize? = nil,
        isDuoRailActive: Bool = false,
        isTopBarBesideStatus: Bool = false,
        hasDockedSidePanel: Bool = false,
        textLandscapeLayout: TextLandscapeLayoutMode = .splitSinglePage
    ) {
        self.size = size
        self.fullWindowSize = fullWindowSize ?? size
        self.isDuoRailActive = isDuoRailActive
        self.isTopBarBesideStatus = isTopBarBesideStatus
        self.hasDockedSidePanel = hasDockedSidePanel
        self.textLandscapeLayout = textLandscapeLayout
    }

    var isDuoDevice: Bool {
        isDuoRailActive || isTopBarBesideStatus
    }

    var isDualFullTextSpread: Bool {
        usesTwoColumns && textLandscapeLayout == .dualFullPages
    }

    var isLandscape: Bool {
        fullWindowSize.width > fullWindowSize.height
    }

    var isCompactHeight: Bool {
        size.height < 520
    }

    var isShortPortrait: Bool {
        size.height < 720 && size.height >= size.width
    }

    var isSleekChrome: Bool {
        isCompactHeight || isDuoRailActive || isShortPortrait
    }

    var isNarrowPhone: Bool {
        size.width < 520
    }

    var contentTop: CGFloat {
        #if os(macOS)
        return isCompactHeight ? 12 : 16
        #else
        if isCompactHeight { return 46 }
        if isTopBarBesideStatus { return 78 }
        if isShortPortrait { return 58 }
        if isDuoRailActive { return 60 }
        return isNarrowPhone ? 68 : 82
        #endif
    }

    var contentBottom: CGFloat {
        if isDuoDevice {
            return 12
        }
        #if os(macOS)
        return isCompactHeight ? 58 : 74
        #else
        if isCompactHeight { return 56 }
        return isNarrowPhone ? 64 : 76
        #endif
    }

    var contentHeight: CGFloat {
        max(80, size.height - contentTop - contentBottom)
    }

    var horizontalInset: CGFloat {
        if isCompactHeight && usesTwoColumns {
            return 8
        }
        if isNarrowPhone {
            return min(max(size.width * 0.05, 18), 24)
        }
        let proportional = size.width * 0.065
        return min(max(proportional, 24), 76)
    }

    var usesTwoColumns: Bool {
        !hasDockedSidePanel
            && fullWindowSize.width > fullWindowSize.height
            && fullWindowSize.width >= 600
            && size.width >= 540
    }

    var txtContentTop: CGFloat {
        if usesTwoColumns {
            if isCompactHeight { return 52 }
            if isDuoRailActive { return 58 }
            return 70
        }
        return contentTop
    }

    var txtContentBottom: CGFloat {
        if isDuoDevice {
            return 10
        }
        return contentBottom
    }

    var txtContentHeight: CGFloat {
        max(80, size.height - txtContentTop - txtContentBottom)
    }

    var txtHorizontalInset: CGFloat {
        if usesTwoColumns {
            if isCompactHeight {
                return 8
            }
            return min(max(size.width * 0.024, 14), 28)
        }
        return horizontalInset
    }

    func renderTextLayout(canonical: TextPageLayout) -> TextPageLayout {
        let availableWidth = max(1, size.width - txtHorizontalInset * 2)
        if usesTwoColumns && textLandscapeLayout == .splitSinglePage {
            let pageWidth = min(availableWidth, 1360)
            let gutter: CGFloat = (isDuoRailActive && !isCompactHeight)
                ? max(36, min(44, availableWidth * 0.05))
                : (isCompactHeight ? min(24, max(16, availableWidth * 0.03)) : min(30, max(16, availableWidth * 0.03)))
            return TextPageLayout(
                size: CGSize(width: pageWidth, height: txtContentHeight),
                columnCount: 2,
                gutter: gutter
            )
        } else {
            return TextPageLayout(
                size: CGSize(
                    width: min(canonical.size.width, availableWidth),
                    height: txtContentHeight
                ),
                columnCount: 1
            )
        }
    }

    var dualFullPageGutter: CGFloat {
        if isDuoRailActive && !isCompactHeight {
            return max(36, min(44, size.width * 0.05))
        }
        if isCompactHeight {
            return min(24, max(16, size.width * 0.03))
        }
        return min(34, max(20, size.width * 0.032))
    }

    func dualFullPortraitPageSize() -> CGSize {
        let availableWidth = max(1, size.width - txtHorizontalInset * 2)
        let spreadWidth = min(availableWidth, 1360)
        let slotW = max(1, (spreadWidth - dualFullPageGutter) * 0.5)
        return CGSize(
            width: slotW.rounded(.down),
            height: txtContentHeight.rounded(.down)
        )
    }

    func dualFullPortraitPlacement(canonical: TextPageLayout) -> (pageLayout: TextPageLayout, leftOrigin: CGPoint, rightOrigin: CGPoint) {
        let availableWidth = max(1, size.width - txtHorizontalInset * 2)
        let spreadWidth = min(availableWidth, 1360)
        let gutter = dualFullPageGutter
        let slotW = max(1, (spreadWidth - gutter) * 0.5)
        let pageLayout = TextPageLayout(
            size: CGSize(width: slotW, height: txtContentHeight),
            columnCount: 1,
            fillsVerticalHeight: true
        )
        let spreadLeft = (size.width - spreadWidth) * 0.5
        let leftX = spreadLeft
        let rightX = spreadLeft + slotW + gutter
        return (
            pageLayout: pageLayout,
            leftOrigin: CGPoint(x: leftX, y: txtContentTop),
            rightOrigin: CGPoint(x: rightX, y: txtContentTop)
        )
    }

    var pdfHorizontalInset: CGFloat {
        min(max(size.width * 0.035, 16), 44)
    }

    var chromeTopClearance: CGFloat {
        contentTop
    }

    var chromeBottomClearance: CGFloat {
        contentBottom
    }
}

private struct TextLayoutTaskKey: Hashable {
    let bookID: UUID
    let contentRevision: Int
    let canonicalLayout: TextPageLayout?
    let typographyPreset: String
}

private struct PageJumpPopoverView: View {
    let currentPage: Int
    let pageCount: Int
    let theme: ReaderTheme
    let onJump: (Int) -> Void

    @State private var inputText: String = ""
    @State private var sliderValue: Double
    @State private var showOutOfRangeHint = false
    @FocusState private var isInputFocused: Bool

    init(currentPage: Int, pageCount: Int, theme: ReaderTheme, onJump: @escaping (Int) -> Void) {
        self.currentPage = currentPage
        self.pageCount = max(1, pageCount)
        self.theme = theme
        self.onJump = onJump
        _sliderValue = State(initialValue: Double(min(max(currentPage, 1), max(1, pageCount))))
    }

    private var parsedPage: Int? {
        let digits = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !digits.isEmpty, let value = Int(digits) else { return nil }
        return value
    }

    private var isInputValid: Bool {
        guard let value = parsedPage else { return false }
        return value >= 1 && value <= pageCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("跳转到指定页")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                Spacer()
                Text("1 – \(pageCount)")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondaryInkColor)
            }

            HStack(spacing: 8) {
                TextField("页码（当前 \(currentPage)）", text: $inputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.inkColor)
                    .focused($isInputFocused)
                    #if canImport(UIKit)
                    .keyboardType(.numberPad)
                    #endif
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(theme.inkColor.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                showOutOfRangeHint
                                    ? Color.red.opacity(0.65)
                                    : theme.inkColor.opacity(0.12),
                                lineWidth: 0.8
                            )
                    )
                    .onChange(of: inputText) { _, newValue in
                        let filtered = newValue.filter(\.isNumber)
                        if filtered != newValue {
                            inputText = filtered
                        }
                        if let n = Int(filtered), n >= 1, n <= pageCount {
                            sliderValue = Double(n)
                            showOutOfRangeHint = false
                        } else if filtered.isEmpty {
                            showOutOfRangeHint = false
                        }
                    }
                    .onSubmit {
                        submit()
                    }

                Button {
                    submit()
                } label: {
                    Text("跳转")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(theme.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(inputText.isEmpty && Int(sliderValue.rounded()) == currentPage)
                .opacity((inputText.isEmpty && Int(sliderValue.rounded()) == currentPage) ? 0.45 : 1)
            }

            if showOutOfRangeHint {
                Text("请输入 1 到 \(pageCount) 之间的页码")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.red.opacity(0.85))
            }

            if pageCount > 1 {
                VStack(spacing: 4) {
                    Slider(
                        value: $sliderValue,
                        in: 1...Double(pageCount),
                        step: 1
                    )
                    .tint(theme.accentColor)
                    .onChange(of: sliderValue) { _, newVal in
                        let page = Int(newVal.rounded())
                        if parsedPage != page {
                            inputText = "\(page)"
                        }
                        showOutOfRangeHint = false
                    }

                    HStack {
                        Button("首页") {
                            onJump(1)
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                        .buttonStyle(.plain)

                        Spacer()

                        Button("末页") {
                            onJump(pageCount)
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 248)
        .background(theme.pageColor)
        .presentationCompactAdaptation(.popover)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isInputFocused = true
            }
        }
    }

    private func submit() {
        if let value = parsedPage {
            guard value >= 1 && value <= pageCount else {
                showOutOfRangeHint = true
                return
            }
            onJump(value)
        } else {
            let sliderPage = Int(sliderValue.rounded())
            if sliderPage >= 1 && sliderPage <= pageCount {
                onJump(sliderPage)
            }
        }
    }
}

private enum BindNoteTarget: Identifiable {
    case wholeBook
    case txtAnnotation(TextAnnotation)
    case txtSelection(range: TextRange, quote: String)
    case pdfAnnotation(PDFAnnotationItem)
    case pdfSelection(PDFActiveSelection)

    var id: String {
        switch self {
        case .wholeBook: "wholeBook"
        case .txtAnnotation(let a): "txtAnn-\(a.id.uuidString)"
        case .txtSelection(let r, _): "txtSel-\(r.location)-\(r.length)"
        case .pdfAnnotation(let p): "pdfAnn-\(p.id.uuidString)"
        case .pdfSelection(let s): "pdfSel-\(s.pageIndex)-\(s.quote.hashValue)"
        }
    }
}

private struct ReaderIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.48 : 1)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}
