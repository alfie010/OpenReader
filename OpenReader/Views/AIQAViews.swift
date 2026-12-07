import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Whole-Book / Whole-PDF / RSS Article Persistent AI Q&A Sheet

enum AIQADocumentKind: Equatable {
    case pdf
    case text
    case rss(feedTitle: String)

    var isPDF: Bool {
        if case .pdf = self { return true }
        return false
    }

    var isRSS: Bool {
        if case .rss = self { return true }
        return false
    }
}

struct BookAIQASheetView: View {
    let conversationID: UUID
    let bookTitle: String
    let documentKind: AIQADocumentKind
    let pdfFileURL: URL?
    let pageCount: Int
    let currentPage: Int
    let theme: ReaderTheme
    let buildContext: (String, AIPageScope) async -> String
    var onClose: (() -> Void)? = nil

    private var isPDF: Bool { documentKind.isPDF }
    private var isRSS: Bool { documentKind.isRSS }

    init(
        book: ReaderBook,
        bookTitle: String,
        isPDF: Bool,
        pdfFileURL: URL?,
        pageCount: Int,
        currentPage: Int,
        theme: ReaderTheme,
        buildContext: @escaping (String, AIPageScope) async -> String,
        onClose: (() -> Void)? = nil
    ) {
        self.conversationID = book.id
        self.bookTitle = bookTitle
        self.documentKind = isPDF ? .pdf : .text
        self.pdfFileURL = pdfFileURL
        self.pageCount = pageCount
        self.currentPage = currentPage
        self.theme = theme
        self.buildContext = buildContext
        self.onClose = onClose
    }

    init(
        rssArticle: RSSArticle,
        feedTitle: String,
        theme: ReaderTheme,
        buildContext: @escaping (String) async -> String,
        onClose: (() -> Void)? = nil
    ) {
        self.conversationID = rssArticle.aiConversationID
        self.bookTitle = rssArticle.title
        self.documentKind = .rss(feedTitle: feedTitle)
        self.pdfFileURL = nil
        self.pageCount = 1
        self.currentPage = 0
        self.theme = theme
        self.buildContext = { question, _ in
            await buildContext(question)
        }
        self.onClose = onClose
    }

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    private func closePanel() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    @AppStorage("reader.ai.thinkingLevel") private var thinkingLevelRawValue: String = AIThinkingLevel.medium.rawValue

    @State private var inputText = ""
    @State private var isGenerating = false
    @State private var isExtractingContext = false
    @State private var errorMessage: String?
    @State private var generationTask: Task<Void, Never>?
    @State private var isLLMSettingsPresented = false
    @State private var isPageScopePickerPresented = false
    @State private var isPDFCropSheetPresented = false
    @State private var isPhotosPickerPresented = false
    @State private var isFileImageImporterPresented = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var pageScope: AIPageScope = .all
    @State private var pendingImages: [AIAttachedImage] = []
    @State private var isAttachingImages = false
    @State private var copiedMessageID: UUID?
    @FocusState private var isInputFocused: Bool

    private var aiStore: AIStore { library.aiStore }
    private var messages: [AIChatMessage] { aiStore.messages(for: conversationID) }
    private var activeProvider: LLMProviderConfig? { aiStore.activeProvider }

    private var thinkingLevel: AIThinkingLevel {
        AIThinkingLevel(rawValue: thinkingLevelRawValue) ?? .medium
    }

    private var thinkingLevelBinding: Binding<AIThinkingLevel> {
        Binding(
            get: { AIThinkingLevel(rawValue: thinkingLevelRawValue) ?? .medium },
            set: { thinkingLevelRawValue = $0.rawValue }
        )
    }

