import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @AppStorage("library.viewMode") private var viewModeRawValue: String = LibraryViewMode.compact.rawValue
    @AppStorage("library.selectedCategory") private var selectedCategoryKey: String = "all"
    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue

    @State private var path: [LibraryDestination] = []
    @State private var isImporterPresented = false
    @State private var isCreateNotebookPresented = false
    @State private var isAddRSSPresented = false
    @State private var isRefreshingAllRSS = false
    @State private var isImporting = false
    @State private var isSettingsPresented = false
    @State private var isICloudSyncPresented = false
    @State private var isAboutInfoPresented = false
    @State private var activeAlert: LibraryAlert?
    @State private var renameBookTarget: ReaderBook?
    @State private var renameNotebookTarget: ReaderNotebook?
    @State private var renameFeedTarget: RSSFeed?
    @State private var renameDraftTitle: String = ""
    @State private var bibSheetBook: ReaderBook?
    @State private var categorySheetBook: ReaderBook?
    @State private var isManageCategoriesPresented = false
    @State private var searchQuery: String = ""
    @FocusState private var isSearchFieldFocused: Bool
    @State private var isDropTargeted = false
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var activeTheme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private enum CategoryFilter: Equatable {
        case all
        case uncategorized
        case category(UUID)
    }

    private var activeCategoryFilter: CategoryFilter {
        if selectedCategoryKey == "all" {
            return .all
        }
        if selectedCategoryKey == "uncategorized" {
            return library.categories.isEmpty ? .all : .uncategorized
        }
        if let id = UUID(uuidString: selectedCategoryKey),
           library.categories.contains(where: { $0.id == id }) {
            return .category(id)
        }
        return .all
    }

    private var viewMode: LibraryViewMode {
        LibraryViewMode(rawValue: viewModeRawValue) ?? .compact
    }

    private func gridColumns(
        isDuoRailActive: Bool,
        isCompactHeight: Bool = false,
        isMediumPortrait: Bool = false
    ) -> [GridItem] {
        if isCompactHeight {
            return [
                GridItem(
                    .adaptive(minimum: 132, maximum: 162),
                    spacing: 14,
                    alignment: .top
                )
            ]
        }
        if isDuoRailActive {
            return [
                GridItem(
                    .adaptive(minimum: 158, maximum: 186),
                    spacing: 16,
                    alignment: .top
                )
            ]
        }
        if isMediumPortrait {
            return [
                GridItem(
                    .adaptive(minimum: 170, maximum: 206),
                    spacing: 16,
                    alignment: .top
                )
            ]
        }
        let compact = horizontalSizeClass == .compact
        return [
            GridItem(
                .adaptive(
                    minimum: compact ? 148 : 176,
                    maximum: compact ? 200 : 230
                ),
                spacing: compact ? 14 : 18,
                alignment: .top
            )
        ]
    }

    private var palette: LibraryPalette {
        LibraryPalette(theme: activeTheme)
    }

    private var horizontalPadding: CGFloat {
        horizontalSizeClass == .compact ? 16 : 44
    }

    var body: some View {
        NavigationStack(path: $path) {
            DuoAdaptiveShell(
                background: {
                    LibraryBackground(palette: palette)
                },
                content: { duo in
                    if viewMode == .detailed {
                        ZoteroLibraryWorkspaceView(
                            theme: activeTheme,
                            books: filteredBooks,
                            notebooks: filteredNotebooks,
                            feeds: filteredFeeds,
                            selectedCategoryKey: $selectedCategoryKey,
                            searchQuery: $searchQuery,
                            isRefreshingAllRSS: isRefreshingAllRSS,
                            onOpenBook: { book in path.append(.book(book)) },
                            onOpenNotebook: { id in path.append(.notebook(id)) },
                            onOpenFeed: { id in path.append(.rssFeed(id)) },
                            onOpenAbout: { isAboutInfoPresented = true },
                            onOpenICloudSync: { isICloudSyncPresented = true },
                            onOpenSettings: { isSettingsPresented = true },
                            onOpenAddRSS: { isAddRSSPresented = true },
                            onOpenCreateNotebook: { isCreateNotebookPresented = true },
                            onOpenImportFile: { isImporterPresented = true },
                            onOpenManageCategories: { isManageCategoriesPresented = true },
                            onExportAllBibTeX: { exportAllBibTeX() },
                            onRefreshAllRSS: { refreshAllRSSFeeds() },
                            onBibTeXBook: { book in bibSheetBook = book },
                            onCopyBibTeXBook: { book in copyBibTeX(for: book) },
                            onCategoryBook: { book in categorySheetBook = book },
                            onRenameBook: { book in beginRename(for: book) },
                            onDeleteBook: { book in activeAlert = .delete(book) },
                            onRenameNotebook: { note in
                                renameDraftTitle = note.title
                                renameNotebookTarget = note
                            },
                            onDeleteNotebook: { note in activeAlert = .deleteNotebook(note) },
                            onRefreshFeed: { feed in refreshSingleFeed(feed) },
                            onRenameFeed: { feed in
                                renameDraftTitle = feed.title
                                renameFeedTarget = feed
                            },
                            onCopyFeedURL: { feed in
                                copyToClipboard(feed.feedURL)
                                showToast(L10n.tr("已复制 RSS 订阅地址"))
                            },
                            onDeleteFeed: { feed in activeAlert = .deleteRSSFeed(feed) },
                            onWebSearch: { query in
                                openWebSearch(for: query)
                            },
                            isDuoRailActive: duo.isActive,
                            isTopBarBesideStatus: duo.isTopBarBesideStatus,
                            topBarTopPadding: duo.topBarTopPadding(barHeight: 34, fallback: 10),
                            topBarTrailingClearance: duo.topBarTrailingClearance
                        )
                    } else {
                        GeometryReader { pageGeo in
                            ScrollView {
                                libraryPage(size: pageGeo.size, duo: duo)
                            }
                            .scrollIndicators(.hidden)
                            .frame(width: pageGeo.size.width, height: pageGeo.size.height)
                        }
                    }
                },
                rightRail: { _ in
                    duoLibraryRightRail
                }
            )
            .readerHiddenNavigationBar()
                .navigationDestination(for: LibraryDestination.self) { destination in
                    switch destination {
                    case .book(let book):
                        ReaderView(
                            book: book,
                            onSelectBook: { nextBook in
                                guard nextBook.id != book.id else { return }
                                path = [.book(nextBook)]
                            },
                            onSelectNotebook: { notebookID in
                                path = [.notebook(notebookID)]
                            },
                            onSelectFeed: { feedID in
                                path = [.rssFeed(feedID)]
                            }
                        )
                        .id(book.id)
                    case .notebook(let notebookID):
                        NotebookEditorView(
                            notebookID: notebookID,
                            onSelectBook: { nextBook in
                                path = [.book(nextBook)]
                            },
                            onSelectNotebook: { nextID in
                                guard nextID != notebookID else { return }
                                path = [.notebook(nextID)]
                            },
                            onSelectFeed: { feedID in
                                path = [.rssFeed(feedID)]
                            }
                        )
                        .id(notebookID)
                    case .rssFeed(let feedID):
                        RSSReaderView(
                            feedID: feedID,
                            onSelectBook: { nextBook in
                                path = [.book(nextBook)]
                            },
                            onSelectNotebook: { nextID in
                                path = [.notebook(nextID)]
                            },
                            onSelectFeed: { nextFeedID in
                                guard nextFeedID != feedID else { return }
                                path = [.rssFeed(nextFeedID)]
                            }
                        )
                        .id(feedID)
                    case .webBrowser(let query):
                        LibraryWebBrowserView(
                            initialQuery: query,
                            theme: activeTheme,
                            onOpenImportedBook: { imported in
                                path = [.book(imported)]
                            }
                        )
                    }
                }
                .fileImporter(
                    isPresented: $isImporterPresented,
                    allowedContentTypes: [.pdf, .plainText],
                    allowsMultipleSelection: false,
                    onCompletion: handleImportResult
                )
                .alert(item: $activeAlert) { alert in
                    makeAlert(alert)
                }
                .alert(
                    "重命名",
                    isPresented: Binding(
                        get: { renameBookTarget != nil || renameNotebookTarget != nil || renameFeedTarget != nil },
                        set: { presented in
                            if !presented {
                                renameBookTarget = nil
                                renameNotebookTarget = nil
                                renameFeedTarget = nil
                            }
                        }
                    )
                ) {
                    TextField("输入新名称", text: $renameDraftTitle)
                    Button("取消", role: .cancel) {
                        renameBookTarget = nil
                        renameNotebookTarget = nil
                        renameFeedTarget = nil
                    }
                    Button("保存") {
                        commitRename()
                    }
                } message: {
                    if let target = renameBookTarget {
                        Text("修改「\(target.title)」在书库中的显示名称。")
                    } else if let noteTarget = renameNotebookTarget {
                        Text("修改笔记「\(noteTarget.title)」的名称。")
                    } else if let feedTarget = renameFeedTarget {
                        Text("修改 RSS 订阅「\(feedTarget.title)」的显示名称。")
                    }
                }
                .overlay {
                    if isImporting {
                        importingOverlay
                            .transition(.opacity)
                    } else if isDropTargeted {
                        fileDropTargetOverlay
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .top) {
                    if let toastMessage {
                        Text(toastMessage)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.28))
                            .padding(.top, 16)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .allowsHitTesting(false)
                    }
                }
                .sheet(item: $bibSheetBook) { targetBook in
                    let liveBook = library.books.first(where: { $0.id == targetBook.id }) ?? targetBook
                    BibTeXSheetView(
                        book: liveBook,
                        pdfURL: library.fileURL(for: liveBook),
                        bibStore: library.bibTeXStore,
                        theme: activeTheme,
                        onApplyTitleToBook: { newTitle in
                            library.renameBook(liveBook.id, title: newTitle)
                            showToast(L10n.tr("已同步标题到书库"))
                        }
                    )
                }
                .sheet(item: $categorySheetBook) { targetBook in
                    BookCategoriesSheetView(
                        bookID: targetBook.id,
                        theme: activeTheme
                    )
                }
                .sheet(isPresented: $isManageCategoriesPresented) {
                    ManageCategoriesSheetView(
                        theme: activeTheme,
                        onDeletedCategory: { deletedID in
                            if selectedCategoryKey == deletedID.uuidString {
                                selectedCategoryKey = "all"
                            }
                        }
                    )
                }
                .sheet(isPresented: $isSettingsPresented) {
                    ReaderSettingsView(title: "设置")
                        .readerSettingsSheetPresentation()
                }
                .sheet(isPresented: $isICloudSyncPresented) {
                    ICloudSyncSheetView(theme: activeTheme)
                        #if os(macOS)
                        .frame(minWidth: 500, minHeight: 560)
                        #endif
                }
                .sheet(isPresented: $isAboutInfoPresented) {
                    AboutOpenReaderSheetView(theme: activeTheme)
                        #if os(macOS)
                        .frame(minWidth: 500, minHeight: 560)
                        #endif
                }
                .sheet(isPresented: $isCreateNotebookPresented) {
                    CreateNotebookSheet(theme: activeTheme) { title, template, tone in
                        var catIDs: [UUID] = []
                        if case .category(let activeCatID) = activeCategoryFilter {
                            catIDs = [activeCatID]
                        }
                        let created = library.notebookStore.createNotebook(
                            title: title,
                            paperTemplate: template,
                            paperTone: tone,
                            categoryIDs: catIDs
                        )
                        path.append(.notebook(created.id))
                    }
                }
                .sheet(isPresented: $isAddRSSPresented) {
                    let preselectedCategory: UUID? = {
                        if case .category(let activeCatID) = activeCategoryFilter {
                            return activeCatID
                        }
                        return nil
                    }()
                    AddRSSFeedSheetView(
                        theme: activeTheme,
                        initialCategoryID: preselectedCategory,
                        onSubscribed: { feed in
                            showToast(L10n.fmt("已订阅「%@」", feed.title))
                            path.append(.rssFeed(feed.id))
                        },
                        onImportedOPML: { count in
                            showToast(L10n.fmt("已导入 %lld 个 RSS 订阅", count))
                        }
                    )
                    #if os(macOS)
                    .frame(minWidth: 520, minHeight: 580)
                    #endif
                }
                .task(id: library.books.map(\.id)) {
                    for item in library.books where item.format == .pdf {
                        _ = await library.bibTeXStore.loadIfNeeded(for: item.id)
                    }
                }
                .onChange(of: library.storageError) { _, newValue in
                    guard let newValue else { return }
                    activeAlert = .storage(newValue)
                    library.clearError()
                }
            }
            .ignoresSafeArea(.keyboard)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDroppedFileProviders(providers)
            }
            .onOpenURL { incomingURL in
                handleExternalOpenURL(incomingURL)
            }
            .preferredColorScheme(activeTheme.preferredColorScheme)
            .tint(palette.accent)
            .macWindowToolbarTheme(backgroundColor: activeTheme.backgroundColor, colorScheme: activeTheme.preferredColorScheme)
    }

    private var duoLibraryRightRail: some View {
        DuoRightActionRail(tint: activeTheme.pageColor.opacity(0.24)) {
            DuoRailButton(
                systemName: "plus",
                label: "打开文件",
                foreground: .white,
                filledAccent: palette.accent,
                iconSize: 16
            ) {
                isImporterPresented = true
            }

            DuoRailButton(
                systemName: "square.and.pencil",
                label: "新建手写笔记",
                foreground: palette.ink
            ) {
                isCreateNotebookPresented = true
            }

            DuoRailButton(
                systemName: "dot.radiowaves.up.forward",
                label: "添加 RSS 订阅",
                foreground: palette.ink
            ) {
                isAddRSSPresented = true
            }

            DuoRailDivider(color: palette.ink)

            DuoRailButton(
                systemName: library.syncEngine.backend.isConfigured ? "icloud" : "icloud.slash",
                label: "iCloud 同步",
                foreground: library.syncEngine.status.isSyncing ? palette.accent : palette.ink.opacity(0.86),
                badgeColor: (library.syncEngine.backend.isConfigured && library.syncEngine.workingDiff.hasChanges)
                    ? palette.accent
                    : nil,
                iconSize: 14.5
            ) {
                isICloudSyncPresented = true
            }

            DuoRailButton(
                systemName: "gearshape",
                label: "设置",
                foreground: palette.ink.opacity(0.86)
            ) {
                isSettingsPresented = true
            }

            DuoRailButton(
                systemName: "info.circle",
                label: "关于 OpenReader",
                foreground: palette.ink.opacity(0.86)
            ) {
                isAboutInfoPresented = true
            }
        }
    }

    private func libraryPage(size: CGSize, duo: DuoLayoutContext = .inactive) -> some View {
        let isDuoRailActive = duo.isActive
        let isTopBarBesideStatus = duo.isTopBarBesideStatus
        let isLandscape = size.width > size.height
        let isCompactHeight = size.height < 520
        let isShortPortrait = size.height < 720 && size.height >= size.width
        let isMediumPortrait = !isDuoRailActive && size.width >= 520 && size.width < 740 && size.height > size.width
        let effectiveHorizontalPadding: CGFloat = {
            if isLandscape {
                if isCompactHeight { return 22 }
                if isDuoRailActive { return 30 }
                return max(horizontalPadding, 28)
            }
            if isCompactHeight { return 14 }
            if isDuoRailActive { return 18 }
            if isMediumPortrait { return 24 }
            return horizontalPadding
        }()
        let contentWidth = min(
            1120,
            max(280, size.width - effectiveHorizontalPadding * 2)
        )

        let isPhoneWidth = contentWidth < 520
        let topBarTrailingInset = isTopBarBesideStatus
            ? max(0, duo.topBarTrailingClearance - effectiveHorizontalPadding)
            : 0

        return VStack(alignment: .leading, spacing: 0) {
            masthead(
                contentWidth: contentWidth,
                isDuoRailActive: isDuoRailActive,
                isCompactHeight: isCompactHeight,
                isShortPortrait: isShortPortrait,
                isMediumPortrait: isMediumPortrait,
                isTopBarBesideStatus: isTopBarBesideStatus,
                topBarTrailingInset: topBarTrailingInset
            )
            .padding(.bottom, isCompactHeight ? 12 : (isShortPortrait ? 16 : (isPhoneWidth ? 22 : (isDuoRailActive ? 18 : (isMediumPortrait ? 26 : 42)))))

            if library.books.isEmpty && library.notebookStore.notebooks.isEmpty && library.rssStore.feeds.isEmpty {
                emptyState
            } else {
                libraryContent(
                    isDuoRailActive: isDuoRailActive,
                    isCompactHeight: isCompactHeight,
                    isMediumPortrait: isMediumPortrait
                )
            }
        }
        .frame(width: contentWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.top, isTopBarBesideStatus
            ? duo.topBarTopPadding(barHeight: 35, fallback: 14)
            : (isLandscape ? (isCompactHeight ? 16 : 22) : ((isPhoneWidth || isDuoRailActive || isCompactHeight) ? 8 : 14)))
        .padding(.bottom, isLandscape ? (isCompactHeight ? 20 : 28) : (isCompactHeight ? 18 : 28))
    }

    private func masthead(
        contentWidth: CGFloat,
        isDuoRailActive: Bool = false,
        isCompactHeight: Bool = false,
        isShortPortrait: Bool = false,
        isMediumPortrait: Bool = false,
        isTopBarBesideStatus: Bool = false,
        topBarTrailingInset: CGFloat = 0
    ) -> some View {
        let isPhoneWidth = contentWidth < 520
        let isCompactHeader = contentWidth < 780
        let controlHeight: CGFloat = (isPhoneWidth || isCompactHeader || isCompactHeight) ? 35 : 38
        let controlSpacing: CGFloat = (isCompactHeader || isCompactHeight) ? 6 : 10
        let stackSpacing: CGFloat = isCompactHeight ? 10 : (isShortPortrait ? 12 : ((isPhoneWidth || isDuoRailActive) ? 14 : (isMediumPortrait ? 18 : 26)))

        return VStack(alignment: .leading, spacing: stackSpacing) {
            if isPhoneWidth {
                // iPhone Row 1: Brand + compact utility icons
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .fill(palette.accent)
                        Image(systemName: "books.vertical.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)

                    Text("OpenReader")
                        .font(.system(size: 18.5, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    if !isDuoRailActive {
                        GlassEffectContainer(spacing: 7) {
                            HStack(spacing: 7) {
                                aboutUtilityButton(size: 35)
                                iCloudUtilityButton(size: 35)
                                settingsUtilityButton(size: 35)
                            }
                        }
                    }
                }

                // iPhone Hero Title
                VStack(alignment: .leading, spacing: isShortPortrait ? 4 : 6) {
                    Text("书库")
                        .font(.system(size: isShortPortrait ? 32 : 36, weight: .regular, design: .serif))
                        .tracking(-0.9)
                        .foregroundStyle(palette.ink)

                    Text(heroSubtitle)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                }

                // iPhone Row 2: Equal-width quick creation & import pills
                if !isDuoRailActive {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            Button {
                                isAddRSSPresented = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "dot.radiowaves.up.forward")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("RSS")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .foregroundStyle(palette.ink)
                                .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.24), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("添加 RSS 订阅")

                            Button {
                                isCreateNotebookPresented = true
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "square.and.pencil")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("笔记")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .foregroundStyle(palette.ink)
                                .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.24), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("新建手写笔记")

                            Button {
                                isImporterPresented = true
                            } label: {
                                HStack(spacing: 5) {
                                    PlusGlyph(size: 10)
                                    Text("导入")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .foregroundStyle(.white)
                                .liquidGlassCapsule(tint: palette.accent, interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("打开文件")
                            .accessibilityHint("选择 TXT 或 PDF 文件")
                        }
                    }
                }
            } else {
                HStack(spacing: isCompactHeader ? 8 : 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(palette.accent)
                        Image(systemName: "books.vertical.fill")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)

                    Text("OpenReader")
                        .font(.system(size: isCompactHeader ? 19 : 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 10)

                    if !isDuoRailActive {
                    GlassEffectContainer(spacing: controlSpacing) {
                        HStack(spacing: controlSpacing) {
                            aboutUtilityButton(size: controlHeight)
                            iCloudUtilityButton(size: controlHeight)
                            settingsUtilityButton(size: controlHeight)

                            Button {
                                isAddRSSPresented = true
                            } label: {
                                if isTopBarBesideStatus {
                                    Image(systemName: "dot.radiowaves.up.forward")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(palette.ink)
                                        .frame(width: controlHeight, height: controlHeight)
                                        .liquidGlassCircle(tint: activeTheme.pageColor.opacity(0.24), interactive: true)
                                } else {
                                    HStack(spacing: 5) {
                                        Image(systemName: "dot.radiowaves.up.forward")
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text("RSS")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                    .padding(.horizontal, isCompactHeader ? 11 : 13)
                                    .frame(height: controlHeight)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(palette.ink)
                                    .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.24), interactive: true)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("添加 RSS 订阅")

                            Button {
                                isCreateNotebookPresented = true
                            } label: {
                                if isTopBarBesideStatus {
                                    Image(systemName: "square.and.pencil")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(palette.ink)
                                        .frame(width: controlHeight, height: controlHeight)
                                        .liquidGlassCircle(tint: activeTheme.pageColor.opacity(0.24), interactive: true)
                                } else {
                                    HStack(spacing: 5) {
                                        Image(systemName: "square.and.pencil")
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(isCompactHeader ? "笔记" : "新建笔记")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                    .padding(.horizontal, isCompactHeader ? 11 : 14)
                                    .frame(height: controlHeight)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(palette.ink)
                                    .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.24), interactive: true)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("新建手写笔记")

                            Button {
                                isImporterPresented = true
                            } label: {
                                HStack(spacing: 6) {
                                    PlusGlyph(size: 10)
                                    Text((isCompactHeader || isTopBarBesideStatus) ? "导入" : "打开文件")
                                        .font(.system(size: 13.5, weight: .semibold))
                                }
                                .padding(.horizontal, (isCompactHeader || isTopBarBesideStatus) ? 12 : 16)
                                .frame(height: controlHeight)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(.white)
                                .liquidGlassCapsule(tint: palette.accent, interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("打开文件")
                            .accessibilityHint("选择 TXT 或 PDF 文件")
                        }
                    }
                    }
                }
                .padding(.trailing, topBarTrailingInset)

                let heroTitleSize: CGFloat = isCompactHeight ? 28 : (isDuoRailActive ? 38 : (isMediumPortrait ? 44 : 52))
                VStack(alignment: .leading, spacing: (isCompactHeight || isDuoRailActive) ? 4 : 9) {
                    Text("书库")
                        .font(.system(size: heroTitleSize, weight: .regular, design: .serif))
                        .tracking(isCompactHeight ? -0.7 : (isDuoRailActive ? -1.0 : -1.4))
                        .foregroundStyle(palette.ink)

                    Text(heroSubtitle)
                        .font(.system(size: (isCompactHeight || isDuoRailActive) ? 13 : 15, weight: .regular))
                        .foregroundStyle(palette.secondaryInk)
                }
            }
        }
    }

    private func aboutUtilityButton(size: CGFloat) -> some View {
        Button {
            isAboutInfoPresented = true
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(palette.ink.opacity(0.86))
                .frame(width: size, height: size)
                .liquidGlassCircle(interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("关于 OpenReader")
        .accessibilityHint("查看应用介绍、开发者、版本与开源引用")
    }

    private func iCloudUtilityButton(size: CGFloat) -> some View {
        Button {
            isICloudSyncPresented = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: library.syncEngine.backend.isConfigured ? "icloud" : "icloud.slash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(
                        library.syncEngine.status.isSyncing
                            ? palette.accent
                            : palette.ink.opacity(0.86)
                    )
                    .frame(width: size, height: size)
                    .liquidGlassCircle(interactive: true)
                    .contentShape(Circle())

                if library.syncEngine.backend.isConfigured && library.syncEngine.workingDiff.hasChanges {
                    Circle()
                        .fill(palette.accent)
                        .frame(width: 7, height: 7)
                        .offset(x: -5, y: 6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("iCloud 同步")
    }

    private func settingsUtilityButton(size: CGFloat) -> some View {
        Button {
            isSettingsPresented = true
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(palette.ink.opacity(0.86))
                .frame(width: size, height: size)
                .liquidGlassCircle(interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置")
        .accessibilityHint("调整背景主题、排版档位与 AI 模型")
    }

    private var heroSubtitle: String {
        let bookCount = library.books.count
        let noteCount = library.notebookStore.notebooks.count
        let feedCount = library.rssStore.feeds.count
        var parts: [String] = []
        if bookCount > 0 { parts.append(L10n.fmt("%lld 本书", bookCount)) }
        if noteCount > 0 { parts.append(L10n.fmt("%lld 篇笔记", noteCount)) }
        if feedCount > 0 { parts.append(L10n.fmt("%lld 个订阅", feedCount)) }
        if parts.isEmpty {
            return L10n.tr("把想读的、想写的、想追的，留在这里。")
        }
        return L10n.fmt("共 %@ · 在字里行间，慢慢读。", parts.joined(separator: L10n.tr("、")))
    }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var categoryFilteredBooks: [ReaderBook] {
        switch activeCategoryFilter {
        case .all:
            return library.books
        case .uncategorized:
            let validIDs = Set(library.categories.map(\.id))
            return library.books.filter { book in
                !book.categoryIDs.contains(where: { validIDs.contains($0) })
            }
        case .category(let id):
            return library.books.filter { $0.categoryIDs.contains(id) }
        }
    }

    private var filteredBooks: [ReaderBook] {
        let base = categoryFilteredBooks
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return base }
        _ = library.bibTeXStore.revision
        let tokens = query
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !tokens.isEmpty else { return base }
        return base.filter { matchesSearch($0, tokens: tokens) }
    }

    private func matchesSearch(_ book: ReaderBook, tokens: [String]) -> Bool {
        var haystackParts: [String] = [book.title, book.format.title]
        let cats = library.categories(for: book)
        for cat in cats {
            haystackParts.append(cat.name)
        }
        if book.format == .pdf, let bib = library.bibTeXStore.entry(for: book.id) {
            haystackParts.append(bib.title)
            haystackParts.append(contentsOf: bib.authors)
            haystackParts.append(bib.venue)
            haystackParts.append(bib.year)
            haystackParts.append(bib.resolvedCitationKey)
            haystackParts.append(bib.arxivID)
            haystackParts.append(bib.doi)
        }
        let haystack = haystackParts.joined(separator: " ").lowercased()
        return tokens.allSatisfy { haystack.contains($0) }
    }

    private var hasPDFBooks: Bool {
        filteredBooks.contains { $0.format == .pdf }
    }

    private var pdfBooks: [ReaderBook] {
        filteredBooks.filter { $0.format == .pdf }
    }

    private var txtBooks: [ReaderBook] {
        filteredBooks.filter { $0.format == .text }
    }

    private var categoryFilteredNotebooks: [ReaderNotebook] {
        let _ = library.notebookStore.revision
        switch activeCategoryFilter {
        case .all:
            return library.notebookStore.notebooks
        case .uncategorized:
            let validIDs = Set(library.categories.map(\.id))
            return library.notebookStore.notebooks.filter { note in
                !note.categoryIDs.contains(where: { validIDs.contains($0) })
            }
        case .category(let id):
            return library.notebookStore.notebooks.filter { $0.categoryIDs.contains(id) }
        }
    }

    private var filteredNotebooks: [ReaderNotebook] {
        let base = categoryFilteredNotebooks
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return base }
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return base }
        return base.filter { note in
            let cats = library.categories(for: note).map(\.name).joined(separator: " ")
            let haystack = "\(note.title) \(note.paperTemplate.title) \(note.paperTone.title) 笔记 \(cats)".lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private var categoryFilteredFeeds: [RSSFeed] {
        let _ = library.rssStore.revision
        switch activeCategoryFilter {
        case .all:
            return library.rssStore.feeds
        case .uncategorized:
            let validIDs = Set(library.categories.map(\.id))
            return library.rssStore.feeds.filter { feed in
                !feed.categoryIDs.contains(where: { validIDs.contains($0) })
            }
        case .category(let id):
            return library.rssStore.feeds.filter { $0.categoryIDs.contains(id) }
        }
    }

    private var filteredFeeds: [RSSFeed] {
        let base = categoryFilteredFeeds
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return base }
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return base }
        return base.filter { feed in
            let cats = library.categories(for: feed).map(\.name).joined(separator: " ")
            let recentTitles = library.rssStore.articles(for: feed.id).prefix(12).map(\.title).joined(separator: " ")
            let haystack = "\(feed.title) \(feed.hostDisplay) \(feed.summary) rss 订阅 \(cats) \(recentTitles)".lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private func libraryContent(
        isDuoRailActive: Bool,
        isCompactHeight: Bool = false,
        isMediumPortrait: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: (isDuoRailActive || isCompactHeight) ? 12 : 18) {
            HStack(alignment: .center, spacing: 10) {
                Text("最近阅读")
                    .font(.system(size: 22, weight: .medium, design: .serif))
                    .foregroundStyle(palette.ink)

                if !isDuoRailActive {
                    Spacer(minLength: 8)
                }

                HStack(spacing: 10) {
                    if hasPDFBooks {
                        Button {
                            exportAllBibTeX()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "graduationcap")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("导出 BibTeX")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 11)
                            .frame(height: 32)
                            .liquidGlassCapsule(tint: palette.accent.opacity(0.14), interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("导出当前视图 PDF 的 BibTeX")
                    }
                }

                if isDuoRailActive {
                    Spacer(minLength: 8)
                }
            }

            librarySearchBar

            categoryFilterStrip

            if filteredBooks.isEmpty && filteredNotebooks.isEmpty && filteredFeeds.isEmpty {
                if !trimmedSearchQuery.isEmpty {
                    emptySearchState
                } else {
                    emptyCategoryState
                }
            } else {
                LazyVGrid(
                    columns: gridColumns(
                        isDuoRailActive: isDuoRailActive,
                        isCompactHeight: isCompactHeight,
                        isMediumPortrait: isMediumPortrait
                    ),
                    alignment: .leading,
                    spacing: isCompactHeight ? 16 : (isDuoRailActive ? 20 : 26)
                ) {
                    ForEach(filteredBooks) { book in
                        bookButton(book)
                    }
                    ForEach(filteredNotebooks) { notebook in
                        notebookCardButton(notebook)
                    }
                    ForEach(filteredFeeds) { feed in
                        rssFeedCardButton(feed)
                    }
                }

                if !trimmedSearchQuery.isEmpty {
                    webSearchSecondaryBanner
                }
            }
        }
    }

    private var librarySearchBar: some View {
        let localMatchCount = filteredBooks.count + filteredNotebooks.count + filteredFeeds.count
        let isDirectURL = WebSearchURLResolver.isDirectURLInput(trimmedSearchQuery)

        return HStack(spacing: 8) {
            Image(systemName: isDirectURL ? "globe" : "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSearchFieldFocused ? palette.accent : palette.secondaryInk)

            TextField("搜索书库、笔记、RSS 或输入网址 / 网页搜索…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(palette.ink)
                .focused($isSearchFieldFocused)
                #if canImport(UIKit)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .onSubmit {
                    guard !trimmedSearchQuery.isEmpty else { return }
                    // Prioritize existing local matches; auto-open web when input is a direct URL or has no local match.
                    if isDirectURL || localMatchCount == 0 {
                        openWebSearch(for: trimmedSearchQuery)
                    }
                }

            if !trimmedSearchQuery.isEmpty {
                Text("\(localMatchCount) 项")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(palette.chip, in: Capsule())

                Button {
                    openWebSearch(for: trimmedSearchQuery)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isDirectURL ? "打开网页" : "搜网页")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("在应用内浏览器中打开网页，自动识别 PDF 与 TXT 并支持导入")

                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.secondaryInk.opacity(0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .liquidGlassCapsule(
            tint: isSearchFieldFocused ? palette.accent.opacity(0.14) : activeTheme.pageColor.opacity(0.16)
        )
    }

    private var webSearchSecondaryBanner: some View {
        let isDirectURL = WebSearchURLResolver.isDirectURLInput(trimmedSearchQuery)
        return Button {
            openWebSearch(for: trimmedSearchQuery)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 30, height: 30)
                    .background(palette.accent.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(isDirectURL ? L10n.fmt("打开网页：%@", trimmedSearchQuery) : L10n.fmt("在网页中搜索「%@」", trimmedSearchQuery))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text("自动识别网页中的 PDF / TXT 文档，一键导入书库")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryInk)
                }

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 0.8)
            }
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var emptySearchState: some View {
        let isDirectURL = WebSearchURLResolver.isDirectURLInput(trimmedSearchQuery)
        return VStack(spacing: 12) {
            Image(systemName: isDirectURL ? "globe" : "magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(palette.secondaryInk.opacity(0.6))
            Text("书库中未找到匹配内容")
                .font(.system(size: 17, weight: .medium, design: .serif))
                .foregroundStyle(palette.ink)
            Text("可以直接在应用内网页中查找，并自动识别 PDF / TXT 导入书库。")
                .font(.system(size: 12.5))
                .foregroundStyle(palette.secondaryInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            HStack(spacing: 10) {
                Button {
                    openWebSearch(for: trimmedSearchQuery)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 12, weight: .semibold))
                        Text(isDirectURL ? "打开网页" : L10n.fmt("网页搜索「%@」", trimmedSearchQuery))
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 34)
                    .background(palette.accent, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())

                Button {
                    searchQuery = ""
                } label: {
                    Text("清除搜索")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(palette.accent.opacity(0.11), in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())

                if activeCategoryFilter != .all {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedCategoryKey = "all"
                        }
                    } label: {
                        Text("在「全部」中搜索")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(palette.chip, in: Capsule())
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 20)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.7)
        }
    }

    private var categoryFilterStrip: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                categoryFilterPill(
                    title: L10n.tr("全部"),
                    count: library.books.count + library.notebookStore.notebooks.count + library.rssStore.feeds.count,
                    dotHex: nil,
                    isSelected: activeCategoryFilter == .all
                ) {
                    withAnimation(.snappy(duration: 0.2)) {
                        selectedCategoryKey = "all"
                    }
                }

                ForEach(library.categories) { category in
                    categoryFilterPill(
                        title: category.name,
                        count: library.bookCount(in: category.id),
                        dotHex: category.colorHex,
                        isSelected: activeCategoryFilter == .category(category.id)
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedCategoryKey = category.id.uuidString
                        }
                    }
                    .contextMenu {
                        Button {
                            isManageCategoriesPresented = true
                        } label: {
                            Label("管理分类", systemImage: "folder.badge.gearshape")
                        }

                        Button(role: .destructive) {
                            if selectedCategoryKey == category.id.uuidString {
                                selectedCategoryKey = "all"
                            }
                            library.deleteCategory(category.id)
                        } label: {
                            Label("删除分类", systemImage: "trash")
                        }
                    }
                }

                if !library.categories.isEmpty && library.uncategorizedBookCount() > 0 {
                    categoryFilterPill(
                        title: L10n.tr("未分类"),
                        count: library.uncategorizedBookCount(),
                        dotHex: nil,
                        isSelected: activeCategoryFilter == .uncategorized
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedCategoryKey = "uncategorized"
                        }
                    }
                }

                Button {
                    isManageCategoriesPresented = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: library.categories.isEmpty ? "folder.badge.plus" : "slider.horizontal.3")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(library.categories.isEmpty ? "新建分类" : "管理分类")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .liquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("管理分类")
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func categoryFilterPill(
        title: String,
        count: Int,
        dotHex: UInt32?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotHex {
                    Circle()
                        .fill(Color(hex: dotHex))
                        .frame(width: 7, height: 7)
                }

                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))

                Text("\(count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .opacity(isSelected ? 0.78 : 0.65)
            }
            .foregroundStyle(
                isSelected
                    ? (activeTheme == .night ? palette.backgroundTop : Color.white)
                    : palette.ink.opacity(0.86)
            )
            .padding(.horizontal, 12)
            .frame(height: 32)
            .liquidGlassCapsule(
                tint: isSelected ? palette.ink : nil,
                interactive: true
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyCategoryState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(palette.secondaryInk.opacity(0.6))
            Text("当前分类还没有书籍")
                .font(.system(size: 17, weight: .medium, design: .serif))
                .foregroundStyle(palette.ink)
            Text("在「全部」中长按书籍或点击「分类」按钮，即可把 PDF 或 TXT 添加到此分类。")
                .font(.system(size: 12.5))
                .foregroundStyle(palette.secondaryInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    selectedCategoryKey = "all"
                }
            } label: {
                Text("查看全部书籍")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(palette.accent.opacity(0.11), in: Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 20)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.7)
        }
    }

    private var viewModeBinding: Binding<LibraryViewMode> {
        Binding(
            get: { viewMode },
            set: { newValue in
                withAnimation(.snappy(duration: 0.2)) {
                    viewModeRawValue = newValue.rawValue
                }
            }
        )
    }

    private var viewModeSwitcher: some View {
        Picker("视图模式", selection: viewModeBinding) {
            ForEach(LibraryViewMode.allCases) { mode in
                Text(mode.shortTitle)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 124)
        .accessibilityLabel("切换书库视图模式")
    }

    private var detailedListContent: some View {
        let _ = library.bibTeXStore.revision
        return VStack(alignment: .leading, spacing: 28) {
            if !pdfBooks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    sectionHeader(
                        title: L10n.tr("PDF 文献"),
                        countText: L10n.fmt("%lld 篇", pdfBooks.count),
                        systemImage: "doc.richtext"
                    )

                    LazyVStack(spacing: 10) {
                        ForEach(pdfBooks) { book in
                            detailedPDFRow(book)
                        }
                    }
                }
            }

            if !txtBooks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    sectionHeader(
                        title: L10n.tr("TXT 书籍"),
                        countText: L10n.fmt("%lld 本", txtBooks.count),
                        systemImage: "book.closed"
                    )

                    LazyVStack(spacing: 10) {
                        ForEach(txtBooks) { book in
                            detailedTXTRow(book)
                        }
                    }
                }
            }

            if !filteredNotebooks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    sectionHeader(
                        title: L10n.tr("手写笔记"),
                        countText: L10n.fmt("%lld 篇", filteredNotebooks.count),
                        systemImage: "note.text"
                    )

                    LazyVStack(spacing: 10) {
                        ForEach(filteredNotebooks) { notebook in
                            detailedNotebookRow(notebook)
                        }
                    }
                }
            }

            if !filteredFeeds.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        sectionHeader(
                            title: L10n.tr("RSS 订阅"),
                            countText: L10n.fmt("%lld 个", filteredFeeds.count),
                            systemImage: "dot.radiowaves.up.forward"
                        )

                        Button {
                            refreshAllRSSFeeds()
                        } label: {
                            HStack(spacing: 4) {
                                if isRefreshingAllRSS {
                                    ProgressView()
                                        .controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                Text(isRefreshingAllRSS ? "刷新中…" : "全部刷新")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(palette.accent.opacity(0.11), in: Capsule())
                        }
                        .buttonStyle(PressableButtonStyle())
                        .disabled(isRefreshingAllRSS)
                    }

                    LazyVStack(spacing: 10) {
                        ForEach(filteredFeeds) { feed in
                            detailedRSSFeedRow(feed)
                        }
                    }
                }
            }
        }
    }

    private func sectionHeader(title: String, countText: String, systemImage: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accent)
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .serif))
                .foregroundStyle(palette.ink)
            Text(countText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.secondaryInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(palette.chip, in: Capsule())
            Spacer()
        }
    }

    private func detailedPDFRow(_ book: ReaderBook) -> some View {
        let bib = library.bibTeXStore.entry(for: book.id)
        let bookCats = library.categories(for: book)
        let displayTitle = (bib?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? bib!.title
            : book.title

        return HStack(alignment: .top, spacing: 14) {
            Button {
                path.append(.book(book))
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    MiniBookThumbnail(book: book, coverURL: library.coverURL(for: book))
                        .frame(width: 48, height: 66)
                        .allowsHitTesting(false)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(displayTitle)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let bib, !bib.authors.isEmpty {
                            Text(formattedAuthors(bib.authors))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }

                        if let bib {
                            detailedBibTagsRow(bib)
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkle.magnifyingglass")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("尚未补全 BibTeX 文献信息")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(palette.secondaryInk.opacity(0.75))
                        }

                        if !bookCats.isEmpty {
                            bookCategoryChipsRow(bookCats)
                        }

                        detailedProgressMetaRow(for: book)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Three trailing action pills stacked top-to-bottom from longest to shortest.
            VStack(alignment: .trailing, spacing: 5) {
                Button {
                    bibSheetBook = book
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "graduationcap")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(bib == nil ? "补足 Bib" : "BibTeX")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 9)
                    .frame(height: 25)
                    .background(palette.accent.opacity(0.11), in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("查看或补足 \(book.title) 的 BibTeX")

                Button {
                    categorySheetBook = book
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("分类")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.chip, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("设置 \(book.title) 的分类")

                Button {
                    copyBibTeX(for: book)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                        .frame(width: 26, height: 24)
                        .background(palette.chip, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("复制 \(book.title) 的 BibTeX")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.7)
        }
        .contextMenu {
            bookContextMenu(book)
        }
    }

    private func detailedBibTagsRow(_ bib: BibEntry) -> some View {
        HStack(spacing: 6) {
            if !bib.year.isEmpty {
                Text(bib.year)
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(palette.accent.opacity(0.11), in: Capsule())
            }

            if !bib.venue.isEmpty {
                Text(bib.venue)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.ink.opacity(0.80))
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(palette.chip, in: Capsule())
            } else if !bib.arxivID.isEmpty {
                Text("arXiv:\(bib.arxivID)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.ink.opacity(0.80))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(palette.chip, in: Capsule())
            }

            Text(bib.resolvedCitationKey)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(palette.chip.opacity(0.75), in: Capsule())

            if !bib.doi.isEmpty {
                Text("DOI:\(bib.doi)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            }
        }
    }

    private func detailedProgressMetaRow(for book: ReaderBook) -> some View {
        HStack(spacing: 10) {
            Text(book.wasOpened ? progressLabel(for: book) : "未读")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(book.wasOpened ? palette.accent : palette.secondaryInk)

            Capsule()
                .fill(palette.secondaryInk.opacity(0.14))
                .frame(width: 58, height: 2.5)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(palette.accent)
                        .frame(width: 58 * book.progress)
                }
                .opacity(book.wasOpened ? 1 : 0.45)

            Text(formattedFileSize(book.fileSize))
                .font(.system(size: 10.5))
                .foregroundStyle(palette.secondaryInk.opacity(0.75))

            Spacer(minLength: 0)
        }
        .padding(.top, 1)
    }

    private func detailedTXTRow(_ book: ReaderBook) -> some View {
        let bookCats = library.categories(for: book)
        return HStack(alignment: .top, spacing: 14) {
            Button {
                path.append(.book(book))
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    MiniBookThumbnail(book: book, coverURL: library.coverURL(for: book))
                        .frame(width: 48, height: 66)
                        .allowsHitTesting(false)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(book.title)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if !bookCats.isEmpty {
                            bookCategoryChipsRow(bookCats)
                        }

                        detailedProgressMetaRow(for: book)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 5) {
                Button {
                    beginRename(for: book)
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("重命名")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.chip, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("重命名 \(book.title)")

                Button {
                    categorySheetBook = book
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("分类")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.chip, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("设置 \(book.title) 的分类")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.7)
        }
        .contextMenu {
            bookContextMenu(book)
        }
    }

    private func bookCategoryChipsRow(_ categories: [ReaderCategory]) -> some View {
        HStack(spacing: 5) {
            ForEach(categories.prefix(4)) { category in
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color(hex: category.colorHex))
                        .frame(width: 5.5, height: 5.5)
                    Text(category.name)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.ink.opacity(0.78))
                        .lineLimit(1)
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Color(hex: category.colorHex).opacity(0.11), in: Capsule())
            }
            if categories.count > 4 {
                Text("+\(categories.count - 4)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryInk)
            }
        }
    }

    @ViewBuilder
    private func bookContextMenu(_ book: ReaderBook) -> some View {
        Button {
            path.append(.book(book))
        } label: {
            Label(book.wasOpened ? "继续阅读" : "开始阅读", systemImage: "book")
        }

        Button {
            categorySheetBook = book
        } label: {
            Label("添加到分类…", systemImage: "folder.badge.plus")
        }

        Button {
            beginRename(for: book)
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        if book.format == .pdf {
            Button {
                bibSheetBook = book
            } label: {
                Label("查看 / 补足 BibTeX", systemImage: "graduationcap")
            }

            Button {
                copyBibTeX(for: book)
            } label: {
                Label("复制 BibTeX", systemImage: "doc.on.doc")
            }
        }

        Divider()

        Button(role: .destructive) {
            activeAlert = .delete(book)
        } label: {
            Label("删除", systemImage: "trash")
        }
    }

    private func formattedAuthors(_ authors: [String]) -> String {
        if authors.count <= 3 {
            return authors.joined(separator: ", ")
        }
        return L10n.fmt("%@ 等 %lld 人", authors.prefix(3).joined(separator: ", "), authors.count)
    }

    private func formattedFileSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(bytes, 0), countStyle: .file)
    }

    private func bookButton(_ book: ReaderBook) -> some View {
        let _ = library.bibTeXStore.revision
        let bibCitation = book.format == .pdf
            ? library.bibTeXStore.entry(for: book.id)?.shortCitationLabel
            : nil
        let bookCats = library.categories(for: book)

        return Button {
            path.append(.book(book))
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                BookCoverView(book: book, coverURL: library.coverURL(for: book))

                VStack(alignment: .leading, spacing: 6) {
                    Text(book.title)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    if let bibCitation, !bibCitation.isEmpty {
                        Text(bibCitation)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondaryInk.opacity(0.86))
                            .lineLimit(1)
                    }

                    if !bookCats.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(bookCats.prefix(2)) { cat in
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(Color(hex: cat.colorHex))
                                        .frame(width: 5, height: 5)
                                    Text(cat.name)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(palette.secondaryInk)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(Color(hex: cat.colorHex).opacity(0.11), in: Capsule())
                            }
                            if bookCats.count > 2 {
                                Text("+\(bookCats.count - 2)")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.secondaryInk)
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        if book.wasOpened {
                            Text(progressLabel(for: book))
                                .foregroundStyle(palette.accent)
                        } else {
                            Text("未读")
                                .foregroundStyle(palette.secondaryInk)
                        }

                        Spacer(minLength: 4)

                        Text(book.format.title)
                            .foregroundStyle(palette.secondaryInk.opacity(0.72))
                    }
                    .font(.system(size: 10.5, weight: .medium))

                    Capsule()
                        .fill(palette.secondaryInk.opacity(0.12))
                        .frame(height: 2.5)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(palette.accent)
                                    .frame(width: proxy.size.width * book.progress)
                            }
                        }
                        .opacity(book.wasOpened ? 1 : 0.45)
                }
                .padding(.horizontal, 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            bookContextMenu(book)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.title)，\(book.format.title)，\(book.wasOpened ? progressLabel(for: book) : "未读")")
        .accessibilityHint("打开阅读")
    }

    private func detailedNotebookRow(_ notebook: ReaderNotebook) -> some View {
        let noteCats = library.categories(for: notebook)
        let linkedBooks = library.booksLinked(to: notebook.id)
        return HStack(alignment: .top, spacing: 14) {
            Button {
                path.append(.notebook(notebook.id))
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    NotePaperBackgroundView(
                        template: notebook.paperTemplate,
                        tone: notebook.paperTone,
                        isThumbnail: true
                    )
                    .frame(width: 48, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: 0.8)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil.and.outline")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(notebook.paperTone.inkColor.opacity(0.65))
                            .padding(4)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(notebook.title)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            Text(notebook.paperTemplate.title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.accent.opacity(0.11), in: Capsule())

                            Text(notebook.paperTone.title)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.chip, in: Capsule())

                            if !linkedBooks.isEmpty {
                                HStack(spacing: 3) {
                                    Image(systemName: "link")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text("已关联 \(linkedBooks.count) 本")
                                        .font(.system(size: 10.5, weight: .medium))
                                }
                                .foregroundStyle(palette.secondaryInk)
                            }
                        }

                        if !noteCats.isEmpty {
                            bookCategoryChipsRow(noteCats)
                        }

                        HStack(spacing: 10) {
                            Text("\(notebook.pageCount) 页")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.accent)

                            Text(notebook.updatedAt, style: .date)
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.secondaryInk.opacity(0.75))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 5) {
                Button {
                    renameDraftTitle = notebook.title
                    renameNotebookTarget = notebook
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("重命名")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.chip, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())

                Button(role: .destructive) {
                    activeAlert = .deleteNotebook(notebook)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("删除")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(Color.red.opacity(0.82))
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(Color.red.opacity(0.08), in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.7)
        }
        .contextMenu {
            notebookContextMenu(notebook)
        }
    }

    private func notebookCardButton(_ notebook: ReaderNotebook) -> some View {
        let noteCats = library.categories(for: notebook)
        return Button {
            path.append(.notebook(notebook.id))
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Color.clear
                    .aspectRatio(0.72, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        ZStack(alignment: .topLeading) {
                            NotePaperBackgroundView(
                                template: notebook.paperTemplate,
                                tone: notebook.paperTone,
                                isThumbnail: true
                            )

                            Rectangle()
                                .fill(notebook.paperTone.marginAccentColor.opacity(0.55))
                                .frame(width: 4)

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("NOTE")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(notebook.paperTone.inkColor.opacity(0.70))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            notebook.paperTone.inkColor.opacity(0.08),
                                            in: Capsule()
                                        )
                                    Spacer()
                                    Image(systemName: notebook.paperTemplate.systemImage)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(notebook.paperTone.inkColor.opacity(0.55))
                                }

                                Spacer()

                                Text(notebook.title)
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                    .foregroundStyle(notebook.paperTone.inkColor)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)

                                Text("\(notebook.paperTemplate.title) · \(notebook.paperTone.title)")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(notebook.paperTone.inkColor.opacity(0.62))
                            }
                            .padding(12)
                        }
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 0.8)
                }
                .shadow(color: Color.black.opacity(activeTheme == .night ? 0.30 : 0.08), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(notebook.title)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    if !noteCats.isEmpty {
                        bookCategoryChipsRow(noteCats)
                    }

                    HStack(spacing: 6) {
                        Text("\(notebook.pageCount) 页")
                            .foregroundStyle(palette.accent)
                        Spacer(minLength: 4)
                        Text("笔记")
                            .foregroundStyle(palette.secondaryInk.opacity(0.72))
                    }
                    .font(.system(size: 10.5, weight: .medium))
                }
                .padding(.horizontal, 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            notebookContextMenu(notebook)
        }
    }

    @ViewBuilder
    private func notebookContextMenu(_ notebook: ReaderNotebook) -> some View {
        Button {
            path.append(.notebook(notebook.id))
        } label: {
            Label("打开笔记", systemImage: "pencil.and.outline")
        }

        Button {
            renameDraftTitle = notebook.title
            renameNotebookTarget = notebook
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        Menu {
            ForEach(NotePaperTemplate.allCases) { tpl in
                Button {
                    library.notebookStore.updatePaper(notebook.id, template: tpl)
                } label: {
                    if notebook.paperTemplate == tpl {
                        Label(tpl.title, systemImage: "checkmark")
                    } else {
                        Text(tpl.title)
                    }
                }
            }
        } label: {
            Label("切换纸张材质", systemImage: "square.grid.2x2")
        }

        if !library.categories.isEmpty {
            Menu {
                ForEach(library.categories) { cat in
                    Button {
                        library.notebookStore.toggleCategory(cat.id, for: notebook.id)
                    } label: {
                        if notebook.categoryIDs.contains(cat.id) {
                            Label(cat.name, systemImage: "checkmark")
                        } else {
                            Text(cat.name)
                        }
                    }
                }
            } label: {
                Label("分类", systemImage: "folder")
            }
        }

        Divider()

        Button(role: .destructive) {
            activeAlert = .deleteNotebook(notebook)
        } label: {
            Label("删除笔记", systemImage: "trash")
        }
    }

    private func rssFeedCardButton(_ feed: RSSFeed) -> some View {
        let feedCats = library.categories(for: feed)
        let unread = library.rssStore.unreadCount(for: feed.id)
        let total = library.rssStore.articles(for: feed.id).count
        let latest = library.rssStore.latestHeadline(for: feed.id)
        let isRefreshing = library.rssStore.isRefreshing(feed.id)
        let accent = Color(hex: feed.accentHex)

        return Button {
            path.append(.rssFeed(feed.id))
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Color.clear
                    .aspectRatio(0.72, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        ZStack(alignment: .topLeading) {
                            LinearGradient(
                                colors: [
                                    accent.opacity(activeTheme == .night ? 0.34 : 0.17),
                                    activeTheme == .night ? Color(hex: 0x1D201D) : Color(hex: 0xFBF6EC)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )

                            Rectangle()
                                .fill(accent.opacity(0.85))
                                .frame(width: 4.5)

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    Text("RSS")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(accent, in: Capsule())

                                    Spacer()

                                    if isRefreshing {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else if unread > 0 {
                                        Text("\(unread)")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundStyle(accent)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(accent.opacity(0.14), in: Capsule())
                                    } else {
                                        Image(systemName: "dot.radiowaves.up.forward")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(accent.opacity(0.75))
                                    }
                                }

                                Spacer(minLength: 6)

                                Text(feed.title)
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)

                                if let latest, !latest.isEmpty {
                                    Text(latest)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(palette.secondaryInk)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                } else if !feed.summary.isEmpty {
                                    Text(feed.summary)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(palette.secondaryInk)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 2)

                                Text(feed.hostDisplay.uppercased())
                                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.secondaryInk.opacity(0.75))
                                    .lineLimit(1)
                            }
                            .padding(12)
                        }
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 0.8)
                }
                .shadow(color: Color.black.opacity(activeTheme == .night ? 0.30 : 0.08), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(feed.title)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    if !feedCats.isEmpty {
                        bookCategoryChipsRow(feedCats)
                    }

                    HStack(spacing: 6) {
                        if unread > 0 {
                            Text("\(unread) 篇未读")
                                .foregroundStyle(palette.accent)
                        } else if total > 0 {
                            Text("已读完 · \(total) 篇")
                                .foregroundStyle(palette.secondaryInk)
                        } else {
                            Text("点击拉取")
                                .foregroundStyle(palette.secondaryInk)
                        }
                        Spacer(minLength: 4)
                        Text("RSS")
                            .foregroundStyle(palette.secondaryInk.opacity(0.72))
                    }
                    .font(.system(size: 10.5, weight: .medium))
                }
                .padding(.horizontal, 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            rssFeedContextMenu(feed)
        }
    }

    private func detailedRSSFeedRow(_ feed: RSSFeed) -> some View {
        let feedCats = library.categories(for: feed)
        let unread = library.rssStore.unreadCount(for: feed.id)
        let total = library.rssStore.articles(for: feed.id).count
        let latest = library.rssStore.latestHeadline(for: feed.id)
        let isRefreshing = library.rssStore.isRefreshing(feed.id)
        let accent = Color(hex: feed.accentHex)

        return HStack(alignment: .top, spacing: 14) {
            Button {
                path.append(.rssFeed(feed.id))
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(accent.opacity(0.16))
                        Image(systemName: "dot.radiowaves.up.forward")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    .frame(width: 48, height: 66)
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(accent.opacity(0.28), lineWidth: 0.8)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(feed.title)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let latest, !latest.isEmpty {
                            Text("最新：\(latest)")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }

                        HStack(spacing: 6) {
                            Text(unread > 0 ? "\(unread) 未读" : "全部已读")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(unread > 0 ? palette.accent : palette.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    unread > 0 ? palette.accent.opacity(0.11) : palette.chip,
                                    in: Capsule()
                                )

                            Text(feed.hostDisplay)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.chip, in: Capsule())
                                .lineLimit(1)

                            if total > 0 {
                                Text("共 \(total) 篇")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(palette.secondaryInk.opacity(0.8))
                            }
                        }

                        if !feedCats.isEmpty {
                            bookCategoryChipsRow(feedCats)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 5) {
                Button {
                    refreshSingleFeed(feed)
                } label: {
                    HStack(spacing: 3.5) {
                        if isRefreshing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        Text(isRefreshing ? "刷新中" : "刷新")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.accent.opacity(0.11), in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(isRefreshing)

                Button {
                    renameDraftTitle = feed.title
                    renameFeedTarget = feed
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("重命名")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(palette.chip, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())

                Button(role: .destructive) {
                    activeAlert = .deleteRSSFeed(feed)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("取消")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(Color.red.opacity(0.82))
                    .padding(.horizontal, 8.5)
                    .frame(height: 24)
                    .background(Color.red.opacity(0.08), in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 0.7)
        }
        .contextMenu {
            rssFeedContextMenu(feed)
        }
    }

    @ViewBuilder
    private func rssFeedContextMenu(_ feed: RSSFeed) -> some View {
        Button {
            path.append(.rssFeed(feed.id))
        } label: {
            Label("打开阅读", systemImage: "newspaper")
        }

        Button {
            refreshSingleFeed(feed)
        } label: {
            Label("刷新订阅", systemImage: "arrow.clockwise")
        }

        Button {
            renameDraftTitle = feed.title
            renameFeedTarget = feed
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        Button {
            copyToClipboard(feed.feedURL)
            showToast(L10n.tr("已复制 RSS 订阅地址"))
        } label: {
            Label("复制订阅地址", systemImage: "doc.on.doc")
        }

        if !library.categories.isEmpty {
            Menu {
                ForEach(library.categories) { cat in
                    Button {
                        library.rssStore.toggleCategory(cat.id, for: feed.id)
                    } label: {
                        if feed.categoryIDs.contains(cat.id) {
                            Label(cat.name, systemImage: "checkmark")
                        } else {
                            Text(cat.name)
                        }
                    }
                }
            } label: {
                Label("分类", systemImage: "folder")
            }
        }

        Divider()

        Button(role: .destructive) {
            activeAlert = .deleteRSSFeed(feed)
        } label: {
            Label("取消订阅", systemImage: "trash")
        }
    }

    private func refreshSingleFeed(_ feed: RSSFeed) {
        Task {
            do {
                let delta = try await library.rssStore.refreshFeed(feed.id)
                showToast(delta > 0 ? L10n.fmt("「%@」更新了 %lld 篇新文章", feed.title, delta) : L10n.fmt("「%@」已是最新", feed.title))
            } catch {
                showToast(L10n.fmt("刷新失败：%@", error.localizedDescription))
            }
        }
    }

    private func refreshAllRSSFeeds() {
        guard !isRefreshingAllRSS else { return }
        isRefreshingAllRSS = true
        Task {
            defer { isRefreshingAllRSS = false }
            let result = await library.rssStore.refreshAllFeeds()
            if result.newArticles > 0 {
                showToast(L10n.fmt("已刷新 %lld 个订阅，新增 %lld 篇文章", result.refreshed, result.newArticles))
            } else if result.failed > 0 {
                showToast(L10n.fmt("已刷新 %lld 个订阅，%lld 个失败", result.refreshed, result.failed))
            } else {
                showToast(L10n.tr("全部订阅均已是最新"))
            }
        }
    }

    private func beginRename(for book: ReaderBook) {
        let currentTitle: String = {
            if book.format == .pdf,
               let bibTitle = library.bibTeXStore.entry(for: book.id)?.title.trimmingCharacters(in: .whitespacesAndNewlines),
               !bibTitle.isEmpty {
                return bibTitle
            }
            return book.title
        }()
        renameDraftTitle = currentTitle
        renameBookTarget = book
    }

    private func commitRename() {
        let trimmed = renameDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let target = renameBookTarget {
            renameBookTarget = nil
            guard !trimmed.isEmpty else { return }
            library.renameBook(target.id, title: trimmed)
            if target.format == .pdf, var bib = library.bibTeXStore.entry(for: target.id) {
                bib.title = trimmed
                library.bibTeXStore.save(bib, for: target.id)
            }
            showToast(L10n.tr("已重命名"))
        } else if let noteTarget = renameNotebookTarget {
            renameNotebookTarget = nil
            guard !trimmed.isEmpty else { return }
            library.notebookStore.renameNotebook(noteTarget.id, title: trimmed)
            showToast(L10n.tr("已重命名"))
        } else if let feedTarget = renameFeedTarget {
            renameFeedTarget = nil
            guard !trimmed.isEmpty else { return }
            library.rssStore.renameFeed(feedTarget.id, title: trimmed)
            showToast(L10n.tr("已重命名"))
        }
    }

    private func progressLabel(for book: ReaderBook) -> String {
        let percent = Int((book.progress * 100).rounded())
        if percent >= 100 { return L10n.tr("已读完") }
        return L10n.fmt("已读 %lld%%", max(0, percent))
    }

    private var emptyState: some View {
        VStack(spacing: 26) {
            EmptyLibraryArtwork(palette: palette)
                .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text("还没有书")
                    .font(.system(size: 27, weight: .medium, design: .serif))
                    .foregroundStyle(palette.ink)

                Text("导入一本 TXT 或 PDF，开始安静地读一会儿。")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                Button {
                    isImporterPresented = true
                } label: {
                    HStack(spacing: 8) {
                        PlusGlyph(size: 11)
                        Text("选择文件")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 22)
                    .frame(height: 44)
                    .foregroundStyle(.white)
                    .liquidGlassCapsule(tint: palette.accent, interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("选择文件")

                Button {
                    isCreateNotebookPresented = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("新建笔记")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .foregroundStyle(palette.ink)
                    .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.28), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新建手写笔记")

                Button {
                    isAddRSSPresented = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "dot.radiowaves.up.forward")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("添加 RSS")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .foregroundStyle(palette.ink)
                    .liquidGlassCapsule(tint: activeTheme.pageColor.opacity(0.28), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加 RSS 订阅")
            }

            HStack(spacing: 10) {
                FormatBadge(title: "TXT", palette: palette)
                FormatBadge(title: "PDF", palette: palette)
                FormatBadge(title: L10n.tr("笔记"), palette: palette)
                FormatBadge(title: "RSS", palette: palette)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, 20)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(palette.panel)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [5, 6]))
                }
        )
    }

    private var importingOverlay: some View {
        ZStack {
            Color.black.opacity(0.16)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(palette.accent)
                Text("正在导入…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.ink)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 22)
            .liquidGlassCard(cornerRadius: 20, tint: activeTheme.pageColor.opacity(0.32))
            .accessibilityElement(children: .combine)
        }
        .transition(.opacity)
    }

    private var fileDropTargetOverlay: some View {
        ZStack {
            Color.black.opacity(activeTheme == .night ? 0.45 : 0.20)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(palette.accent)
                Text("松开即可导入 PDF / TXT 到书库")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.ink)
                Text("支持同时拖入多个文件")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondaryInk)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .background(activeTheme.pageColor.opacity(0.75), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(palette.accent.opacity(0.65), style: StrokeStyle(lineWidth: 1.6, dash: [6, 5]))
            }
            .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
        }
        .allowsHitTesting(false)
    }

    private func openWebSearch(for rawQuery: String) {
        let cleaned = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isSearchFieldFocused = false
        path.append(.webBrowser(cleaned))
    }

    private func handleDroppedFileProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        Task {
            var resolvedURLs: [URL] = []
            for provider in fileProviders {
                if let url = await loadDroppedFileURL(from: provider) {
                    let ext = url.pathExtension.lowercased()
                    if ext == "pdf" || ext == "txt" {
                        resolvedURLs.append(url)
                    }
                }
            }
            guard !resolvedURLs.isEmpty else {
                showToast(L10n.tr("目前仅支持拖入 PDF 或 TXT 文件"))
                return
            }
            await importDroppedDocuments(resolvedURLs)
        }
        return true
    }

    private func loadDroppedFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let str = String(data: data, encoding: .utf8),
                          let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else if let str = item as? String,
                          let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func handleExternalOpenURL(_ incomingURL: URL) {
        guard incomingURL.isFileURL else { return }
        let ext = incomingURL.pathExtension.lowercased()
        guard ext == "pdf" || ext == "txt" else { return }
        importDocument(at: incomingURL)
    }

    private func importDroppedDocuments(_ urls: [URL]) async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }

        var importedBooks: [ReaderBook] = []
        var firstError: Error?
        for url in urls {
            do {
                let book = try await library.importFile(from: url)
                if case .category(let activeCatID) = activeCategoryFilter {
                    library.addCategory(activeCatID, to: book.id)
                }
                importedBooks.append(book)
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }

        if importedBooks.count == 1, let only = importedBooks.first {
            showToast(L10n.fmt("已导入「%@」", only.title))
            path = [.book(only)]
        } else if importedBooks.count > 1 {
            showToast(L10n.fmt("已导入 %lld 个文件到书库", importedBooks.count))
        } else if let firstError {
            activeAlert = .importFailure(firstError.localizedDescription)
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            importDocument(at: url)
        case .failure(let error):
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
                return
            }
            activeAlert = .importFailure(error.localizedDescription)
        }
    }

    private func importDocument(at url: URL) {
        guard !isImporting else { return }
        isImporting = true

        Task {
            defer { isImporting = false }
            do {
                let book = try await library.importFile(from: url)
                if case .category(let activeCatID) = activeCategoryFilter {
                    library.addCategory(activeCatID, to: book.id)
                }
                path.append(.book(book))
            } catch {
                activeAlert = .importFailure(error.localizedDescription)
            }
        }
    }

    private func copyBibTeX(for book: ReaderBook) {
        Task {
            if let existing = await library.bibTeXStore.loadIfNeeded(for: book.id) {
                copyToClipboard(existing.renderedBibTeX)
                showToast(L10n.fmt("已复制 BibTeX（%@）", existing.resolvedCitationKey))
            } else {
                showToast(L10n.tr("正在检索 BibTeX…"))
                let (entry, _) = await BibTeXLookupService.lookup(
                    pdfURL: library.fileURL(for: book),
                    fallbackTitle: book.title
                )
                library.bibTeXStore.save(entry, for: book.id)
                copyToClipboard(entry.renderedBibTeX)
                showToast(L10n.tr("已检索并复制 BibTeX"))
            }
        }
    }

    private func exportAllBibTeX() {
        let pdfIDs = pdfBooks.map(\.id)
        guard !pdfIDs.isEmpty else { return }
        let isFiltered: Bool = {
            if case .category = activeCategoryFilter { return true }
            return false
        }()
        Task {
            let combined = await library.bibTeXStore.exportCombinedBibTeX(for: pdfIDs)
            if combined.isEmpty {
                showToast(L10n.tr("尚未生成 BibTeX，请先打开文献检索"))
            } else {
                copyToClipboard(combined)
                showToast(isFiltered ? L10n.tr("已复制当前分类 BibTeX 到剪贴板") : L10n.tr("已复制全部 BibTeX 到剪贴板"))
            }
        }
    }

    private func copyToClipboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }

    private func makeAlert(_ alert: LibraryAlert) -> Alert {
        switch alert.kind {
        case .importFailure(let message):
            return Alert(
                title: Text("无法打开文件"),
                message: Text(message),
                dismissButton: .default(Text("好"))
            )
        case .delete(let book):
            return Alert(
                title: Text("删除《\(book.title)》？"),
                message: Text("文件会从 OpenReader 中移除，此操作无法撤销。"),
                primaryButton: .destructive(Text("删除")) {
                    library.delete(book)
                },
                secondaryButton: .cancel(Text("取消"))
            )
        case .deleteNotebook(let notebook):
            return Alert(
                title: Text("删除笔记「\(notebook.title)」？"),
                message: Text("笔记及其中所有手写页面会从 OpenReader 中移除，此操作无法撤销。"),
                primaryButton: .destructive(Text("删除")) {
                    library.deleteNotebook(notebook.id)
                },
                secondaryButton: .cancel(Text("取消"))
            )
        case .deleteRSSFeed(let feed):
            return Alert(
                title: Text("取消订阅「\(feed.title)」？"),
                message: Text("该 RSS 订阅及本地缓存文章会从 OpenReader 中移除。"),
                primaryButton: .destructive(Text("取消订阅")) {
                    library.deleteRSSFeed(feed.id)
                },
                secondaryButton: .cancel(Text("保留"))
            )
        case .storage(let message):
            return Alert(
                title: Text("书库保存失败"),
                message: Text(message),
                dismissButton: .default(Text("好"))
            )
        }
    }
}

