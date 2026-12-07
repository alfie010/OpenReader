<div align="center">

<img src="OpenReader/Assets.xcassets/AppIcon.appiconset/AppIcon-mac-256.png" width="128" height="128" alt="OpenReader 应用图标" />

# OpenReader

**原生、本地优先的 Apple 生态深度阅读与研究工作台。**  
在一个统一精致的 Liquid Glass 应用中管理 **PDF**、**TXT**、**手写 / Markdown 笔记** 与 **RSS 订阅**——集成 Apple Pencil 手写、Markdown + LaTeX 实时渲染、自带密钥 AI 问答、BibTeX 学术检索以及 Git 式 iCloud 增量同步。

<p>
  <a href="README.md">English</a> · <strong>简体中文</strong> · <a href="https://alfie010.github.io/OpenReader/">应用官网 ↗</a>
</p>

<p>
  <a href="https://github.com/alfie010/OpenReader"><img src="https://img.shields.io/badge/平台-macOS%20%7C%20iPadOS%20%7C%20iOS%20%7C%20visionOS-007AFF?style=flat-square&logo=apple&logoColor=white" alt="支持平台" /></a>
  <img src="https://img.shields.io/badge/SwiftUI-纯原生-F05138?style=flat-square&logo=swift&logoColor=white" alt="纯原生 SwiftUI" />
  <img src="https://img.shields.io/badge/第三方依赖-零依赖-34C759?style=flat-square" alt="零第三方依赖" />
  <img src="https://img.shields.io/badge/多端同步-Git%20式%20iCloud%20云盘-5856D6?style=flat-square&logo=icloud&logoColor=white" alt="Git 式 iCloud 同步" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/开源协议-MIT-blue?style=flat-square" alt="MIT 开源协议" /></a>
</p>

<p>
  <a href="#核心亮点">核心亮点</a> •
  <a href="#功能一览">功能一览</a> •
  <a href="#git-式-icloud-同步与隐私设计">同步与隐私</a> •
  <a href="#交互与快捷键">交互操作</a> •
  <a href="#从源码构建">从源码构建</a> •
  <a href="#项目架构">项目架构</a> •
  <a href="#致谢">致谢</a>
</p>

</div>

---

## 核心亮点

- **100% 纯原生，零第三方依赖**：完全基于 `SwiftUI`、`PDFKit`、`PencilKit`、`CoreText` 与 `CryptoKit` 构建，启动轻快、遵循原生 Liquid Glass 视觉语言，无任何第三方遥测或闭源 SDK。
- **一体化阅读与知识库**：将 **PDF 论文**、**TXT 电子书**、**手写 / Markdown 笔记** 与 **RSS 订阅** 作为同级一等公民统一管理。
- **双书库视图（各端独立保存）**：在 **简洁封面** 与 **Liquid Glass 紧凑文献表** 之间自由切换；布局偏好仅存本机，Mac 与 iPad 可各自保留最顺手的视图。
- **同页手写 + Markdown 打字**：5 种矢量纸张 × 5 种护眼纸色，既可用 Apple Pencil 自由书写，也可切换至带实时分栏预览与原生 `$LaTeX$` 公式的 Markdown 编辑器；切回手写模式时，已输入的 Markdown 仍清晰渲染在纸面底层，可直接用笔圈画批注。
- **免付费权限的 Git 式 iCloud 同步**：基于 SHA-256 内容寻址与三路语义合并，直接依托用户选择的 iCloud 云盘目录实现增量同步——无需付费 Apple Developer iCloud Container 权限，个人免费签名即可使用。
- **隐私优先的自备密钥 AI（BYOK）**：原生兼容 OpenAI 协议、Anthropic Claude、Google Gemini 及本地 Ollama；所有 API Key 严格隔离在仅存本机的密钥文件中，**绝不上传至 iCloud**。

---

## 功能一览