    private var starterCards: [(icon: String, title: String, prompt: String)] {
        switch documentKind {
        case .pdf:
            return [
                ("lightbulb", L10n.tr("核心贡献与创新"), L10n.tr("总结这篇论文的核心贡献与创新点")),
                ("list.bullet.rectangle.portrait", L10n.tr("方法与实验结论"), L10n.tr("梳理文章的研究方法与实验结论")),
                ("doc.text.magnifyingglass", L10n.fmt("精读第 %lld 页", currentPage + 1), L10n.fmt("解释第 %lld 页的重点内容", currentPage + 1)),
                ("arrow.triangle.branch", L10n.tr("局限与未来方向"), L10n.tr("这篇文章有哪些局限性或未来方向？"))
            ]
        case .text:
            return [
                ("book.pages", L10n.tr("情节与脉络梳理"), L10n.tr("总结目前读到的主要情节与脉络")),
                ("person.2", L10n.tr("人物关系图谱"), L10n.tr("梳理书中的主要人物及其关系")),
                ("sparkles", L10n.tr("主题与伏笔分析"), L10n.tr("分析当前章节的核心主题与伏笔")),
                ("text.alignleft", L10n.tr("全书核心速览"), L10n.tr("用简洁要点概括这本书的核心内容"))
            ]
        case .rss:
            return [
                ("lightbulb", L10n.tr("总结核心要点"), L10n.tr("请用清晰的条目总结这篇文章的核心观点、关键事实与结论。")),
                ("character.book.closed", L10n.tr("全文流畅翻译"), L10n.tr("请将这篇文章的标题与正文准确、流畅地翻译成中文。")),
                ("sparkles", L10n.tr("深度点评与延伸"), L10n.tr("请结合行业或学术背景，点评这篇文章的价值、局限与值得延伸思考的问题。")),
                ("text.magnifyingglass", L10n.tr("关键概念拆解"), L10n.tr("提取并通俗解释这篇文章中出现的关键概念、方法或专有名词。"))
            ]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(theme.inkColor.opacity(0.06))
                .frame(height: 0.6)

            if aiStore.providers.isEmpty {
                noProviderState
            } else {
                chatBody
                composerDock
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerPanelSurface(theme: theme, isSidebar: onClose != nil)
        .adaptiveDockedKeyboardAvoidance()
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .task(id: conversationID) {
            await aiStore.loadConversationIfNeeded(for: conversationID)
        }
        .onDisappear {
            generationTask?.cancel()
            aiStore.persistConversation(for: conversationID)
        }
        .sheet(isPresented: $isLLMSettingsPresented) {
            LLMSettingsSheetView(theme: theme, openAddImmediately: aiStore.providers.isEmpty)
                #if os(macOS)
                .frame(minWidth: 460, minHeight: 500)
                #endif
        }
        .sheet(isPresented: $isPageScopePickerPresented) {
            AIPageScopePickerSheet(
                totalPages: pageCount,
                currentPage: currentPage,
                isPDF: isPDF,
                theme: theme,
                initialScope: pageScope,
                onApply: { newScope, shouldAttachPageImages in
                    pageScope = newScope
                    if shouldAttachPageImages, let indices = newScope.selectedIndices {
                        attachPDFPagesAsImages(Array(indices.sorted().prefix(4)))
                    }
                }
            )
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 520)
            #endif
        }
        .sheet(isPresented: $isPDFCropSheetPresented) {
            if let pdfFileURL {
                PDFRegionCaptureSheet(
                    fileURL: pdfFileURL,
                    pageCount: pageCount,
                    initialPage: currentPage,
                    theme: theme,
                    onCaptured: { captured in
                        appendPendingImage(captured)
                    }
                )
                #if os(macOS)
                .frame(minWidth: 560, minHeight: 620)
                #endif
            }
        }
        .photosPicker(
            isPresented: $isPhotosPickerPresented,
            selection: $selectedPhotoItems,
            maxSelectionCount: 4,
            matching: .images
        )
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            let itemsToLoad = newItems
            selectedPhotoItems = []
            loadPhotosPickerItems(itemsToLoad)
        }
        .fileImporter(
            isPresented: $isFileImageImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                loadImageFiles(urls)
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accentColor.opacity(theme == .night ? 0.18 : 0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 问答")
                        .font(.system(size: 17.5, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)

                    Text(bookTitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    providerSwitcherMenu

                    if !messages.isEmpty {
                        Button {
                            generationTask?.cancel()
                            isGenerating = false
                            errorMessage = nil
                            aiStore.clearConversation(for: conversationID)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor)
                                .frame(width: 32, height: 32)
                                .liquidGlassCircle(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空问答记录")
                    }

                    Button {
                        closePanel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)
                            .frame(width: 32, height: 32)
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var providerSwitcherMenu: some View {
        Menu {
            if !aiStore.providers.isEmpty {
                ForEach(aiStore.providers) { provider in
                    Button {
                        aiStore.setActiveProvider(id: provider.id)
                    } label: {
                        HStack {
                            Text(provider.displayName)
                            if provider.id == activeProvider?.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
            }
            Button {
                isLLMSettingsPresented = true
            } label: {
                Label("管理 AI 模型…", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(activeProvider?.isReady == true ? Color.green.opacity(0.85) : theme.secondaryInkColor.opacity(0.45))
                    .frame(width: 6, height: 6)
                Text(activeProvider?.displayName ?? "配置模型")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 112, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
            }
            .foregroundStyle(theme.inkColor)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .liquidGlassCapsule(interactive: true)
        }
        .menuStyle(.borderlessButton)
    }

    // MARK: - Empty / No-Provider States

    private var noProviderState: some View {
        VStack(spacing: 16) {
            Spacer()
            ZStack {
                Circle()
                    .fill(theme.accentColor.opacity(theme == .night ? 0.16 : 0.10))
                    .frame(width: 64, height: 64)
                Image(systemName: "sparkles")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(theme.accentColor)
            }
            Text("请先配置 AI 模型")
                .font(.system(size: 19, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)
            Text("添加一个或多个 LLM（如 DeepSeek、OpenAI、Claude、Gemini 或本地 Ollama），即可针对整本 TXT 或整篇 PDF 发起问答，所有对话会自动保存在本机。")
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInkColor)
                .multilineTextAlignment(.center)
                .lineSpacing(3.5)
                .frame(maxWidth: 340)
            Button {
                isLLMSettingsPresented = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("去配置模型")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(theme.pageColor)
                .padding(.horizontal, 22)
                .frame(height: 42)
                .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            Spacer()
        }
        .padding(24)
    }

    // MARK: - Chat Stream

    private var chatBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if messages.isEmpty {
                        emptyConversationPrompt
                    } else {
                        ForEach(messages) { message in
                            AIChatBubbleView(
                                message: message,
                                theme: theme,
                                isStreaming: isGenerating && message.id == messages.last?.id && message.role == .assistant,
                                isCopied: copiedMessageID == message.id,
                                onCopy: { copyText(message.content, id: message.id) },
                                onDelete: {
                                    aiStore.deleteMessage(id: message.id, in: conversationID)
                                }
                            )
                            .id(message.id)
                        }
                    }

                    if let errorMessage {
                        AIErrorBannerView(message: errorMessage, theme: theme)
                            .id("aiErrorBanner")
                    }

                    Color.clear
                        .frame(height: 8)
                        .id("aiBottomAnchor")
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.last?.content) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("aiBottomAnchor", anchor: .bottom)
                }
            }
            .onChange(of: messages.last?.thinkingContent) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("aiBottomAnchor", anchor: .bottom)
                }
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("aiBottomAnchor", anchor: .bottom)
                }
            }
        }
    }

    private var emptyConversationPrompt: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accentColor.opacity(theme == .night ? 0.16 : 0.10))
                        .frame(width: 54, height: 54)
                    Image(systemName: isRSS ? "dot.radiowaves.up.forward" : (isPDF ? "doc.text.magnifyingglass" : "book.pages"))
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(theme.accentColor)
                }

                Text(isRSS ? "解读这篇文章" : (isPDF ? "研读这篇文档" : "与本书对话"))
                    .font(.system(size: 22, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)

                Text(bookTitle)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryInkColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 380)

                Text(isRSS ? "问答记录自动按文章保存 · 支持切换模型、思考强度与附带图片" : "问答记录自动按书保存 · 可选指定页码或框选图表提问")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 20)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(starterCards, id: \.title) { card in
                    Button {
                        sendQuestion(card.prompt)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: card.icon)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.accentColor)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInkColor.opacity(0.65))
                            }

                            Text(card.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .lineLimit(1)

                            Text(card.prompt)
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.secondaryInkColor)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            theme.inkColor.opacity(theme == .night ? 0.065 : 0.036),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating)
                }
            }
        }
    }

    // MARK: - Floating Liquid Glass Composer Dock

    private var composerDock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isExtractingContext || isAttachingImages {
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(
                        isAttachingImages
                            ? "正在处理图片…"
                            : (isRSS ? "正在整理文章内容…" : (isPDF ? "正在读取所选 PDF 页面内容…" : "正在整理所选书籍内容…"))
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInkColor)
                    Spacer()
                }
                .padding(.horizontal, 4)
            }

            if !pendingImages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingImages) { item in
                            ZStack(alignment: .topTrailing) {
                                VStack(spacing: 3) {
                                    if let img = makePlatformImage(from: item.jpegData) {
                                        img
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 58, height: 58)
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .strokeBorder(theme.inkColor.opacity(0.12), lineWidth: 0.7)
                                            }
                                    }
                                    if let caption = item.caption, !caption.isEmpty {
                                        Text(caption)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(theme.secondaryInkColor)
                                            .lineLimit(1)
                                            .frame(width: 58)
                                    }
                                }

                                Button {
                                    pendingImages.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(.white, Color.black.opacity(0.65))
                                }
                                .buttonStyle(.plain)
                                .offset(x: 4, y: -4)
                                .accessibilityLabel("移除图片")
                            }
                            .padding(.top, 5)
                            .padding(.trailing, 4)
                        }
                    }
                }
            }

            // Clean borderless multi-line text input
            TextField(
                pendingImages.isEmpty
                    ? (isRSS ? "问任何关于这篇文章的问题…" : "问任何关于本书或所选页面的问题…")
                    : "输入关于图片的问题（留空默认解读图片）…",
                text: $inputText,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: 14.5))
            .foregroundStyle(theme.inkColor)
            .lineLimit(1...5)
            .focused($isInputFocused)
            .onSubmit {
                if !isGenerating {
                    sendQuestion(inputText)
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)

            // Bottom tool strip + circular Liquid Glass Send / Stop button
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        AIThinkingLevelChip(selection: thinkingLevelBinding, theme: theme)

                        if !isRSS {
                            Button {
                                isPageScopePickerPresented = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(pageScope == .all ? "全部 \(pageCount) 页" : pageScope.summaryLabel(totalPages: pageCount, isPDF: isPDF))
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .foregroundStyle(pageScope == .all ? theme.secondaryInkColor : theme.accentColor)
                                .padding(.horizontal, 9)
                                .frame(height: 29)
                                .background(
                                    pageScope == .all ? theme.inkColor.opacity(0.06) : theme.accentColor.opacity(0.14),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if isPDF, pdfFileURL != nil {
                            Button {
                                isPDFCropSheetPresented = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "crop")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text("框选")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .foregroundStyle(theme.secondaryInkColor)
                                .padding(.horizontal, 9)
                                .frame(height: 29)
                                .background(theme.inkColor.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("框选图表")
                        }

                        Menu {
                            if isPDF, pdfFileURL != nil {
                                Button {
                                    isPDFCropSheetPresented = true
                                } label: {
                                    Label("框选 PDF 图表 / 公式", systemImage: "crop")
                                }

                                Button {
                                    attachPDFPagesAsImages([currentPage])
                                } label: {
                                    Label("附带当前第 \(currentPage + 1) 页截图", systemImage: "doc.viewfinder")
                                }

                                Divider()
                            }

                            Button {
                                isPhotosPickerPresented = true
                            } label: {
                                Label("从相册选择图片", systemImage: "photo.on.rectangle")
                            }

                            Button {
                                isFileImageImporterPresented = true
                            } label: {
                                Label("从文件选择图片", systemImage: "folder")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(pendingImages.isEmpty ? "选图" : "图片 (\(pendingImages.count))")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundStyle(pendingImages.isEmpty ? theme.secondaryInkColor : theme.accentColor)
                            .padding(.horizontal, 9)
                            .frame(height: 29)
                            .background(
                                pendingImages.isEmpty ? theme.inkColor.opacity(0.06) : theme.accentColor.opacity(0.14),
                                in: Capsule()
                            )
                        }
                        .menuStyle(.borderlessButton)
                    }
                }

                if isGenerating {
                    Button {
                        generationTask?.cancel()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .liquidGlassCircle(tint: .red, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("停止生成")
                } else {
                    let hasPayload = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingImages.isEmpty
                    let canSend = hasPayload && (activeProvider?.isReady == true)
                    Button {
                        sendQuestion(inputText)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(canSend ? theme.pageColor : theme.secondaryInkColor.opacity(0.6))
                            .frame(width: 34, height: 34)
                            .liquidGlassCircle(tint: canSend ? theme.accentColor : nil, interactive: canSend)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 22)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 4)
    }

    // MARK: - Actions

    private func sendQuestion(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachedImages = pendingImages
        let question = trimmed.isEmpty && !attachedImages.isEmpty
            ? "请结合当前文档内容，详细解读附带的图片或图表。"
            : trimmed
        guard !question.isEmpty, !isGenerating else { return }
        guard let provider = activeProvider, provider.isReady else {
            errorMessage = "当前模型未配置完整，请先检查接口地址、模型名称与 API Key。"
            return
        }

        let currentScope = pageScope
        let chosenThinkingLevel = thinkingLevel
        inputText = ""
        pendingImages = []
        errorMessage = nil
        isGenerating = true
        isExtractingContext = true

        let priorMessages = messages
        aiStore.appendMessage(
            role: .user,
            content: question,
            images: attachedImages.isEmpty ? nil : attachedImages,
            to: conversationID,
            persistImmediately: true
        )
        let assistantMsg = aiStore.appendMessage(
            role: .assistant,
            content: "",
            thinkingLevel: chosenThinkingLevel,
            modelName: provider.displayName,
            to: conversationID,
            persistImmediately: false
        )

        generationTask = Task {
            let docContext = await buildContext(question, currentScope)
            isExtractingContext = false
            if Task.isCancelled {
                finishGeneration(assistantID: assistantMsg.id, wasCancelled: true)
                return
            }

            let baseSystem = provider.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? LLMProviderConfig.defaultSystemPrompt
                : provider.systemPrompt
            let contextLead: String
            switch documentKind {
            case .rss(let feedTitle):
                contextLead = "以下是用户当前正在阅读的 RSS 订阅文章（来源：\(feedTitle)），请严格基于文章内容（及附带图片）作答："
            case .pdf, .text:
                contextLead = "以下是用户当前正在阅读的文档内容，请严格基于文档内容（及附带图片）作答："
            }
            let fullSystemPrompt = """
            \(baseSystem)

            \(contextLead)
            \(docContext)
            """

            var requestMessages: [LLMRequestMessage] = priorMessages.suffix(12).map {
                LLMRequestMessage(
                    role: $0.role,
                    content: $0.content,
                    images: $0.attachedImages.map(\.jpegData)
                )
            }
            requestMessages.append(
                LLMRequestMessage(
                    role: .user,
                    content: question,
                    images: attachedImages.map(\.jpegData)
                )
            )

            var streamed = ""
            var streamedThinking = ""
            do {
                _ = try await LLMClient.streamChat(
                    provider: provider,
                    systemPrompt: fullSystemPrompt,
                    messages: requestMessages,
                    thinkingLevel: chosenThinkingLevel,
                    onThinkingDelta: { thinkingDelta in
                        await MainActor.run {
                            streamedThinking += thinkingDelta
                            aiStore.updateMessage(
                                id: assistantMsg.id,
                                content: streamed,
                                thinkingContent: streamedThinking,
                                in: conversationID,
                                persistImmediately: false
                            )
                        }
                    },
                    onDelta: { delta in
                        await MainActor.run {
                            streamed += delta
                            aiStore.updateMessage(
                                id: assistantMsg.id,
                                content: streamed,
                                thinkingContent: streamedThinking.isEmpty ? nil : streamedThinking,
                                in: conversationID,
                                persistImmediately: false
                            )
                        }
                    }
                )
                aiStore.persistConversation(for: conversationID)
                finishGeneration(assistantID: assistantMsg.id, wasCancelled: false)
            } catch LLMClientError.cancelled {
                finishGeneration(assistantID: assistantMsg.id, wasCancelled: true)
            } catch {
                if streamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    aiStore.deleteMessage(id: assistantMsg.id, in: conversationID)
                } else {
                    aiStore.persistConversation(for: conversationID)
                }
                errorMessage = error.localizedDescription
                isGenerating = false
                isExtractingContext = false
                generationTask = nil
            }
        }
    }

    private func appendPendingImage(_ image: AIAttachedImage) {
        if pendingImages.count >= 6 {
            pendingImages.removeFirst()
        }
        pendingImages.append(image)
    }

    private func attachPDFPagesAsImages(_ pageIndices: [Int]) {
        guard let pdfFileURL else { return }
        isAttachingImages = true
        Task {
            for idx in pageIndices {
                if let jpeg = await AIDocumentContextBuilder.renderPDFPageJPEG(
                    fileURL: pdfFileURL,
                    pageIndex: idx,
                    maxDimension: 1536,
                    cropNormalizedRect: nil
                ) {
                    appendPendingImage(AIAttachedImage(jpegData: jpeg, caption: "第 \(idx + 1) 页"))
                }
            }
            isAttachingImages = false
        }
    }

    private func loadPhotosPickerItems(_ items: [PhotosPickerItem]) {
        isAttachingImages = true
        Task {
            for item in items {
                if let rawData = try? await item.loadTransferable(type: Data.self),
                   let jpeg = await AIDocumentContextBuilder.compressImageDataToJPEG(rawData, maxDimension: 1536) {
                    appendPendingImage(AIAttachedImage(jpegData: jpeg, caption: "相册图片"))
                }
            }
            isAttachingImages = false
        }
    }

    private func loadImageFiles(_ urls: [URL]) {
        isAttachingImages = true
        Task {
            for url in urls.prefix(4) {
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                if let rawData = try? Data(contentsOf: url),
                   let jpeg = await AIDocumentContextBuilder.compressImageDataToJPEG(rawData, maxDimension: 1536) {
                    let name = url.deletingPathExtension().lastPathComponent
                    appendPendingImage(AIAttachedImage(jpegData: jpeg, caption: name.isEmpty ? "图片" : name))
                }
            }
            isAttachingImages = false
        }
    }

    private func makePlatformImage(from data: Data) -> Image? {
        #if canImport(UIKit)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }

    private func finishGeneration(assistantID: UUID, wasCancelled: Bool) {
        if wasCancelled {
            if let current = messages.first(where: { $0.id == assistantID }),
               current.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                aiStore.deleteMessage(id: assistantID, in: conversationID)
            } else {
                aiStore.persistConversation(for: conversationID)
            }
        }
        isGenerating = false
        isExtractingContext = false
        generationTask = nil
    }

    private func copyText(_ text: String, id: UUID) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copiedMessageID = id
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if copiedMessageID == id {
                copiedMessageID = nil
            }
        }
    }
}

// MARK: - Selection AI Q&A Sheet (Automatically Becomes an Annotation!)

struct SelectionAIQASheetView: View {
    let context: AISelectionQAContext
    let bookTitle: String
    let theme: ReaderTheme
    let highlightColor: AnnotationColor
    /// Called automatically once an AI answer finishes (and on follow-ups), returning the annotation UUID.
    let onSaveToAnnotation: (String, UUID?) -> UUID?
    let onClose: (() -> Void)?

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    private func closePanel() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    @AppStorage("reader.ai.thinkingLevel") private var thinkingLevelRawValue: String = AIThinkingLevel.medium.rawValue

    @State private var messages: [AIChatMessage] = []
    @State private var inputText = ""
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var generationTask: Task<Void, Never>?
    @State private var savedAnnotationID: UUID?
    @State private var didSaveToAnnotation = false
    @State private var isQuoteExpanded = false
    @State private var isLLMSettingsPresented = false
    @State private var copiedMessageID: UUID?
    @FocusState private var isInputFocused: Bool

    private var aiStore: AIStore { library.aiStore }
    private var activeProvider: LLMProviderConfig? { aiStore.activeProvider }

    private var thinkingLevel: AIThinkingLevel {
        AIThinkingLevel(rawValue: thinkingLevelRawValue) ?? .medium
    }

    private var thinkingLevelBinding: Binding<AIThinkingLevel> {
        Binding(
            get: { AIThinkingLevel(rawValue: thinkingLevelRawValue) ?? .medium },
            set: { thinkingLevelRawValue = $0.rawValue }
        )
    }

    private let quickPromptCards: [(icon: String, prompt: String)] = [
        ("lightbulb", "解释这段内容"),
        ("character.book.closed", "翻译为中文"),
        ("list.bullet", "提炼核心要点"),
        ("text.magnifyingglass", "结合上下文分析")
    ]

    init(
        context: AISelectionQAContext,
        bookTitle: String,
        theme: ReaderTheme,
        highlightColor: AnnotationColor,
        onSaveToAnnotation: @escaping (String, UUID?) -> UUID?,
        onClose: (() -> Void)? = nil
    ) {
        self.context = context
        self.bookTitle = bookTitle
        self.theme = theme
        self.highlightColor = highlightColor
        self.onSaveToAnnotation = onSaveToAnnotation
        self.onClose = onClose
        switch context.target {
        case .text(_, let existingID):
            _savedAnnotationID = State(initialValue: existingID)
        case .pdf(_, _, let existingID):
            _savedAnnotationID = State(initialValue: existingID)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(theme.inkColor.opacity(0.06))
                .frame(height: 0.6)

            if aiStore.providers.isEmpty {
                noProviderState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            quoteCard

                            if didSaveToAnnotation {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(highlightColor.swatchColor)
                                        .frame(width: 8, height: 8)
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(theme.accentColor)
                                    Text("问答已自动保存为标注，后续追问会同步更新")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(theme.inkColor.opacity(0.88))
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    theme.accentColor.opacity(theme == .night ? 0.16 : 0.10),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            }

                            if messages.isEmpty {
                                quickPromptGrid
                            } else {
                                ForEach(messages) { message in
                                    AIChatBubbleView(
                                        message: message,
                                        theme: theme,
                                        isStreaming: isGenerating && message.id == messages.last?.id && message.role == .assistant,
                                        isCopied: copiedMessageID == message.id,
                                        onCopy: { copyText(message.content, id: message.id) },
                                        onDelete: nil
                                    )
                                    .id(message.id)
                                }
                            }

                            if let errorMessage {
                                AIErrorBannerView(message: errorMessage, theme: theme)
                            }

                            Color.clear
                                .frame(height: 8)
                                .id("selectionAIBottom")
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: messages.last?.content) { _, _ in
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("selectionAIBottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: messages.last?.thinkingContent) { _, _ in
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("selectionAIBottom", anchor: .bottom)
                        }
                    }
                }

                composerDock
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerPanelSurface(theme: theme, isSidebar: onClose != nil)
        .adaptiveDockedKeyboardAvoidance()
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onDisappear {
            generationTask?.cancel()
        }
        .sheet(isPresented: $isLLMSettingsPresented) {
            LLMSettingsSheetView(theme: theme, openAddImmediately: aiStore.providers.isEmpty)
                #if os(macOS)
                .frame(minWidth: 460, minHeight: 500)
                #endif
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accentColor.opacity(theme == .night ? 0.18 : 0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("划词 AI 问答")
                        .font(.system(size: 17.5, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("回答后自动保存为第 \(context.pageNumber) 页标注")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                }
            }

            Spacer(minLength: 8)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Menu {
                        if !aiStore.providers.isEmpty {
                            ForEach(aiStore.providers) { provider in
                                Button {
                                    aiStore.setActiveProvider(id: provider.id)
                                } label: {
                                    HStack {
                                        Text(provider.displayName)
                                        if provider.id == activeProvider?.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                            Divider()
                        }
                        Button {
                            isLLMSettingsPresented = true
                        } label: {
                            Label("管理 AI 模型…", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(activeProvider?.isReady == true ? Color.green.opacity(0.85) : theme.secondaryInkColor.opacity(0.45))
                                .frame(width: 6, height: 6)
                            Text(activeProvider?.displayName ?? "配置模型")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor)
                        }
                        .foregroundStyle(theme.inkColor)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .liquidGlassCapsule(interactive: true)
                    }
                    .menuStyle(.borderlessButton)

                    Button {
                        closePanel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)
                            .frame(width: 32, height: 32)
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }

    private var quoteCard: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                isQuoteExpanded.toggle()
            }
        } label: {
            HStack(alignment: .top, spacing: 11) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(highlightColor.swatchColor)
                    .frame(width: 3.5)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("选中原文 · 第 \(context.pageNumber) 页")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)
                        Spacer()
                        Image(systemName: isQuoteExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor.opacity(0.7))
                    }

                    Text(context.quote)
                        .font(.system(size: 14, design: .serif))
                        .foregroundStyle(theme.inkColor)
                        .lineSpacing(3.5)
                        .lineLimit(isQuoteExpanded ? nil : 4)
                        .multilineTextAlignment(.leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                theme.inkColor.opacity(theme == .night ? 0.065 : 0.038),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
            }
        }
        .buttonStyle(.plain)
    }

    private var quickPromptGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("快捷提问")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(quickPromptCards, id: \.prompt) { item in
                    Button {
                        sendSelectionQuestion(item.prompt)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.icon)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                            Text(item.prompt)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(theme.inkColor)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.6))
                        }
                        .padding(.horizontal, 13)
                        .frame(height: 44)
                        .background(
                            theme.inkColor.opacity(theme == .night ? 0.065 : 0.038),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating)
                }
            }
        }
    }

    private var noProviderState: some View {
        VStack(spacing: 15) {
            Spacer()
            ZStack {
                Circle()
                    .fill(theme.accentColor.opacity(theme == .night ? 0.16 : 0.10))
                    .frame(width: 60, height: 60)
                Image(systemName: "sparkles")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(theme.accentColor)
            }
            Text("尚未配置 AI 模型")
                .font(.system(size: 18, weight: .medium, design: .serif))
                .foregroundStyle(theme.inkColor)
            Text("配置 LLM 后，即可对选中内容提问并将问答自动保存为高亮标注。")
                .font(.system(size: 13))
                .foregroundStyle(theme.secondaryInkColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button {
                isLLMSettingsPresented = true
            } label: {
                Text("去配置模型")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.pageColor)
                    .padding(.horizontal, 22)
                    .frame(height: 40)
                    .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(24)
    }

    // MARK: - Floating Liquid Glass Composer Dock

    private var composerDock: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("针对选中片段输入你的问题…", text: $inputText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(theme.inkColor)
                .lineLimit(1...4)
                .focused($isInputFocused)
                .onSubmit {
                    if !isGenerating {
                        sendSelectionQuestion(inputText)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)

            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        AIThinkingLevelChip(selection: thinkingLevelBinding, theme: theme)

                        HStack(spacing: 5) {
                            Circle()
                                .fill(highlightColor.swatchColor)
                                .frame(width: 7, height: 7)
                            Text("自动存为第 \(context.pageNumber) 页标注")
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.secondaryInkColor)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 29)
                        .background(theme.inkColor.opacity(0.05), in: Capsule())
                    }
                }

                if isGenerating {
                    Button {
                        generationTask?.cancel()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .liquidGlassCircle(tint: .red, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("停止生成")
                } else {
                    let canSend = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (activeProvider?.isReady == true)
                    Button {
                        sendSelectionQuestion(inputText)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(canSend ? theme.pageColor : theme.secondaryInkColor.opacity(0.6))
                            .frame(width: 34, height: 34)
                            .liquidGlassCircle(tint: canSend ? theme.accentColor : nil, interactive: canSend)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 22)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 4)
    }

    // MARK: - Actions

    private func sendSelectionQuestion(_ raw: String) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isGenerating else { return }
        guard let provider = activeProvider, provider.isReady else {
            errorMessage = "当前模型未配置完整，请先检查配置。"
            return
        }

        let chosenThinkingLevel = thinkingLevel
        inputText = ""
        errorMessage = nil
        isGenerating = true

        let priorMessages = messages
        messages.append(AIChatMessage(role: .user, content: question))
        let assistantMsg = AIChatMessage(
            role: .assistant,
            content: "",
            thinkingLevel: chosenThinkingLevel,
            modelName: provider.displayName
        )
        messages.append(assistantMsg)

        let baseSystem = provider.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? LLMProviderConfig.defaultSystemPrompt
            : provider.systemPrompt

        let fullSystemPrompt = """
        \(baseSystem)

        当前书籍/文档：《\(bookTitle)》（第 \(context.pageNumber) 页）
        用户选中的原文片段：
        「\(context.quote)」

        附近上下文参考：
        \(context.surroundingContext)

        请紧扣用户选中的原文片段和上下文，给出简洁、准确、适合保存为阅读标注笔记的回答。
        """

        var requestMessages: [LLMRequestMessage] = priorMessages.map {
            LLMRequestMessage(role: $0.role, content: $0.content)
        }
        requestMessages.append(LLMRequestMessage(role: .user, content: question))

        generationTask = Task {
            var streamed = ""
            var streamedThinking = ""
            do {
                _ = try await LLMClient.streamChat(
                    provider: provider,
                    systemPrompt: fullSystemPrompt,
                    messages: requestMessages,
                    thinkingLevel: chosenThinkingLevel,
                    onThinkingDelta: { thinkingDelta in
                        await MainActor.run {
                            streamedThinking += thinkingDelta
                            if let idx = messages.firstIndex(where: { $0.id == assistantMsg.id }) {
                                messages[idx].thinkingContent = streamedThinking
                            }
                        }
                    },
                    onDelta: { delta in
                        await MainActor.run {
                            streamed += delta
                            if let idx = messages.firstIndex(where: { $0.id == assistantMsg.id }) {
                                messages[idx].content = streamed
                            }
                        }
                    }
                )
                persistTurnsAsAnnotation()
                isGenerating = false
                generationTask = nil
            } catch LLMClientError.cancelled {
                if streamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    messages.removeAll { $0.id == assistantMsg.id }
                } else {
                    persistTurnsAsAnnotation()
                }
                isGenerating = false
                generationTask = nil
            } catch {
                if streamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    messages.removeAll { $0.id == assistantMsg.id }
                } else {
                    persistTurnsAsAnnotation()
                }
                errorMessage = error.localizedDescription
                isGenerating = false
                generationTask = nil
            }
        }
    }

    private func persistTurnsAsAnnotation() {
        var blocks: [String] = []
        if let existingNote = context.existingNote?.trimmingCharacters(in: .whitespacesAndNewlines),
           !existingNote.isEmpty {
            blocks.append(existingNote)
        }

        var qaLines: [String] = []
        var idx = 0
        while idx < messages.count {
            let msg = messages[idx]
            if msg.role == .user {
                let answer = (idx + 1 < messages.count && messages[idx + 1].role == .assistant)
                    ? messages[idx + 1]
                    : nil
                if let answer, !answer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let modelTag = answer.modelName.map { " · \($0)" } ?? ""
                    qaLines.append("【AI 问答\(modelTag)】\n问：\(msg.content)\n答：\(answer.content.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
            }
            idx += 1
        }

        guard !qaLines.isEmpty else { return }
        blocks.append(qaLines.joined(separator: "\n\n"))
        let combinedNote = blocks.joined(separator: "\n\n")
        if let newID = onSaveToAnnotation(combinedNote, savedAnnotationID) {
            savedAnnotationID = newID
            withAnimation(.snappy(duration: 0.2)) {
                didSaveToAnnotation = true
            }
        }
    }

    private func copyText(_ text: String, id: UUID) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        copiedMessageID = id
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if copiedMessageID == id {
                copiedMessageID = nil
            }
        }
    }
}

