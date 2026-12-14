import SwiftUI

/// Zotero-inspired high-density professional workspace for OpenReader's Detailed library mode.
/// Removes large decorative hero banners in favor of a compact top toolbar, collection/type
/// filters, and a sortable multi-column tabular reference list across PDF, TXT, Notes, and RSS.
struct ZoteroLibraryWorkspaceView: View {
    let theme: ReaderTheme
    let books: [ReaderBook]
    let notebooks: [ReaderNotebook]
    let feeds: [RSSFeed]
    @Binding var selectedCategoryKey: String
    @Binding var searchQuery: String
    let isRefreshingAllRSS: Bool

    let onOpenBook: (ReaderBook) -> Void
    let onOpenNotebook: (UUID) -> Void
    let onOpenFeed: (UUID) -> Void

    let onOpenAbout: () -> Void
    let onOpenICloudSync: () -> Void
    let onOpenSettings: () -> Void
    let onOpenAddRSS: () -> Void
    let onOpenCreateNotebook: () -> Void
    let onOpenImportFile: () -> Void
    let onOpenManageCategories: () -> Void

    let onExportAllBibTeX: () -> Void
    let onRefreshAllRSS: () -> Void

    let onBibTeXBook: (ReaderBook) -> Void
    let onCopyBibTeXBook: (ReaderBook) -> Void
    let onCategoryBook: (ReaderBook) -> Void
    let onRenameBook: (ReaderBook) -> Void
    let onDeleteBook: (ReaderBook) -> Void

    let onRenameNotebook: (ReaderNotebook) -> Void
    let onDeleteNotebook: (ReaderNotebook) -> Void

    let onRefreshFeed: (RSSFeed) -> Void
    let onRenameFeed: (RSSFeed) -> Void
    let onCopyFeedURL: (RSSFeed) -> Void
    let onDeleteFeed: (RSSFeed) -> Void
    var onWebSearch: ((String) -> Void)? = nil
    var isDuoRailActive: Bool = false
    var isTopBarBesideStatus: Bool = false
    var topBarTopPadding: CGFloat = 10
    var topBarTrailingClearance: CGFloat = 0

    @Environment(LibraryStore.self) private var library
    @FocusState private var isSearchFocused: Bool

