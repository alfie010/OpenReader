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
    @State private var toolController = HandwritingToolController()
    @State private var viewport = NotebookViewportState()
    @State private var latestStageSize: CGSize = CGSize(width: 756, height: 1100)
    @State private var latestPageSize: CGSize = CGSize(width: 700, height: 933)
    @State private var isShowingPaperPicker = false
    @State private var isShowingLibrarySidebar = false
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
                        GeometryReader { stageProxy in
                            let stageSize = stageProxy.size
                            let topInset: CGFloat = 68
                            let bottomInset: CGFloat = 78
                            let sideInset: CGFloat = 24
                            let availW = max(220, stageSize.width - sideInset * 2)
                            let availH = max(280, stageSize.height - topInset - bottomInset)
                            let fitted = fittedPageSize(maxWidth: availW, maxHeight: availH)

                            NotebookPageCanvasView(
                                notebookID: notebook.id,
                                pageIndex: min(pageIndex, max(0, notebook.pageCount - 1)),
                                paperTemplate: notebook.paperTemplate,
                                paperTone: notebook.paperTone,
                                store: library.notebookStore,
                                toolController: toolController,
                                viewport: viewport,
                                basePageSize: fitted,
                                stageBackgroundColor: theme.backgroundColor,
                                showsPaperCardChrome: true,
                                resetPillBottomPadding: 74,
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

                        // Floating top & bottom chrome
                        VStack {
                            topBar(for: notebook)
                            Spacer()
                            bottomBar(for: notebook)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 14)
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
                            .padding(.vertical, 10)

                            Spacer()
                        }
                        .transition(.move(edge: .leading))
                        .zIndex(16)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.backgroundColor.ignoresSafeArea())
        .ignoresSafeArea(.keyboard)
        .focusEffectDisabled()
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #else
        .navigationBarBackButtonHidden(true)
        #endif
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            toolController.applyDefaultFingerDrawingPolicy()
            library.notebookStore.markOpened(notebookID)
        }
        .onChange(of: notebookID) { _, newID in
            pageIndex = 0
            viewport.reset()
            library.notebookStore.markOpened(newID)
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
    }

    // MARK: - Top Bar

    private func topBar(for notebook: ReaderNotebook) -> some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                    Text("书库")
                        .font(.system(size: 13.5, weight: .medium))
                }
                .foregroundStyle(theme.inkColor)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    isShowingLibrarySidebar.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isShowingLibrarySidebar ? theme.accentColor : theme.inkColor)
                    .frame(width: 36, height: 36)
                    .liquidGlassCircle(
                        tint: isShowingLibrarySidebar ? theme.accentColor.opacity(0.18) : theme.pageColor.opacity(0.24),
                        interactive: true
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换书库侧边栏")

            // Notebook title & paper subtitle (tap to rename)
            Button {
                renameDraft = notebook.title
                isRenaming = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                    Text(notebook.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                        .lineLimit(1)
                    Text("· \(notebook.paperTemplate.title)")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 13)
                .frame(height: 36)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.22), interactive: true)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            // Linked books jump menu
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
                    HStack(spacing: 5) {
                        Image(systemName: "link")
                            .font(.system(size: 12, weight: .semibold))
                        Text("关联 \(linkedBooks.count)")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(theme.accentColor)
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .liquidGlassCapsule(tint: theme.accentColor.opacity(0.12), interactive: true)
                }
                .buttonStyle(.plain)
            }

            // Zoom controls (- 100% +)
            HStack(spacing: 1) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        viewport.stepZoom(by: -0.25, pageSize: latestPageSize, viewportSize: latestStageSize)
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(viewport.scale > 1.01 ? 1 : 0.28))
                        .frame(width: 26, height: 34)
                }
                .buttonStyle(.plain)
                .disabled(viewport.scale <= 1.01)
                .accessibilityLabel("缩小笔记")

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
                        .foregroundStyle(viewport.isZoomed ? theme.accentColor : theme.inkColor)
                        .frame(minWidth: 38, minHeight: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(viewport.isZoomed ? "重置缩放到 100%" : "放大至 150%")

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        viewport.stepZoom(by: 0.25, pageSize: latestPageSize, viewportSize: latestStageSize)
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(viewport.scale < NotebookViewportState.maxScale - 0.01 ? 1 : 0.28))
                        .frame(width: 26, height: 34)
                }
                .buttonStyle(.plain)
                .disabled(viewport.scale >= NotebookViewportState.maxScale - 0.01)
                .accessibilityLabel("放大笔记")
            }
            .padding(.horizontal, 4)
            .frame(height: 36)
            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))

            // Paper template & tone picker
            Button {
                isShowingPaperPicker.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: notebook.paperTemplate.systemImage)
                        .font(.system(size: 13, weight: .medium))
                    Text("纸张")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(theme.inkColor)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
            }
            .buttonStyle(.plain)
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

            // Page switcher & add page
            HStack(spacing: 2) {
                Button {
                    if pageIndex > 0 { pageIndex -= 1 }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(pageIndex > 0 ? 1 : 0.28))
                        .frame(width: 28, height: 34)
                }
                .buttonStyle(.plain)
                .disabled(pageIndex <= 0)

                Text("\(min(pageIndex + 1, notebook.pageCount)) / \(notebook.pageCount)")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 4)

                Button {
                    if pageIndex + 1 < notebook.pageCount {
                        pageIndex += 1
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inkColor.opacity(pageIndex + 1 < notebook.pageCount ? 1 : 0.28))
                        .frame(width: 28, height: 34)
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
                        .frame(width: 30, height: 34)
                }
                .buttonStyle(.plain)
                .help("添加新页面")
            }
            .padding(.horizontal, 6)
            .frame(height: 36)
            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24))
        }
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
}