private struct LibraryAlert: Identifiable {
    enum Kind {
        case importFailure(String)
        case delete(ReaderBook)
        case deleteNotebook(ReaderNotebook)
        case deleteRSSFeed(RSSFeed)
        case storage(String)
    }

    let id = UUID()
    let kind: Kind

    static func importFailure(_ message: String) -> LibraryAlert {
        LibraryAlert(kind: .importFailure(message))
    }

    static func delete(_ book: ReaderBook) -> LibraryAlert {
        LibraryAlert(kind: .delete(book))
    }

    static func deleteNotebook(_ notebook: ReaderNotebook) -> LibraryAlert {
        LibraryAlert(kind: .deleteNotebook(notebook))
    }

    static func deleteRSSFeed(_ feed: RSSFeed) -> LibraryAlert {
        LibraryAlert(kind: .deleteRSSFeed(feed))
    }

    static func storage(_ message: String) -> LibraryAlert {
        LibraryAlert(kind: .storage(message))
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

private struct PlusGlyph: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Capsule().frame(width: size, height: max(1.4, size * 0.16))
            Capsule().frame(width: max(1.4, size * 0.16), height: size)
        }
        .accessibilityHidden(true)
    }
}

private struct FormatBadge: View {
    let title: String
    let palette: LibraryPalette

