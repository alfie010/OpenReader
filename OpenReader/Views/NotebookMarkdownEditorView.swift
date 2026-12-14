import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Input mode for any notebook page (handwriting canvas vs. Markdown typing).
enum NotebookInputMode: String, CaseIterable, Identifiable {
    case handwriting
    case markdown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .handwriting: L10n.tr("手写")
        case .markdown: "Markdown"
        }
    }

    var compactTitle: String {
        switch self {
        case .handwriting: L10n.tr("手写")
        case .markdown: "MD"
        }
    }

    var systemImage: String {
        switch self {
        case .handwriting: "pencil.tip"
        case .markdown: "text.alignleft"
        }
    }
}

/// Reusable Markdown split-view editor for a notebook page.
/// Left pane edits Markdown source; right pane renders the exact same live, interactive
/// `NotebookPageCanvasView` as handwriting mode (paper lines, ruled-line-aligned Markdown,
/// live Apple Pencil / mouse drawing, erasing, zoom & pan).
struct NotebookMarkdownEditorView: View {
    let notebookID: UUID
    let pageIndex: Int
    let paperTemplate: NotePaperTemplate
    let paperTone: NotePaperTone
    let store: NotebookStore
    var toolController: HandwritingToolController
    var viewport: NotebookViewportState
    let theme: ReaderTheme
    var isCompactContainer: Bool = false
    /// Optional fixed unzoomed page size (used by floating notebook so resizing the window
    /// never scales the page content).
    var fixedCanvasPageSize: CGSize? = nil
    /// Reports `(stageSize, pageSize)` of the live right-hand canvas so external zoom controls stay accurate.
    var onCanvasMetricsChange: ((CGSize, CGSize) -> Void)? = nil

    @State private var draftText: String = ""
    @State private var activeNotebookID: UUID?
    @State private var activePageIndex: Int = 0
    @State private var pendingSaveTask: Task<Void, Never>?
    @State private var didCopyMarkdown = false
    @FocusState private var isEditorFocused: Bool

    private var editorSurfaceColor: Color {
        theme.pageColor
    }

    private var surfaceInkColor: Color {
        theme.inkColor
    }

    private var surfaceSecondaryInkColor: Color {
        theme.secondaryInkColor
    }

    private var surfaceDividerColor: Color {
        theme.inkColor.opacity(theme == .night ? 0.14 : 0.10)
    }

    private var surfaceControlFill: Color {
        theme.inkColor.opacity(theme == .night ? 0.11 : 0.055)
    }

    private var characterCount: Int {
        draftText.reduce(0) { count, ch in
            ch.isWhitespace || ch.isNewline ? count : count + 1
        }
    }

    private struct QuickInsertItem: Identifiable {
        let id: String
        let label: String
        let icon: String?
        let snippet: String
        let requiresNewLine: Bool
    }

    private var quickInsertItems: [QuickInsertItem] {
        [
            QuickInsertItem(id: "h1", label: "H1", icon: nil, snippet: "# ", requiresNewLine: true),
            QuickInsertItem(id: "h2", label: "H2", icon: nil, snippet: "## ", requiresNewLine: true),
            QuickInsertItem(id: "bold", label: L10n.tr("粗体"), icon: "bold", snippet: L10n.tr("**重点**"), requiresNewLine: false),
            QuickInsertItem(id: "italic", label: L10n.tr("斜体"), icon: "italic", snippet: L10n.tr("*斜体*"), requiresNewLine: false),
            QuickInsertItem(id: "bullet", label: L10n.tr("列表"), icon: "list.bullet", snippet: "- ", requiresNewLine: true),
            QuickInsertItem(id: "task", label: L10n.tr("待办"), icon: "checklist", snippet: "- [ ] ", requiresNewLine: true),
            QuickInsertItem(id: "quote", label: L10n.tr("引用"), icon: "text.quote", snippet: "> ", requiresNewLine: true),
            QuickInsertItem(id: "inlineCode", label: L10n.tr("行内代码"), icon: "chevron.left.forwardslash.chevron.right", snippet: "`code`", requiresNewLine: false),
            QuickInsertItem(id: "codeBlock", label: L10n.tr("代码块"), icon: "curlybraces", snippet: "```\n\n```", requiresNewLine: true),
            QuickInsertItem(id: "inlineMath", label: L10n.tr("公式"), icon: "function", snippet: "$x_0$", requiresNewLine: false),
            QuickInsertItem(id: "blockMath", label: L10n.tr("公式块"), icon: "sum", snippet: "$$\n\\pi_0 = \\arg\\max \\mathbb{E}[R]\n$$", requiresNewLine: true),
            QuickInsertItem(id: "table", label: L10n.tr("表格"), icon: "tablecells", snippet: L10n.tr("| 项目 | 说明 |\n| --- | --- |\n|  |  |"), requiresNewLine: true),
            QuickInsertItem(id: "divider", label: L10n.tr("分割线"), icon: "minus", snippet: "---\n", requiresNewLine: true),
        ]
    }

