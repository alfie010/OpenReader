import SwiftUI

/// Standalone full-screen handwritable notebook view, opened directly from Library or from a floating note.
struct NotebookEditorView: View {
    let notebookID: UUID
    var onSelectBook: ((ReaderBook) -> Void)? = nil
    var onSelectNotebook: ((UUID) -> Void)? = nil
    var onSelectFeed: ((UUID) -> Void)? = nil

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue

    @State private var pageIndex = 0
    @State private var inputMode: NotebookInputMode = .handwriting
    @State private var toolController = HandwritingToolController()
    @State private var viewport = NotebookViewportState()
    @State private var latestStageSize: CGSize = CGSize(width: 756, height: 1100)
    @State private var latestPageSize: CGSize = CGSize(width: 700, height: 933)
    @State private var isShowingPaperPicker = false
    @State private var isShowingImageInsertPopover = false
    @State private var isShowingLibrarySidebar = false
    @State private var isImageFileImporterPresented = false
    @State private var isPhotosPickerPresented = false
    @State private var isRenaming = false
    @State private var renameDraft = ""

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private var notebook: ReaderNotebook? {
        let _ = library.notebookStore.revision
        return library.notebookStore.notebook(id: notebookID)
    }

    private var linkedBooks: [ReaderBook] {
        library.booksLinked(to: notebookID)
    }

