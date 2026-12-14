<div align="center">

<img src="OpenReader/Assets.xcassets/AppIcon.appiconset/AppIcon-mac-256.png" width="128" height="128" alt="OpenReader 应用图标" />

# OpenReader

**原生、本地优先的 Apple 生态深度阅读与研究工作台。**  
在一个统一精致的 Liquid Glass 应用中管理 **PDF**、**TXT**、**手写 / Markdown 笔记** 与 **RSS 订阅**——集成 Apple Pencil 手写、横线对齐 Markdown + LaTeX、阅读实时截图插图、内置网页搜索与 PDF/TXT 自动识别导入、自备密钥 AI 问答、BibTeX 学术检索以及 Git 式 iCloud 增量同步。

<p>
  <a href="README.md">English</a> · <strong>简体中文</strong> · <a href="https://alfie010.github.io/OpenReader/">应用官网 ↗</a> · <a href="https://github.com/alfie010/OpenReader/releases/latest">下载 v1.1 ↗</a>
</p>

<p>
  <a href="https://github.com/alfie010/OpenReader/releases/latest"><img src="https://img.shields.io/badge/版本-v1.1-C78652?style=flat-square" alt="最新版本 v1.1" /></a>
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

- **100% 纯原生，零第三方依赖**：完全基于 `SwiftUI`、`PDFKit`、`PencilKit`、`CoreText`、`WebKit` 与 `CryptoKit` 构建，启动轻快、遵循原生 Liquid Glass 视觉语言与 macOS 原生窗口工具栏规范，无任何第三方遥测或闭源 SDK。
- **一体化阅读、笔记与网页入库**：将 **PDF 论文**、**TXT 电子书**、**手写 / Markdown 笔记** 与 **RSS 订阅** 作为同级一等公民统一管理，并内置网页搜索与 PDF / TXT 链接自动识别，一键下载导入书库。
- **双书库视图（各端独立保存）**：在 **简洁封面** 与 **Liquid Glass 紧凑文献表** 之间自由切换；布局与主题偏好仅存本机，Mac 与 iPad 可各自保留最顺手的视图。
- **同页手写 + 横线对齐 Markdown + 实时截图插图**：5 种高矢量清晰度纸张 × 5 种护眼纸色，Markdown 分栏右侧即实时可手写预览页（与纸张横线精准对齐，夜色模式全适配），并支持相册/文件/剪贴板插图以及悬浮笔记直接框选当前阅读内容截图插入。
- **全形态多端适配（含折叠屏 iPhone Duo）**：支持 macOS 原生标题栏与拖拽导入、iPad 分栏、iPhone 紧凑布局，以及 iPhone Duo 闭合/展开、横竖屏全形态自适应（右侧悬浮 Liquid Glass 工具条、竖屏顶部栏与时间并排、展开横屏隐藏状态栏）。
- **免付费权限的 Git 式 iCloud 同步**：基于 SHA-256 内容寻址与三路语义合并，直接依托用户选择的 iCloud 云盘目录实现增量同步——无需付费 Apple Developer iCloud Container 权限，个人免费签名即可使用。
- **隐私优先的自备密钥 AI（BYOK）**：PDF、TXT、RSS 共享统一 AI 问答界面，原生兼容 OpenAI 协议、Anthropic Claude、Google Gemini 及本地 Ollama；所有 API Key 严格隔离在仅存本机的密钥文件中，**绝不上传至 iCloud**。

---

## 功能一览

### 统一书库与网页导入
- **全类型同级筛选**：一键筛选 `全部`、`PDF`、`TXT`、`笔记`、`RSS`，配合自定义分类标签与实时搜索（覆盖标题、作者、年份、BibTeX Key、笔记与订阅源）。
- **本地优先搜索 + 内置网页浏览**：搜索优先匹配书库已有内容，也可一键进入应用内浏览器检索网页，自动识别网页中的 PDF / arXiv / OpenReview / TXT 链接并一键下载入库。
- **macOS 直接拖拽导入**：直接将本地 PDF 或 TXT 文件拖入应用窗口即可完成导入。
- **两套书库布局（仅本机生效，不同步）**：
  - **简洁封面**：统一尺寸的书架卡片浏览，展示 PDF 首页封面缩略图与阅读进度。
  - **详细文献列表**：紧凑专业的 Liquid Glass 文献表格，集中呈现类型、标题、作者/来源、年份、阅读/未读状态与快捷操作（BibTeX、分类、复制、刷新、重命名）。
