import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Add RSS Subscription Sheet

struct AddRSSFeedSheetView: View {
    let theme: ReaderTheme
    var initialCategoryID: UUID? = nil
    let onSubscribed: (RSSFeed) -> Void
    var onImportedOPML: ((Int) -> Void)? = nil

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var customTitle = ""
    @State private var selectedAccentHex: UInt32 = RSSFeed.paletteHexes[0]
    @State private var selectedCategoryIDs: Set<UUID> = []
    @State private var isFetching = false
    @State private var preview: ParsedRSSFeed?
    @State private var errorMessage: String?
    @State private var isOPMLImporterPresented = false

    private var trimmedURL: String {
        urlText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    urlInputSection

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.red)
                                .padding(.top, 1)
                            Text(errorMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(theme.inkColor)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }

                    if let preview {
                        previewCard(preview)
                    }

                    accentPickerSection

                    if !library.categories.isEmpty {
                        categoryPickerSection
                    }

                    curatedPresetsSection

                    opmlImportSection
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            }

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            footerActions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            if let initialCategoryID {
                selectedCategoryIDs = [initialCategoryID]
            }
            selectedAccentHex = RSSFeed.paletteHexes[library.rssStore.feeds.count % RSSFeed.paletteHexes.count]
        }
        .fileImporter(
            isPresented: $isOPMLImporterPresented,
            allowedContentTypes: [.xml, UTType(filenameExtension: "opml") ?? .xml],
            allowsMultipleSelection: false,
            onCompletion: handleOPMLImport
        )
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accentColor.opacity(theme == .night ? 0.20 : 0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: "dot.radiowaves.up.forward")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("添加 RSS 订阅")
                        .font(.system(size: 19, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("支持 RSS 2.0、Atom、JSON Feed 及网站自动发现 · 自动 iCloud 同步")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                }
            }

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                    .frame(width: 32, height: 32)
                    .background(theme.inkColor.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 15)
    }

    private var urlInputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("订阅地址 (RSS / Atom / 网站链接)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            HStack(spacing: 8) {
                TextField("https://rss.arxiv.org/rss/cs.AI", text: $urlText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundStyle(theme.inkColor)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit {
                        fetchPreview()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                    }

                Button {
                    fetchPreview()
                } label: {
                    HStack(spacing: 5) {
                        if isFetching {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(isFetching ? "解析中" : "解析")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(theme.inkColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(trimmedURL.isEmpty || isFetching)
                .opacity(trimmedURL.isEmpty ? 0.45 : 1)
            }
        }
    }

    private func previewCard(_ parsed: ParsedRSSFeed) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.green)
                Text("解析成功 · 获取到 \(parsed.articles.count) 篇文章")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("显示名称")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                TextField(parsed.title, text: $customTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            if !parsed.summary.isEmpty {
                Text(parsed.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryInkColor)
                    .lineLimit(2)
            }

            if let first = parsed.articles.first {
                Text("最新文章：\(first.title)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkColor.opacity(0.84))
                    .lineLimit(1)
            }
        }
        .padding(14)
        .background(Color.green.opacity(theme == .night ? 0.11 : 0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.green.opacity(0.26), lineWidth: 0.8)
        }
    }

    private var accentPickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("封面色系")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            HStack(spacing: 10) {
                ForEach(RSSFeed.paletteHexes, id: \.self) { hex in
                    let isSelected = selectedAccentHex == hex
                    Button {
                        selectedAccentHex = hex
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 28, height: 28)
                            if isSelected {
                                Circle()
                                    .strokeBorder(theme.inkColor, lineWidth: 2)
                                    .frame(width: 34, height: 34)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var categoryPickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("加入分类（可选）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(library.categories) { cat in
                        let selected = selectedCategoryIDs.contains(cat.id)
                        Button {
                            if selected {
                                selectedCategoryIDs.remove(cat.id)
                            } else {
                                selectedCategoryIDs.insert(cat.id)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color(hex: cat.colorHex))
                                    .frame(width: 6.5, height: 6.5)
                                Text(cat.name)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? theme.pageColor : theme.inkColor)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                selected ? theme.inkColor : theme.inkColor.opacity(0.06),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var curatedPresetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("精选推荐订阅")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], spacing: 8) {
                ForEach(RSSPresetFeed.curated) { preset in
                    let alreadySubscribed = library.rssStore.feeds.contains {
                        $0.normalizedFeedURLKey == RSSFeed.normalizeFeedURL(preset.feedURL).lowercased()
                    }
                    Button {
                        urlText = preset.feedURL
                        customTitle = preset.title
                        selectedAccentHex = preset.accentHex
                        fetchPreview()
                    } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color(hex: preset.accentHex))
                                .frame(width: 6, height: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(preset.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.inkColor)
                                        .lineLimit(1)
                                    if alreadySubscribed {
                                        Text("已订阅")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(theme.accentColor)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(theme.accentColor.opacity(0.12), in: Capsule())
                                    }
                                }
                                Text(preset.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.secondaryInkColor)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(theme.inkColor.opacity(0.07), lineWidth: 0.7)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var opmlImportSection: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("批量迁移订阅")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                Text("从其他 RSS 阅读器导入标准 .opml 订阅列表")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            Spacer()

            Button {
                isOPMLImporterPresented = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("导入 OPML")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(theme.accentColor)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(theme.accentColor.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(theme.inkColor.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var footerActions: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.inkColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .liquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                commitSubscribe()
            } label: {
                HStack(spacing: 6) {
                    if isFetching {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.pageColor)
                    }
                    Text(preview != nil ? "确认订阅" : "解析并订阅")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(theme.pageColor)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(trimmedURL.isEmpty || isFetching)
            .opacity(trimmedURL.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private func fetchPreview() {
        let target = trimmedURL
        guard !target.isEmpty, !isFetching else { return }
        isFetching = true
        errorMessage = nil

        Task {
            defer { isFetching = false }
            do {
                let parsed = try await RSSFeedService.fetchFeed(from: target)
                preview = parsed
                if customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    customTitle = parsed.title
                }
            } catch {
                preview = nil
                errorMessage = error.localizedDescription
            }
        }
    }

    private func commitSubscribe() {
        if let preview {
            let saved = library.rssStore.subscribe(
                parsed: preview,
                customTitle: customTitle,
                accentHex: selectedAccentHex,
                categoryIDs: Array(selectedCategoryIDs)
            )
            onSubscribed(saved)
            dismiss()
            return
        }

        let target = trimmedURL
        guard !target.isEmpty, !isFetching else { return }
        isFetching = true
        errorMessage = nil

        Task {
            defer { isFetching = false }
            do {
                let parsed = try await RSSFeedService.fetchFeed(from: target)
                let saved = library.rssStore.subscribe(
                    parsed: parsed,
                    customTitle: customTitle.isEmpty ? parsed.title : customTitle,
                    accentHex: selectedAccentHex,
                    categoryIDs: Array(selectedCategoryIDs)
                )
                onSubscribed(saved)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func handleOPMLImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = "无法读取 OPML 文件。"
                return
            }
            let entries = RSSFeedService.parseOPML(data: data)
            guard !entries.isEmpty else {
                errorMessage = "OPML 文件中未找到有效的 RSS 订阅项。"
                return
            }
            let count = library.rssStore.addSubscriptionsFromOPML(
                entries,
                categoryIDs: Array(selectedCategoryIDs)
            )
            onImportedOPML?(count)
            dismiss()
        case .failure(let error):
            let nsErr = error as NSError
            if nsErr.domain == NSCocoaErrorDomain && nsErr.code == NSUserCancelledError {
                return
            }
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Editorial RSS Reader View

struct RSSReaderView: View {
    let feedID: UUID
    var onSelectBook: ((ReaderBook) -> Void)? = nil
    var onSelectNotebook: ((UUID) -> Void)? = nil
    var onSelectFeed: ((UUID) -> Void)? = nil

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue
    @AppStorage(ReaderSettingsKeys.typographyPreset) private var typographyRawValue: String = ReaderTypographyPreset.normal.rawValue

    private enum ArticleFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case unread = "未读"
        case starred = "收藏"
        var id: String { rawValue }
        var title: String { L10n.tr(rawValue) }
    }

    private enum ReadingViewMode: String, CaseIterable, Identifiable {
        case reader
        case web
        var id: String { rawValue }
    }

    @State private var filter: ArticleFilter = .all
    @State private var searchQuery = ""
    @State private var selectedArticleID: String?
    @State private var readingMode: ReadingViewMode = .reader
    @State private var webController = RSSWebViewController()
    @State private var isImportingPDF = false
    @State private var importedBooksByURL: [String: ReaderBook] = [:]
    @State private var importedBannerBook: ReaderBook?
    @State private var importedBannerTask: Task<Void, Never>?
    @State private var isLibrarySidebarPresented = false
    @State private var isSettingsPresented = false
    @State private var isAIQAPresented = false
    @State private var isRightSidebarEligible = false
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private var typographyPreset: ReaderTypographyPreset {
        ReaderTypographyPreset(rawValue: typographyRawValue) ?? .normal
    }

    private var articleBodyFontSize: CGFloat {
        switch typographyPreset {
        case .compact: 14.5
        case .snug: 15.5
        case .normal: 16.5
        case .comfortable: 18.0
        case .relaxed: 19.5
        }
    }

    private var feed: RSSFeed? {
        let _ = library.rssStore.revision
        return library.rssStore.feed(id: feedID)
    }

    private var allArticles: [RSSArticle] {
        let _ = library.rssStore.revision
        return library.rssStore.articles(for: feedID)
    }

    private var filteredArticles: [RSSArticle] {
        let byFilter: [RSSArticle]
        switch filter {
        case .all:
            byFilter = allArticles
        case .unread:
            byFilter = allArticles.filter { !$0.isRead }
        case .starred:
            byFilter = allArticles.filter { $0.isStarred }
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byFilter }
        return byFilter.filter {
            $0.title.lowercased().contains(q)
                || $0.summary.lowercased().contains(q)
                || $0.author.lowercased().contains(q)
        }
    }

    private var selectedArticle: RSSArticle? {
        guard let selectedArticleID else { return nil }
        return allArticles.first(where: { $0.id == selectedArticleID })
    }

    private var unreadCount: Int {
        allArticles.reduce(0) { $0 + ($1.isRead ? 0 : 1) }
    }

    private var starredCount: Int {
        allArticles.reduce(0) { $0 + ($1.isStarred ? 1 : 0) }
    }

    var body: some View {
        DuoAdaptiveShell(
            background: { theme.backgroundColor },
            content: { duo in
        GeometryReader { geo in
            let isPhoneWidth = geo.size.width < 520
            let isCompactHeight = geo.size.height < 520
            let isTwoPane = geo.size.width >= 740 && !isCompactHeight
            let canDockAISidebar = geo.size.width >= 1020
            let activeArticle = selectedArticle ?? (isTwoPane ? filteredArticles.first : nil)
            let showDockedAISidebar = canDockAISidebar && isAIQAPresented && activeArticle != nil
            let aiSidebarWidth = min(max(geo.size.width * 0.34, 340), 420)

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        #if !os(macOS)
                        topBar(
                            isTwoPane: isTwoPane,
                            canDockAISidebar: canDockAISidebar,
                            isPhoneWidth: isPhoneWidth,
                            isCompactHeight: isCompactHeight,
                            isDuoRailActive: duo.isActive,
                            isTopBarBesideStatus: duo.isTopBarBesideStatus,
                            topBarTopPadding: duo.topBarTopPadding(barHeight: 34, fallback: 10),
                            topBarTrailingClearance: duo.topBarTrailingClearance
                        )

                        Divider()
                            .overlay(theme.inkColor.opacity(0.08))
                        #endif

                        if isTwoPane {
                            HStack(spacing: 0) {
                                articleListPane(isTwoPane: true)
                                    .frame(
                                        width: duo.isActive
                                            ? 272
                                            : min(showDockedAISidebar ? 290 : 350, max(265, geo.size.width * 0.28))
                                    )

                                Divider()
                                    .overlay(theme.inkColor.opacity(0.08))

                                if let article = activeArticle {
                                    articleReadingPane(article, showBackToList: false, isPhoneWidth: false)
                                } else {
                                    emptyReadingPlaceholder
                                }
                            }
                        } else {
                            if let article = selectedArticle {
                                articleReadingPane(article, showBackToList: true, isPhoneWidth: isPhoneWidth)
                            } else {
                                articleListPane(isTwoPane: false)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if showDockedAISidebar, let article = activeArticle {
                        rssAIQAPanelView(for: article, isSidebar: true)
                            .frame(width: aiSidebarWidth)
                            .padding(.top, 10)
                            .padding(.trailing, 10)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.snappy(duration: 0.26, extraBounce: 0.02), value: showDockedAISidebar)

                if isLibrarySidebarPresented {
                    Color.black.opacity(0.24)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.snappy(duration: 0.22)) {
                                isLibrarySidebarPresented = false
                            }
                        }
                        .transition(.opacity)

                    ReaderLibrarySidebarView(
                        currentBookID: nil,
                        currentNotebookID: nil,
                        currentFeedID: feedID,
                        theme: theme,
                        onSelectBook: { nextBook in
                            withAnimation(.snappy(duration: 0.2)) {
                                isLibrarySidebarPresented = false
                            }
                            onSelectBook?(nextBook)
                        },
                        onSelectNotebook: { nextID in
                            withAnimation(.snappy(duration: 0.2)) {
                                isLibrarySidebarPresented = false
                            }
                            onSelectNotebook?(nextID)
                        },
                        onSelectFeed: { nextFeedID in
                            withAnimation(.snappy(duration: 0.2)) {
                                isLibrarySidebarPresented = false
                            }
                            onSelectFeed?(nextFeedID)
                        },
                        onClose: {
                            withAnimation(.snappy(duration: 0.2)) {
                                isLibrarySidebarPresented = false
                            }
                        }
                    )
                    .frame(width: min(320, geo.size.width * 0.82))
                    .padding(.top, duo.isTopBarBesideStatus ? 16 : 0)
                    .transition(.move(edge: .leading))
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    if let importedBook = importedBannerBook {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.green)
                            Text(L10n.fmt("已导入书库：%@", importedBook.title))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .lineLimit(1)
                            if let onSelectBook {
                                Button {
                                    dismissImportedBanner()
                                    onSelectBook(importedBook)
                                } label: {
                                    Text("立即阅读")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(theme.pageColor)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(theme.accentColor, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule(tint: theme.pageColor.opacity(0.38))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if let toastMessage {
                        Text(toastMessage)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.inkColor)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .liquidGlassCapsule(tint: theme.pageColor.opacity(0.32))
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .allowsHitTesting(false)
                    }
                }
                #if os(macOS)
                .padding(.top, 12)
                #else
                .padding(.top, duo.isTopBarBesideStatus ? 76 : 64)
                #endif
            }
            .onChange(of: isTwoPane) { _, wide in
                if wide, selectedArticleID == nil, let first = filteredArticles.first {
                    selectedArticleID = first.id
                }
            }
            .onChange(of: canDockAISidebar) { _, eligible in
                isRightSidebarEligible = eligible
            }
            .onChange(of: selectedArticleID) { _, _ in
                if let article = selectedArticle, !hasWebURL(for: article) {
                    readingMode = .reader
                }
            }
            .onAppear {
                isRightSidebarEligible = canDockAISidebar
                webController.onDownloadedDocument = { tempURL, _, suggestedTitle in
                    importDownloadedPDFFile(at: tempURL, suggestedTitle: suggestedTitle, sourceKey: webController.currentURL?.absoluteString)
                }
                webController.onDownloadedPDF = { tempURL, suggestedTitle in
                    importDownloadedPDFFile(at: tempURL, suggestedTitle: suggestedTitle, sourceKey: webController.currentURL?.absoluteString)
                }
                library.rssStore.markOpened(feedID)
                if isTwoPane, selectedArticleID == nil, let first = filteredArticles.first {
                    selectedArticleID = first.id
                }
                // Auto-refresh if feed has no articles yet (e.g. imported via OPML)
                if allArticles.isEmpty {
                    refreshNow(silentIfEmpty: false)
                }
            }
        }
            },
            rightRail: { _ in
                duoRSSRightRail
            }
        )
        .readerHiddenNavigationBar()
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        #if os(macOS)
        .navigationBarBackButtonHidden(true)
        .navigationTitle(feed?.title ?? L10n.tr("RSS 订阅"))
        .navigationSubtitle(unreadCount > 0 ? L10n.fmt("%lld 篇未读", unreadCount) : L10n.tr("全部已读"))
        .toolbar {
            macRSSToolbarContent
        }
        .macWindowToolbarTheme(backgroundColor: theme.backgroundColor, colorScheme: theme.preferredColorScheme)
        #endif
        .sheet(isPresented: $isSettingsPresented) {
            ReaderSettingsView(title: "阅读设置")
                .readerSettingsSheetPresentation()
        }
        .sheet(isPresented: compactAISheetBinding) {
            if let article = selectedArticle ?? filteredArticles.first {
                rssAIQAPanelView(for: article, isSidebar: false)
                    #if os(macOS)
                    .frame(minWidth: 520, minHeight: 580)
                    #endif
            }
        }
    }

    private var compactAISheetBinding: Binding<Bool> {
        Binding(
            get: { isAIQAPresented && !isRightSidebarEligible },
            set: { newValue in
                if !newValue {
                    isAIQAPresented = false
                }
            }
        )
    }

    private func rssAIQAPanelView(for article: RSSArticle, isSidebar: Bool) -> some View {
        BookAIQASheetView(
            rssArticle: article,
            feedTitle: feed?.title ?? "RSS",
            theme: theme,
            buildContext: { _ in
                await buildArticleAIContext(for: article)
            },
            onClose: isSidebar ? {
                withAnimation(.snappy(duration: 0.24)) {
                    isAIQAPresented = false
                }
            } : nil
        )
    }

    // MARK: - macOS Native Window Toolbar

    #if os(macOS)
    @ToolbarContentBuilder
    private var macRSSToolbarContent: some ToolbarContent {
        let isRefreshing = library.rssStore.isRefreshing(feedID)
        let activeArticle = selectedArticle ?? filteredArticles.first

        ToolbarItemGroup(placement: .navigation) {
            Button {
                dismiss()
            } label: {
                Label("返回书库", systemImage: "chevron.left")
            }
            .help("返回书库")

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    isLibrarySidebarPresented.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .foregroundStyle(isLibrarySidebarPresented ? theme.accentColor : Color.primary)
            }
            .help("书库列表")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                refreshNow(silentIfEmpty: false)
            } label: {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .disabled(isRefreshing)
            .help("刷新订阅")

            if unreadCount > 0 {
                Button {
                    library.rssStore.markAllRead(in: feedID)
                    showToast(L10n.tr("已全部标为已读"))
                } label: {
                    Image(systemName: "checkmark.circle")
                }
                .help("全部标为已读")
            }

            if activeArticle != nil {
                let isAISidebarActive = isRightSidebarEligible && isAIQAPresented
                Button {
                    if isRightSidebarEligible {
                        withAnimation(.snappy(duration: 0.24)) {
                            isAIQAPresented.toggle()
                        }
                    } else {
                        isAIQAPresented = true
                    }
                } label: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(isAISidebarActive ? theme.accentColor : Color.primary)
                }
                .help("AI 解读当前文章")
            }

            Button {
                isSettingsPresented = true
            } label: {
                Image(systemName: "gearshape")
            }
            .help("阅读设置")
        }
    }
    #endif

    // MARK: - Top Bar

    private func topBar(
        isTwoPane: Bool,
        canDockAISidebar: Bool,
        isPhoneWidth: Bool,
        isCompactHeight: Bool = false,
        isDuoRailActive: Bool = false,
        isTopBarBesideStatus: Bool = false,
        topBarTopPadding: CGFloat = 10,
        topBarTrailingClearance: CGFloat = 0
    ) -> some View {
        let isRefreshing = library.rssStore.isRefreshing(feedID)
        let activeArticle = selectedArticle ?? (isTwoPane ? filteredArticles.first : nil)
        let btnSize: CGFloat = (isPhoneWidth || isCompactHeight || isTopBarBesideStatus) ? 34 : 36

        return HStack(spacing: isPhoneWidth ? 8 : 10) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        if !isTwoPane && selectedArticleID != nil {
                            withAnimation(.snappy(duration: 0.2)) {
                                selectedArticleID = nil
                            }
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.inkColor)
                            .frame(width: btnSize, height: btnSize)
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(!isTwoPane && selectedArticleID != nil ? "返回文章列表" : "返回书库")

                    if !isPhoneWidth || selectedArticleID == nil {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                isLibrarySidebarPresented.toggle()
                            }
                        } label: {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .frame(width: btnSize, height: btnSize)
                                .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开书库列表")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(feed?.title ?? "RSS 订阅")
                    .font(.system(size: isPhoneWidth ? 15 : 16, weight: .semibold, design: .serif))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    if unreadCount > 0 {
                        Text("\(unreadCount) 篇未读")
                            .foregroundStyle(theme.accentColor)
                    } else {
                        Text("全部已读")
                            .foregroundStyle(theme.secondaryInkColor)
                    }
                    if !isPhoneWidth, let fetched = feed?.lastFetchedAt {
                        Text("·")
                            .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
                        Text("更新于 \(fetched, style: .relative)")
                            .foregroundStyle(theme.secondaryInkColor)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            }

            Spacer(minLength: 6)

            if !isDuoRailActive {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if isPhoneWidth {
                        if activeArticle != nil {
                            Button {
                                isAIQAPresented = true
                            } label: {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.accentColor)
                                    .frame(width: btnSize, height: btnSize)
                                    .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("AI 解读当前文章")
                        } else {
                            Button {
                                refreshNow(silentIfEmpty: false)
                            } label: {
                                Group {
                                    if isRefreshing {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 13.5, weight: .semibold))
                                    }
                                }
                                .foregroundStyle(theme.inkColor)
                                .frame(width: btnSize, height: btnSize)
                                .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(isRefreshing)
                            .accessibilityLabel("刷新订阅")
                        }

                        Menu {
                            if selectedArticleID != nil {
                                Button {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        isLibrarySidebarPresented.toggle()
                                    }
                                } label: {
                                    Label("书库列表", systemImage: "sidebar.left")
                                }

                                Button {
                                    refreshNow(silentIfEmpty: false)
                                } label: {
                                    Label("刷新订阅", systemImage: "arrow.clockwise")
                                }
                                .disabled(isRefreshing)
                            }

                            if unreadCount > 0 {
                                Button {
                                    library.rssStore.markAllRead(in: feedID)
                                    showToast(L10n.tr("已全部标为已读"))
                                } label: {
                                    Label("全部标为已读", systemImage: "checkmark.circle")
                                }
                            }

                            Button {
                                isSettingsPresented = true
                            } label: {
                                Label("阅读设置", systemImage: "gearshape")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .frame(width: btnSize, height: btnSize)
                                .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("更多操作")
                    } else {
                        Button {
                            refreshNow(silentIfEmpty: false)
                        } label: {
                            Group {
                                if isRefreshing {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 13.5, weight: .semibold))
                                }
                            }
                            .foregroundStyle(theme.inkColor)
                            .frame(width: btnSize, height: btnSize)
                            .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .disabled(isRefreshing)
                        .accessibilityLabel("刷新订阅")

                        if unreadCount > 0 {
                            Button {
                                library.rssStore.markAllRead(in: feedID)
                                showToast(L10n.tr("已全部标为已读"))
                            } label: {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(theme.inkColor)
                                    .frame(width: btnSize, height: btnSize)
                                    .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("全部标为已读")
                        }

                        if activeArticle != nil {
                            let isAISidebarActive = canDockAISidebar && isAIQAPresented
                            Button {
                                if canDockAISidebar {
                                    withAnimation(.snappy(duration: 0.24)) {
                                        isAIQAPresented.toggle()
                                    }
                                } else {
                                    isAIQAPresented = true
                                }
                            } label: {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(isAISidebarActive ? theme.pageColor : theme.accentColor)
                                    .frame(width: btnSize, height: btnSize)
                                    .liquidGlassCircle(
                                        tint: isAISidebarActive ? theme.accentColor : nil,
                                        interactive: true
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("AI 解读当前文章")
                        }

                        Button {
                            isSettingsPresented = true
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .frame(width: btnSize, height: btnSize)
                                .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("阅读设置")
                    }
                }
            }
            }
        }
        .padding(.leading, isPhoneWidth ? 12 : 16)
        .padding(.trailing, isTopBarBesideStatus ? topBarTrailingClearance : (isPhoneWidth ? 12 : 16))
        .padding(.top, isTopBarBesideStatus ? topBarTopPadding : ((isPhoneWidth || isCompactHeight) ? 6 : 10))
        .padding(.bottom, (isPhoneWidth || isCompactHeight) ? 6 : 10)
        .background(theme.pageColor.opacity(0.86))
    }

    private var duoRSSRightRail: some View {
        let isRefreshing = library.rssStore.isRefreshing(feedID)
        let activeArticle = selectedArticle ?? filteredArticles.first
        let isAISidebarActive = isRightSidebarEligible && isAIQAPresented

        return DuoRightActionRail(tint: theme.pageColor.opacity(0.24)) {
            if activeArticle != nil {
                DuoRailButton(
                    systemName: "sparkles",
                    label: "AI 解读当前文章",
                    foreground: isAISidebarActive ? .white : theme.accentColor,
                    filledAccent: isAISidebarActive ? theme.accentColor : nil
                ) {
                    if isRightSidebarEligible {
                        withAnimation(.snappy(duration: 0.24)) {
                            isAIQAPresented.toggle()
                        }
                    } else {
                        isAIQAPresented = true
                    }
                }
            }

            Button {
                refreshNow(silentIfEmpty: false)
            } label: {
                Group {
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                }
                .foregroundStyle(theme.inkColor)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing)
            .accessibilityLabel("刷新订阅")

            if unreadCount > 0 {
                DuoRailButton(
                    systemName: "checkmark.circle",
                    label: "全部标为已读",
                    foreground: theme.inkColor
                ) {
                    library.rssStore.markAllRead(in: feedID)
                    showToast(L10n.tr("已全部标为已读"))
                }
            }

            DuoRailDivider(color: theme.inkColor)

            DuoRailButton(
                systemName: "gearshape",
                label: "阅读设置",
                foreground: theme.inkColor
            ) {
                isSettingsPresented = true
            }
        }
    }

    // MARK: - Article List Pane

    private func articleListPane(isTwoPane: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                    TextField("搜索文章标题或摘要…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.inkColor)
                        .autocorrectionDisabled()
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(theme.inkColor.opacity(theme == .night ? 0.08 : 0.05), in: Capsule())

                HStack(spacing: 6) {
                    ForEach(ArticleFilter.allCases) { item in
                        let selected = filter == item
                        let badge: Int? = {
                            switch item {
                            case .all: return allArticles.count
                            case .unread: return unreadCount
                            case .starred: return starredCount
                            }
                        }()
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                filter = item
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(item.title)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                if let badge, badge > 0 {
                                    Text("\(badge)")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .monospacedDigit()
                                        .opacity(selected ? 0.8 : 0.65)
                                }
                            }
                            .foregroundStyle(selected ? theme.pageColor : theme.inkColor.opacity(0.84))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                selected ? theme.inkColor : theme.inkColor.opacity(0.055),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if let errorText = library.rssStore.lastErrorByFeed[feedID] {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.orange)
                    Text(errorText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            if filteredArticles.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: filter == .starred ? "star" : "newspaper")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
                    Text(emptyListTitle)
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    if allArticles.isEmpty {
                        Button {
                            refreshNow(silentIfEmpty: false)
                        } label: {
                            Text("立即拉取文章")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                                .padding(.horizontal, 14)
                                .frame(height: 32)
                                .background(theme.accentColor.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredArticles) { article in
                            let isSelected = isTwoPane && (selectedArticleID ?? filteredArticles.first?.id) == article.id
                            articleListRow(article, isSelected: isSelected)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 20)
                }
                .refreshable {
                    await refreshAsync()
                }
            }
        }
        .background(theme.pageColor.opacity(theme == .night ? 0.5 : 0.45))
    }

    private var emptyListTitle: String {
        switch filter {
        case .all: return searchQuery.isEmpty ? L10n.tr("暂无文章") : L10n.tr("没有匹配的文章")
        case .unread: return L10n.tr("所有文章都已读完")
        case .starred: return L10n.tr("还没有收藏的文章")
        }
    }

    private func articleListRow(_ article: RSSArticle, isSelected: Bool) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.18)) {
                selectedArticleID = article.id
            }
            if !article.isRead {
                library.rssStore.markArticleRead(article.id, in: feedID, isRead: true)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 7) {
                    if !article.isRead {
                        Circle()
                            .fill(theme.accentColor)
                            .frame(width: 7, height: 7)
                            .padding(.top, 6)
                    }

                    Text(article.title)
                        .font(.system(size: 14.5, weight: article.isRead ? .medium : .semibold, design: .serif))
                        .foregroundStyle(article.isRead ? theme.inkColor.opacity(0.76) : theme.inkColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 4)

                    if article.isStarred {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.orange)
                            .padding(.top, 3)
                    }
                }

                if !article.summary.isEmpty {
                    Text(article.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 6) {
                    if !article.author.isEmpty {
                        Text(article.author)
                            .lineLimit(1)
                        Text("·")
                    }
                    if let date = article.publishedAt {
                        Text(date, style: .date)
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(theme.secondaryInkColor.opacity(0.78))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? theme.accentColor.opacity(theme == .night ? 0.18 : 0.12)
                    : theme.pageColor.opacity(theme == .night ? 0.55 : 0.85),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        isSelected ? theme.accentColor.opacity(0.45) : theme.inkColor.opacity(0.07),
                        lineWidth: isSelected ? 1.1 : 0.7
                    )
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                library.rssStore.markArticleRead(article.id, in: feedID, isRead: !article.isRead)
            } label: {
                Label(article.isRead ? "标为未读" : "标为已读", systemImage: article.isRead ? "envelope.badge" : "checkmark.circle")
            }

            Button {
                library.rssStore.toggleArticleStar(article.id, in: feedID)
            } label: {
                Label(article.isStarred ? "取消收藏" : "收藏文章", systemImage: article.isStarred ? "star.slash" : "star")
            }

            Button {
                selectArticle(article)
                isAIQAPresented = true
            } label: {
                Label("AI 解读", systemImage: "sparkles")
            }

            if let url = webURL(for: article) {
                Button {
                    selectArticle(article)
                    withAnimation(.snappy(duration: 0.18)) {
                        readingMode = .web
                    }
                } label: {
                    Label("应用内网页查看", systemImage: "globe")
                }

                Button {
                    openURL(url)
                } label: {
                    Label("在浏览器中打开", systemImage: "safari")
                }

                Button {
                    copyToClipboard(article.link)
                    showToast(L10n.tr("已复制文章链接"))
                } label: {
                    Label("复制链接", systemImage: "doc.on.doc")
                }
            }
        }
    }

    // MARK: - Editorial Article Reading Pane + In-App WebView

    private func articleReadingPane(_ article: RSSArticle, showBackToList: Bool, isPhoneWidth: Bool) -> some View {
        let articleWebURL = webURL(for: article)
        let effectiveWebMode = (readingMode == .web && articleWebURL != nil)
        let detectedDocument: (url: URL, kind: WebImportableDocumentKind)? = effectiveWebMode
            ? (webController.activeImportableDocument ?? articleWebURL.flatMap { RSSPDFURLResolver.inferredImportableDocument(from: $0) })
            : articleWebURL.flatMap { RSSPDFURLResolver.inferredImportableDocument(from: $0) }
        let detectedPDFURL: URL? = detectedDocument?.url

        return VStack(spacing: 0) {
            if showBackToList || articleWebURL != nil || detectedDocument != nil {
                articleModeBar(
                    article: article,
                    showBackToList: showBackToList,
                    isPhoneWidth: isPhoneWidth,
                    articleWebURL: articleWebURL,
                    effectiveWebMode: effectiveWebMode,
                    detectedDocument: detectedDocument
                )

                Divider()
                    .overlay(theme.inkColor.opacity(0.08))
            }

            if effectiveWebMode, let articleWebURL {
                articleWebViewPane(
                    article: article,
                    initialURL: articleWebURL,
                    detectedPDFURL: detectedPDFURL
                )
            } else {
                articleEditorialScrollPane(
                    article: article,
                    articleWebURL: articleWebURL,
                    detectedPDFURL: detectedPDFURL,
                    isPhoneWidth: isPhoneWidth
                )
            }
        }
        .background(theme.pageColor)
    }

    private func articleModeBar(
        article: RSSArticle,
        showBackToList: Bool,
        isPhoneWidth: Bool,
        articleWebURL: URL?,
        effectiveWebMode: Bool,
        detectedDocument: (url: URL, kind: WebImportableDocumentKind)?
    ) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: isPhoneWidth ? 6 : 8) {
                if showBackToList {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedArticleID = nil
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("列表")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, isPhoneWidth ? 9 : 10)
                        .frame(height: 29)
                        .background(theme.accentColor.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if articleWebURL != nil {
                    HStack(spacing: 2) {
                        modeSegmentButton(
                            title: L10n.tr("正文"),
                            icon: "doc.plaintext",
                            selected: !effectiveWebMode
                        ) {
                            withAnimation(.snappy(duration: 0.18)) {
                                readingMode = .reader
                            }
                        }

                        modeSegmentButton(
                            title: L10n.tr("网页"),
                            icon: "globe",
                            selected: effectiveWebMode
                        ) {
                            withAnimation(.snappy(duration: 0.18)) {
                                readingMode = .web
                            }
                        }
                    }
                    .padding(2)
                    .background(theme.inkColor.opacity(0.06), in: Capsule())
                }

                if effectiveWebMode && !isPhoneWidth {
                    webNavigationButtons

                    Text(webController.hostDisplay)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                if let doc = detectedDocument {
                    let importedBook = importedBooksByURL[doc.url.absoluteString]
                    Button {
                        if let importedBook {
                            onSelectBook?(importedBook)
                        } else {
                            downloadAndImportDocument(from: doc.url, kind: doc.kind, fallbackTitle: article.title)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isImportingPDF {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(theme.pageColor)
                            } else {
                                Image(systemName: importedBook != nil ? "book.closed.fill" : "arrow.down.doc.fill")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(
                                isImportingPDF
                                    ? L10n.tr("导入中…")
                                    : (importedBook != nil ? L10n.fmt("打开 %@", doc.kind.badgeTitle) : L10n.fmt("导入 %@", doc.kind.badgeTitle))
                            )
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        }
                        .foregroundStyle(theme.pageColor)
                        .padding(.horizontal, isPhoneWidth ? 9 : 11)
                        .frame(height: 29)
                        .background(importedBook != nil ? Color.green : theme.accentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isImportingPDF)
                }

                if let externalURL = (effectiveWebMode ? (webController.currentURL ?? articleWebURL) : articleWebURL) {
                    Button {
                        openURL(externalURL)
                    } label: {
                        Image(systemName: "safari")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.secondaryInkColor)
                            .frame(width: 29, height: 29)
                            .background(theme.inkColor.opacity(0.055), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("在外部浏览器中打开")
                }
            }

            if effectiveWebMode && isPhoneWidth {
                HStack(spacing: 6) {
                    webNavigationButtons

                    Text(webController.hostDisplay)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 6)
                .frame(height: 30)
                .background(theme.inkColor.opacity(0.045), in: Capsule())
            }
        }
        .padding(.horizontal, isPhoneWidth ? 12 : 14)
        .padding(.vertical, 7)
        .background(theme.pageColor.opacity(0.95))
    }

    private var webNavigationButtons: some View {
        HStack(spacing: 2) {
            Button {
                webController.goBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(webController.canGoBack ? theme.inkColor : theme.secondaryInkColor.opacity(0.35))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!webController.canGoBack)
            .accessibilityLabel("后退")

            Button {
                webController.goForward()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(webController.canGoForward ? theme.inkColor : theme.secondaryInkColor.opacity(0.35))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(!webController.canGoForward)
            .accessibilityLabel("前进")

            Button {
                webController.reloadOrStop()
            } label: {
                Image(systemName: webController.isLoading ? "xmark" : "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(webController.isLoading ? "停止加载" : "重新加载")
        }
    }

    private func modeSegmentButton(
        title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
            }
            .foregroundStyle(selected ? theme.pageColor : theme.secondaryInkColor)
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background(selected ? theme.inkColor : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func articleWebViewPane(
        article: RSSArticle,
        initialURL: URL,
        detectedPDFURL: URL?
    ) -> some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if webController.isLoading && webController.estimatedProgress > 0 && webController.estimatedProgress < 1 {
                    GeometryReader { barGeo in
                        Rectangle()
                            .fill(theme.accentColor)
                            .frame(width: barGeo.size.width * webController.estimatedProgress, height: 2)
                            .animation(.easeOut(duration: 0.16), value: webController.estimatedProgress)
                    }
                    .frame(height: 2)
                }

                if let loadError = webController.loadErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.orange)
                        Text(loadError)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(2)
                        Spacer()
                        Button("重试") {
                            webController.reloadOrStop()
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.10))
                }

                RSSWebViewRepresentable(
                    url: initialURL,
                    theme: theme,
                    controller: webController
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if webController.isCurrentPageDirectPDF, let pdfURL = detectedPDFURL {
                let importedBook = importedBooksByURL[pdfURL.absoluteString]
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accentColor)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(importedBook != nil ? "该 PDF 已导入书库" : "检测到 PDF 文档")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.inkColor)
                        Text(importedBook != nil ? "可直接切换至 OpenReader 精读与批注" : "下载后自动导入书库并匹配 BibTeX 文献信息")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryInkColor)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Button {
                        if let importedBook {
                            onSelectBook?(importedBook)
                        } else {
                            downloadAndImportPDF(from: pdfURL, fallbackTitle: article.title)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isImportingPDF {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(theme.pageColor)
                            } else {
                                Image(systemName: importedBook != nil ? "book.closed" : "arrow.down.circle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(
                                isImportingPDF
                                    ? L10n.tr("下载导入中…")
                                    : (importedBook != nil ? L10n.tr("立即阅读") : L10n.tr("下载并导入"))
                            )
                            .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.pageColor)
                        .padding(.horizontal, 13)
                        .frame(height: 32)
                        .background(importedBook != nil ? Color.green : theme.accentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isImportingPDF)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .liquidGlassCard(cornerRadius: 16, tint: theme.pageColor.opacity(0.45))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func articleEditorialScrollPane(
        article: RSSArticle,
        articleWebURL: URL?,
        detectedPDFURL: URL?,
        isPhoneWidth: Bool
    ) -> some View {
        let currentIndex = filteredArticles.firstIndex(where: { $0.id == article.id })
        let prevArticle = currentIndex.flatMap { $0 > 0 ? filteredArticles[$0 - 1] : nil }
        let nextArticle = currentIndex.flatMap { $0 + 1 < filteredArticles.count ? filteredArticles[$0 + 1] : nil }

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Editorial Header
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let feed {
                            Text(feed.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(hex: feed.accentHex))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color(hex: feed.accentHex).opacity(0.13), in: Capsule())
                        }
                        if let pubDate = article.publishedAt {
                            Text(pubDate.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.secondaryInkColor)
                        }
                    }

                    Text(article.title)
                        .font(.system(size: articleBodyFontSize + 9, weight: .semibold, design: .serif))
                        .foregroundStyle(theme.inkColor)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    if !article.author.isEmpty {
                        Text("作者：\(article.author)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.secondaryInkColor)
                    }

                    // Quick Action Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            articleActionPill(
                                icon: article.isStarred ? "star.fill" : "star",
                                title: article.isStarred ? L10n.tr("已收藏") : L10n.tr("收藏"),
                                tint: article.isStarred ? Color.orange : nil
                            ) {
                                library.rssStore.toggleArticleStar(article.id, in: feedID)
                            }

                            articleActionPill(
                                icon: article.isRead ? "envelope.badge" : "checkmark.circle",
                                title: article.isRead ? L10n.tr("标为未读") : L10n.tr("标为已读")
                            ) {
                                library.rssStore.markArticleRead(article.id, in: feedID, isRead: !article.isRead)
                            }

                            articleActionPill(
                                icon: "sparkles",
                                title: L10n.tr("AI 解读"),
                                tint: theme.accentColor
                            ) {
                                isAIQAPresented = true
                            }

                            if articleWebURL != nil {
                                articleActionPill(icon: "globe", title: L10n.tr("网页全文")) {
                                    withAnimation(.snappy(duration: 0.18)) {
                                        readingMode = .web
                                    }
                                }
                            }

                            if let pdfURL = detectedPDFURL {
                                let importedBook = importedBooksByURL[pdfURL.absoluteString]
                                articleActionPill(
                                    icon: importedBook != nil ? "book.closed" : "arrow.down.doc",
                                    title: importedBook != nil ? L10n.tr("打开 PDF") : L10n.tr("导入 PDF"),
                                    tint: importedBook != nil ? Color.green : theme.accentColor
                                ) {
                                    if let importedBook {
                                        onSelectBook?(importedBook)
                                    } else {
                                        downloadAndImportPDF(from: pdfURL, fallbackTitle: article.title)
                                    }
                                }
                            }

                            if let url = articleWebURL {
                                articleActionPill(icon: "safari", title: L10n.tr("外部浏览器")) {
                                    openURL(url)
                                }

                                articleActionPill(icon: "doc.on.doc", title: L10n.tr("复制链接")) {
                                    copyToClipboard(article.link)
                                    showToast(L10n.tr("已复制原文链接"))
                                }
                            }
                        }
                    }
                }

                Divider()
                    .overlay(theme.inkColor.opacity(0.10))

                // Optional Hero Image
                if let imgStr = article.imageURL, let imgURL = URL(string: imgStr) {
                    AsyncImage(url: imgURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 340)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .frame(maxWidth: .infinity)
                        default:
                            EmptyView()
                        }
                    }
                }

                // Body Content via OpenReader's Rich Markdown + LaTeX Renderer
                let bodyText = article.readableBodyMarkdown
                if bodyText.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("该订阅源仅提供标题与原文链接。")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.secondaryInkColor)
                        if let url = articleWebURL {
                            HStack(spacing: 10) {
                                Button {
                                    withAnimation(.snappy(duration: 0.18)) {
                                        readingMode = .web
                                    }
                                } label: {
                                    Label("在应用内网页阅读全文", systemImage: "globe")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(theme.pageColor)
                                        .padding(.horizontal, 16)
                                        .frame(height: 38)
                                        .background(theme.accentColor, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    openURL(url)
                                } label: {
                                    Label("外部浏览器", systemImage: "safari")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(theme.inkColor)
                                        .padding(.horizontal, 14)
                                        .frame(height: 38)
                                        .background(theme.inkColor.opacity(0.07), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 16)
                } else {
                    MarkdownContentView(
                        markdown: bodyText,
                        theme: theme,
                        baseFontSize: articleBodyFontSize
                    )
                }

                Divider()
                    .overlay(theme.inkColor.opacity(0.10))
                    .padding(.top, 12)

                // Prev / Next Article Navigation
                HStack(spacing: 12) {
                    if let prevArticle {
                        Button {
                            selectArticle(prevArticle)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11.5, weight: .semibold))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("上一篇")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.secondaryInkColor)
                                    Text(prevArticle.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.inkColor)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let nextArticle {
                        Button {
                            selectArticle(nextArticle)
                        } label: {
                            HStack(spacing: 6) {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("下一篇")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.secondaryInkColor)
                                    Text(nextArticle.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.inkColor)
                                        .lineLimit(1)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, isPhoneWidth ? 18 : 28)
            .padding(.vertical, isPhoneWidth ? 16 : 24)
            .frame(maxWidth: .infinity)
        }
        .background(theme.pageColor)
        .id(article.id)
    }

    private func articleActionPill(
        icon: String,
        title: String,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(tint ?? theme.inkColor.opacity(0.84))
            .padding(.horizontal, 10)
            .frame(height: 29)
            .background(
                (tint ?? theme.inkColor).opacity(tint != nil ? 0.12 : 0.055),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyReadingPlaceholder: some View {
        VStack(spacing: 12) {
            Image(systemName: "dot.radiowaves.up.forward")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(theme.secondaryInkColor.opacity(0.55))
            Text("选择一篇文章开始阅读")
                .font(.system(size: 16, weight: .medium, design: .serif))
                .foregroundStyle(theme.secondaryInkColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.pageColor)
    }

    // MARK: - Actions

    private func selectArticle(_ article: RSSArticle) {
        withAnimation(.snappy(duration: 0.18)) {
            selectedArticleID = article.id
        }
        if !article.isRead {
            library.rssStore.markArticleRead(article.id, in: feedID, isRead: true)
        }
    }

    private func refreshNow(silentIfEmpty: Bool) {
        Task {
            await refreshAsync(silentIfEmpty: silentIfEmpty)
        }
    }

    private func refreshAsync(silentIfEmpty: Bool = false) async {
        do {
            let newCount = try await library.rssStore.refreshFeed(feedID)
            if newCount > 0 {
                showToast("已更新 \(newCount) 篇新文章")
            } else if !silentIfEmpty {
                showToast("已是最新内容")
            }
        } catch {
            showToast("刷新失败：\(error.localizedDescription)")
        }
    }

    private func webURL(for article: RSSArticle) -> URL? {
        let trimmed = article.link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return nil
        }
        return url
    }

    private func hasWebURL(for article: RSSArticle) -> Bool {
        webURL(for: article) != nil
    }

    private func buildArticleAIContext(for article: RSSArticle) async -> String {
        var sections: [String] = []
        sections.append("标题：\(article.title)")
        if !article.author.isEmpty {
            sections.append("作者：\(article.author)")
        }
        if let pubDate = article.publishedAt {
            sections.append("发布时间：\(pubDate.formatted(date: .abbreviated, time: .shortened))")
        }
        if !article.link.isEmpty {
            sections.append("链接：\(article.link)")
        }

        let rssBody = String(article.readableBodyMarkdown.prefix(32_000))
        if !rssBody.isEmpty {
            sections.append("RSS 正文/摘要：\n\(rssBody)")
        }

        if readingMode == .web,
           let pageText = await webController.extractReadablePageText(maxCharacters: 28_000),
           !pageText.isEmpty,
           pageText.count > rssBody.count + 120 {
            sections.append("应用内网页全文：\n\(pageText)")
        }

        return sections.joined(separator: "\n\n")
    }

    private func downloadAndImportDocument(
        from documentURL: URL,
        kind: WebImportableDocumentKind,
        fallbackTitle: String
    ) {
        guard !isImportingPDF else { return }
        isImportingPDF = true
        showToast(L10n.fmt("正在下载 %@…", kind.badgeTitle))

        Task {
            defer { isImportingPDF = false }
            do {
                let tempURL = try await RSSPDFDownloader.downloadDocumentToTemporaryFile(
                    from: documentURL,
                    kind: kind,
                    suggestedTitle: fallbackTitle,
                    cookieStore: webController.cookieStore()
                )
                defer {
                    try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
                }
                let imported = try await library.importFile(from: tempURL)
                importedBooksByURL[documentURL.absoluteString] = imported
                showImportedBanner(book: imported)
            } catch {
                showToast(L10n.fmt("导入 %@ 失败：%@", kind.badgeTitle, error.localizedDescription))
            }
        }
    }

    private func downloadAndImportPDF(from pdfURL: URL, fallbackTitle: String) {
        downloadAndImportDocument(from: pdfURL, kind: .pdf, fallbackTitle: fallbackTitle)
    }

    private func importDownloadedPDFFile(at tempURL: URL, suggestedTitle: String?, sourceKey: String?) {
        guard !isImportingPDF else {
            try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
            return
        }
        isImportingPDF = true
        Task {
            defer {
                isImportingPDF = false
                try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
            }
            do {
                let imported = try await library.importFile(from: tempURL)
                if let sourceKey, !sourceKey.isEmpty {
                    importedBooksByURL[sourceKey] = imported
                }
                showImportedBanner(book: imported)
            } catch {
                showToast(L10n.fmt("导入 PDF 失败：%@", error.localizedDescription))
            }
        }
    }

    private func showImportedBanner(book: ReaderBook) {
        importedBannerTask?.cancel()
        toastTask?.cancel()
        withAnimation(.snappy(duration: 0.22)) {
            toastMessage = nil
            importedBannerBook = book
        }
        importedBannerTask = Task {
            try? await Task.sleep(for: .seconds(5.5))
            guard !Task.isCancelled else { return }
            dismissImportedBanner()
        }
    }

    private func dismissImportedBanner() {
        importedBannerTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            importedBannerBook = nil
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
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }
}