    private enum TypeFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case pdf = "PDF"
        case txt = "TXT"
        case note = "笔记"
        case rss = "RSS"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: L10n.tr("全部")
            case .pdf: "PDF"
            case .txt: "TXT"
            case .note: L10n.tr("笔记")
            case .rss: "RSS"
            }
        }

        var icon: String {
            switch self {
            case .all: "tray.full"
            case .pdf: "doc.richtext"
            case .txt: "book.closed"
            case .note: "note.text"
            case .rss: "dot.radiowaves.up.forward"
            }
        }
    }

    private enum SortColumn: String, CaseIterable {
        case title
        case creator
        case year
        case activity
    }

    private enum RowPayload {
        case book(ReaderBook)
        case notebook(ReaderNotebook)
        case feed(RSSFeed)
    }

    private struct TableRow: Identifiable {
        let id: String
        let payload: RowPayload
        let typeFilter: TypeFilter
        let title: String
        let creator: String
        let venueOrHost: String
        let citationKey: String
        let year: String
        let statusText: String
        let statusIsHighlighted: Bool
        let sizeOrCount: String
        let activityDate: Date
        let categories: [ReaderCategory]
        let accentColor: Color
    }

    @State private var typeFilter: TypeFilter = .all
    @State private var sortColumn: SortColumn = .activity
    @State private var sortAscending: Bool = false

    private var backgroundTop: Color {
        switch theme {
        case .paper: Color(hex: 0xF7F2E8)
        case .sage: Color(hex: 0xEFF3E7)
        case .night: Color(hex: 0x161814)
        }
    }

    private var backgroundBottom: Color {
        switch theme {
        case .paper: Color(hex: 0xEBE1D0)
        case .sage: Color(hex: 0xDDE5D4)
        case .night: Color(hex: 0x0D0F0C)
        }
    }

    private var ambientGlow: Color {
        switch theme {
        case .paper: Color(hex: 0xC78652)
        case .sage: Color(hex: 0x7A9C80)
        case .night: Color(hex: 0x9A6338)
        }
    }

    private var headerBg: Color {
        theme == .night ? Color.white.opacity(0.055) : theme.inkColor.opacity(0.045)
    }

    private var stripeBg: Color {
        theme == .night ? Color.white.opacity(0.028) : theme.inkColor.opacity(0.022)
    }

    private var hairline: Color {
        theme.inkColor.opacity(theme == .night ? 0.13 : 0.095)
    }

    private var allRowsUnfilteredByType: [TableRow] {
        let _ = library.bibTeXStore.revision
        let _ = library.notebookStore.revision
        let _ = library.rssStore.revision

        var items: [TableRow] = []
        items.reserveCapacity(books.count + notebooks.count + feeds.count)

        for book in books {
            let cats = library.categories(for: book)
            if book.format == .pdf {
                let bib = library.bibTeXStore.entry(for: book.id)
                let title = (bib?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? bib!.title
                    : book.title
                let creator: String = {
                    guard let authors = bib?.authors, !authors.isEmpty else { return "—" }
                    if authors.count == 1 { return authors[0] }
                    if authors.count == 2 { return "\(authors[0]), \(authors[1])" }
                    return "\(authors[0]) et al."
                }()
                let venue: String = {
                    if let v = bib?.venue, !v.isEmpty { return v }
                    if let ax = bib?.arxivID, !ax.isEmpty { return "arXiv:\(ax)" }
                    return ""
                }()
                let year = bib?.year ?? ""
                let citeKey = bib?.resolvedCitationKey ?? ""
                let pct = Int((book.progress * 100).rounded())
                let status = book.wasOpened ? (pct >= 100 ? L10n.tr("已读完") : "\(pct)%") : L10n.tr("未读")
                items.append(
                    TableRow(
                        id: "book-\(book.id.uuidString)",
                        payload: .book(book),
                        typeFilter: .pdf,
                        title: title,
                        creator: creator,
                        venueOrHost: venue,
                        citationKey: citeKey,
                        year: year.isEmpty ? "—" : year,
                        statusText: status,
                        statusIsHighlighted: book.wasOpened,
                        sizeOrCount: ByteCountFormatter.string(fromByteCount: max(book.fileSize, 0), countStyle: .file),
                        activityDate: book.activityDate,
                        categories: cats,
                        accentColor: Color(hex: 0x3A6082)
                    )
                )
            } else {
                let pct = Int((book.progress * 100).rounded())
                let status = book.wasOpened ? (pct >= 100 ? L10n.tr("已读完") : "\(pct)%") : L10n.tr("未读")
                items.append(
                    TableRow(
                        id: "book-\(book.id.uuidString)",
                        payload: .book(book),
                        typeFilter: .txt,
                        title: book.title,
                        creator: L10n.tr("TXT 电子书"),
                        venueOrHost: "",
                        citationKey: "",
                        year: formattedYear(book.importedAt),
                        statusText: status,
                        statusIsHighlighted: book.wasOpened,
                        sizeOrCount: ByteCountFormatter.string(fromByteCount: max(book.fileSize, 0), countStyle: .file),
                        activityDate: book.activityDate,
                        categories: cats,
                        accentColor: Color(hex: 0x4E6E58)
                    )
                )
            }
        }

        for note in notebooks {
            let linkedCount = library.booksLinked(to: note.id).count
            let meta = linkedCount > 0 ? L10n.fmt("已关联 %lld 本", linkedCount) : "\(note.paperTemplate.title) · \(note.paperTone.title)"
            items.append(
                TableRow(
                    id: "note-\(note.id.uuidString)",
                    payload: .notebook(note),
                    typeFilter: .note,
                    title: note.title,
                    creator: meta,
                    venueOrHost: L10n.tr("手写笔记"),
                    citationKey: "",
                    year: formattedYear(note.updatedAt),
                    statusText: L10n.fmt("%lld 页", note.pageCount),
                    statusIsHighlighted: true,
                    sizeOrCount: note.paperTemplate.title,
                    activityDate: note.activityDate,
                    categories: library.categories(for: note),
                    accentColor: Color(hex: 0xA4713E)
                )
            )
        }

        for feed in feeds {
            let unread = library.rssStore.unreadCount(for: feed.id)
            let total = library.rssStore.articles(for: feed.id).count
            let latest = library.rssStore.latestHeadline(for: feed.id) ?? ""
            items.append(
                TableRow(
                    id: "rss-\(feed.id.uuidString)",
                    payload: .feed(feed),
                    typeFilter: .rss,
                    title: feed.title,
                    creator: feed.hostDisplay,
                    venueOrHost: latest,
                    citationKey: "",
                    year: formattedYear(feed.lastFetchedAt ?? feed.updatedAt),
                    statusText: unread > 0 ? L10n.fmt("%lld 未读", unread) : (total > 0 ? L10n.tr("已读完") : L10n.tr("待拉取")),
                    statusIsHighlighted: unread > 0,
                    sizeOrCount: L10n.fmt("%lld 篇", total),
                    activityDate: feed.activityDate,
                    categories: library.categories(for: feed),
                    accentColor: Color(hex: feed.accentHex)
                )
            )
        }

        return items
    }

    private var visibleRows: [TableRow] {
        let filtered = typeFilter == .all
            ? allRowsUnfilteredByType
            : allRowsUnfilteredByType.filter { $0.typeFilter == typeFilter }

        return filtered.sorted { lhs, rhs in
            let ordered: Bool
            switch sortColumn {
            case .title:
                ordered = lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case .creator:
                ordered = lhs.creator.localizedCaseInsensitiveCompare(rhs.creator) == .orderedAscending
            case .year:
                if lhs.year != rhs.year {
                    ordered = lhs.year < rhs.year
                } else {
                    ordered = lhs.activityDate < rhs.activityDate
                }
            case .activity:
                ordered = lhs.activityDate < rhs.activityDate
            }
            return sortAscending ? ordered : !ordered
        }
    }

    private func count(for filter: TypeFilter) -> Int {
        switch filter {
        case .all: return allRowsUnfilteredByType.count
        default: return allRowsUnfilteredByType.filter { $0.typeFilter == filter }.count
        }
    }

    private var hasAnyPDF: Bool {
        books.contains { $0.format == .pdf }
    }

    private var hasAnyRSS: Bool {
        !feeds.isEmpty
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let isCompactHeight = geo.size.height < 520
            let isWide = geo.size.width >= 900
            let showCreatorColumn = geo.size.width >= 600
            let showYearColumn = geo.size.width >= 520
            let landscapeHPad: CGFloat = isCompactHeight ? 20 : 24
            let landscapeBottomPad: CGFloat = isCompactHeight ? 16 : 20

            VStack(spacing: 10) {
                compactTopToolbar(
                    width: geo.size.width,
                    isLandscape: isLandscape,
                    isCompactHeight: isCompactHeight
                )

                if isWide {
                    HStack(spacing: 12) {
                        leftCollectionsSidebar
                            .frame(width: 214)

                        tableWorkspace(
                            showCreatorColumn: showCreatorColumn,
                            showYearColumn: showYearColumn,
                            showTopFilterStrip: false
                        )
                    }
                    .padding(.horizontal, isLandscape ? landscapeHPad : 14)
                    .padding(.bottom, isLandscape ? landscapeBottomPad : 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let isPhoneTable = geo.size.width < 560
                    VStack(spacing: isPhoneTable ? 8 : 10) {
                        compactFilterStrip
                            .padding(.horizontal, isLandscape ? max(0, landscapeHPad - 14) : 0)

                        tableWorkspace(
                            showCreatorColumn: showCreatorColumn,
                            showYearColumn: showYearColumn,
                            showTopFilterStrip: false,
                            isPhoneTable: isPhoneTable
                        )
                        .padding(.horizontal, isLandscape ? landscapeHPad : (isPhoneTable ? 10 : 14))
                        .padding(.bottom, isLandscape ? landscapeBottomPad : 12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                ambientCanvas
            }
        }
    }

    private var ambientCanvas: some View {
        ZStack {
            LinearGradient(
                colors: [backgroundTop, backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(ambientGlow.opacity(0.14))
                .frame(width: 480, height: 480)
                .blur(radius: 110)
                .offset(x: 200, y: -230)

            Circle()
                .fill(Color.white.opacity(theme == .night ? 0.04 : 0.10))
                .frame(width: 360, height: 360)
                .blur(radius: 95)
                .offset(x: -220, y: 280)
        }
        .ignoresSafeArea()
    }

    // MARK: - Compact Single-Row Liquid Glass Zotero Toolbar (No Hero Banner!)

    private func compactTopToolbar(
        width: CGFloat,
        isLandscape: Bool = false,
        isCompactHeight: Bool = false
    ) -> some View {
        let isPhoneWidth = width < 600 && !isDuoRailActive && !isTopBarBesideStatus
        let isCompactWidth = width < 860 || isTopBarBesideStatus
        let isIconOnlyPills = width < 740 || isTopBarBesideStatus
        let landscapeHPad: CGFloat = isCompactHeight ? 20 : 24

        return GlassEffectContainer(spacing: 7) {
            if isPhoneWidth {
                VStack(spacing: 8) {
                    // iPhone Row 1: Brand + utility icons + primary import
                    HStack(spacing: 7) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(theme.accentColor)
                            Image(systemName: "books.vertical.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 28, height: 28)
                        .shadow(color: theme.accentColor.opacity(0.24), radius: 5, y: 2)
                        .accessibilityHidden(true)

                        Text("OpenReader")
                            .font(.system(size: 17, weight: .semibold, design: .serif))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        compactToolbarIcon(
                            systemImage: library.syncEngine.backend.isConfigured ? "icloud" : "icloud.slash",
                            isAccent: library.syncEngine.status.isSyncing,
                            showBadge: library.syncEngine.backend.isConfigured && library.syncEngine.workingDiff.hasChanges,
                            accessibility: "iCloud 同步",
                            action: onOpenICloudSync
                        )

                        compactToolbarIcon(
                            systemImage: "gearshape",
                            accessibility: "设置",
                            action: onOpenSettings
                        )

                        compactToolbarIcon(
                            systemImage: "info.circle",
                            accessibility: "关于 OpenReader",
                            action: onOpenAbout
                        )

                        Button(action: onOpenImportFile) {
                            HStack(spacing: 3.5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("导入")
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开文件")
                    }

                    // iPhone Row 2: Full-width search + RSS + Notebook pills
                    HStack(spacing: 7) {
                        toolbarSearchCapsule
                            .frame(maxWidth: .infinity)

                        compactToolbarPill(
                            icon: "dot.radiowaves.up.forward",
                            label: "RSS",
                            accessibility: "添加 RSS 订阅",
                            action: onOpenAddRSS
                        )

                        compactToolbarPill(
                            icon: "square.and.pencil",
                            label: "笔记",
                            accessibility: "新建手写笔记",
                            action: onOpenCreateNotebook
                        )
                    }
                }
            } else {
                HStack(spacing: isCompactWidth ? 7 : 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.accentColor)
                        Image(systemName: "books.vertical.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 30, height: 30)
                    .shadow(color: theme.accentColor.opacity(0.24), radius: 5, y: 2)
                    .accessibilityHidden(true)

                    toolbarSearchCapsule
                        .frame(minWidth: isTopBarBesideStatus ? 100 : 160, maxWidth: isDuoRailActive ? .infinity : 420)
                        .layoutPriority(0)

                    if !isDuoRailActive {
                    Spacer(minLength: 4)

                    // Liquid Glass Compact Action Group
                    HStack(spacing: isCompactWidth ? 6 : 7) {
                        if isIconOnlyPills {
                            compactToolbarIcon(
                                systemImage: "dot.radiowaves.up.forward",
                                accessibility: "添加 RSS 订阅",
                                action: onOpenAddRSS
                            )

                            compactToolbarIcon(
                                systemImage: "square.and.pencil",
                                accessibility: "新建手写笔记",
                                action: onOpenCreateNotebook
                            )
                        } else {
                            compactToolbarPill(
                                icon: "dot.radiowaves.up.forward",
                                label: "RSS",
                                accessibility: "添加 RSS 订阅",
                                action: onOpenAddRSS
                            )

                            compactToolbarPill(
                                icon: "square.and.pencil",
                                label: "笔记",
                                accessibility: "新建手写笔记",
                                action: onOpenCreateNotebook
                            )
                        }

                        Button(action: onOpenImportFile) {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .bold))
                                Text(isCompactWidth ? "导入" : "导入文件")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开文件")

                        compactToolbarIcon(
                            systemImage: library.syncEngine.backend.isConfigured ? "icloud" : "icloud.slash",
                            isAccent: library.syncEngine.status.isSyncing,
                            showBadge: library.syncEngine.backend.isConfigured && library.syncEngine.workingDiff.hasChanges,
                            accessibility: "iCloud 同步",
                            action: onOpenICloudSync
                        )

                        compactToolbarIcon(
                            systemImage: "gearshape",
                            accessibility: "设置",
                            action: onOpenSettings
                        )

                        compactToolbarIcon(
                            systemImage: "info.circle",
                            accessibility: "关于 OpenReader",
                            action: onOpenAbout
                        )
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(.leading, isLandscape ? landscapeHPad : (isPhoneWidth ? 12 : 14))
        .padding(.trailing, isTopBarBesideStatus
            ? topBarTrailingClearance
            : (isDuoRailActive && !isLandscape ? 82 : (isLandscape ? landscapeHPad : (isPhoneWidth ? 12 : 14))))
        .padding(.top, isTopBarBesideStatus
            ? topBarTopPadding
            : (isLandscape ? (isCompactHeight ? 14 : 18) : (isPhoneWidth ? 8 : 10)))
    }

    private var toolbarSearchCapsule: some View {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDirectURL = WebSearchURLResolver.isDirectURLInput(trimmed)
        let hasLocalMatches = !books.isEmpty || !notebooks.isEmpty || !feeds.isEmpty

        return HStack(spacing: 6) {
            Image(systemName: isDirectURL ? "globe" : "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isSearchFocused ? theme.accentColor : theme.secondaryInkColor)

            TextField("搜索书库、笔记、RSS 或搜网页…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.inkColor)
                .focused($isSearchFocused)
                #if canImport(UIKit)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .onSubmit {
                    guard !trimmed.isEmpty else { return }
                    if isDirectURL || !hasLocalMatches {
                        onWebSearch?(trimmed)
                    }
                }

            if !trimmed.isEmpty {
                if let onWebSearch {
                    Button {
                        onWebSearch(trimmed)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "globe")
                                .font(.system(size: 10, weight: .semibold))
                            Text(isDirectURL ? "打开" : "网页")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 6.5)
                        .frame(height: 20)
                        .background(theme.accentColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .liquidGlassCapsule(
            tint: isSearchFocused ? theme.accentColor.opacity(0.14) : theme.pageColor.opacity(0.20)
        )
    }

    private func compactToolbarPill(
        icon: String,
        label: LocalizedStringKey?,
        accessibility: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                if let label {
                    Text(label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(theme.inkColor.opacity(0.90))
            .padding(.horizontal, label == nil ? 10 : 11)
            .frame(height: 34)
            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.24), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }

    private func compactToolbarIcon(
        systemImage: String,
        isAccent: Bool = false,
        showBadge: Bool = false,
        accessibility: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isAccent ? theme.accentColor : theme.inkColor.opacity(0.86))
                    .frame(width: 34, height: 34)
                    .liquidGlassCircle(interactive: true)
                    .contentShape(Circle())
                if showBadge {
                    Circle()
                        .fill(theme.accentColor)
                        .frame(width: 6.5, height: 6.5)
                        .offset(x: -4, y: 5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }

    // MARK: - Wide-Screen Liquid Glass Zotero Left Collections Sidebar

    private var leftCollectionsSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    sidebarSectionTitle("文库视图")
                    ForEach(TypeFilter.allCases) { item in
                        let selected = typeFilter == item && selectedCategoryKey == "all"
                        sidebarItemRow(
                            icon: item.icon,
                            title: item == .all ? L10n.tr("全部条目") : item.title,
                            count: count(for: item),
                            dotHex: nil,
                            isSelected: selected
                        ) {
                            withAnimation(.snappy(duration: 0.16)) {
                                selectedCategoryKey = "all"
                                typeFilter = item
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        sidebarSectionTitle("分类集合")
                        Spacer()
                        Button(action: onOpenManageCategories) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(theme.secondaryInkColor)
                                .frame(width: 22, height: 22)
                                .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("管理分类")
                    }

                    ForEach(library.categories) { cat in
                        let selected = selectedCategoryKey == cat.id.uuidString
                        sidebarItemRow(
                            icon: nil,
                            title: cat.name,
                            count: library.bookCount(in: cat.id),
                            dotHex: cat.colorHex,
                            isSelected: selected
                        ) {
                            withAnimation(.snappy(duration: 0.16)) {
                                selectedCategoryKey = cat.id.uuidString
                                typeFilter = .all
                            }
                        }
                    }

                    if !library.categories.isEmpty && library.uncategorizedBookCount() > 0 {
                        sidebarItemRow(
                            icon: "tray",
                            title: L10n.tr("未分类"),
                            count: library.uncategorizedBookCount(),
                            dotHex: nil,
                            isSelected: selectedCategoryKey == "uncategorized"
                        ) {
                            withAnimation(.snappy(duration: 0.16)) {
                                selectedCategoryKey = "uncategorized"
                                typeFilter = .all
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity)
        .background(theme.pageColor.opacity(theme == .night ? 0.48 : 0.52))
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(theme == .night ? 0.10 : 0.45),
                    lineWidth: 0.8
                )
        }
        .shadow(color: .black.opacity(theme == .night ? 0.28 : 0.06), radius: 14, y: 4)
    }

    private func sidebarSectionTitle(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(theme.secondaryInkColor)
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
    }

    private func sidebarItemRow(
        icon: String?,
        title: String,
        count: Int,
        dotHex: UInt32?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let dotHex {
                    Circle()
                        .fill(Color(hex: dotHex))
                        .frame(width: 7, height: 7)
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isSelected ? theme.accentColor : theme.secondaryInkColor)
                        .frame(width: 14)
                }

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? theme.inkColor : theme.inkColor.opacity(0.84))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondaryInkColor)
            }
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(
                isSelected ? theme.accentColor.opacity(theme == .night ? 0.22 : 0.13) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Compact Liquid Glass Filter Strip (Portrait / Medium Screens)

    private var compactFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    // Type filter Liquid Glass capsules
                    ForEach(TypeFilter.allCases) { item in
                        let selected = typeFilter == item
                        Button {
                            withAnimation(.snappy(duration: 0.16)) {
                                typeFilter = item
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                Text(item.title)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                Text("\(count(for: item))")
                                    .font(.system(size: 10, weight: .medium))
                                    .monospacedDigit()
                                    .opacity(0.76)
                            }
                            .foregroundStyle(
                                selected
                                    ? (theme == .night ? backgroundTop : Color.white)
                                    : theme.inkColor.opacity(0.86)
                            )
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .liquidGlassCapsule(
                                tint: selected ? theme.inkColor : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if !library.categories.isEmpty {
                        Divider()
                            .frame(height: 16)
                            .overlay(hairline)
                            .padding(.horizontal, 2)

                        compactCategoryTab(title: L10n.tr("全部分类"), dotHex: nil, isSelected: selectedCategoryKey == "all") {
                            selectedCategoryKey = "all"
                        }

                        ForEach(library.categories) { cat in
                            compactCategoryTab(
                                title: cat.name,
                                dotHex: cat.colorHex,
                                isSelected: selectedCategoryKey == cat.id.uuidString
                            ) {
                                selectedCategoryKey = cat.id.uuidString
                            }
                        }

                        if library.uncategorizedBookCount() > 0 {
                            compactCategoryTab(
                                title: L10n.tr("未分类"),
                                dotHex: nil,
                                isSelected: selectedCategoryKey == "uncategorized"
                            ) {
                                selectedCategoryKey = "uncategorized"
                            }
                        }
                    }

                    Button(action: onOpenManageCategories) {
                        HStack(spacing: 3.5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("分类")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(theme.secondaryInkColor)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
        }
    }

    private func compactCategoryTab(
        title: String,
        dotHex: UInt32?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.16)) { action() }
        } label: {
            HStack(spacing: 4) {
                if let dotHex {
                    Circle()
                        .fill(Color(hex: dotHex))
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? theme.accentColor : theme.inkColor.opacity(0.82))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .liquidGlassCapsule(
                tint: isSelected ? theme.accentColor.opacity(0.16) : nil,
                interactive: true
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Zotero Tabular Reference List

    private func tableWorkspace(
        showCreatorColumn: Bool,
        showYearColumn: Bool,
        showTopFilterStrip: Bool,
        isPhoneTable: Bool = false
    ) -> some View {
        let rows = visibleRows

        return VStack(spacing: 0) {
            if showTopFilterStrip {
                compactFilterStrip
            }

            // Column Header Row
            HStack(spacing: isPhoneTable ? 6 : 8) {
                Text("类型")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                    .frame(width: isPhoneTable ? 28 : 34, alignment: .center)

                sortableColumnHeader("标题", column: .title, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if showCreatorColumn {
                    sortableColumnHeader("作者 / 来源", column: .creator, alignment: .leading)
                        .frame(width: 155, alignment: .leading)
                }

                if showYearColumn {
                    sortableColumnHeader("年份", column: .year, alignment: .trailing)
                        .frame(width: 48, alignment: .trailing)
                }

                sortableColumnHeader("状态", column: .activity, alignment: .trailing)
                    .frame(width: isPhoneTable ? 50 : 58, alignment: .trailing)

                if !isPhoneTable {
                    Text("操作")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 82, alignment: .trailing)
                } else {
                    Color.clear
                        .frame(width: 26, height: 1)
                }
            }
            .padding(.horizontal, isPhoneTable ? 10 : 14)
            .frame(height: 30)
            .background(headerBg)

            Divider().overlay(hairline)

            if rows.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.55))
                    Text(searchQuery.isEmpty ? "当前视图暂无条目" : "未找到匹配的条目")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                    if typeFilter != .all || selectedCategoryKey != "all" || !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            typeFilter = .all
                            selectedCategoryKey = "all"
                        } label: {
                            Text("显示全部条目")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(theme.accentColor.opacity(0.11), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            zoteroRowView(
                                row,
                                isStriped: index.isMultiple(of: 2) == false,
                                showCreatorColumn: showCreatorColumn,
                                showYearColumn: showYearColumn,
                                isPhoneTable: isPhoneTable
                            )
                            Divider()
                                .overlay(hairline.opacity(0.65))
                                .padding(.leading, 14)
                        }
                    }
                }
            }

            Divider().overlay(hairline)

            // Compact Liquid Glass Status Bar
            bottomStatusBar(visibleCount: rows.count, isPhoneTable: isPhoneTable)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.pageColor.opacity(theme == .night ? 0.56 : 0.62))
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(theme == .night ? 0.10 : 0.48),
                    lineWidth: 0.85
                )
        }
        .shadow(color: .black.opacity(theme == .night ? 0.28 : 0.06), radius: 14, y: 4)
    }

    private func sortableColumnHeader(
        _ title: LocalizedStringKey,
        column: SortColumn,
        alignment: Alignment
    ) -> some View {
        let active = sortColumn == column
        return Button {
            if sortColumn == column {
                sortAscending.toggle()
            } else {
                sortColumn = column
                sortAscending = (column == .title || column == .creator)
            }
        } label: {
            HStack(spacing: 3) {
                if alignment == .trailing, active {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                if alignment != .trailing, active {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
            }
            .foregroundStyle(active ? theme.accentColor : theme.secondaryInkColor)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func zoteroRowView(
        _ row: TableRow,
        isStriped: Bool,
        showCreatorColumn: Bool,
        showYearColumn: Bool,
        isPhoneTable: Bool = false
    ) -> some View {
        HStack(spacing: isPhoneTable ? 6 : 8) {
            // Tappable main row area
            Button {
                openRow(row)
            } label: {
                HStack(spacing: isPhoneTable ? 7 : 8) {
                    // Type badge icon
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(row.accentColor.opacity(theme == .night ? 0.22 : 0.13))
                        Image(systemName: row.typeFilter.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(row.accentColor)
                    }
                    .frame(width: 28, height: 28)
                    .frame(width: isPhoneTable ? 28 : 34, alignment: .center)

                    // Title + compact secondary metadata line
                    VStack(alignment: .leading, spacing: 2.5) {
                        titleText(row.title)
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(isPhoneTable ? 2 : 1)
                            .truncationMode(.tail)

                        HStack(spacing: 5) {
                            if !showCreatorColumn, row.creator != "—" {
                                Text(row.creator)
                                    .lineLimit(1)
                            }
                            if !row.venueOrHost.isEmpty {
                                Text(row.venueOrHost)
                                    .lineLimit(1)
                            }
                            if !isPhoneTable, !row.citationKey.isEmpty {
                                Text(row.citationKey)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.secondaryInkColor.opacity(0.85))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 0.5)
                                    .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .lineLimit(1)
                            }
                            ForEach(row.categories.prefix(isPhoneTable ? 1 : 2)) { cat in
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(Color(hex: cat.colorHex))
                                        .frame(width: 5, height: 5)
                                    Text(cat.name)
                                        .lineLimit(1)
                                }
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor)
                            }
                        }
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryInkColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if showCreatorColumn {
                        Text(row.creator)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.inkColor.opacity(0.78))
                            .lineLimit(1)
                            .frame(width: 155, alignment: .leading)
                    }

                    if showYearColumn {
                        Text(row.year)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(theme.secondaryInkColor)
                            .frame(width: 48, alignment: .trailing)
                    }

                    VStack(alignment: .trailing, spacing: 1) {
                        Text(row.statusText)
                            .font(.system(size: 11, weight: row.statusIsHighlighted ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(row.statusIsHighlighted ? theme.accentColor : theme.secondaryInkColor)
                            .lineLimit(1)
                        Text(row.sizeOrCount)
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.secondaryInkColor.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(width: isPhoneTable ? 50 : 58, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Compact inline trailing actions
            if isPhoneTable {
                Menu {
                    rowContextMenu(for: row)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 26, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("更多操作")
            } else {
                rowInlineActions(for: row)
                    .frame(width: 82, alignment: .trailing)
            }
        }
        .padding(.horizontal, isPhoneTable ? 10 : 14)
        .padding(.vertical, isPhoneTable ? 9 : 8)
        .background(isStriped ? stripeBg : Color.clear)
        .contextMenu {
            rowContextMenu(for: row)
        }
    }

    private func titleText(_ raw: String) -> Text {
        if raw.contains("$") || raw.contains("\\(") {
            return Text(
                MarkdownInlineRenderer.render(
                    raw,
                    fontSize: 13.5,
                    baseWeight: .medium,
                    design: .default,
                    accentColor: theme.accentColor,
                    codeBackground: theme.inkColor.opacity(0.06)
                )
            )
        }
        return Text(raw).font(.system(size: 13.5, weight: .medium))
    }

    @ViewBuilder
    private func rowInlineActions(for row: TableRow) -> some View {
        switch row.payload {
        case .book(let book) where book.format == .pdf:
            HStack(spacing: 4) {
                tinyIconAction("graduationcap", tint: theme.accentColor, label: "BibTeX") {
                    onBibTeXBook(book)
                }
                tinyIconAction("folder", label: "分类") {
                    onCategoryBook(book)
                }
                tinyIconAction("doc.on.doc", label: "复制 BibTeX") {
                    onCopyBibTeXBook(book)
                }
            }

        case .book(let book):
            HStack(spacing: 4) {
                tinyIconAction("folder", label: "分类") {
                    onCategoryBook(book)
                }
                tinyIconAction("pencil", label: "重命名") {
                    onRenameBook(book)
                }
            }

        case .notebook(let notebook):
            HStack(spacing: 4) {
                tinyIconAction("pencil", label: "重命名") {
                    onRenameNotebook(notebook)
                }
                tinyIconAction("trash", tint: Color.red.opacity(0.8), label: "删除") {
                    onDeleteNotebook(notebook)
                }
            }

        case .feed(let feed):
            let refreshing = library.rssStore.isRefreshing(feed.id)
            HStack(spacing: 4) {
                Button {
                    onRefreshFeed(feed)
                } label: {
                    Group {
                        if refreshing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                    }
                    .foregroundStyle(theme.accentColor)
                    .frame(width: 24, height: 24)
                    .background(theme.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(refreshing)
                .accessibilityLabel("刷新订阅")

                tinyIconAction("pencil", label: "重命名") {
                    onRenameFeed(feed)
                }

                tinyIconAction("trash", tint: Color.red.opacity(0.8), label: "取消订阅") {
                    onDeleteFeed(feed)
                }
            }
        }
    }

    private func tinyIconAction(
        _ systemImage: String,
        tint: Color? = nil,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint ?? theme.secondaryInkColor)
                .frame(width: 24, height: 24)
                .background(
                    (tint ?? theme.inkColor).opacity(tint != nil ? 0.11 : 0.055),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func rowContextMenu(for row: TableRow) -> some View {
        switch row.payload {
        case .book(let book):
            Button { onOpenBook(book) } label: {
                Label(book.wasOpened ? "继续阅读" : "开始阅读", systemImage: "book")
            }
            Button { onCategoryBook(book) } label: {
                Label("添加到分类…", systemImage: "folder.badge.plus")
            }
            Button { onRenameBook(book) } label: {
                Label("重命名", systemImage: "pencil")
            }
            if book.format == .pdf {
                Button { onBibTeXBook(book) } label: {
                    Label("查看 / 补足 BibTeX", systemImage: "graduationcap")
                }
                Button { onCopyBibTeXBook(book) } label: {
                    Label("复制 BibTeX", systemImage: "doc.on.doc")
                }
            }
            Divider()
            Button(role: .destructive) { onDeleteBook(book) } label: {
                Label("删除", systemImage: "trash")
            }

        case .notebook(let notebook):
            Button { onOpenNotebook(notebook.id) } label: {
                Label("打开笔记", systemImage: "pencil.and.outline")
            }
            Button { onRenameNotebook(notebook) } label: {
                Label("重命名", systemImage: "pencil")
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
            Button(role: .destructive) { onDeleteNotebook(notebook) } label: {
                Label("删除笔记", systemImage: "trash")
            }

        case .feed(let feed):
            Button { onOpenFeed(feed.id) } label: {
                Label("打开阅读", systemImage: "newspaper")
            }
            Button { onRefreshFeed(feed) } label: {
                Label("刷新订阅", systemImage: "arrow.clockwise")
            }
            Button { onRenameFeed(feed) } label: {
                Label("重命名", systemImage: "pencil")
            }
            Button { onCopyFeedURL(feed) } label: {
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
            Button(role: .destructive) { onDeleteFeed(feed) } label: {
                Label("取消订阅", systemImage: "trash")
            }
        }
    }

    private func bottomStatusBar(visibleCount: Int, isPhoneTable: Bool = false) -> some View {
        HStack(spacing: isPhoneTable ? 6 : 10) {
            Text(
                isPhoneTable
                    ? "\(visibleCount) 项 · PDF \(count(for: .pdf)) · TXT \(count(for: .txt))"
                    : "\(visibleCount) 项 · PDF \(count(for: .pdf)) · TXT \(count(for: .txt)) · 笔记 \(count(for: .note)) · RSS \(count(for: .rss))"
            )
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(theme.secondaryInkColor)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            Spacer(minLength: 6)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if hasAnyPDF {
                        Button(action: onExportAllBibTeX) {
                            HStack(spacing: 4) {
                                Image(systemName: "graduationcap")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(isPhoneTable ? "BibTeX" : "导出 BibTeX")
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(theme.accentColor)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .liquidGlassCapsule(tint: theme.accentColor.opacity(0.14), interactive: true)
                        }
                        .buttonStyle(.plain)
                    }

                    if hasAnyRSS {
                        Button(action: onRefreshAllRSS) {
                            HStack(spacing: 4) {
                                if isRefreshingAllRSS {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                Text(isRefreshingAllRSS ? "刷新中…" : "刷新全部 RSS")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(theme.accentColor)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .liquidGlassCapsule(tint: theme.accentColor.opacity(0.14), interactive: true)
                        }
                        .buttonStyle(.plain)
                        .disabled(isRefreshingAllRSS)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(headerBg.opacity(0.75))
    }

    private func openRow(_ row: TableRow) {
        switch row.payload {
        case .book(let book):
            onOpenBook(book)
        case .notebook(let notebook):
            onOpenNotebook(notebook.id)
        case .feed(let feed):
            onOpenFeed(feed.id)
        }
    }

    private func formattedYear(_ date: Date) -> String {
        let yr = Calendar.current.component(.year, from: date)
        return "\(yr)"
    }
}