- **三套护眼主题（各端独立保存）**：内置 **纸张**、**青笺**、**夜色** 三种主题，浅色与深色 Liquid Glass 界面自适应联动。

### PDF 与学术文献阅读
- **跨页保持缩放与平移**：翻页时无缝保留当前缩放比例与平移视野（直接以目标缩放渲染，无闪回跳变），配合相邻页预渲染缓存与 macOS 触控板双指 2D 平移。
- **macOS 原生窗口工具栏**：PDF / TXT / RSS 顶部操作按钮全面融入 macOS 原生窗口栏，macOS 打开 PDF 时默认展开左侧书库列表，方便快速切换文献。
- **标注与 PDF 原位手写**：支持文本高亮/下划线、全文检索，并可直接在 PDF 页面上批注手写（iPadOS/iOS 使用 `PencilKit`，macOS 使用高清矢量墨迹，双端坐标严格对齐同步）。
- **内置学术 BibTeX 管理**：自动对接 **arXiv**、**Crossref (DOI)** 与 **DBLP** 补全论文元数据与 BibTeX，支持可视化编辑、一键复制以及整库批量导出 `.bib`。

### TXT 深度阅读
- **多编码自动识别**：依次精准识别 `UTF-8`、带 BOM 的 `UTF-16`/`UTF-32`、`GB18030` 与 `Big5`，开箱即读无乱码。
- **Core Text 后台分页与仿真翻书**：iOS / iPadOS 采用原生苹果图书风格仿真卷页动画；翻至最后一页继续向后翻页时弹出友好提示，支持一键返回书库或留在本页。
- **横屏双排版模式（总页数完全一致）**：
  - **单页分栏**：横屏下将单页内容分为左右两栏优雅呈现。
  - **双页竖排**：横屏左右各完整呈现一页竖向正文，自动调节字号与行距，且与竖屏总页数严格保持一致。
  - **侧栏自动单列**：横屏打开左侧书库栏或右侧 AI / 标注 / 笔记面板时自动切为居中单列，关闭后自动恢复双栏/双页。
- **智能目录、原位手写与划词翻译**：自动解析中英文章节标题，支持高亮批注、页面直接手写以及选中即译。

### 手写 + Markdown + 图像混合笔记
- **5 种矢量纸张模板 × 5 种纸张色调**：`空白纸`、`横线纸`、`方格纸`、`点阵纸`、`康奈尔` 搭配 `素白`、`暖米`、`牛皮`、`青笺`、`夜墨`，任意放大依然锐利清晰。
- **分栏 Markdown 与实时可手写预览**：
  - **Markdown 分栏模式**：左侧提供顶部快捷语法条（`H1`、`H2`、粗体、斜体、列表、待办、引用、行内代码、代码块、行内/块级 `$LaTeX$` 公式、表格、分割线）与完整夜色模式适配；右侧直接渲染为与手写模式一致的**实时可手写纸面**，文字严格对齐纸张横线，并可直接落笔圈画、缩放和平移。
  - **手写模式**：支持全画布缩放并顺滑平移至顶部与底部边缘、Apple Pencil 书写与手指绘制开关，macOS 与 iPadOS/iOS 墨迹精准同步。
- **插入图片与阅读实时截图**：支持从相册、本地文件、剪贴板插入图片，或在阅读悬浮/停靠笔记时直接框选当前 PDF / TXT 内容截图插入，支持自由拖动、缩放与 iCloud 同步。
- **三种工作形态**（浮窗与右侧停靠调整窗口大小时不自动缩放内容，内容缩放保持独立手动控制）：
  1. **全屏独立笔记**：从书库直接打开进行专注创作。
  2. **阅读器悬浮笔记卡**：可自由拖拽、调整尺寸并贴边收起，随时呼出记录灵感或截图。
  3. **右侧栏停靠笔记**：与阅读页面并排联动，支持绑定至整本书或某条具体标注。

