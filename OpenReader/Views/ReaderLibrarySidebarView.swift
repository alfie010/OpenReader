import SwiftUI

/// Compact left-hand library sidebar shown inside `ReaderView`,
/// mirroring the home library's concise view for one-tap book switching.
struct ReaderLibrarySidebarView: View {
    let currentBookID: UUID?
    var currentNotebookID: UUID? = nil
    var currentFeedID: UUID? = nil
    let theme: ReaderTheme
    let onSelectBook: (ReaderBook) -> Void
    var onSelectNotebook: ((UUID) -> Void)? = nil
    var onSelectFeed: ((UUID) -> Void)? = nil
    let onClose: () -> Void

    @Environment(LibraryStore.self) private var library
    @AppStorage("library.selectedCategory") private var selectedCategoryKey: String = "all"
    @State private var searchQuery = ""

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

    private var filteredBooks: [ReaderBook] {
        let _ = library.bibTeXStore.revision
        let categoryFiltered: [ReaderBook] = switch activeCategoryFilter {
        case .all:
            library.books
        case .uncategorized:
            library.books.filter { $0.categoryIDs.isEmpty }
        case .category(let id):
            library.books.filter { $0.categoryIDs.contains(id) }
        }

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return categoryFiltered }
        let query = trimmed.lowercased()
        return categoryFiltered.filter { book in
            if book.title.lowercased().contains(query) { return true }
            if let bib = library.bibTeXStore.entry(for: book.id) {
                if bib.title.lowercased().contains(query) { return true }
                if bib.authors.joined(separator: " ").lowercased().contains(query) { return true }
            }
            return false
        }
    }

    private var pdfBooks: [ReaderBook] {
        filteredBooks.filter { $0.format == .pdf }
    }

    private var txtBooks: [ReaderBook] {
        filteredBooks.filter { $0.format == .text }
    }

    private var filteredNotebooks: [ReaderNotebook] {
        let _ = library.notebookStore.revision
        let categoryFiltered: [ReaderNotebook] = switch activeCategoryFilter {
        case .all:
            library.notebookStore.notebooks
        case .uncategorized:
            library.notebookStore.notebooks.filter { $0.categoryIDs.isEmpty }
        case .category(let id):
            library.notebookStore.notebooks.filter { $0.categoryIDs.contains(id) }
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return categoryFiltered }
        let query = trimmed.lowercased()
        return categoryFiltered.filter { $0.title.lowercased().contains(query) }
    }

    private var filteredFeeds: [RSSFeed] {
        let _ = library.rssStore.revision
        let categoryFiltered: [RSSFeed] = switch activeCategoryFilter {
        case .all:
            library.rssStore.feeds
        case .uncategorized:
            library.rssStore.feeds.filter { $0.categoryIDs.isEmpty }
        case .category(let id):
            library.rssStore.feeds.filter { $0.categoryIDs.contains(id) }
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return categoryFiltered }
        let query = trimmed.lowercased()
        return categoryFiltered.filter {
            $0.title.lowercased().contains(query) || $0.hostDisplay.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerBar

            Rectangle()
                .fill(theme.inkColor.opacity(0.06))
                .frame(height: 0.6)

            VStack(spacing: 10) {
                searchBar

                if !library.categories.isEmpty {
                    categoryStrip
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if filteredBooks.isEmpty && filteredNotebooks.isEmpty && filteredFeeds.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if !pdfBooks.isEmpty {
                            bookSection(
                                title: L10n.tr("PDF 文献"),
                                count: "\(pdfBooks.count)",
                                icon: "doc.richtext",
                                books: pdfBooks
                            )
                        }

                        if !txtBooks.isEmpty {
                            bookSection(
                                title: L10n.tr("TXT 书籍"),
                                count: "\(txtBooks.count)",
                                icon: "book.closed",
                                books: txtBooks
                            )
                        }

                        if !filteredNotebooks.isEmpty, onSelectNotebook != nil {
                            notebookSection(notebooks: filteredNotebooks)
                        }

                        if !filteredFeeds.isEmpty, onSelectFeed != nil {
                            rssFeedSection(feeds: filteredFeeds)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .readerPanelSurface(theme: theme, isSidebar: true)
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("书库")
                    .font(.system(size: 18, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)
                Text("共 \(library.books.count + library.notebookStore.notebooks.count + library.rssStore.feeds.count) 项 · 点击快速切换")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            Spacer(minLength: 6)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                    .frame(width: 30, height: 30)
                    .liquidGlassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭书库列表")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)

            TextField("搜索书名或作者…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.inkColor)
                .autocorrectionDisabled()

            if !searchQuery.isEmpty {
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
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(theme.inkColor.opacity(theme == .night ? 0.08 : 0.05), in: Capsule())
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                categoryChip(title: L10n.tr("全部"), dotHex: nil, isSelected: activeCategoryFilter == .all) {
                    withAnimation(.snappy(duration: 0.2)) {
                        selectedCategoryKey = "all"
                    }
                }

                ForEach(library.categories) { category in
                    categoryChip(
                        title: category.name,
                        dotHex: category.colorHex,
                        isSelected: activeCategoryFilter == .category(category.id)
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedCategoryKey = category.id.uuidString
                        }
                    }
                }

                if library.uncategorizedBookCount() > 0 {
                    categoryChip(
                        title: L10n.tr("未分类"),
                        dotHex: nil,
                        isSelected: activeCategoryFilter == .uncategorized
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedCategoryKey = "uncategorized"
                        }
                    }
                }
            }
        }
    }

    private func categoryChip(
        title: String,
        dotHex: UInt32?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let dotHex {
                    Circle()
                        .fill(Color(hex: dotHex))
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? theme.pageColor : theme.secondaryInkColor)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                isSelected ? theme.inkColor : theme.inkColor.opacity(0.06),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
    }

    private func bookSection(title: String, count: String, icon: String, books: [ReaderBook]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                Text(count)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                Spacer()
            }
            .padding(.horizontal, 6)

            LazyVStack(spacing: 6) {
                ForEach(books) { book in
                    compactBookRow(book)
                }
            }
        }
    }

    private func compactBookRow(_ book: ReaderBook) -> some View {
        let isCurrent = book.id == currentBookID
        let bib = book.format == .pdf ? library.bibTeXStore.entry(for: book.id) : nil
        let displayTitle: String = {
            if let bibTitle = bib?.title.trimmingCharacters(in: .whitespacesAndNewlines), !bibTitle.isEmpty {
                return bibTitle
            }
            return book.title
        }()

        return Button {
            onSelectBook(book)
        } label: {
            HStack(spacing: 10) {
                MiniBookThumbnail(book: book, coverURL: library.coverURL(for: book))
                    .frame(width: 34, height: 48)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 4) {
                    Text(displayTitle)
                        .font(.system(size: 13, weight: isCurrent ? .semibold : .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        Text(book.format == .pdf ? "PDF" : "TXT")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(isCurrent ? theme.accentColor : theme.secondaryInkColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                isCurrent ? theme.accentColor.opacity(0.14) : theme.inkColor.opacity(0.06),
                                in: Capsule()
                            )

                        let progressPercent = Int((book.progress * 100).rounded())
                        Text(progressPercent > 0 ? "已读 \(progressPercent)%" : "未读")
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(theme.secondaryInkColor)

                        Spacer(minLength: 2)

                        if isCurrent {
                            Text("正在阅读")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isCurrent
                    ? theme.accentColor.opacity(theme == .night ? 0.16 : 0.10)
                    : theme.inkColor.opacity(theme == .night ? 0.05 : 0.03),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        isCurrent ? theme.accentColor.opacity(0.38) : theme.inkColor.opacity(0.06),
                        lineWidth: isCurrent ? 1.0 : 0.6
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func notebookSection(notebooks: [ReaderNotebook]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "note.text")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                Text("手写笔记")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                Text("\(notebooks.count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                Spacer()
            }
            .padding(.horizontal, 6)

            LazyVStack(spacing: 6) {
                ForEach(notebooks) { notebook in
                    compactNotebookRow(notebook)
                }
            }
        }
    }

    private func compactNotebookRow(_ notebook: ReaderNotebook) -> some View {
        let isCurrent = notebook.id == currentNotebookID
        return Button {
            onSelectNotebook?(notebook.id)
        } label: {
            HStack(spacing: 10) {
                NotePaperBackgroundView(
                    template: notebook.paperTemplate,
                    tone: notebook.paperTone,
                    isThumbnail: true
                )
                .frame(width: 34, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(0.14), lineWidth: 0.7)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(notebook.title)
                        .font(.system(size: 13, weight: isCurrent ? .semibold : .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        Text(notebook.paperTemplate.title)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(isCurrent ? theme.accentColor : theme.secondaryInkColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                isCurrent ? theme.accentColor.opacity(0.14) : theme.inkColor.opacity(0.06),
                                in: Capsule()
                            )

                        Text("\(notebook.pageCount) 页")
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(theme.secondaryInkColor)

                        Spacer(minLength: 2)

                        if isCurrent {
                            Text("正在编辑")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isCurrent
                    ? theme.accentColor.opacity(theme == .night ? 0.16 : 0.10)
                    : theme.inkColor.opacity(theme == .night ? 0.05 : 0.03),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        isCurrent ? theme.accentColor.opacity(0.38) : theme.inkColor.opacity(0.06),
                        lineWidth: isCurrent ? 1.0 : 0.6
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rssFeedSection(feeds: [RSSFeed]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "dot.radiowaves.up.forward")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                Text("RSS 订阅")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                Text("\(feeds.count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                Spacer()
            }
            .padding(.horizontal, 6)

            LazyVStack(spacing: 6) {
                ForEach(feeds) { feed in
                    compactRSSFeedRow(feed)
                }
            }
        }
    }

    private func compactRSSFeedRow(_ feed: RSSFeed) -> some View {
        let isCurrent = feed.id == currentFeedID
        let unread = library.rssStore.unreadCount(for: feed.id)
        let accent = Color(hex: feed.accentHex)

        return Button {
            onSelectFeed?(feed.id)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(accent.opacity(0.16))
                    Image(systemName: "dot.radiowaves.up.forward")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .frame(width: 34, height: 48)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 0.7)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(feed.title)
                        .font(.system(size: 13, weight: isCurrent ? .semibold : .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        Text(unread > 0 ? "\(unread) 未读" : "已读完")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(unread > 0 ? theme.accentColor : theme.secondaryInkColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                unread > 0 ? theme.accentColor.opacity(0.14) : theme.inkColor.opacity(0.06),
                                in: Capsule()
                            )

                        Spacer(minLength: 2)

                        if isCurrent {
                            Text("正在阅读")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isCurrent
                    ? theme.accentColor.opacity(theme == .night ? 0.16 : 0.10)
                    : theme.inkColor.opacity(theme == .night ? 0.05 : 0.03),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        isCurrent ? theme.accentColor.opacity(0.38) : theme.inkColor.opacity(0.06),
                        lineWidth: isCurrent ? 1.0 : 0.6
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "books.vertical")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
            Text(searchQuery.isEmpty ? "当前分类暂无书籍" : "未找到匹配的书籍")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }
}
