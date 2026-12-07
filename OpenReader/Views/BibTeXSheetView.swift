import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct BibTeXSheetView: View {
    let book: ReaderBook
    let pdfURL: URL
    let bibStore: BibTeXStore
    let theme: ReaderTheme
    let onApplyTitleToBook: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case fields
        case rawBibTeX

        var id: String { rawValue }

        var title: String {
            switch self {
            case .fields: L10n.tr("文献信息")
            case .rawBibTeX: L10n.tr("BibTeX 源码")
            }
        }
    }

    @State private var mode: Mode = .fields
    @State private var entry: BibEntry
    @State private var authorsText: String
    @State private var rawBibText: String
    @State private var manualQuery = ""
    @State private var isSearching = false
    @State private var statusMessage: String?
    @State private var isErrorStatus = false
    @State private var didCopy = false

    init(
        book: ReaderBook,
        pdfURL: URL,
        bibStore: BibTeXStore,
        theme: ReaderTheme,
        onApplyTitleToBook: ((String) -> Void)? = nil
    ) {
        self.book = book
        self.pdfURL = pdfURL
        self.bibStore = bibStore
        self.theme = theme
        self.onApplyTitleToBook = onApplyTitleToBook

        let initial = bibStore.entry(for: book.id) ?? BibEntry(
            entryType: .misc,
            title: book.title,
            source: "未检索"
        )
        _entry = State(initialValue: initial)
        _authorsText = State(initialValue: initial.authors.joined(separator: ", "))
        _rawBibText = State(initialValue: initial.renderedBibTeX)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            actionRow

            if let statusMessage {
                HStack(spacing: 6) {
                    Image(systemName: isErrorStatus ? "exclamationmark.triangle" : "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(statusMessage)
                        .font(.system(size: 12))
                        .lineLimit(2)
                }
                .foregroundStyle(isErrorStatus ? Color.orange : theme.accentColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (isErrorStatus ? Color.orange : theme.accentColor).opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }

            modeSwitcher

            if mode == .fields {
                fieldsForm
            } else {
                rawBibEditor
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(minWidth: 360, idealWidth: 540, maxWidth: 620, minHeight: 480, idealHeight: 620, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .task {
            if let existing = await bibStore.loadIfNeeded(for: book.id) {
                syncUI(with: existing)
            } else {
                await runAutoLookup(manualQuery: nil)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("BibTeX 文献信息")
                    .font(.system(size: 21, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)

                HStack(spacing: 6) {
                    Text(entry.resolvedCitationKey)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    if !entry.source.isEmpty {
                        Text("·")
                            .opacity(0.5)
                        Text("来源：\(entry.source)")
                            .font(.system(size: 11.5))
                    }
                }
                .foregroundStyle(theme.secondaryInkColor)
            }

            Spacer()

            Button {
                saveCurrentFields()
                dismiss()
            } label: {
                Text("保存")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(theme.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)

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

    private var actionRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    Task { await runAutoLookup(manualQuery: nil) }
                } label: {
                    HStack(spacing: 6) {
                        if isSearching {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "sparkle.magnifyingglass")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(isSearching ? "检索中…" : "自动检索补足")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(theme.pageColor)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(theme.inkColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSearching)

                Button {
                    copyBibTeX()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 12, weight: .semibold))
                        Text(didCopy ? "已复制" : "复制 BibTeX")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(theme.inkColor)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(theme.inkColor.opacity(0.07), in: Capsule())
                }
                .buttonStyle(.plain)

                if let onApplyTitleToBook,
                   !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   entry.title != book.title {
                    Button {
                        onApplyTitleToBook(entry.title)
                        statusMessage = L10n.tr("已将论文正式标题同步到书库")
                        isErrorStatus = false
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "text.badge.checkmark")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("同步书名")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(theme.accentColor.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }

            // Optional manual lookup query (paste arXiv ID / DOI / exact title)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.secondaryInkColor)

                TextField("手动输入 arXiv ID、DOI 或论文标题检索…", text: $manualQuery)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.inkColor)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        guard !manualQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        Task { await runAutoLookup(manualQuery: manualQuery) }
                    }

                if !manualQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("搜索") {
                        Task { await runAutoLookup(manualQuery: manualQuery) }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                    .buttonStyle(.plain)
                    .disabled(isSearching)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
            }
        }
    }

    private var modeSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(Mode.allCases) { item in
                let selected = (mode == item)
                Button {
                    if item == .rawBibTeX {
                        syncFieldsIntoEntry()
                        rawBibText = entry.renderedBibTeX
                    }
                    mode = item
                } label: {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(selected ? theme.pageColor : theme.secondaryInkColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background {
                            Capsule()
                                .fill(selected ? theme.inkColor : theme.inkColor.opacity(0.06))
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var fieldsForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("条目类型")
                        Picker("类型", selection: $entry.entryType) {
                            ForEach(BibEntryType.allCases) { type in
                                Text(type.title).tag(type)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("Citation Key")
                        HStack(spacing: 6) {
                            TextField("如 black2025pi05", text: $entry.citationKey)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(theme.inkColor)
                                .textFieldStyle(.plain)

                            Button {
                                syncFieldsIntoEntry()
                                entry.citationKey = BibEntry.generateCitationKey(
                                    authors: entry.authors,
                                    year: entry.year,
                                    title: entry.title,
                                    arxivID: entry.arxivID
                                )
                            } label: {
                                Image(systemName: "wand.and.stars")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(theme.accentColor)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("自动生成 Citation Key")
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }

                labeledTextField("标题 (title)", placeholder: "论文标题", text: $entry.title)
                labeledTextField("作者 (author，逗号分隔)", placeholder: "Kevin Black, Noah Brown, ...", text: $authorsText)

                HStack(spacing: 10) {
                    labeledTextField("年份 (year)", placeholder: "2025", text: $entry.year)
                        .frame(width: 96)
                    labeledTextField("期刊 / 会议 (journal / booktitle)", placeholder: "如 CoRL / ICRA / arXiv", text: $entry.venue)
                }

                HStack(spacing: 10) {
                    labeledTextField("arXiv ID", placeholder: "2504.16054", text: $entry.arxivID)
                    labeledTextField("DOI", placeholder: "10.xxxx/...", text: $entry.doi)
                }

                HStack(spacing: 10) {
                    labeledTextField("卷 (volume)", placeholder: "", text: $entry.volume)
                    labeledTextField("期 (number)", placeholder: "", text: $entry.number)
                    labeledTextField("页码 (pages)", placeholder: "1--12", text: $entry.pages)
                }

                labeledTextField("链接 (url)", placeholder: "https://...", text: $entry.url)

                VStack(alignment: .leading, spacing: 4) {
                    fieldLabel("摘要 (abstract)")
                    TextEditor(text: $entry.abstract)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.inkColor)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(minHeight: 84, maxHeight: 140)
                        .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                        }
                }
            }
            .padding(.bottom, 14)
        }
        .scrollIndicators(.hidden)
    }

    private var rawBibEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $rawBibText)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(theme.inkColor)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(0.09), lineWidth: 0.7)
                }

            HStack {
                Text("可直接粘贴或编辑标准 BibTeX，点击「解析应用」同步到字段。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInkColor)

                Spacer()

                Button("解析应用") {
                    if let parsed = BibTeXParser.parse(rawBibText) {
                        syncUI(with: parsed)
                        bibStore.save(parsed, for: book.id)
                        statusMessage = L10n.tr("已解析 BibTeX 并保存")
                        isErrorStatus = false
                        mode = .fields
                    } else {
                        statusMessage = L10n.tr("BibTeX 格式无法解析，请检查 @type{key, ...} 结构")
                        isErrorStatus = true
                    }
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.accentColor)
                .buttonStyle(.plain)
            }
        }
    }

    private func fieldLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.secondaryInkColor)
    }

    private func labeledTextField(_ title: LocalizedStringKey, placeholder: LocalizedStringKey, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel(title)
            TextField(placeholder, text: text)
                .font(.system(size: 13))
                .foregroundStyle(theme.inkColor)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(0.07), lineWidth: 0.6)
                }
        }
    }

    private func runAutoLookup(manualQuery: String?) async {
        guard !isSearching else { return }
        isSearching = true
        statusMessage = nil
        isErrorStatus = false
        defer { isSearching = false }

        let result = await BibTeXLookupService.lookup(
            pdfURL: pdfURL,
            fallbackTitle: book.title,
            manualQuery: manualQuery
        )
        syncUI(with: result.entry)
        bibStore.save(result.entry, for: book.id)

        if let warning = result.warning {
            statusMessage = warning
            isErrorStatus = true
        } else {
            let idNote = !result.entry.arxivID.isEmpty
                ? "arXiv:\(result.entry.arxivID)"
                : (!result.entry.doi.isEmpty ? "DOI:\(result.entry.doi)" : result.entry.resolvedCitationKey)
            statusMessage = L10n.fmt("已通过 %@ 自动补全（%@）", result.entry.source, idNote)
            isErrorStatus = false
        }
    }

    private func syncUI(with newEntry: BibEntry) {
        entry = newEntry
        authorsText = newEntry.authors.joined(separator: ", ")
        rawBibText = newEntry.renderedBibTeX
    }

    private func syncFieldsIntoEntry() {
        let parsedAuthors = authorsText
            .replacingOccurrences(of: " and ", with: ",")
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        entry.authors = parsedAuthors
        if entry.citationKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entry.citationKey = entry.resolvedCitationKey
        }
    }

    private func saveCurrentFields() {
        if mode == .rawBibTeX, let parsed = BibTeXParser.parse(rawBibText) {
            bibStore.save(parsed, for: book.id)
            return
        }
        syncFieldsIntoEntry()
        bibStore.save(entry, for: book.id)
    }

    private func copyBibTeX() {
        syncFieldsIntoEntry()
        let bib = (mode == .rawBibTeX && !rawBibText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ? rawBibText
            : entry.renderedBibTeX
        #if canImport(UIKit)
        UIPasteboard.general.string = bib
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(bib, forType: .string)
        #endif
        didCopy = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            didCopy = false
        }
    }
}