### 统一书库
- **全类型同级筛选**：一键筛选 `全部`、`PDF`、`TXT`、`笔记`、`RSS`，配合自定义分类标签与实时搜索（覆盖标题、作者、年份、BibTeX Key、笔记与订阅源）。
- **两套书库布局（仅本机生效，不同步）**：
  - **简洁封面**：书架式卡片浏览，展示 PDF 首页封面缩略图与阅读进度。
  - **详细文献列表**：紧凑专业的 Liquid Glass 文献表格，集中呈现类型、标题、作者/来源、年份、阅读/未读状态与快捷操作（BibTeX、分类、复制、刷新、重命名）。
- **三套护眼主题**：内置 **纸张**、**青笺**、**夜色** 三种主题，浅色与深色 Liquid Glass 界面自适应联动。

### PDF 与学术文献阅读
- **流畅分页与精准缩放**：相邻页预渲染缓存、常见页面旋转适配、手势/按钮缩放，以及 macOS 触控板双指 2D 平移与指针锚定缩放。
- **标注与 PDF 原位手写**：支持文本高亮/下划线、全文检索，并可直接在 PDF 页面上批注手写（iPadOS 使用 `PencilKit`，macOS 使用矢量墨迹，双端互通同步）。
- **内置学术 BibTeX 管理**：自动对接 **arXiv**、**Crossref (DOI)** 与 **DBLP** 补全论文元数据与 BibTeX，支持可视化编辑、一键复制以及整库批量导出 `.bib`。

### TXT 深度阅读
- **多编码自动识别**：依次精准识别 `UTF-8`、带 BOM 的 `UTF-16`/`UTF-32`、`GB18030` 与 `Big5`，开箱即读无乱码。
- **Core Text 后台分页**：字号、行距或窗口尺寸变化时在后台异步重排，界面保持流畅响应并精准保留阅读锚点。
- **横屏双栏页码恒定**：横屏自动切换双栏排布，同时保持同一页的文字范围与页码不变。
- **智能目录与划词翻译**：自动解析中英文章节标题（兼容无空格与标点变体），支持高亮批注与选中即译。

### 手写 + Markdown 混合笔记
- **5 种纸张模板 × 5 种纸张色调**：`空白纸`、`横线纸`、`方格纸`、`点阵纸`、`康奈尔` 搭配 `素白`、`暖米`、`牛皮`、`青笺`、`夜墨`。
- **同页手写与 Markdown 双模共存**：
  - **Markdown 模式**：支持 **编辑 / 分栏 / 预览** 三态切换，顶部快捷格式条（`H1`、`H2`、粗体、斜体、列表、待办、引用、行内代码、代码块、行内/块级公式、表格、分割线），内置中文安全粗体解析与原生 `$LaTeX$` / `$$...$$` 公式渲染。
  - **手写模式**：支持全画布 PDF 式缩放平移与手指绘制开关；切回手写时本页 Markdown 自动作为只读底层呈现，方便直接用笔圈注重点。
- **三种工作形态**：
  1. **全屏独立笔记**：从书库直接打开进行专注创作。
  2. **阅读器悬浮笔记卡**：可自由拖拽、缩放大小并贴边收起，随时呼出记录灵感。
  3. **右侧栏停靠笔记**：与阅读页面并排联动，支持绑定至整本书或某条具体标注。

### RSS 订阅
- **原生订阅解析**：完整支持 **RSS 2.0**、**Atom** 与 **RDF** 格式，输入网站地址可自动发现订阅源。
- **纯净文章阅读**：提供未读角标统计、一键刷新与清爽正文排版，订阅列表与已读状态自动通过 iCloud 同步。

### AI 阅读问答（BYOK）
- **带上下文的流式侧栏问答**：可结合当前书籍、页面或选中段落提问，支持流式输出与推理/思考深度控制。
- **多模型协议接入**：
  | 协议类型 | 内置快捷预设 |
  | --- | --- |
  | **OpenAI 兼容** | OpenAI、DeepSeek、通义千问、Kimi、本地 Ollama、自定义 |
  | **Anthropic** | Claude（`x-api-key` 流式 SSE） |
  | **Google Gemini** | Gemini（`x-goog-api-key`、思考深度调节、默认 `gemini-4-hydrogen`） |
- **富文本与公式渲染**：零依赖流式 Markdown 引擎，支持带一键复制的代码块、表格、中文加粗以及原生 **LaTeX 数学公式**。

