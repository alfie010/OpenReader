import SwiftUI

struct ReaderView: View {
    let book: ReaderBook

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(ReaderSettingsKeys.fontSize) private var fontSize: Double = 19
    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue
    @AppStorage(ReaderSettingsKeys.lineSpacing) private var lineSpacingRawValue: String = ReaderLineSpacing.normal.rawValue

    @State private var model: ReaderModel
    @State private var pager = PagerController()
    @State private var isChromeVisible = true
    @State private var isSettingsPresented = false
    @State private var isTextPaginating = false
    @State private var canonicalTextLayout: TextPageLayout?
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var isKeyboardFocused: Bool

    init(book: ReaderBook) {
        self.book = book
        _model = State(initialValue: ReaderModel(book: book))
    }

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private var lineSpacing: ReaderLineSpacing {
        ReaderLineSpacing(rawValue: lineSpacingRawValue) ?? .normal
    }

    var body: some View {
        GeometryReader { proxy in
            let metrics = ReaderMetrics(size: proxy.size)

            ZStack {
                readerBackground

                readerContent(metrics: metrics)

                chrome(compact: metrics.isCompactHeight)

                if !isChromeVisible {
                    pageWhisper
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .focusable()
            .focused($isKeyboardFocused)
            .onKeyPress(.leftArrow) {
                guard !isTextPaginating else { return .handled }
                pager.requestPrevious()
                return .handled
            }
            .onKeyPress(.rightArrow) {
                guard !isTextPaginating else { return .handled }
                pager.requestNext()
                return .handled
            }
            .onKeyPress(.space) {
                guard !isTextPaginating else { return .handled }
                pager.requestNext()
                return .handled
            }
            .onKeyPress(.escape) {
                dismiss()
                return .handled
            }
            .task(id: book.id) {
                await model.load(from: library.fileURL(for: book))
                if model.loadError == nil {
                    library.markOpened(book.id)
                    if !model.isText {
                        pager.configure(
                            pageCount: model.pageCount,
                            page: model.restoredPDFPage(),
                            isReady: model.hasReadableContent
                        )
                    }
                }
                isKeyboardFocused = true
            }
            .task(id: textLayoutTaskKey) {
                await paginateTextIfNeeded()
            }
            .onChange(of: proxy.size, initial: true) { _, newSize in
                guard newSize.width > 2, newSize.height > 2 else { return }
                if canonicalTextLayout == nil {
                    canonicalTextLayout = makeCanonicalLayout(
                        metrics: ReaderMetrics(size: newSize)
                    )
                }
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
                if !presented {
                    isKeyboardFocused = true
                }
            }
            .onAppear {
                isKeyboardFocused = true
            }
            .onDisappear {
                saveTask?.cancel()
                saveProgress()
            }
        }
        .background(theme.pageColor.ignoresSafeArea())
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .readerHiddenNavigationBar()
        .sheet(isPresented: $isSettingsPresented) {
            ReaderSettingsView()
                .readerSettingsSheetPresentation()
        }
    }

    private var readerBackground: some View {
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
        .ignoresSafeArea()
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
                isInteractionEnabled: !isTextPaginating,
                tapTopInset: metrics.chromeTopClearance,
                tapBottomInset: metrics.chromeBottomClearance,
                onCenterTap: toggleChrome,
                onPageCommitted: handlePageCommitted
            ) { pageIndex in
                textPage(at: pageIndex, metrics: metrics)
            }
        }
    }