    var body: some View {
        GeometryReader { proxy in
            let isSideBySide = proxy.size.width >= 480

            VStack(spacing: 0) {
                headerStrip

                Rectangle()
                    .fill(surfaceDividerColor)
                    .frame(height: 0.6)

                quickInsertBar

                Rectangle()
                    .fill(surfaceDividerColor)
                    .frame(height: 0.6)

                contentStage(isSideBySide: isSideBySide)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(editorSurfaceColor)
            .environment(\.colorScheme, theme == .night ? .dark : .light)
            .onAppear {
                loadCurrentPageFromStore()
            }
        }
        .onChange(of: notebookID) { _, _ in
            flushPendingSave()
            loadCurrentPageFromStore()
        }
        .onChange(of: pageIndex) { _, _ in
            flushPendingSave()
            loadCurrentPageFromStore()
        }
        .onChange(of: store.markdownRevision) { _, _ in
            // Reflect external updates (e.g. iCloud sync) without interrupting active local debounce.
            guard pendingSaveTask == nil else { return }
            let stored = store.markdownText(notebookID: notebookID, pageIndex: pageIndex)
            if stored != draftText {
                draftText = stored
            }
        }
        .onChange(of: draftText) { _, newValue in
            guard activeNotebookID == notebookID, activePageIndex == pageIndex else { return }
            scheduleDebouncedSave(text: newValue, notebookID: notebookID, pageIndex: pageIndex)
        }
        .onDisappear {
            flushPendingSave()
        }
    }

    // MARK: - Status Header

    private var headerStrip: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: isCompactContainer ? 10.5 : 11, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
                Text("分栏")
                    .font(.system(size: isCompactContainer ? 11 : 12, weight: .semibold))
                    .foregroundStyle(surfaceInkColor.opacity(0.86))
                Text("·")
                    .font(.system(size: isCompactContainer ? 11 : 12, weight: .medium))
                    .foregroundStyle(surfaceSecondaryInkColor.opacity(0.55))
                Text(paperTemplate.title)
                    .font(.system(size: isCompactContainer ? 10.5 : 11.5, weight: .medium))
                    .foregroundStyle(surfaceSecondaryInkColor)
            }
            .padding(.horizontal, isCompactContainer ? 8 : 10)
            .frame(height: isCompactContainer ? 24 : 26)
            .background(Capsule().fill(surfaceControlFill))

            Spacer(minLength: 6)

