import SwiftUI
import UniformTypeIdentifiers

struct ICloudSyncSheetView: View {
    let theme: ReaderTheme

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var isFolderPickerPresented = false
    @State private var isConfirmFullPullPresented = false
    @State private var isConfirmFullPushPresented = false
    @State private var pickerErrorMessage: String?

    private var sync: ICloudGitSyncEngine { library.syncEngine }

    private var syncedScopeTags: [(icon: String, label: String)] {
        [
            ("doc.richtext", L10n.tr("PDF / TXT 书籍")),
            ("note.text", L10n.tr("笔记与纸张")),
            ("dot.radiowaves.up.forward", L10n.tr("RSS 订阅与文章")),
            ("bookmark", L10n.tr("阅读进度")),
            ("highlighter", L10n.tr("标注与笔记")),
            ("pencil.tip", L10n.tr("手写批注")),
            ("graduationcap", "BibTeX"),
            ("sparkles", L10n.tr("AI 问答与模型")),
            ("folder", L10n.tr("分类与设置"))
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(theme.inkColor.opacity(0.06))
                .frame(height: 0.6)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    repositoryCard
                    syncActionSection
                    syncedScopeSection
                    commitHistorySection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .task {
            await sync.refreshRepositoryStatus()
        }
        .fileImporter(
            isPresented: $isFolderPickerPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let folderURL = urls.first else { return }
                do {
                    try sync.bindICloudDriveFolder(folderURL)
                    pickerErrorMessage = nil
                } catch {
                    pickerErrorMessage = error.localizedDescription
                }
            case .failure(let error):
                pickerErrorMessage = error.localizedDescription
            }
        }
        .alert("确认全量推送？", isPresented: $isConfirmFullPushPresented) {
            Button("取消", role: .cancel) {}
            Button("全量推送") {
                Task { await sync.syncFullPush() }
            }
        } message: {
            Text("将重新校验本机全部文件哈希，补齐云端数据块并生成新的全量快照提交（以本机当前状态为准）。")
        }
        .alert("确认全量拉取？", isPresented: $isConfirmFullPullPresented) {
            Button("取消", role: .cancel) {}
            Button("全量拉取", role: .destructive) {
                Task { await sync.syncFullPull() }
            }
        } message: {
            Text("将以云端最新提交为准重建本机书库、手写笔记、RSS 订阅、标注、批注和 AI 问答数据；未推送的本地改动会被云端版本覆盖。")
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
                    Image(systemName: "icloud")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("iCloud 同步")
                        .font(.system(size: 18, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("Git 式内容寻址 · 支持增量与全量多端同步")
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
                    .liquidGlassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    // MARK: - Repository & Status Card

    private var repositoryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(sync.backend.isConfigured ? Color.green.opacity(0.85) : Color.orange.opacity(0.85))
                    .frame(width: 8, height: 8)

                Text(sync.backend.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if case .ubiquityContainer = sync.backend {
                    Text("自动")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.12), in: Capsule())
                } else {
                    Button {
                        isFolderPickerPresented = true
                    } label: {
                        Text(sync.backend.isConfigured ? "更换目录" : "选择 iCloud 目录")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(theme.accentColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !sync.backend.isConfigured {
                Text("在 iPad 与 Mac 上各选择同一个 iCloud 云盘文件夹（例如「iCloud 云盘 / OpenReaderSync」），即可开始 Git 式内容寻址增量同步；相同文件按 SHA-256 去重，不会重复上传大体积 PDF。")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryInkColor)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                statPill(
                    title: "HEAD",
                    value: sync.currentHeadCommitID.map { "#\($0.prefix(7))" } ?? L10n.tr("未提交"),
                    monospaced: true
                )
                statPill(
                    title: L10n.tr("本地变更"),
                    value: sync.workingDiff.badgeText,
                    highlight: sync.workingDiff.hasChanges
                )
                statPill(
                    title: L10n.tr("数据规模"),
                    value: L10n.fmt("%lld 项 · %@", sync.workingDiff.totalTrackedFiles, formattedBytes(sync.workingDiff.totalTrackedBytes))
                )
            }

            if let lastSyncedAt = sync.lastSyncedAt {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryInkColor)
                    Text("上次同步：\(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                }
            }

            statusFeedbackView

            if let pickerErrorMessage {
                statusBanner(icon: "exclamationmark.triangle.fill", color: .red, text: pickerErrorMessage)
            }
        }
        .padding(15)
        .background(
            theme.inkColor.opacity(theme == .night ? 0.065 : 0.036),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
        }
    }

    @ViewBuilder
    private var statusFeedbackView: some View {
        switch sync.status {
        case .idle:
            EmptyView()
        case .syncing(let stage, let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .tint(theme.accentColor)
                    Text(stage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.inkColor)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.secondaryInkColor)
                }
                ProgressView(value: progress)
                    .tint(theme.accentColor)
            }
            .padding(.top, 2)
        case .succeeded(let msg):
            statusBanner(icon: "checkmark.circle.fill", color: .green, text: msg)
        case .failed(let msg):
            statusBanner(icon: "exclamationmark.triangle.fill", color: .red, text: msg)
        }
    }

    private func statusBanner(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12.5))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(theme.inkColor)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func statPill(
        title: String,
        value: String,
        monospaced: Bool = false,
        highlight: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.secondaryInkColor)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: monospaced ? .monospaced : .default))
                .foregroundStyle(highlight ? theme.accentColor : theme.inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            highlight ? theme.accentColor.opacity(0.11) : theme.inkColor.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
    }

    // MARK: - Sync Actions

    private var syncActionSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            let canRunSync = sync.backend.isConfigured && !sync.status.isSyncing

            Button {
                if sync.backend.isConfigured {
                    Task { await sync.syncIncremental(silent: false) }
                } else {
                    isFolderPickerPresented = true
                }
            } label: {
                HStack(spacing: 8) {
                    if sync.status.isSyncing {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .controlSize(.small)
                            .tint(theme.pageColor)
                    } else {
                        Image(systemName: sync.backend.isConfigured ? "arrow.triangle.2.circlepath" : "folder.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(
                        sync.status.isSyncing
                            ? "正在同步…"
                            : (sync.backend.isConfigured ? "立即增量同步（推荐）" : "绑定 iCloud 云盘同步目录")
                    )
                    .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(theme.pageColor)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .liquidGlassCapsule(tint: theme.accentColor, interactive: !sync.status.isSyncing)
            }
            .buttonStyle(.plain)

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        isConfirmFullPushPresented = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "icloud.and.arrow.up")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("全量推送")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(theme.inkColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .liquidGlassCapsule(interactive: canRunSync)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canRunSync)
                    .opacity(canRunSync ? 1 : 0.45)

                    Button {
                        isConfirmFullPullPresented = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "icloud.and.arrow.down")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("全量拉取")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(theme.inkColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .liquidGlassCapsule(interactive: canRunSync)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canRunSync)
                    .opacity(canRunSync ? 1 : 0.45)
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动增量同步")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.inkColor)
                    Text("回到前台或书库变动后静默执行三路增量合并")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryInkColor)
                }
                Spacer()
                Toggle(
                    "自动增量同步",
                    isOn: Binding(
                        get: { sync.autoIncrementalSyncEnabled },
                        set: { sync.autoIncrementalSyncEnabled = $0 }
                    )
                )
                .labelsHidden()
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(theme.inkColor.opacity(0.04), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    // MARK: - Synced Content Scope

    private var syncedScopeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("同步范围（自动排除可重建缓存）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(syncedScopeTags, id: \.label) { item in
                        HStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.accentColor)
                            Text(item.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.inkColor.opacity(0.86))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(theme.inkColor.opacity(0.05), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Git Commit History

    private var commitHistorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("提交历史（Git Log）")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor)
                Spacer()
                if !sync.recentCommits.isEmpty {
                    Text("最近 \(sync.recentCommits.count) 条")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                }
            }

            if sync.recentCommits.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 14))
                        .foregroundStyle(theme.secondaryInkColor.opacity(0.65))
                    Text("暂无云端提交记录，完成首次同步后会在此展示提交日志。")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryInkColor)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.inkColor.opacity(0.035), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    ForEach(sync.recentCommits) { commit in
                        HStack(alignment: .top, spacing: 10) {
                            Text("#\(commit.shortHash)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(
                                    commit.id == sync.currentHeadCommitID ? theme.accentColor : theme.secondaryInkColor
                                )
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    commit.id == sync.currentHeadCommitID
                                        ? theme.accentColor.opacity(0.14)
                                        : theme.inkColor.opacity(0.06),
                                    in: Capsule()
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(commit.summary)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.inkColor)
                                    .lineLimit(2)

                                HStack(spacing: 6) {
                                    Text(commit.deviceName)
                                    Text("·")
                                    Text(commit.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    if commit.stats.transferredBytes > 0 {
                                        Text("·")
                                        Text(formattedBytes(commit.stats.transferredBytes))
                                    }
                                }
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.secondaryInkColor)
                            }

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(theme.inkColor.opacity(0.038), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}