### RSS 订阅
- **原生订阅解析**：完整支持 **RSS 2.0**、**Atom**、**RDF**、**JSON Feed** 与 **OPML** 批量导入，输入网站地址可自动发现订阅源。
- **应用内 WebView 全文阅读与一键导 PDF**：支持清爽阅读模式与应用内浏览器全文切换，自动识别网页中的 PDF / arXiv 论文链接并一键下载导入书库。
- **统一 AI 解读**：与 PDF、TXT 共享同一套 AI 问答界面，支持自由切换模型与推理思考深度。

### AI 阅读问答（BYOK）
- **带上下文的流式侧栏问答**：跨 PDF、TXT 与 RSS 结合当前书籍、页面、文章或选中段落提问，支持流式输出与推理深度控制。
- **多模型协议接入**：
  | 协议类型 | 内置快捷预设 |
  | --- | --- |
  | **OpenAI 兼容** | OpenAI、DeepSeek、通义千问、Kimi、本地 Ollama、自定义 |
  | **Anthropic** | Claude（`x-api-key` 流式 SSE、思考预算调节） |
  | **Google Gemini** | Gemini（`x-goog-api-key`、思考深度调节、默认 `gemini-4-hydrogen`） |
- **富文本与公式渲染**：零依赖流式 Markdown 引擎，支持带一键复制的代码块、表格、中文安全加粗以及原生 **LaTeX 数学公式**。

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

- **内容去重与增量传输**：仅上传/下载发生变更的 SHA-256 对象，大体积 PDF、插图与未改动书籍不会重复传输。
- **三路语义合并**：自动按语义合并 `library.json`、`categories.json`、`Notes/notes.json`、`RSS/feeds.json`、各类标注、BibTeX 与 AI 对话记录，避免多设备编辑互相覆盖。
- **明确的本地隐私边界**：

| 数据类型 | 是否同步至 iCloud | 存储位置 |
| --- | :---: | --- |
| 书籍（`PDF` / `TXT`）、阅读进度、分类、BibTeX | 是 | `Application Support/OpenReader/` |
| 笔记（`.pkdrawing`、跨平台矢量墨迹、`page_*.md`、插图） | 是 | `Notes/<notebook-id>/` |
| 文本与 PDF 标注/手写、RSS 订阅与已读状态、AI 对话 | 是 | `Annotations/`、`PDFAnnotations/`、`RSS/`、`AI/Chats/` |
| **大模型 API Key** | **绝不同步** | `SyncState/ai_secrets.local.json`（严格仅存本机） |
| **书库布局、主题背景与语言** | **绝不同步** | 本机 `UserDefaults`（各端独立保存） |

---

## 交互与快捷键