    var body: some View {
        DuoAdaptiveShell(
            background: { theme.backgroundColor },
            content: { duo in
        GeometryReader { outerProxy in
            let fullSize = outerProxy.size
            let isLandscapeSidebar = fullSize.width > fullSize.height && fullSize.width >= 760
            let leftSidebarWidth: CGFloat = min(max(fullSize.width * 0.25, 250), 300)

            HStack(spacing: 0) {
                if isShowingLibrarySidebar && isLandscapeSidebar {
                    ReaderLibrarySidebarView(
                        currentBookID: nil,
                        currentNotebookID: notebookID,
                        theme: theme,
                        onSelectBook: { target in
                            withAnimation(.snappy(duration: 0.22)) {
                                isShowingLibrarySidebar = false
                            }
                            onSelectBook?(target)
                        },
                        onSelectNotebook: { targetID in
                            if targetID != notebookID {
                                onSelectNotebook?(targetID)
                            }
                            withAnimation(.snappy(duration: 0.22)) {
                                isShowingLibrarySidebar = false
                            }
                        },
                        onSelectFeed: { targetFeedID in
                            withAnimation(.snappy(duration: 0.22)) {
                                isShowingLibrarySidebar = false
                            }
                            onSelectFeed?(targetFeedID)
                        },
                        onClose: {
                            withAnimation(.snappy(duration: 0.22)) {
                                isShowingLibrarySidebar = false
                            }
                        }
                    )
                    .frame(width: leftSidebarWidth)
                    .padding(.leading, 12)
                    .padding(.vertical, 12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                ZStack {
                    theme.backgroundColor.ignoresSafeArea()

                    if let notebook {
                        let clampedPageIndex = min(pageIndex, max(0, notebook.pageCount - 1))
                        let isCompactHeight = fullSize.height < 520
                        let contentWidth = (isShowingLibrarySidebar && isLandscapeSidebar)
                            ? max(320, fullSize.width - leftSidebarWidth - 12)
                            : fullSize.width
                        let isTwoRowTopBar = contentWidth < 540 && !isCompactHeight && !duo.isActive && !duo.isTopBarBesideStatus

                        if inputMode == .handwriting {
                            GeometryReader { stageProxy in
                                let stageSize = stageProxy.size
                                let topInset: CGFloat = duo.isTopBarBesideStatus
                                    ? 72
                                    : (isTwoRowTopBar ? 94 : (isCompactHeight ? 46 : (duo.isActive ? 54 : 64)))
                                let bottomInset: CGFloat = isCompactHeight ? 56 : (duo.isActive ? 68 : 76)
                                let sideInset: CGFloat = (duo.isActive || isCompactHeight || isTwoRowTopBar) ? 14 : 24
                                let availW = max(220, stageSize.width - sideInset * 2)
                                let availH = max(200, stageSize.height - topInset - bottomInset)
                                let fitted = fittedPageSize(maxWidth: availW, maxHeight: availH)

                                NotebookPageCanvasView(
                                    notebookID: notebook.id,
                                    pageIndex: clampedPageIndex,
                                    paperTemplate: notebook.paperTemplate,
                                    paperTone: notebook.paperTone,
                                    store: library.notebookStore,
                                    toolController: toolController,
                                    viewport: viewport,
                                    basePageSize: fitted,
                                    stageBackgroundColor: theme.backgroundColor,
                                    showsPaperCardChrome: true,
                                    resetPillBottomPadding: isCompactHeight ? 54 : (duo.isActive ? 64 : 74),
                                    interactive: true
                                )
                                .frame(width: stageSize.width, height: stageSize.height)
                                .onChange(of: stageSize, initial: true) { _, newStage in
                                    latestStageSize = newStage
                                }
                                .onChange(of: fitted, initial: true) { _, newSize in
                                    latestPageSize = newSize
                                }
                            }
                            .zIndex(0)
                        } else {
                            NotebookMarkdownEditorView(
                                notebookID: notebook.id,
                                pageIndex: clampedPageIndex,
                                paperTemplate: notebook.paperTemplate,
                                paperTone: notebook.paperTone,
                                store: library.notebookStore,
                                toolController: toolController,
                                viewport: viewport,
                                theme: theme,
                                isCompactContainer: isCompactHeight || isTwoRowTopBar,
                                onCanvasMetricsChange: { stage, page in
                                    latestStageSize = stage
                                    latestPageSize = page
                                }
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(
                                        theme.inkColor.opacity(theme == .night ? 0.16 : 0.10),
                                        lineWidth: 0.8
                                    )
                            }
                            .shadow(
                                color: Color.black.opacity(theme == .night ? 0.42 : 0.10),
                                radius: 18,
                                y: 8
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.top, duo.isTopBarBesideStatus ? 68 : (isTwoRowTopBar ? 88 : (isCompactHeight ? 44 : (duo.isActive ? 48 : 58))))
                            .padding(.horizontal, (duo.isActive || isCompactHeight || isTwoRowTopBar) ? 10 : 16)
                            .padding(.bottom, isCompactHeight ? 56 : (duo.isActive ? 66 : 76))
                            .zIndex(0)
                        }

                        // Floating top & bottom chrome (handwriting toolbar stays active in split Markdown mode too)
                        VStack {
                            topBar(
                                for: notebook,
                                availableWidth: duo.isTopBarBesideStatus ? max(320, contentWidth - duo.topBarTrailingClearance) : contentWidth,
                                isCompactHeight: isCompactHeight,
                                isDuoRailActive: duo.isActive,
                                isBesideStatus: duo.isTopBarBesideStatus
                            )
                            .padding(.trailing, duo.isTopBarBesideStatus ? max(0, duo.topBarTrailingClearance - 16) : 0)
                            Spacer()
                            bottomBar(for: notebook)
                        }
                        .padding(.horizontal, (duo.isActive || isCompactHeight || isTwoRowTopBar) ? 10 : 16)
                        .padding(.top, duo.isTopBarBesideStatus ? duo.topBarTopPadding(barHeight: 34, fallback: 10) : ((duo.isActive || isCompactHeight) ? 6 : 10))
                        .padding(.bottom, (duo.isActive || isCompactHeight || duo.isTopBarBesideStatus) ? 10 : 14)
                        .zIndex(2)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "note.text")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(theme.secondaryInkColor)
                            Text("该笔记已被删除")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor)
                            Button("返回书库") { dismiss() }
                                .buttonStyle(.borderedProminent)
                        }
                    }

                    // Portrait left library drawer
                    if isShowingLibrarySidebar && !isLandscapeSidebar {
                        Color.black.opacity(0.24)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.snappy(duration: 0.22)) {
                                    isShowingLibrarySidebar = false
                                }
                            }
                            .zIndex(15)

                        HStack(spacing: 0) {
                            ReaderLibrarySidebarView(
                                currentBookID: nil,
                                currentNotebookID: notebookID,
                                theme: theme,
                                onSelectBook: { target in
                                    isShowingLibrarySidebar = false
                                    onSelectBook?(target)
                                },
                                onSelectNotebook: { targetID in
                                    isShowingLibrarySidebar = false
                                    if targetID != notebookID {
                                        onSelectNotebook?(targetID)
                                    }
                                },
                                onSelectFeed: { targetFeedID in
                                    isShowingLibrarySidebar = false
                                    onSelectFeed?(targetFeedID)
                                },
                                onClose: {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        isShowingLibrarySidebar = false
                                    }
                                }
                            )
                            .frame(width: min(300, fullSize.width * 0.78))
                            .padding(.leading, 10)
                            .padding(.top, duo.isTopBarBesideStatus ? 20 : 10)
                            .padding(.bottom, 10)

                            Spacer()
                        }
                        .transition(.move(edge: .leading))
                        .zIndex(16)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
            },
            rightRail: { _ in
                duoNotebookRightRail
            }
        )
        .background(theme.backgroundColor.ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: inputMode == .handwriting ? .all : [])
        .focusEffectDisabled()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #else
        .navigationBarBackButtonHidden(true)
        #endif
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .macWindowToolbarTheme(backgroundColor: theme.backgroundColor, colorScheme: theme.preferredColorScheme)
        .onAppear {
            toolController.applyDefaultFingerDrawingPolicy()
            library.notebookStore.markOpened(notebookID)
            syncInitialInputMode(for: notebookID, page: pageIndex)
        }
        .onChange(of: notebookID) { _, newID in
            pageIndex = 0
            viewport.reset()
            library.notebookStore.markOpened(newID)
            syncInitialInputMode(for: newID, page: 0)
        }
        .onChange(of: pageIndex) { _, _ in
            viewport.reset()
        }
        .alert("重命名笔记", isPresented: $isRenaming) {
            TextField("笔记名称", text: $renameDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                library.notebookStore.renameNotebook(notebookID, title: renameDraft)
            }
        }
        .notebookImagePickerHost(
            notebookID: notebookID,
            pageIndex: min(pageIndex, max(0, (notebook?.pageCount ?? 1) - 1)),
            store: library.notebookStore,
            isFileImporterPresented: $isImageFileImporterPresented,
            isPhotosPickerPresented: $isPhotosPickerPresented
        )
    }

