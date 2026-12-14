import SwiftUI

enum LibraryViewMode: String, CaseIterable, Identifiable {
    case compact
    case detailed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: L10n.tr("简洁封面")
        case .detailed: L10n.tr("详细列表")
        }
    }

    var shortTitle: String {
        switch self {
        case .compact: L10n.tr("简洁")
        case .detailed: L10n.tr("详细")
        }
    }

    var subtitle: String {
        switch self {
        case .compact: L10n.tr("书架卡片视图")
        case .detailed: L10n.tr("紧凑文献表")
        }
    }

    var systemImage: String {
        switch self {
        case .compact: "square.grid.2x2"
        case .detailed: "tablecells"
        }
    }
}

struct ReaderSettingsView: View {
    var title: String = "阅读设置"

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @AppStorage(ReaderSettingsKeys.theme) private var themeRawValue: String = ReaderTheme.paper.rawValue
    @AppStorage(ReaderSettingsKeys.typographyPreset) private var typographyPresetRawValue: String = ReaderTypographyPreset.normal.rawValue
    @AppStorage(ReaderSettingsKeys.textLandscapeLayout) private var textLandscapeLayoutRawValue: String = TextLandscapeLayoutMode.splitSinglePage.rawValue
    @AppStorage("library.viewMode") private var libraryViewModeRawValue: String = LibraryViewMode.compact.rawValue
    @AppStorage(AppLanguageKeys.preference) private var appLanguageRawValue: String = AppLanguage.system.rawValue
    @State private var isLLMSettingsPresented = false
    @State private var isICloudSyncPresented = false

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private var typographyPreset: ReaderTypographyPreset {
        ReaderTypographyPreset(rawValue: typographyPresetRawValue) ?? .normal
    }

    private var textLandscapeLayout: TextLandscapeLayoutMode {
        TextLandscapeLayoutMode(rawValue: textLandscapeLayoutRawValue) ?? .splitSinglePage
    }

    private var libraryViewMode: LibraryViewMode {
        LibraryViewMode(rawValue: libraryViewModeRawValue) ?? .compact
    }

