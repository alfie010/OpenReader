import SwiftUI

struct AboutOpenReaderSheetView: View {
    let theme: ReaderTheme

    @Environment(\.dismiss) private var dismiss

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "v\(short) (Build \(build))"
    }

    private struct FeatureHighlight: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let detail: String
    }

    private struct OpenSourceReference: Identifiable {
        let id = UUID()
        let name: String
        let role: String
        let licenseOrNote: String
        let urlString: String?
    }

    private var features: [FeatureHighlight] {
        [
            FeatureHighlight(
                icon: "book.pages",
                title: L10n.tr("TXT / PDF 深度阅读"),
                detail: L10n.tr("Core Text 精准分页与章节自动识别，横屏双栏排版与多主题护眼体验。")
            ),
            FeatureHighlight(
                icon: "pencil.and.outline",
                title: L10n.tr("多纸张手写与 Markdown 笔记"),
                detail: L10n.tr("空白、横线、方格、点阵、康奈尔 5 种纸张材质；同页支持手写与 Markdown/LaTeX 打字，可独立全屏、悬浮贴边或右侧停靠。")
            ),
            FeatureHighlight(
                icon: "icloud",
                title: L10n.tr("Git 式 iCloud 多端同步"),
                detail: L10n.tr("基于 SHA-256 内容寻址与三路语义合并，书籍、笔记、RSS、标注与 AI 记录在 iPad 与 Mac 间增量同步。")
            ),
            FeatureHighlight(
                icon: "sparkles",
                title: L10n.tr("AI 问答与学术 BibTeX"),
                detail: L10n.tr("支持 OpenAI / Anthropic / Gemini 协议流式问答与思考深度调节，内置 arXiv / Crossref / DBLP 文献补全。")
            )
        ]
    }

    private var references: [OpenSourceReference] {
        [
            OpenSourceReference(
                name: "OpenReader",
                role: L10n.tr("本应用开源代码仓库（MIT License，欢迎 Star 与 Issue 反馈）"),
                licenseOrNote: "MIT License · GitHub",
                urlString: "https://github.com/alfie010/OpenReader"
            ),
            OpenSourceReference(
                name: "Zotero",
                role: L10n.tr("紧凑型学术文献表与参考管理交互灵感来源"),
                licenseOrNote: "AGPL-3.0 Inspiration",
                urlString: "https://www.zotero.org"
            ),
            OpenSourceReference(
                name: "Git Content-Addressable Storage",
                role: L10n.tr("增量同步引擎架构参考：SHA-256 对象寻址、索引缓存与三路合并思想"),
                licenseOrNote: "GPL-2.0 Concept Reference",
                urlString: "https://git-scm.com"
            ),
            OpenSourceReference(
                name: "arXiv API",
                role: L10n.tr("学术论文预印本元数据、摘要与 BibTeX 自动检索接口"),
                licenseOrNote: "Open Access API",
                urlString: "https://info.arxiv.org/help/api/"
            ),
            OpenSourceReference(
                name: "Crossref REST API",
                role: L10n.tr("DOI 文献标识与期刊/会议出版信息检索服务"),
                licenseOrNote: "Open Metadata API",
                urlString: "https://www.crossref.org"
            ),
            OpenSourceReference(
                name: "DBLP Bibliography",
                role: L10n.tr("计算机科学论文与会议录检索接口"),
                licenseOrNote: "CC0 Public Domain",
                urlString: "https://dblp.org"
            ),
            OpenSourceReference(
                name: "OpenAI / Anthropic / Gemini API",
                role: L10n.tr("兼容主流开放大模型流式对话与推理协议"),
                licenseOrNote: "Standard REST / SSE",
                urlString: "https://platform.openai.com/docs/api-reference"
            ),
            OpenSourceReference(
                name: L10n.tr("Apple 原生系统框架"),
                role: L10n.tr("SwiftUI · PDFKit · PencilKit · CoreText · CryptoKit（零第三方二进制依赖，隐私完全留存本机）"),
                licenseOrNote: "Apple SDK",
                urlString: nil
            )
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
                    heroIdentityCard
                    featuresSection
                    referencesSection
                    footerNote
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(theme.accentColor.opacity(theme == .night ? 0.18 : 0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: "info.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("关于 OpenReader")
                        .font(.system(size: 18, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("应用信息 · 开发者与开源引用")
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
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - App Identity Card

    private var heroIdentityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(theme.accentColor)
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 54, height: 54)
                .shadow(color: theme.accentColor.opacity(0.28), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("OpenReader")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(theme.inkColor)

                    Text("安静、专注的原生跨平台阅读与手写笔记工具")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.secondaryInkColor)
                }
            }

            Text("OpenReader 致力于在 iPad 与 Mac 上提供纸质书般沉静的阅读与批注体验：支持 TXT / PDF 深度阅读、多纸张材质手写笔记、整书与标注悬浮关联、多协议 AI 辅助理解，以及基于 Git 思想的 iCloud 增量同步。")
                .font(.system(size: 13))
                .foregroundStyle(theme.inkColor.opacity(0.86))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            Rectangle()
                .fill(theme.inkColor.opacity(0.07))
                .frame(height: 0.6)

            HStack(spacing: 12) {
                infoBadge(label: "开发者", value: "alfie", icon: "person.fill")
                infoBadge(label: "当前版本", value: appVersion, icon: "tag.fill")
            }

            if let repoURL = URL(string: "https://github.com/alfie010/OpenReader") {
                Link(destination: repoURL) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                        Text("github.com/alfie010/OpenReader")
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.inkColor)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(theme.inkColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func infoBadge(label: LocalizedStringKey, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accentColor)
                .frame(width: 24, height: 24)
                .background(theme.accentColor.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 1.5) {
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.secondaryInkColor)
                Text(value)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.inkColor.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Core Features

    private var featuresSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("核心功能")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)
                .padding(.leading, 2)

            VStack(spacing: 10) {
                ForEach(features) { item in
                    HStack(alignment: .top, spacing: 11) {
                        Image(systemName: item.icon)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                            .frame(width: 28, height: 28)
                            .background(theme.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.inkColor)
                            Text(item.detail)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryInkColor)
                                .lineSpacing(2.5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(14)
            .background(cardBackground)
        }
    }

    // MARK: - Open Source & References

    private var referencesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("开源项目与技术引用")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.secondaryInkColor)
                .padding(.leading, 2)

            VStack(spacing: 0) {
                ForEach(Array(references.enumerated()), id: \.element.id) { index, ref in
                    referenceRow(ref)
                    if index < references.count - 1 {
                        Rectangle()
                            .fill(theme.inkColor.opacity(0.06))
                            .frame(height: 0.6)
                            .padding(.leading, 14)
                    }
                }
            }
            .background(cardBackground)
        }
    }

    @ViewBuilder
    private func referenceRow(_ ref: OpenSourceReference) -> some View {
        let content = HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(ref.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.inkColor)

                    Text(ref.licenseOrNote)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(theme.accentColor.opacity(0.11), in: Capsule())
                }

                Text(ref.role)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryInkColor)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            if ref.urlString != nil {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryInkColor.opacity(0.75))
                    .padding(.top, 3)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())

        if let urlString = ref.urlString, let url = URL(string: urlString) {
            Link(destination: url) {
                content
            }
            .buttonStyle(.plain)
        } else {
            content
        }
    }

    private var footerNote: some View {
        Text("Made with care by alfie · 所有本地文档默认仅保存于设备中，仅在启用 iCloud 同步或主动调用外部 AI / 文献查询时产生网络请求。")
            .font(.system(size: 11))
            .foregroundStyle(theme.secondaryInkColor.opacity(0.76))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .padding(.bottom, 6)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(theme.pageColor.opacity(theme == .night ? 0.55 : 0.78))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.inkColor.opacity(0.08), lineWidth: 0.7)
            }
    }
}