            Text("\(characterCount) 字")
                .font(.system(size: isCompactContainer ? 10.5 : 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(surfaceSecondaryInkColor)
                .fixedSize()

            if !draftText.isEmpty {
                Button {
                    copyToPasteboard(draftText)
                    withAnimation(.snappy(duration: 0.16)) {
                        didCopyMarkdown = true
                    }
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        withAnimation(.easeOut(duration: 0.2)) {
                            didCopyMarkdown = false
                        }
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: didCopyMarkdown ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                        if !isCompactContainer {
                            Text(didCopyMarkdown ? "已复制" : "复制 MD")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                    }
                    .foregroundStyle(didCopyMarkdown ? theme.accentColor : surfaceSecondaryInkColor)
                    .padding(.horizontal, isCompactContainer ? 7 : 9)
                    .frame(height: isCompactContainer ? 24 : 26)
                    .background(Capsule().fill(surfaceControlFill))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("复制本页 Markdown 原文")
            }

            #if os(iOS)
            if isEditorFocused {
                Button {
                    isEditorFocused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(surfaceSecondaryInkColor)
                        .frame(width: 26, height: 24)
                        .background(Capsule().fill(surfaceControlFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起键盘")
            }
            #endif
        }
        .padding(.horizontal, isCompactContainer ? 10 : 16)
        .padding(.vertical, isCompactContainer ? 6 : 8)
    }

    // MARK: - Quick Markdown Insertion Toolbar

    private var quickInsertBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(quickInsertItems) { item in
                    Button {
                        insertSnippet(item)
                    } label: {
                        HStack(spacing: 3.5) {
                            if let icon = item.icon {
                                Image(systemName: icon)
                                    .font(.system(size: isCompactContainer ? 10 : 10.5, weight: .semibold))
                            }
                            Text(item.label)
                                .font(.system(size: isCompactContainer ? 10.5 : 11.5, weight: .medium))
                        }
                        .foregroundStyle(surfaceInkColor.opacity(0.84))
                        .padding(.horizontal, isCompactContainer ? 7.5 : 9)
                        .frame(height: isCompactContainer ? 24 : 26)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(surfaceControlFill)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, isCompactContainer ? 10 : 16)
            .padding(.vertical, isCompactContainer ? 5 : 6)
        }
    }

    // MARK: - Split Stage (Left: Markdown Editor, Right: Live Handwritten Page Preview)

    @ViewBuilder
    private func contentStage(isSideBySide: Bool) -> some View {
        if isSideBySide {
            HStack(spacing: 0) {
                editorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle()
                    .fill(surfaceDividerColor)
                    .frame(width: 0.8)

                handwrittenPreviewPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack(spacing: 0) {
                editorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle()
                    .fill(surfaceDividerColor)
                    .frame(height: 0.8)

                handwrittenPreviewPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var editorPane: some View {
        ZStack(alignment: .topLeading) {
            if draftText.isEmpty {
                Text(verbatim: L10n.tr("使用 Markdown 记笔记…\n支持 # 标题、**粗体**、列表、代码块、表格与 $LaTeX$ 公式"))
                    .font(.system(size: isCompactContainer ? 13.5 : 15))
                    .lineSpacing(5)
                    .foregroundStyle(surfaceSecondaryInkColor.opacity(0.68))
                    .padding(.horizontal, isCompactContainer ? 14 : 22)
                    .padding(.vertical, isCompactContainer ? 14 : 20)
                    .allowsHitTesting(false)
            }

            TextEditor(text: $draftText)
                .focused($isEditorFocused)
                .scrollContentBackground(.hidden)
                .font(.system(size: isCompactContainer ? 13.5 : 15))
                .lineSpacing(5)
                .foregroundStyle(surfaceInkColor)
                .tint(theme.accentColor)
                .padding(.horizontal, isCompactContainer ? 10 : 18)
                .padding(.vertical, isCompactContainer ? 8 : 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(editorSurfaceColor)
        .environment(\.colorScheme, theme == .night ? .dark : .light)
    }

    private var handwrittenPreviewPane: some View {
        GeometryReader { previewProxy in
            let stageSize = previewProxy.size
            let fitted: CGSize = {
                if let fixedCanvasPageSize {
                    return fixedCanvasPageSize
                }
                let inset: CGFloat = isCompactContainer ? 10 : 18
                let availW = max(1, stageSize.width - inset * 2)
                let availH = max(1, stageSize.height - inset * 2)
                let ratio = NotebookCanvasMetrics.aspectRatio
                if availW / availH > ratio {
                    return CGSize(width: availH * ratio, height: availH)
                } else {
                    return CGSize(width: availW, height: availW / ratio)
                }
            }()

            NotebookPageCanvasView(
                notebookID: notebookID,
                pageIndex: pageIndex,
                paperTemplate: paperTemplate,
                paperTone: paperTone,
                store: store,
                toolController: toolController,
                viewport: viewport,
                markdownOverride: draftText,
                basePageSize: fitted,
                stageBackgroundColor: theme.backgroundColor,
                showsPaperCardChrome: true,
                resetPillBottomPadding: isCompactContainer ? 10 : 14,
                interactive: true
            )
            .frame(width: stageSize.width, height: stageSize.height)
            .onChange(of: stageSize, initial: true) { _, newStage in
                onCanvasMetricsChange?(newStage, fitted)
            }
            .onChange(of: fitted, initial: true) { _, newFitted in
                onCanvasMetricsChange?(stageSize, newFitted)
            }
        }
    }

    // MARK: - Persistence & Helpers

    private func loadCurrentPageFromStore() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        activeNotebookID = notebookID
        activePageIndex = pageIndex
        draftText = store.markdownText(notebookID: notebookID, pageIndex: pageIndex)
    }

    private func scheduleDebouncedSave(text: String, notebookID: UUID, pageIndex: Int) {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            store.saveMarkdownText(text, notebookID: notebookID, pageIndex: pageIndex)
            pendingSaveTask = nil
        }
    }

    private func flushPendingSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        if let activeID = activeNotebookID {
            store.saveMarkdownText(draftText, notebookID: activeID, pageIndex: activePageIndex)
        }
    }

    private func insertSnippet(_ item: QuickInsertItem) {
        if item.requiresNewLine {
            if !draftText.isEmpty && !draftText.hasSuffix("\n") {
                draftText.append("\n")
            }
            draftText.append(item.snippet)
        } else {
            draftText.append(item.snippet)
        }
        isEditorFocused = true
        // Save immediately after toolbar insertion so tests and rapid page switches never miss it
        if let activeID = activeNotebookID {
            pendingSaveTask?.cancel()
            pendingSaveTask = nil
            store.saveMarkdownText(draftText, notebookID: activeID, pageIndex: activePageIndex)
        }
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        #endif
    }
}
