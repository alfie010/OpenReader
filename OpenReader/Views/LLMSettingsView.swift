import SwiftUI

struct LLMSettingsSheetView: View {
    let theme: ReaderTheme
    var openAddImmediately: Bool = false

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var editingConfig: LLMProviderConfig?
    @State private var isCreatingNew = false
    @State private var didHandleInitialAdd = false

    private var aiStore: AIStore { library.aiStore }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if aiStore.providers.isEmpty {
                        emptyStateCard
                    } else {
                        ForEach(aiStore.providers) { provider in
                            providerRow(provider)
                        }
                    }

                    Button {
                        isCreatingNew = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 15, weight: .semibold))
                            Text("添加 LLM 模型")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(theme.pageColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)

                    Text("支持同时配置多个模型（OpenAI 兼容接口、DeepSeek、Claude、Gemini、通义千问、Kimi、本地 Ollama 等）。iCloud 仅同步模型配置，API Key 严格留存本机，不会上传至云端。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onAppear {
            if openAddImmediately && !didHandleInitialAdd && aiStore.providers.isEmpty {
                didHandleInitialAdd = true
                isCreatingNew = true
            }
        }
        .sheet(isPresented: $isCreatingNew) {
            LLMProviderEditorView(
                theme: theme,
                initialConfig: nil,
                onSave: { newConfig in
                    let saved = aiStore.saveProvider(newConfig)
                    aiStore.setActiveProvider(id: saved.id)
                }
            )
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
            #endif
        }
        .sheet(item: $editingConfig) { existing in
            LLMProviderEditorView(
                theme: theme,
                initialConfig: existing,
                onSave: { updated in
                    aiStore.saveProvider(updated)
                },
                onDelete: {
                    aiStore.deleteProvider(id: existing.id)
                }
            )
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
            #endif
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("AI 模型配置")
                    .font(.system(size: 20, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)
                Text("配置多个 LLM，用于整书问答与划词批注")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            Spacer()

            Button {
                dismiss()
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
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(theme.accentColor)
            Text("尚未配置 AI 模型")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.inkColor)
            Text("添加一个或多个 LLM 后，即可对整本 TXT / 整篇 PDF 提问，或对选中段落发起 AI 问答并自动保存为标注。")
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondaryInkColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 26)
        .background(theme.inkColor.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
        }
    }

    private func providerRow(_ provider: LLMProviderConfig) -> some View {
        let isActive = aiStore.activeProvider?.id == provider.id
        return HStack(spacing: 12) {
            Button {
                aiStore.setActiveProvider(id: provider.id)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isActive ? theme.accentColor : theme.inkColor.opacity(0.08))
                            .frame(width: 24, height: 24)
                        if isActive {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(provider.displayName)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                                .lineLimit(1)

                            Text(provider.apiFormat.shortTitle)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(theme.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accentColor.opacity(0.12), in: Capsule())

                            if isActive {
                                Text("默认")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.pageColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(theme.inkColor, in: Capsule())
                            }

                            if !provider.isReady {
                                Text("需填 Key")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.14), in: Capsule())
                            }
                        }

                        Text("\(provider.model) · \(provider.hostSummary)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.secondaryInkColor)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                editingConfig = provider
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                    .frame(width: 32, height: 32)
                    .background(theme.inkColor.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("编辑 \(provider.displayName)")

            Button {
                aiStore.deleteProvider(id: provider.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.red.opacity(0.82))
                    .frame(width: 32, height: 32)
                    .background(Color.red.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除 \(provider.displayName)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            isActive ? theme.accentColor.opacity(0.07) : theme.inkColor.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    isActive ? theme.accentColor.opacity(0.45) : theme.inkColor.opacity(0.08),
                    lineWidth: isActive ? 1.2 : 0.7
                )
        }
    }
}

struct LLMProviderEditorView: View {
    let theme: ReaderTheme
    let initialConfig: LLMProviderConfig?
    let onSave: (LLMProviderConfig) -> Void
    var onDelete: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private enum ConnectionTestState: Equatable {
        case idle
        case testing
        case succeeded(String)
        case failed(String)

        var isTesting: Bool {
            if case .testing = self { return true }
            return false
        }
    }

    @State private var name: String
    @State private var apiFormat: LLMAPIFormat
    @State private var baseURL: String
    @State private var apiKey: String
    @State private var model: String
    @State private var systemPrompt: String
    @State private var showAPIKey = false
    @State private var testState: ConnectionTestState = .idle
    @State private var testTask: Task<Void, Never>?