    // MARK: - Top Bar

    private func topBar(
        for notebook: ReaderNotebook,
        availableWidth: CGFloat,
        isCompactHeight: Bool = false,
        isDuoRailActive: Bool = false,
        isBesideStatus: Bool = false
    ) -> some View {
        let isPhoneBar = availableWidth < 540 && !isCompactHeight && !isDuoRailActive && !isBesideStatus
        let isWideBar = availableWidth >= 900 && !isBesideStatus
        let isCompactBar = availableWidth < 820 || isCompactHeight || isBesideStatus
        let isIconOnlyBack = availableWidth < 740 || isCompactHeight || isBesideStatus
        let controlHeight: CGFloat = (isCompactHeight || isBesideStatus) ? 34 : 36

        return Group {
            if isPhoneBar {
                VStack(spacing: 7) {
                    // iPhone Row 1: Back, Sidebar, Title, Input Mode Switcher
                    HStack(spacing: 6) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .frame(width: 34, height: 34)
                                .liquidGlassCircle(tint: theme.pageColor.opacity(0.24), interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("返回书库")

                        sidebarToggleButton(size: 34)

                        notebookTitlePill(notebook, isWideBar: false, height: 34)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        inputModeSwitcher(isWideBar: false, height: 34)
                    }

                    // iPhone Row 2: Paper, Insert Image, Linked Books, Zoom, Page Switcher
                    HStack(spacing: 6) {
                        paperPickerButton(notebook, isCompactBar: true, height: 34)

                        insertImageButton(notebook, isCompactBar: true, height: 34)

                        if !linkedBooks.isEmpty {
                            linkedBooksMenu(isCompactBar: true, height: 34)
                        }

                        zoomControlPill(isCompactBar: true, height: 34)

                        Spacer(minLength: 4)

                        pageSwitcherPill(notebook, height: 34)
                    }
                }
            } else {
                HStack(spacing: isCompactBar ? 5 : 8) {
                    Button {
                        dismiss()
                    } label: {
                        if isIconOnlyBack {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .frame(width: controlHeight, height: controlHeight)
                                .liquidGlassCircle(tint: theme.pageColor.opacity(0.24), interactive: true)
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("书库")
                                    .font(.system(size: 13.5, weight: .medium))
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(theme.inkColor)
                            .padding(.horizontal, 12)
                            .frame(height: controlHeight)
                            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回书库")

                    sidebarToggleButton(size: controlHeight)

                    notebookTitlePill(notebook, isWideBar: isWideBar, height: controlHeight)

                    Spacer(minLength: 4)

                    if !isDuoRailActive {
                        if !linkedBooks.isEmpty {
                            linkedBooksMenu(isCompactBar: isCompactBar, height: controlHeight)
                        }

                        inputModeSwitcher(isWideBar: isWideBar, height: controlHeight)

                        zoomControlPill(isCompactBar: isCompactBar, height: controlHeight)

                        insertImageButton(notebook, isCompactBar: isCompactBar, height: controlHeight)

                        paperPickerButton(notebook, isCompactBar: isCompactBar, height: controlHeight)
                    }

                    pageSwitcherPill(notebook, height: controlHeight)
                }
            }
        }
    }

    @ViewBuilder
    private var duoNotebookRightRail: some View {
        if let notebook {
            let clampedPage = min(pageIndex, max(0, notebook.pageCount - 1))
            DuoRightActionRail(tint: theme.pageColor.opacity(0.24)) {
                DuoRailButton(
                    systemName: inputMode == .handwriting ? "doc.text" : "pencil.tip",
                    label: inputMode == .handwriting ? "切换到 Markdown 分栏" : "切换到手写模式",
                    foreground: inputMode == .markdown ? theme.accentColor : theme.inkColor
                ) {
                    withAnimation(.snappy(duration: 0.2)) {
                        inputMode = (inputMode == .handwriting) ? .markdown : .handwriting
                    }
                }

                Button {
                    isShowingImageInsertPopover.toggle()
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("插入图片")
                .popover(isPresented: $isShowingImageInsertPopover, arrowEdge: .trailing) {
                    NotebookImageInsertPopoverView(
                        theme: theme,
                        onPickPhotos: {
                            #if canImport(PhotosUI) && canImport(UIKit)
                            return {
                                isShowingImageInsertPopover = false
                                isPhotosPickerPresented = true
                            }
                            #else
                            return nil
                            #endif
                        }(),
                        onPickFiles: {
                            isShowingImageInsertPopover = false
                            isImageFileImporterPresented = true
                        },
                        onPasteClipboard: {
                            isShowingImageInsertPopover = false
                            if let clip = NotebookImageClipboard.readImageData() {
                                library.notebookStore.addImage(
                                    data: clip.data,
                                    preferredExtension: clip.ext,
                                    notebookID: notebook.id,
                                    pageIndex: clampedPage
                                )
                            }
                        }
                    )
                }

                Button {
                    isShowingPaperPicker.toggle()
                } label: {
                    Image(systemName: notebook.paperTemplate.systemImage)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("纸张样式")
                .popover(isPresented: $isShowingPaperPicker, arrowEdge: .trailing) {
                    NotePaperPickerView(
                        template: Binding(
                            get: { notebook.paperTemplate },
                            set: { library.notebookStore.updatePaper(notebook.id, template: $0) }
                        ),
                        tone: Binding(
                            get: { notebook.paperTone },
                            set: { library.notebookStore.updatePaper(notebook.id, tone: $0) }
                        ),
                        theme: theme
                    )
                }

                if !linkedBooks.isEmpty {
                    Menu {
                        ForEach(linkedBooks) { book in
                            Button {
                                onSelectBook?(book)
                            } label: {
                                Label(book.title, systemImage: book.format == .pdf ? "doc.richtext" : "book.closed")
                            }
                        }
                    } label: {
                        Image(systemName: "link")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关联书籍")
                }

                DuoRailDivider(color: theme.inkColor)

                DuoRailButton(
                    systemName: "plus.magnifyingglass",
                    label: "放大笔记",
                    foreground: theme.inkColor,
                    isDisabled: viewport.scale >= NotebookViewportState.maxScale - 0.01
                ) {
                    viewport.stepZoom(by: 0.25, pageSize: latestPageSize, viewportSize: latestStageSize)
                }

                if viewport.isZoomed {
                    DuoRailButton(
                        systemName: "arrow.counterclockwise",
                        label: "重置缩放",
                        foreground: theme.accentColor,
                        iconSize: 14
                    ) {
                        viewport.reset()
                    }
                } else {
                    DuoRailButton(
                        systemName: "minus.magnifyingglass",
                        label: "缩小笔记",
                        foreground: theme.inkColor,
                        isDisabled: viewport.scale <= viewport.minScale + 0.01
                    ) {
                        viewport.stepZoom(by: -0.25, pageSize: latestPageSize, viewportSize: latestStageSize)
                    }
                }
            }
        }
    }

    private func sidebarToggleButton(size: CGFloat) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                isShowingLibrarySidebar.toggle()
            }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isShowingLibrarySidebar ? theme.accentColor : theme.inkColor)
                .frame(width: size, height: size)
                .liquidGlassCircle(
                    tint: isShowingLibrarySidebar ? theme.accentColor.opacity(0.18) : theme.pageColor.opacity(0.24),
                    interactive: true
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("切换书库侧边栏")
    }

    private func notebookTitlePill(_ notebook: ReaderNotebook, isWideBar: Bool, height: CGFloat) -> some View {
        Button {
            renameDraft = notebook.title
            isRenaming = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                Text(notebook.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)
                if isWideBar {
                    Text("· \(notebook.paperTemplate.title)")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: height)
            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.22), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func linkedBooksMenu(isCompactBar: Bool, height: CGFloat) -> some View {
        Menu {
            ForEach(linkedBooks) { book in
                Button {
                    onSelectBook?(book)
                } label: {
                    Label(book.title, systemImage: book.format == .pdf ? "doc.richtext" : "book.closed")
                }
            }
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: "link")
                    .font(.system(size: 12, weight: .semibold))
                Text(isCompactBar ? "\(linkedBooks.count)" : "关联 \(linkedBooks.count)")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(theme.accentColor)
            .padding(.horizontal, isCompactBar ? 9 : 11)
            .frame(height: height)
            .liquidGlassCapsule(tint: theme.accentColor.opacity(0.12), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func inputModeSwitcher(isWideBar: Bool, height: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(NotebookInputMode.allCases) { mode in
                let active = inputMode == mode
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        inputMode = mode
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(isWideBar ? mode.title : mode.compactTitle)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(active ? theme.pageColor : theme.inkColor.opacity(0.82))
                    .padding(.horizontal, isWideBar ? 10 : 8)
                    .frame(height: height - 6)
                    .background {
                        if active {
                            Capsule().fill(theme.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 3)
        .frame(height: height)
        .fixedSize(horizontal: true, vertical: false)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))
    }

    private func zoomControlPill(isCompactBar: Bool, height: CGFloat) -> some View {
        HStack(spacing: 1) {
            if !isCompactBar {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        viewport.stepZoom(by: -0.25, pageSize: latestPageSize, viewportSize: latestStageSize)
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(viewport.scale > viewport.minScale + 0.01 ? 1 : 0.28))
                        .frame(width: 26, height: height - 2)
                }
                .buttonStyle(.plain)
                .disabled(viewport.scale <= viewport.minScale + 0.01)
                .accessibilityLabel("缩小笔记")
            }

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    if viewport.isZoomed {
                        viewport.reset()
                    } else {
                        viewport.stepZoom(by: 0.5, pageSize: latestPageSize, viewportSize: latestStageSize)
                    }
                }
            } label: {
                Text(viewport.percentLabel)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(viewport.isZoomed ? theme.accentColor : theme.inkColor)
                    .padding(.horizontal, isCompactBar ? 6 : 0)
                    .frame(minWidth: 38, minHeight: height - 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewport.isZoomed ? "重置缩放到 100%" : "放大至 150%")

            if !isCompactBar {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        viewport.stepZoom(by: 0.25, pageSize: latestPageSize, viewportSize: latestStageSize)
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(viewport.scale < NotebookViewportState.maxScale - 0.01 ? 1 : 0.28))
                        .frame(width: 26, height: height - 2)
                }
                .buttonStyle(.plain)
                .disabled(viewport.scale >= NotebookViewportState.maxScale - 0.01)
                .accessibilityLabel("放大笔记")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: height)
        .fixedSize(horizontal: true, vertical: false)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))
    }

    private func insertImageButton(_ notebook: ReaderNotebook, isCompactBar: Bool, height: CGFloat) -> some View {
        let clampedPage = min(pageIndex, max(0, notebook.pageCount - 1))
        return Button {
            isShowingImageInsertPopover.toggle()
        } label: {
            Group {
                if isCompactBar {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: height, height: height)
                        .liquidGlassCircle(tint: theme.pageColor.opacity(0.24), interactive: true)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 13, weight: .medium))
                        Text("插图")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 12)
                    .frame(height: height)
                    .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("插入图片")
        .popover(isPresented: $isShowingImageInsertPopover, arrowEdge: .top) {
            NotebookImageInsertPopoverView(
                theme: theme,
                onPickPhotos: {
                    #if canImport(PhotosUI) && canImport(UIKit)
                    return {
                        isShowingImageInsertPopover = false
                        isPhotosPickerPresented = true
                    }
                    #else
                    return nil
                    #endif
                }(),
                onPickFiles: {
                    isShowingImageInsertPopover = false
                    isImageFileImporterPresented = true
                },
                onPasteClipboard: {
                    isShowingImageInsertPopover = false
                    if let clip = NotebookImageClipboard.readImageData() {
                        library.notebookStore.addImage(
                            data: clip.data,
                            preferredExtension: clip.ext,
                            notebookID: notebook.id,
                            pageIndex: clampedPage
                        )
                    }
                }
            )
        }
    }