---

## Git 式 iCloud 同步与隐私设计

不同于需要付费开发者账号开通 CloudKit 权限的传统方案，OpenReader 基于 Security-Scoped Bookmarks 直接在用户指定的任意 **iCloud 云盘目录** 上构建了轻量级 **Git 式内容寻址同步引擎**（`ICloudGitSyncEngine`）：

```text
<用户选定的 iCloud 云盘同步目录>/
├── objects/<aa>/<sha256...>     # 去重后的 SHA-256 内容对象
├── commits/<commit-id>.json     # 不可变快照提交记录
├── refs/HEAD.json               # 当前合并后的最新 HEAD 指针
└── refs/devices/<device>.json   # 各设备独立同步引用
```

- **内容去重与增量传输**：仅上传/下载发生变更的 SHA-256 对象，大体积 PDF 与未改动书籍不会重复传输。
- **三路语义合并**：自动按语义合并 `library.json`、`categories.json`、`Notes/notes.json`、`RSS/feeds.json`、各类标注、BibTeX 与 AI 对话记录，避免多设备编辑互相覆盖。
- **明确的本地隐私边界**：

| 数据类型 | 是否同步至 iCloud | 存储位置 |
| --- | :---: | --- |
| 书籍（`PDF` / `TXT`）、阅读进度、分类、BibTeX | 是 | `Application Support/OpenReader/` |
| 笔记（`.pkdrawing`、跨平台矢量墨迹、`page_*.md`） | 是 | `Notes/<notebook-id>/` |
| 文本与 PDF 标注/手写、RSS 订阅与已读状态、AI 对话 | 是 | `Annotations/`、`PDFAnnotations/`、`RSS/`、`AI/Chats/` |
| **大模型 API Key** | **绝不同步** | `SyncState/ai_secrets.local.json`（严格仅存本机） |
| **书库布局、主题背景与语言** | **绝不同步** | 本机 `UserDefaults`（各端独立保存） |

---

## 交互与快捷键

| 操作方式 | 功能说明 |
| --- | --- |
| `←` / `→` / 左右滑动 / 点击两侧 | 上一页 / 下一页翻页 |
| 触控板捏合 / 缩放按钮 | PDF 与笔记的指针锚定缩放 |
| 双指滑动（macOS） | 放大时流畅 2D 平移；100% 视图下快速翻页 |
| 鼠标点击拖拽（macOS） | 直接划选文本，悬停自动切换 I-beam 光标 |
| Apple Pencil（iPadOS） | 在 PDF 与笔记上直接书写（可独立开关手指绘制） |

---

## 从源码构建

### 环境要求
- **Xcode**：27.2 及以上
- **系统目标**：macOS 27.2+、iPadOS / iOS 27.2+、visionOS 27.2+
- **外部依赖**：无（无需配置 SPM 或 CocoaPods）

### 快速运行

```bash
git clone https://github.com/alfie010/OpenReader.git
cd OpenReader
open OpenReader.xcodeproj
```

1. 选择 **`OpenReader`** scheme 与目标设备（`My Mac`、iPad、iPhone 或模拟器）。
2. 在 **Signing & Capabilities** 中选择你的 Apple ID / Personal Team（无需任何付费 iCloud Container 权限）。
3. 按 **`⌘R`** 编译运行。

### 命令行构建 macOS Release 版本

```bash
xcodebuild \
  -project OpenReader.xcodeproj \
  -scheme OpenReader \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/OpenReaderMacRelease \
  build
```

编译产物位于 `/tmp/OpenReaderMacRelease/Build/Products/Release/OpenReader.app`。

---

## 项目架构

项目采用 Xcode 文件夹同步工程结构，启用 `MainActor` 默认隔离并发模型，保持纯原生模块化分层：