// MARK: - Thinking Level Chip + Draggable Popover

private struct AIThinkingLevelChip: View {
    @Binding var selection: AIThinkingLevel
    let theme: ReaderTheme

    @State private var isPopoverPresented = false

    private var isActive: Bool {
        selection != .off
    }

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isActive ? "brain" : "bolt")
                    .font(.system(size: 10.5, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(isActive ? selection.title : "关闭")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(isActive ? theme.accentColor : theme.secondaryInkColor)
            .padding(.horizontal, 9)
            .frame(height: 29)
            .background(
                isActive ? theme.accentColor.opacity(0.14) : theme.inkColor.opacity(0.06),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("调整思考强度")
        .popover(isPresented: $isPopoverPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            AIThinkingLevelPopoverView(selection: $selection, theme: theme)
                .presentationCompactAdaptation(.popover)
        }
    }
}

private struct AIThinkingLevelPopoverView: View {
    @Binding var selection: AIThinkingLevel
    let theme: ReaderTheme

    private var levelSubtitle: String {
        switch selection {
        case .off:
            return L10n.tr("直接快速回答，不启用额外推理链")
        case .low:
            return L10n.tr("轻量推理，兼顾响应速度与准确度")
        case .medium:
            return L10n.tr("推荐强度，适合日常书籍与论文问答")
        case .high:
            return L10n.tr("深度链式思考，适合复杂论证与公式推导")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: selection == .off ? "bolt" : "brain")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selection == .off ? theme.secondaryInkColor : theme.accentColor)
                    .contentTransition(.symbolEffect(.replace))
                Text("思考强度")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                Spacer()
                Text(selection.badgeTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selection == .off ? theme.secondaryInkColor : theme.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .liquidGlassCapsule(
                        tint: selection == .off ? nil : theme.accentColor.opacity(0.16)
                    )
            }

            Picker("思考强度", selection: $selection) {
                ForEach(AIThinkingLevel.allCases) { level in
                    Text(level.title).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.regular)
            .sensoryFeedback(.selection, trigger: selection)

            Text(levelSubtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.secondaryInkColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 280)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }
}

// MARK: - Shared Error Banner

private struct AIErrorBannerView: View {
    let message: String
    let theme: ReaderTheme

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color.red)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.inkColor)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.red.opacity(0.18), lineWidth: 0.7)
        }
    }
}

