import SwiftUI

struct ChaptersSheetView: View {
    let bookTitle: String
    let chapters: [TextChapter]
    let currentChapterID: Int?
    let totalCharacterCount: Int
    let theme: ReaderTheme
    let onSelect: (TextChapter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var isReversed = false

    private var displayedChapters: [TextChapter] {
        let base = isReversed ? Array(chapters.reversed()) : chapters
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }
        return base.filter { chapter in
            chapter.title.localizedCaseInsensitiveContains(query) ||
            (chapter.subtitle?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if chapters.count >= 12 {
                searchBar
            }

            if displayedChapters.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(displayedChapters) { chapter in
                                chapterRow(chapter)
                                    .id(chapter.id)
                            }
                        }
                        .padding(.bottom, 16)
                    }
                    .scrollIndicators(.hidden)
                    .onAppear {
                        if let currentChapterID, searchText.isEmpty {
                            DispatchQueue.main.async {
                                proxy.scrollTo(currentChapterID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .frame(minWidth: 340, maxWidth: 560, minHeight: 420, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("目录")
                    .font(.system(size: 22, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)

                HStack(spacing: 6) {
                    Text(bookTitle)
                        .lineLimit(1)
                    if !chapters.isEmpty {
                        Text("·")
                            .opacity(0.55)
                        Text("共 \(chapters.count) 章")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryInkColor)
            }

            Spacer()

            if chapters.count > 1 {
                Button {
                    isReversed.toggle()
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isReversed ? theme.accentColor : theme.secondaryInkColor)
                        .frame(width: 32, height: 32)
                        .background(theme.inkColor.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isReversed ? "切换为正序" : "切换为倒序")
            }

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
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)

            TextField("搜索章节名称…", text: $searchText)
                .font(.system(size: 13.5))
                .foregroundStyle(theme.inkColor)
                .textFieldStyle(.plain)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
        }
    }

    private func chapterRow(_ chapter: TextChapter) -> some View {
        let isCurrent = (chapter.id == currentChapterID)
        let isMajor = (chapter.level == 0)

        return Button {
            dismiss()
            onSelect(chapter)
        } label: {
            HStack(spacing: 10) {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(theme.accentColor)
                        .frame(width: 3, height: isMajor ? 22 : 18)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(chapter.title)
                        .font(
                            isMajor
                                ? .system(size: 15.5, weight: .semibold, design: .serif)
                                : .system(size: 14, weight: isCurrent ? .semibold : .regular, design: .serif)
                        )
                        .foregroundStyle(
                            isCurrent
                                ? theme.accentColor
                                : (isMajor ? theme.inkColor : theme.inkColor.opacity(0.88))
                        )
                        .lineLimit(1)

                    if let subtitle = chapter.subtitle {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.secondaryInkColor)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(progressLabel(for: chapter))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isCurrent ? theme.accentColor : theme.secondaryInkColor.opacity(0.75))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isMajor ? 11 : 10)
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.accentColor.opacity(theme == .night ? 0.14 : 0.09))
                } else if isMajor {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.inkColor.opacity(0.04))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func progressLabel(for chapter: TextChapter) -> String {
        guard totalCharacterCount > 0 else { return "0%" }
        let fraction = min(max(Double(chapter.characterOffset) / Double(totalCharacterCount), 0), 1)
        let percent = Int((fraction * 100).rounded())
        return "\(percent)%"
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: searchText.isEmpty ? "list.bullet.rectangle" : "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(theme.secondaryInkColor.opacity(0.75))

            Text(searchText.isEmpty ? "未识别到章节目录" : "没有找到匹配的章节")
                .font(.system(size: 16, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)

            if searchText.isEmpty {
                Text("仅支持包含常见章节标题（如「第1章」「序」「尾声」等）的 TXT 文档。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInkColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 270)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 40)
    }
}