    var body: some View {
        Text(title)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(palette.secondaryInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(palette.chip, in: Capsule())
    }
}

struct MiniBookThumbnail: View {
    let book: ReaderBook
    let coverURL: URL?

    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    if let coverURL, let coverImage = loadPlatformImage(from: coverURL) {
                        coverImage
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: book.format == .pdf
                                ? [Color(hex: 0x3D546B), Color(hex: 0x253545)]
                                : [Color(hex: 0x47524A), Color(hex: 0x2A322C)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )

                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(Color.black.opacity(0.18))
                                .frame(width: 4)
                            Spacer(minLength: 0)
                        }

                        VStack(spacing: 5) {
                            Image(systemName: book.format == .pdf ? "doc.richtext" : "book.closed")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.82))

                            Text(book.format.title)
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundStyle(Color.white.opacity(0.9))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.black.opacity(0.24), in: Capsule())
                        }
                        .padding(.leading, 3)
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.6)
        }
        .shadow(color: .black.opacity(0.10), radius: 5, x: 0, y: 3)
    }

    private func loadPlatformImage(from url: URL) -> Image? {
        #if canImport(UIKit)
        guard let uiImage = UIImage(contentsOfFile: url.path) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(contentsOfFile: url.path) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}

private struct EmptyLibraryArtwork: View {
    let palette: LibraryPalette

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [palette.accent.opacity(0.55), palette.accent.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 94, height: 130)
                .rotationEffect(.degrees(-10))
                .offset(x: -45, y: 8)
                .shadow(color: .black.opacity(0.12), radius: 9, x: 0, y: 6)

            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x747C58), Color(hex: 0x424A32)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 94, height: 130)
                .rotationEffect(.degrees(9))
                .offset(x: 43, y: 10)
                .shadow(color: .black.opacity(0.12), radius: 9, x: 0, y: 6)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette.paperCard)

                VStack(alignment: .leading, spacing: 8) {
                    Text("从一章开始")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(palette.ink)
                        .padding(.bottom, 4)

                    ForEach(0..<5, id: \.self) { index in
                        Capsule()
                            .fill(palette.secondaryInk.opacity(index == 4 ? 0.18 : 0.26))
                            .frame(width: index == 4 ? 42 : 78, height: 3)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 22)

                Rectangle()
                    .fill(palette.accent)
                    .frame(width: 13, height: 34)
                    .offset(x: 104, y: 0)
            }
            .frame(width: 122, height: 152)
            .shadow(color: .black.opacity(0.16), radius: 13, x: 0, y: 9)
        }
        .frame(width: 250, height: 175)
    }
}