// MARK: - Shared Editorial Chat Bubble

private struct AIChatBubbleView: View {
    let message: AIChatMessage
    let theme: ReaderTheme
    let isStreaming: Bool
    let isCopied: Bool
    let onCopy: () -> Void
    let onDelete: (() -> Void)?

    @State private var isThinkingExpanded = false

    private var shouldShowThinkingBody: Bool {
        if isThinkingExpanded { return true }
        return isStreaming && message.content.isEmpty && !message.trimmedThinking.isEmpty
    }

    var body: some View {
        if message.role == .user {
            userBubble
        } else {
            assistantEditorialBlock
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 7) {
                if !message.attachedImages.isEmpty {
                    HStack(spacing: 7) {
                        ForEach(message.attachedImages) { item in
                            if let img = bubbleImage(from: item.jpegData) {
                                img
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 92, height: 92)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(theme.inkColor.opacity(0.12), lineWidth: 0.7)
                                    }
                            }
                        }
                    }
                }

                Text(message.content)
                    .font(.system(size: 14.5))
                    .foregroundStyle(theme.inkColor)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        theme.accentColor.opacity(theme == .night ? 0.22 : 0.13),
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 18,
                            bottomTrailingRadius: 6,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                    )
                    .overlay {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 18,
                            bottomTrailingRadius: 6,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .strokeBorder(
                            theme.accentColor.opacity(theme == .night ? 0.34 : 0.22),
                            lineWidth: 0.8
                        )
                    }
            }
        }
    }

    private var assistantEditorialBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(theme.accentColor.opacity(theme == .night ? 0.20 : 0.12))
                        .frame(width: 20, height: 20)
                    Image(systemName: "sparkles")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }

                Text(message.modelName ?? "AI 助手")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.inkColor.opacity(0.84))

                if let level = message.thinkingLevel, level != .off {
                    Text(level.badgeTitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(theme.accentColor.opacity(0.11), in: Capsule())
                }

                if isStreaming {
                    ProgressView()
                        .controlSize(.mini)
                }

                Spacer()
            }

            if !message.trimmedThinking.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isThinkingExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "brain")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.accentColor.opacity(0.85))
                            Text(isStreaming && message.content.isEmpty ? "正在深度思考…" : "思考过程")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor)
                            Image(systemName: shouldShowThinkingBody ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(theme.inkColor.opacity(0.05), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if shouldShowThinkingBody {
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(theme.accentColor.opacity(0.4))
                                .frame(width: 2.5)
                            MarkdownContentView(
                                markdown: message.trimmedThinking,
                                theme: theme,
                                baseFontSize: 12.5,
                                isCompact: true
                            )
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 4)
                        .padding(.vertical, 2)
                    }
                }
            }

            if message.content.isEmpty && isStreaming {
                if message.trimmedThinking.isEmpty {
                    HStack(spacing: 8) {
                        Text(message.thinkingLevel == .off ? "正在生成回答…" : "正在思考…")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.secondaryInkColor)
                    }
                    .padding(.vertical, 2)
                }
            } else if !message.content.isEmpty {
                MarkdownContentView(
                    markdown: message.content,
                    theme: theme,
                    baseFontSize: 15
                )
            }

            if !isStreaming, !message.content.isEmpty {
                HStack(spacing: 10) {
                    Button(action: onCopy) {
                        HStack(spacing: 4) {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .medium))
                            Text(isCopied ? "已复制" : "复制")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(isCopied ? theme.accentColor : theme.secondaryInkColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(theme.inkColor.opacity(0.045), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if let onDelete {
                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.7))
                                .padding(5)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("删除此条回答")
                    }

                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bubbleImage(from data: Data) -> Image? {
        #if canImport(UIKit)
        guard let img = UIImage(data: data) else { return nil }
        return Image(uiImage: img)
        #elseif canImport(AppKit)
        guard let img = NSImage(data: data) else { return nil }
        return Image(nsImage: img)
        #else
        return nil
        #endif
    }
}