| 操作方式 | 功能说明 |
| --- | --- |
| `←` / `→` / 空格 / 左右滑动 / 点击两侧 | 上一页 / 下一页翻页（TXT 末页继续翻页时弹窗提示） |
| `+` / `-` / `0` / 触控板捏合 | PDF 与笔记的指针锚定缩放与一键重置 |
| 双指滑动（macOS） | 放大时流畅 2D 平移；100% 视图下快速翻页 |
| 鼠标点击拖拽（macOS） | 直接划选文本，悬停自动切换 I-beam 光标 |
| 拖拽文件至窗口（macOS） | 快速将 PDF / TXT 导入书库 |
| Apple Pencil（iPadOS / iOS） | 在 PDF、TXT 页面与笔记上直接书写（可独立开关手指绘制） |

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
├── OpenReaderApp.swift                  # 多平台 SwiftUI 应用入口
├── ContentView.swift                    # 根导航容器
├── Models/                              # 纯 Sendable 数据模型
│   ├── ReaderBook.swift                 # 书籍元数据、分类与阅读进度
│   ├── NotebookModels.swift             # 纸张模板、色调、插图与笔记本模型
│   ├── RSSModels.swift                  # RSS 订阅源与文章模型
│   ├── AIModels.swift                   # 大模型协议、预设与对话消息
│   ├── BibEntry.swift                   # 学术 BibTeX 条目模型
│   ├── TextAnnotation.swift             # TXT 高亮与批注模型
│   ├── PDFAnnotationItem.swift          # PDF 高亮与手写元数据
│   └── ReaderTheme.swift                # 纸张 / 青笺 / 夜色主题与 TXT 横屏排版模式
├── Services/                            # 存储、排版引擎与网络服务
│   ├── LibraryStore.swift               # 统一书库状态与 iCloud 同步调度
│   ├── ICloudGitSyncEngine.swift        # SHA-256 内容寻址与三路语义合并引擎
│   ├── NotebookStore.swift              # 按页持久化 PencilKit、矢量墨迹、Markdown 与插图
│   ├── TextFileLoader.swift             # 多编码自动识别加载器（UTF-8/16/32、GB18030、Big5）
│   ├── TextPaginator.swift              # 异步 Core Text 文本分页引擎
│   ├── TextChapterParser.swift          # 中英文章节自动解析器
│   ├── PDFDocumentRenderer.swift        # PDF 页面缓存与渲染管线
│   ├── BibTeXLookupService.swift        # arXiv / Crossref / DBLP 文献补全服务
│   ├── RSSFeedService.swift             # RSS 2.0 / Atom / RDF / JSON Feed 与 OPML 解析
│   ├── LLMClient.swift                  # OpenAI / Anthropic / Gemini 流式对话客户端
│   └── AIStore.swift                    # 模型配置与本地密钥隔离存储
├── Views/                               # SwiftUI 及 AppKit/UIKit 交互视图
│   ├── LibraryView.swift                # 简洁封面书库、统一搜索与拖拽导入
│   ├── ZoteroLibraryView.swift          # Liquid Glass 紧凑文献表视图
│   ├── ReaderView.swift                 # 统一 TXT / PDF 阅读舞台、侧栏与截图捕获
│   ├── InteractivePager.swift           # 原生苹果图书卷页与 macOS 翻页引擎
│   ├── NotebookEditorView.swift         # 全屏手写 + Markdown 混合笔记界面
│   ├── NotebookMarkdownEditorView.swift # 分栏 Markdown + 实时可手写纸面编辑器
│   ├── NotebookCanvasView.swift         # 矢量纸张、横线对齐 Markdown、墨迹与插图画布
│   ├── FloatingNotebookOverlay.swift    # 悬浮贴边笔记卡与右侧停靠笔记栏
│   ├── DuoLayoutSupport.swift           # 折叠屏 / iPhone Duo 全形态自适应容器
│   ├── MarkdownContentView.swift        # 零依赖流式 Markdown 渲染组件
│   ├── LaTeXMathRenderer.swift          # 原生行内与块级 LaTeX 数学公式渲染器
│   ├── AIQAViews.swift                  # 统一上下文感知 AI 问答侧栏
│   ├── RSSReaderView.swift              # RSS 订阅文章阅读器
│   ├── RSSWebView.swift                 # 应用内 WebView、网页搜索与 PDF/TXT 自动导入
│   └── ICloudSyncSheetView.swift        # iCloud 同步状态、历史与目录绑定界面
└── Support/
    ├── Platform.swift                   # AppKit / UIKit 跨平台桥接
    └── ViewModifiers.swift              # Liquid Glass、macOS 原生窗口栏与材质修饰器
```

---

## 致谢

- **[Zotero](https://www.zotero.org)** — 紧凑型学术文献表布局与参考管理交互体验的设计灵感来源。
- **[Git](https://git-scm.com)** — 增量同步引擎的 SHA-256 内容寻址、索引缓存与三路合并架构思想参考。
- **[arXiv API](https://info.arxiv.org/help/api/)**、**[Crossref REST API](https://www.crossref.org)** 与 **[DBLP](https://dblp.org)** — 为学术文献补全与 BibTeX 生成提供开放数据支持。
- **OpenAI / Anthropic / Google Gemini APIs** — 开放的大模型流式对话与推理协议。
- **Apple 原生系统框架** — `SwiftUI`、`PDFKit`、`PencilKit`、`CoreText`、`WebKit`、`CryptoKit`。

---

## 参与贡献

欢迎提交 [Issue](https://github.com/alfie010/OpenReader/issues) 或 Pull Request，一起打磨更顺手的本地优先阅读与研究体验！

---

## 开源协议

OpenReader 基于 [MIT License](LICENSE) 开源发布。