private struct LibraryPalette {
    let ink: Color
    let secondaryInk: Color
    let accent: Color
    let panel: Color
    let chip: Color
    let hairline: Color
    let paperCard: Color
    let backgroundTop: Color
    let backgroundBottom: Color
    let glow: Color

    init(theme: ReaderTheme) {
        switch theme {
        case .paper:
            ink = Color(hex: 0x2D2922)
            secondaryInk = Color(hex: 0x82796B)
            accent = Color(hex: 0xA45E3C)
            panel = Color.white.opacity(0.32)
            chip = Color(hex: 0x2D2922).opacity(0.055)
            hairline = Color(hex: 0x4A4032).opacity(0.13)
            paperCard = Color(hex: 0xFBF6EC)
            backgroundTop = Color(hex: 0xF7F2E8)
            backgroundBottom = Color(hex: 0xEBE1D0)
            glow = Color(hex: 0xC78652)
        case .sage:
            ink = Color(hex: 0x293027)
            secondaryInk = Color(hex: 0x6F7A6B)
            accent = Color(hex: 0x55715B)
            panel = Color.white.opacity(0.36)
            chip = Color(hex: 0x293027).opacity(0.06)
            hairline = Color(hex: 0x3D4A3A).opacity(0.13)
            paperCard = Color(hex: 0xF5F8EF)
            backgroundTop = Color(hex: 0xEFF3E7)
            backgroundBottom = Color(hex: 0xDDE5D4)
            glow = Color(hex: 0x7A9C80)
        case .night:
            ink = Color(hex: 0xEEE8DD)
            secondaryInk = Color(hex: 0xA39E93)
            accent = Color(hex: 0xC68E5C)
            panel = Color.white.opacity(0.035)
            chip = Color.white.opacity(0.07)
            hairline = Color.white.opacity(0.10)
            paperCard = Color(hex: 0xF5EDDD)
            backgroundTop = Color(hex: 0x161814)
            backgroundBottom = Color(hex: 0x0D0F0C)
            glow = Color(hex: 0x9A6338)
        }
    }
}

private struct LibraryBackground: View {
    let palette: LibraryPalette

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [palette.backgroundTop, palette.backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(palette.glow.opacity(0.12))
                .frame(width: 520, height: 520)
                .blur(radius: 120)
                .offset(x: 210, y: -250)

            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 380, height: 380)
                .blur(radius: 100)
                .offset(x: -240, y: 300)

            LinearGradient(
                colors: [Color.white.opacity(0.05), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }
}

#Preview {
    LibraryView()
        .environment(LibraryStore())
}