```text
OpenReader/
├── OpenReaderApp.swift                # 多平台 SwiftUI 应用入口
├── ContentView.swift                  # 根导航容器
├── Models/                            # 纯 Sendable 数据模型
│   ├── ReaderBook.swift               # 书籍元数据、分类与阅读进度
│   ├── NotebookModels.swift           # 纸张模板、色调与笔记本模型
│   ├── RSSModels.swift                # RSS 订阅源与文章模型
│   ├── AIModels.swift                 # 大模型协议、预设与对话消息
│   ├── BibEntry.swift                 # 学术 BibTeX 条目模型
│   ├── TextAnnotation.swift           # TXT 高亮与批注模型
│   ├── PDFAnnotationItem.swift        # PDF 高亮与手写元数据
│   └── ReaderTheme.swift              # 纸张 / 青笺 / 夜色主题定义
├── Services/                          # 存储、排版引擎与网络服务
│   ├── LibraryStore.swift             # 统一书库状态与 iCloud 同步调度
│   ├── ICloudGitSyncEngine.swift      # SHA-256 内容寻址与三路语义合并引擎
│   ├── NotebookStore.swift            # 按页持久化 PencilKit、矢量墨迹与 Markdown (.md)
│   ├── TextFileLoader.swift           # 多编码自动识别加载器（UTF-8/16/32、GB18030、Big5）
│   ├── TextPaginator.swift            # 异步 Core Text 文本分页引擎
│   ├── TextChapterParser.swift        # 中英文章节自动解析器
│   ├── PDFDocumentRenderer.swift      # PDF 页面缓存与渲染管线
│   ├── BibTeXLookupService.swift      # arXiv / Crossref / DBLP 文献补全服务
│   ├── RSSFeedService.swift           # RSS 2.0 / Atom / RDF 解析与自动发现
│   ├── LLMClient.swift                # OpenAI / Anthropic / Gemini 流式对话客户端
│   └── AIStore.swift                  # 模型配置与本地密钥隔离存储
├── Views/                             # SwiftUI 及 AppKit/UIKit 交互视图
│   ├── LibraryView.swift              # 简洁封面书库与统一筛选栏
│   ├── ZoteroLibraryView.swift        # Liquid Glass 紧凑文献表视图
│   ├── ReaderView.swift               # 统一 TXT / PDF 阅读舞台与侧栏
│   ├── NotebookEditorView.swift       # 全屏手写 + Markdown 混合笔记界面
│   ├── NotebookMarkdownEditorView.swift # 分栏/编辑/预览 Markdown + LaTeX 编辑器
│   ├── FloatingNotebookOverlay.swift  # 悬浮贴边笔记卡与右侧停靠笔记栏
│   ├── MarkdownContentView.swift      # 零依赖流式 Markdown 渲染组件
│   ├── LaTeXMathRenderer.swift        # 原生行内与块级 LaTeX 数学公式渲染器
│   ├── AIQAViews.swift                # 上下文感知 AI 问答侧栏
│   ├── RSSReaderView.swift            # RSS 订阅文章阅读器
│   └── ICloudSyncSheetView.swift      # iCloud 同步状态、历史与目录绑定界面
└── Support/
    ├── Platform.swift                 # AppKit / UIKit 跨平台桥接
    └── ViewModifiers.swift            # Liquid Glass 与浮层材质修饰器
```

---

## 致谢

- **[Zotero](https://www.zotero.org)** — 紧凑型学术文献表布局与参考管理交互体验的设计灵感来源。
- **[Git](https://git-scm.com)** — 增量同步引擎的 SHA-256 内容寻址、索引缓存与三路合并架构思想参考。
- **[arXiv API](https://info.arxiv.org/help/api/)**、**[Crossref REST API](https://www.crossref.org)** 与 **[DBLP](https://dblp.org)** — 为学术文献补全与 BibTeX 生成提供开放数据支持。
- **OpenAI / Anthropic / Google Gemini API** — 开放的大模型流式对话与推理协议。
- **Apple 原生系统框架** — `SwiftUI`、`PDFKit`、`PencilKit`、`CoreText`、`CryptoKit`。

---

## 参与贡献

欢迎提交 [Issue](https://github.com/alfie010/OpenReader/issues) 或 Pull Request，一起打磨更顺手的本地优先阅读与研究体验！

---

## 开源协议

OpenReader 基于 [MIT License](LICENSE) 开源发布。