    private var appLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguageRawValue) ?? .system
    }

    private var cardSurfaceFill: Color {
        theme == .night ? Color.white.opacity(0.05) : theme.inkColor.opacity(0.038)
    }

    private var cardSurfaceBorder: Color {
        theme == .night ? Color.white.opacity(0.09) : theme.inkColor.opacity(0.075)
    }

    private var cardDividerColor: Color {
        theme.inkColor.opacity(theme == .night ? 0.11 : 0.075)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .foregroundStyle(theme.inkColor)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryInkColor)
                        .frame(width: 30, height: 30)
                        .liquidGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    appearanceCard

                    aiModelCard

                    iCloudSyncCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .sheet(isPresented: $isLLMSettingsPresented) {
            LLMSettingsSheetView(theme: theme)
                #if os(macOS)
                .frame(minWidth: 460, minHeight: 500)
                #endif
        }
        .sheet(isPresented: $isICloudSyncPresented) {
            ICloudSyncSheetView(theme: theme)
                #if os(macOS)
                .frame(minWidth: 500, minHeight: 560)
                #endif
        }
    }

    // MARK: - Grouped Appearance & Reading Card

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            libraryViewModeSection

            Rectangle().fill(cardDividerColor).frame(height: 0.6)

            themeSection

            Rectangle().fill(cardDividerColor).frame(height: 0.6)

            typographySection

            Rectangle().fill(cardDividerColor).frame(height: 0.6)

            textLandscapeLayoutSection

            Rectangle().fill(cardDividerColor).frame(height: 0.6)

            languageSection
        }
        .padding(12)
        .background(cardSurfaceFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(cardSurfaceBorder, lineWidth: 0.75)
        }
    }

    private var libraryViewModeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("书库布局")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)

                Spacer()

                Text(libraryViewMode.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            GlassEffectContainer(spacing: 7) {
                HStack(spacing: 7) {
                    ForEach(LibraryViewMode.allCases) { mode in
                        let isSelected = libraryViewMode == mode
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                libraryViewModeRawValue = mode.rawValue
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(mode.title)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(
                                isSelected
                                    ? theme.pageColor
                                    : theme.secondaryInkColor
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 33)
                            .liquidGlassCapsule(
                                tint: isSelected ? theme.inkColor : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(mode.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("主题背景")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.inkColor)

            HStack(spacing: 8) {
                ForEach(ReaderTheme.allCases) { option in
                    let isSelected = themeRawValue == option.rawValue
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            themeRawValue = option.rawValue
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Text("Aa")
                                .font(.system(size: 15, weight: .semibold, design: .serif))
                                .foregroundStyle(option.inkColor)

                            Text(option.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(option.inkColor.opacity(0.88))
                                .lineLimit(1)

                            Spacer(minLength: 0)

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 16, height: 16)
                                    .background(option.accentColor, in: Circle())
                            }
                        }
                        .padding(.horizontal, 11)
                        .frame(maxWidth: .infinity)
                        .frame(height: 39)
                        .background(option.pageColor, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(
                                    isSelected ? option.accentColor : option.inkColor.opacity(0.11),
                                    lineWidth: isSelected ? 1.8 : 0.75
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var typographySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("排版")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)

                Spacer()

                Text("字号与行距联动")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(ReaderTypographyPreset.allCases) { preset in
                        let isSelected = typographyPreset == preset
                        Button {
                            typographyPresetRawValue = preset.rawValue
                        } label: {
                            Text(preset.title)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .foregroundStyle(
                                    isSelected
                                        ? theme.pageColor
                                        : theme.secondaryInkColor
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .liquidGlassCapsule(
                                    tint: isSelected ? theme.inkColor : nil,
                                    interactive: true
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(preset.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var textLandscapeLayoutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("TXT 横屏布局")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)

                Spacer()

                Text(textLandscapeLayout.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryInkColor)
            }

            GlassEffectContainer(spacing: 7) {
                HStack(spacing: 7) {
                    ForEach(TextLandscapeLayoutMode.allCases) { mode in
                        let isSelected = textLandscapeLayout == mode
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                textLandscapeLayoutRawValue = mode.rawValue
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode.systemImage)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(mode.title)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(
                                isSelected
                                    ? theme.pageColor
                                    : theme.secondaryInkColor
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 33)
                            .liquidGlassCapsule(
                                tint: isSelected ? theme.inkColor : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(mode.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("语言")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.inkColor)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(AppLanguage.allCases) { option in
                        let isSelected = appLanguage == option
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                appLanguageRawValue = option.rawValue
                            }
                        } label: {
                            Text(option.displayTitle)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .foregroundStyle(
                                    isSelected
                                        ? theme.pageColor
                                        : theme.secondaryInkColor
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .liquidGlassCapsule(
                                    tint: isSelected ? theme.inkColor : nil,
                                    interactive: true
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.displayTitle)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
    }

    // MARK: - AI Model Card

    private var aiModelCard: some View {
        let providers = library.aiStore.providers
        let activeID = library.aiStore.activeProvider?.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                    Text("AI 问答模型")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                }

                Spacer()

                Button {
                    isLLMSettingsPresented = true
                } label: {
                    HStack(spacing: 3) {
                        Text(providers.isEmpty ? "配置模型" : "管理 (\(providers.count))")
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(theme.accentColor)
                }
                .buttonStyle(.plain)
            }

            if providers.isEmpty {
                Button {
                    isLLMSettingsPresented = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(theme.accentColor)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("添加 LLM 模型")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                            Text("支持 DeepSeek、OpenAI、Claude、Gemini 等多个模型")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.secondaryInkColor)
                                .lineLimit(1)
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 7) {
                        HStack(spacing: 7) {
                            ForEach(providers) { provider in
                                let isSelected = provider.id == activeID
                                Button {
                                    library.aiStore.setActiveProvider(id: provider.id)
                                } label: {
                                    HStack(spacing: 5) {
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 9.5, weight: .bold))
                                        }
                                        Text(provider.displayName)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(isSelected ? theme.pageColor : theme.inkColor)
                                    .padding(.horizontal, 11)
                                    .frame(height: 32)
                                    .liquidGlassCapsule(
                                        tint: isSelected ? theme.inkColor : nil,
                                        interactive: true
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }

                            Button {
                                isLLMSettingsPresented = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.secondaryInkColor)
                                    .frame(width: 32, height: 32)
                                    .liquidGlassCircle(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("添加更多 LLM 模型")
                        }
                        .padding(.vertical, 1)
                    }
                }
            }
        }
        .padding(12)
        .background(cardSurfaceFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(cardSurfaceBorder, lineWidth: 0.75)
        }
    }

    // MARK: - iCloud Sync Card

    private var iCloudSyncCard: some View {
        let sync = library.syncEngine
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 5) {
                    Image(systemName: "icloud")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                    Text("iCloud 同步")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)
                }

                Spacer()

                Button {
                    isICloudSyncPresented = true
                } label: {
                    HStack(spacing: 3) {
                        Text(sync.backend.isConfigured ? "管理同步" : "立即配置")
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(theme.accentColor)
                }
                .buttonStyle(.plain)
            }

            Button {
                isICloudSyncPresented = true
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(sync.backend.isConfigured ? Color.green.opacity(0.85) : Color.orange.opacity(0.85))
                        .frame(width: 8, height: 8)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(sync.backend.title)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.inkColor)
                            .lineLimit(1)
                        Text(
                            sync.backend.isConfigured
                                ? "Git 式增量/全量同步 · \(sync.workingDiff.badgeText)"
                                : "绑定 iCloud 云盘目录，增量同步书籍、标注与 AI 问答"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineLimit(1)
                    }

                    Spacer()

                    if sync.status.isSyncing {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(cardSurfaceFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(cardSurfaceBorder, lineWidth: 0.75)
        }
    }
}