    @ViewBuilder
    private func textPage(at pageIndex: Int, metrics: ReaderMetrics) -> some View {
        if let pagination = model.pagination,
           let canonicalTextLayout {
            let renderLayout = metrics.renderTextLayout(canonical: canonicalTextLayout)

            ZStack {
                TextPageCanvas(
                    pagination: pagination,
                    pageIndex: pageIndex,
                    renderLayout: renderLayout
                )
                .frame(
                    width: renderLayout.size.width,
                    height: renderLayout.size.height
                )
                .clipped()
                .position(
                    x: metrics.size.width / 2,
                    y: metrics.contentTop + renderLayout.size.height / 2
                )
            }
            .frame(width: metrics.size.width, height: metrics.size.height)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func pdfContent(metrics: ReaderMetrics) -> some View {
        if let renderer = model.pdfRenderer, model.hasReadableContent {
            InteractivePager(
                controller: pager,
                isInteractionEnabled: true,
                tapTopInset: metrics.chromeTopClearance,
                tapBottomInset: metrics.chromeBottomClearance,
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

    private func pdfPage(
        at pageIndex: Int,
        renderer: PDFDocumentRenderer,
        metrics: ReaderMetrics
    ) -> some View {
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
        let fitted = PageGeometry.fittedSize(aspectRatio: aspect, in: available)

        return ZStack {
            PDFPageView(
                renderer: renderer,
                pageIndex: pageIndex,
                displaySize: fitted
            )
            .position(
                x: metrics.size.width / 2,
                y: metrics.contentTop + metrics.contentHeight / 2
            )
        }
        .frame(width: metrics.size.width, height: metrics.size.height)
    }

    private func chrome(compact: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(compact: compact)
                .padding(.horizontal, compact ? 10 : 14)
                .padding(.top, compact ? 2 : 6)

            Spacer(minLength: compact ? 0 : 12)

            bottomBar(compact: compact)
                .padding(.bottom, compact ? 2 : 8)
        }
        .opacity(isChromeVisible ? 1 : 0)
        .offset(y: isChromeVisible ? 0 : 8)
        .allowsHitTesting(isChromeVisible)
        .animation(.easeInOut(duration: 0.2), value: isChromeVisible)
    }

    private func topBar(compact: Bool) -> some View {
        HStack(spacing: 0) {
            chromeButton(systemName: "chevron.left", label: "返回书库") {
                dismiss()
            }
            .frame(width: 44, height: 44)

            Spacer(minLength: 8)

            Text(book.title)
                .font(.system(size: 15, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            if model.isText {
                chromeButton(systemName: "textformat.size", label: "阅读设置") {
                    isSettingsPresented = true
                }
                .frame(width: 44, height: 44)
            } else {
                Color.clear
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: compact ? 44 : 54)
        .frame(maxWidth: 760)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(theme.pageColor.opacity(0.42))
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(theme.inkColor.opacity(0.09), lineWidth: 0.7)
        }
        .shadow(color: .black.opacity(theme == .night ? 0.28 : 0.08), radius: 18, x: 0, y: 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func bottomBar(compact: Bool) -> some View {
        if pager.isReady {
            HStack(spacing: 2) {
                chromeButton(systemName: "chevron.left", label: "上一页") {
                    pager.requestPrevious()
                }
                .disabled(pager.isFirstPage || isTextPaginating)
                .opacity((pager.isFirstPage || isTextPaginating) ? 0.28 : 1)
                .frame(width: 44, height: 44)

                VStack(spacing: 6) {
                    Text("\(pager.currentPage + 1) / \(max(pager.pageCount, 1))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkColor.opacity(0.86))

                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.inkColor.opacity(0.11))

                            Capsule()
                                .fill(theme.accentColor)
                                .frame(width: proxy.size.width * displayedProgress)
                        }
                    }
                    .frame(width: 86, height: 2)
                }
                .frame(minWidth: 96)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("第 \(pager.currentPage + 1) 页，共 \(pager.pageCount) 页")

                chromeButton(systemName: "chevron.right", label: "下一页") {
                    pager.requestNext()
                }
                .disabled(pager.isLastPage || isTextPaginating)
                .opacity((pager.isLastPage || isTextPaginating) ? 0.28 : 1)
                .frame(width: 44, height: 44)
            }
            .padding(.horizontal, 6)
            .frame(height: compact ? 44 : 56)
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(theme.pageColor.opacity(0.42))
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(theme.inkColor.opacity(0.09), lineWidth: 0.7)
            }
            .shadow(color: .black.opacity(theme == .night ? 0.28 : 0.08), radius: 18, x: 0, y: 8)
        }
    }

    private var displayedProgress: Double {
        guard pager.pageCount > 1 else { return 1 }
        return min(max(Double(pager.currentPage) / Double(pager.pageCount - 1), 0), 1)
    }

    private func chromeButton(
        systemName: String,
        label: String,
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
                Text("\(pager.currentPage + 1)")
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

    private func loadingState(title: String) -> some View {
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
            fontSize: fontSize,
            lineSpacing: lineSpacingRawValue
        )
    }

    private func paginateTextIfNeeded() async {
        guard let canonicalTextLayout,
              model.isText,
              !model.isLoading,
              model.loadError == nil,
              model.text != nil,
              canonicalTextLayout.size.width > 2,
              canonicalTextLayout.size.height > 2
        else {
            return
        }

        if model.contentRevision == 0 { return }

        isTextPaginating = true
        defer {
            if !Task.isCancelled {
                isTextPaginating = false
            }
        }

        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }

        let spacing = (fontSize * lineSpacing.factor).rounded()
        guard let targetPage = await model.paginateAsync(
            pageLayout: canonicalTextLayout,
            fontSize: fontSize,
            lineSpacing: spacing,
            color: theme.inkPlatformColor
        ) else {
            return
        }

        guard !Task.isCancelled else { return }

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pager.configure(
                pageCount: model.pageCount,
                page: targetPage,
                isReady: model.hasReadableContent
            )
        }
        if model.hasReadableContent {
            scheduleProgressSave()
        }
    }

    /// A fixed logical page. The page count and text ranges never change when
    /// the device rotates; only the rendering splits the same page into columns.
    private func makeCanonicalLayout(metrics: ReaderMetrics) -> TextPageLayout {
        if metrics.usesTwoColumns {
            let availableWidth = max(1, metrics.size.width - metrics.horizontalInset * 2)
            let pageWidth = min(availableWidth, 1200)
            let columnWidth = max(120, (pageWidth - 36) / 2)
            let height = min(metrics.contentHeight * 2, 1080)
            return TextPageLayout(
                size: CGSize(width: columnWidth, height: height),
                columnCount: 1
            )
        } else {
            let width = min(
                max(1, metrics.size.width - metrics.horizontalInset * 2),
                680
            )
            let shortSide = min(metrics.size.width, metrics.size.height)
            let landscapeChrome: CGFloat = shortSide < 520 ? 118 : 200
            let estimatedLandscapeColumnHeight = max(180, shortSide - landscapeChrome)
            let height = min(metrics.contentHeight, 2 * estimatedLandscapeColumnHeight)
            return TextPageLayout(
                size: CGSize(width: width, height: height),
                columnCount: 1
            )
        }
    }

    private func handlePageCommitted(_ page: Int) {
        guard pager.isReady else { return }
        if model.isText {
            model.updateTextOffset(forPage: page)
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
        library.updateProgress(
            bookID: book.id,
            pageIndex: pager.currentPage,
            characterOffset: model.isText ? model.currentTextOffset : 0,
            fraction: model.progress(forPage: pager.currentPage)
        )
    }
}

private struct ReaderMetrics {
    let size: CGSize

    init(size: CGSize) {
        self.size = size
    }

    var isCompactHeight: Bool {
        size.height < 520
    }

    var contentTop: CGFloat {
        isCompactHeight ? 46 : 82
    }

    var contentBottom: CGFloat {
        isCompactHeight ? 46 : 96
    }

    var contentHeight: CGFloat {
        max(80, size.height - contentTop - contentBottom)
    }

    var horizontalInset: CGFloat {
        if isCompactHeight && usesTwoColumns {
            return 8
        }
        let proportional = size.width * 0.065
        return min(max(proportional, 24), 76)
    }

    var usesTwoColumns: Bool {
        size.width > size.height && size.width >= 600
    }

    func renderTextLayout(canonical: TextPageLayout) -> TextPageLayout {
        if usesTwoColumns {
            let availableWidth = max(1, size.width - horizontalInset * 2)
            let preferredWidth = canonical.columnWidth * 2 + 36
            let pageWidth = preferredWidth <= availableWidth
                ? preferredWidth
                : availableWidth
            return TextPageLayout(
                size: CGSize(width: pageWidth, height: contentHeight),
                columnCount: 2,
                gutter: 36
            )
        } else {
            return TextPageLayout(
                size: canonical.size,
                columnCount: 1
            )
        }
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
    let fontSize: Double
    let lineSpacing: String
}

private struct ReaderIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.48 : 1)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}