    init(
        theme: ReaderTheme,
        initialConfig: LLMProviderConfig?,
        onSave: @escaping (LLMProviderConfig) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.theme = theme
        self.initialConfig = initialConfig
        self.onSave = onSave
        self.onDelete = onDelete
        let base = initialConfig ?? LLMProviderConfig(
            name: "DeepSeek",
            apiFormat: .openAICompatible,
            baseURL: "https://api.deepseek.com/v1",
            apiKey: "",
            model: "deepseek-chat"
        )
        _name = State(initialValue: base.name)
        _apiFormat = State(initialValue: base.apiFormat)
        _baseURL = State(initialValue: base.baseURL)
        _apiKey = State(initialValue: base.apiKey)
        _model = State(initialValue: base.model)
        _systemPrompt = State(initialValue: base.systemPrompt)
    }

    private var draftConfig: LLMProviderConfig {
        LLMProviderConfig(
            id: initialConfig?.id ?? UUID(),
            name: name,
            apiFormat: apiFormat,
            baseURL: baseURL,
            apiKey: apiKey,
            model: model,
            systemPrompt: systemPrompt,
            createdAt: initialConfig?.createdAt ?? .now,
            updatedAt: .now
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(initialConfig == nil ? "添加 LLM 模型" : "编辑 LLM 模型")
                    .font(.system(size: 19, weight: .medium, design: .serif))
                    .foregroundStyle(theme.inkColor)

                Spacer()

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

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if initialConfig == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("快捷模板")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    ForEach(LLMPresetTemplate.all) { preset in
                                        let isMatched = !preset.baseURL.isEmpty && baseURL == preset.baseURL && apiFormat == preset.apiFormat
                                        Button {
                                            applyPreset(preset)
                                        } label: {
                                            Text(preset.title)
                                                .font(.system(size: 12, weight: isMatched ? .semibold : .medium))
                                                .foregroundStyle(isMatched ? theme.pageColor : theme.inkColor)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(
                                                    isMatched ? theme.inkColor : theme.inkColor.opacity(0.06),
                                                    in: Capsule()
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    fieldBlock(title: "显示名称") {
                        TextField("例如：Gemini / DeepSeek / Claude", text: $name)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .foregroundStyle(theme.inkColor)
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("接口协议")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)

                        HStack(spacing: 6) {
                            ForEach(LLMAPIFormat.allCases) { format in
                                let selected = apiFormat == format
                                Button {
                                    selectAPIFormat(format)
                                } label: {
                                    Text(format.title)
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? theme.pageColor : theme.secondaryInkColor)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .background(
                                            selected ? theme.inkColor : theme.inkColor.opacity(0.055),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if apiFormat == .gemini {
                            Text("采用官方 x-goog-api-key 认证与 v1beta 接口，默认推荐 gemini-4-hydrogen（兼容自定义代理地址）。")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    fieldBlock(title: "接口地址 (Base URL)") {
                        TextField(apiFormat.defaultBaseURL, text: $baseURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(theme.inkColor)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            #endif
                            .autocorrectionDisabled()
                    }

                    fieldBlock(title: "模型名称 (Model)") {
                        TextField(apiFormat.defaultModelPlaceholder, text: $model)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(theme.inkColor)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .autocorrectionDisabled()
                    }

                    fieldBlock(title: draftConfig.isLocalEndpoint ? "API Key（本地模型可留空）" : "API Key（仅存本机，不随 iCloud 同步）") {
                        HStack(spacing: 8) {
                            if showAPIKey {
                                TextField(apiFormat.apiKeyPlaceholder, text: $apiKey)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13.5, design: .monospaced))
                                    .foregroundStyle(theme.inkColor)
                                    #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                    #endif
                                    .autocorrectionDisabled()
                            } else {
                                SecureField(apiFormat.apiKeyPlaceholder, text: $apiKey)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13.5, design: .monospaced))
                                    .foregroundStyle(theme.inkColor)
                                    #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                    #endif
                                    .autocorrectionDisabled()
                            }

                            Button {
                                showAPIKey.toggle()
                            } label: {
                                Image(systemName: showAPIKey ? "eye.slash" : "eye")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(theme.secondaryInkColor)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(showAPIKey ? "隐藏 API Key" : "显示 API Key")
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("自定义系统提示词（可选）")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor)
                            Spacer()
                            Text("留空使用默认阅读助手")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                        }

                        TextEditor(text: $systemPrompt)
                            .scrollContentBackground(.hidden)
                            .font(.system(size: 13))
                            .foregroundStyle(theme.inkColor)
                            .frame(minHeight: 74, maxHeight: 110)
                            .padding(10)
                            .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                            }
                    }

                    if let onDelete {
                        Button(role: .destructive) {
                            onDelete()
                            dismiss()
                        } label: {
                            Text("删除此模型配置")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.red.opacity(0.86))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
            }

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            VStack(spacing: 10) {
                switch testState {
                case .failed(let message):
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.red)
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.opacity)
                case .succeeded(let reply):
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.green)
                        Text("模型响应正常：\(reply)")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.opacity)
                case .idle, .testing:
                    EmptyView()
                }

                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            guard !testState.isTesting else { return }
                            runConnectionTest()
                        } label: {
                            HStack(spacing: 7) {
                                switch testState {
                                case .testing:
                                    ProgressView()
                                        .id("testing-spinner")
                                        .progressViewStyle(.circular)
                                        .controlSize(.small)
                                        .tint(theme.accentColor)
                                    Text("测试中…")
                                case .succeeded:
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text("连接成功")
                                case .failed:
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text("连接失败 · 重试")
                                case .idle:
                                    Image(systemName: "bolt.horizontal.circle")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text("测试连接")
                                }
                            }
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(testButtonForeground)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .liquidGlassCapsule(tint: testButtonTint, interactive: !testState.isTesting)
                        }
                        .buttonStyle(.plain)
                        .disabled(!draftConfig.isReady)
                        .opacity(draftConfig.isReady ? 1 : 0.45)

                        Button {
                            onSave(draftConfig)
                            dismiss()
                        } label: {
                            Text("保存配置")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.pageColor)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                        }
                        .buttonStyle(.plain)
                        .disabled(!draftConfig.isReady)
                        .opacity(draftConfig.isReady ? 1 : 0.45)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .onChange(of: apiFormat) { _, _ in resetTestStateIfNeeded() }
        .onChange(of: baseURL) { _, _ in resetTestStateIfNeeded() }
        .onChange(of: model) { _, _ in resetTestStateIfNeeded() }
        .onChange(of: apiKey) { _, _ in resetTestStateIfNeeded() }
        .onDisappear {
            testTask?.cancel()
            testTask = nil
        }
    }

    private var testButtonForeground: Color {
        switch testState {
        case .testing: return theme.accentColor
        case .succeeded: return .green
        case .failed: return .red
        case .idle: return theme.inkColor
        }
    }

    private var testButtonTint: Color? {
        switch testState {
        case .testing: return theme.accentColor.opacity(0.14)
        case .succeeded: return Color.green.opacity(0.18)
        case .failed: return Color.red.opacity(0.16)
        case .idle: return nil
        }
    }

    private func resetTestStateIfNeeded() {
        testTask?.cancel()
        testTask = nil
        if testState != .idle {
            testState = .idle
        }
    }

    private func fieldBlock<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            content()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(theme.inkColor.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
                }
        }
    }

    private func selectAPIFormat(_ format: LLMAPIFormat) {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)

        let knownURLs = Set(
            LLMPresetTemplate.all.map(\.baseURL).filter { !$0.isEmpty } +
            LLMAPIFormat.allCases.map(\.defaultBaseURL)
        )
        let knownModels = Set(
            LLMPresetTemplate.all.map(\.model).filter { !$0.isEmpty } +
            LLMAPIFormat.allCases.map(\.defaultModelPlaceholder) +
            ["gemini-2.5-flash"]
        )
        let knownNames = Set(
            LLMPresetTemplate.all.map(\.title).filter { !$0.isEmpty } +
            LLMAPIFormat.allCases.map(\.shortTitle)
        )

        apiFormat = format
        if trimmedURL.isEmpty || knownURLs.contains(trimmedURL) {
            baseURL = format.defaultBaseURL
        }
        if trimmedModel.isEmpty || knownModels.contains(trimmedModel) {
            model = format.defaultModelPlaceholder
        }
        if trimmedName.isEmpty || knownNames.contains(trimmedName) {
            name = format.shortTitle
        }
        resetTestStateIfNeeded()
    }

    private func applyPreset(_ preset: LLMPresetTemplate) {
        apiFormat = preset.apiFormat
        if preset.id == "custom" {
            name = ""
            baseURL = ""
            model = ""
        } else {
            name = preset.title
            baseURL = preset.baseURL
            model = preset.model
        }
        testState = .idle
    }

    private func runConnectionTest() {
        testTask?.cancel()
        let candidate = draftConfig
        withAnimation(.snappy(duration: 0.18)) {
            testState = .testing
        }
        testTask = Task {
            do {
                let reply = try await LLMClient.testConnection(provider: candidate)
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.2)) {
                    testState = .succeeded(String(reply.prefix(60)))
                }
            } catch {
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.2)) {
                    testState = .failed(error.localizedDescription)
                }
            }
            testTask = nil
        }
    }
}