    private func paperPickerButton(_ notebook: ReaderNotebook, isCompactBar: Bool, height: CGFloat) -> some View {
        Button {
            isShowingPaperPicker.toggle()
        } label: {
            Group {
                if isCompactBar {
                    Image(systemName: notebook.paperTemplate.systemImage)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(theme.inkColor)
                        .frame(width: height, height: height)
                        .liquidGlassCircle(tint: theme.pageColor.opacity(0.24), interactive: true)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: notebook.paperTemplate.systemImage)
                            .font(.system(size: 13, weight: .medium))
                        Text("纸张")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 12)
                    .frame(height: height)
                    .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("纸张材质")
        .popover(isPresented: $isShowingPaperPicker, arrowEdge: .top) {
            NotePaperPickerView(
                template: Binding(
                    get: { notebook.paperTemplate },
                    set: { library.notebookStore.updatePaper(notebook.id, template: $0) }
                ),
                tone: Binding(
                    get: { notebook.paperTone },
                    set: { library.notebookStore.updatePaper(notebook.id, tone: $0) }
                ),
                theme: theme
            )
        }
    }

    private func pageSwitcherPill(_ notebook: ReaderNotebook, height: CGFloat) -> some View {
        HStack(spacing: 2) {
            Button {
                if pageIndex > 0 { pageIndex -= 1 }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.inkColor.opacity(pageIndex > 0 ? 1 : 0.28))
                    .frame(width: 26, height: height - 2)
            }
            .buttonStyle(.plain)
            .disabled(pageIndex <= 0)

            Text("\(min(pageIndex + 1, notebook.pageCount)) / \(notebook.pageCount)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(theme.inkColor)
                .padding(.horizontal, 3)

            Button {
                if pageIndex + 1 < notebook.pageCount {
                    pageIndex += 1
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.inkColor.opacity(pageIndex + 1 < notebook.pageCount ? 1 : 0.28))
                    .frame(width: 26, height: height - 2)
            }
            .buttonStyle(.plain)
            .disabled(pageIndex + 1 >= notebook.pageCount)

            Rectangle()
                .fill(theme.inkColor.opacity(0.12))
                .frame(width: 0.7, height: 16)

            Button {
                if let newIdx = library.notebookStore.addPage(to: notebook.id) {
                    pageIndex = newIdx
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                    .frame(width: 28, height: height - 2)
            }
            .buttonStyle(.plain)
            .help("添加新页面")
        }
        .padding(.horizontal, 5)
        .frame(height: height)
        .fixedSize(horizontal: true, vertical: false)
        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))
    }

    // MARK: - Bottom Handwriting Toolbar

    private func bottomBar(for notebook: ReaderNotebook) -> some View {
        HandwritingToolbar(
            controller: toolController,
            theme: theme,
            onDone: { dismiss() }
        )
    }

    private func fittedPageSize(maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        let ratio = NotebookCanvasMetrics.aspectRatio
        if maxWidth / maxHeight > ratio {
            return CGSize(width: maxHeight * ratio, height: maxHeight)
        } else {
            return CGSize(width: maxWidth, height: maxWidth / ratio)
        }
    }

    private func syncInitialInputMode(for id: UUID, page: Int) {
        let store = library.notebookStore
        if store.hasMarkdown(notebookID: id, pageIndex: page) && !store.hasHandwriting(notebookID: id, pageIndex: page) {
            inputMode = .markdown
        }
    }
}
