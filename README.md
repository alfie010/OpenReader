<div align="center">

<img src="OpenReader/Assets.xcassets/AppIcon.appiconset/AppIcon-mac-256.png" width="128" height="128" alt="OpenReader App Icon" />

# OpenReader

**A native, local-first reading & research workspace for Apple platforms.**  
Read **PDF**, **TXT**, **Hybrid Notebooks**, and **RSS** in one cohesive Liquid Glass app — with Apple Pencil handwriting, Markdown + LaTeX, BYOK AI Q&A, BibTeX lookup, and Git-like iCloud sync.

<p>
  <strong>English</strong> · <a href="README_CN.md">简体中文</a> · <a href="https://alfie010.github.io/OpenReader/">Website ↗</a>
</p>

<p>
  <a href="https://github.com/alfie010/OpenReader"><img src="https://img.shields.io/badge/Platform-macOS%20%7C%20iPadOS%20%7C%20iOS%20%7C%20visionOS-007AFF?style=flat-square&logo=apple&logoColor=white" alt="Platforms" /></a>
  <img src="https://img.shields.io/badge/SwiftUI-Native-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI Native" />
  <img src="https://img.shields.io/badge/Dependencies-Zero-34C759?style=flat-square" alt="Zero Third-Party Dependencies" />
  <img src="https://img.shields.io/badge/Sync-Git--like%20iCloud%20Drive-5856D6?style=flat-square&logo=icloud&logoColor=white" alt="Git-like iCloud Sync" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" /></a>
</p>

<p>
  <a href="#highlights">Highlights</a> •
  <a href="#features">Features</a> •
  <a href="#git-like-icloud-sync--privacy">Sync &amp; Privacy</a> •
  <a href="#keyboard--trackpad-controls">Controls</a> •
  <a href="#build-from-source">Build from Source</a> •
  <a href="#architecture">Architecture</a> •
  <a href="#acknowledgements">Acknowledgements</a>
</p>

</div>

---

## Highlights

- **100% Native, Zero Third-Party Dependencies** — Built purely on `SwiftUI`, `PDFKit`, `PencilKit`, `CoreText`, and `CryptoKit`. Fast cold start, native Liquid Glass visuals, and zero external SDK tracking.
- **Unified Research & Reading Hub** — Manage **PDF papers**, **TXT ebooks**, **Handwriting + Markdown Notebooks**, and **RSS Subscriptions** as first-class items in one library.
- **Device-Local Dual Library Views** — Switch between **Compact Cover Grid** and a **Liquid Glass Reference Table** independently on each device (e.g., dense reference table on Mac, spacious covers on iPad).
- **Handwriting + Markdown on the Same Page** — Sketch with Apple Pencil on 5 paper templates, or switch to live-preview **Markdown + LaTeX** typing; typed notes remain cleanly rendered beneath your pen strokes when annotating.
- **Git-like iCloud Sync Without Paid Entitlements** — Incremental SHA-256 content-addressable sync with 3-way semantic merging over any user-selected iCloud Drive folder — works even with a free Personal Team signing certificate.
- **Privacy-First BYOK AI** — Connect OpenAI-compatible APIs, Anthropic Claude, Google Gemini, or local Ollama. API keys are strictly isolated in a local-only file and **never** synced to iCloud.

---

## Features

### Unified Library
- **First-Class Item Types**: Filter seamlessly across `All`, `PDF`, `TXT`, `Notebooks`, and `RSS`, plus custom categories/tags and instant search across titles, authors, years, BibTeX keys, notes, and feeds.
- **Two Tailored Layouts** (stored locally per device):
  - **Compact Cover Grid**: Visual bookshelf with live PDF cover thumbnails and reading progress.
  - **Detailed Reference Table**: High-density Liquid Glass metadata list displaying type, title, authors/source, year, status/progress, and quick actions (BibTeX, categories, copy, refresh, rename).
- **Three Curated Themes**: **Paper**, **Sage**, and **Night** with automatic light/dark Liquid Glass adaptation across the library, reader, sidebars, and sheets.

### PDF & Academic Research
- **Smooth Paged Reading**: Adjacent-page caching, automatic page-rotation handling, pinch/button zoom, and full 2D trackpad panning on macOS.
- **Annotations & Direct PDF Ink**: Text highlights/underlines, in-document search, plus **direct handwriting on PDF pages** (`PencilKit` on iPadOS, crisp vector ink on macOS, synced cross-platform).
- **Built-in Academic BibTeX**: Automatic metadata & BibTeX lookup from **arXiv**, **Crossref (DOI)**, and **DBLP**, with editable citation fields, one-click copy, and batch `.bib` library export.

### TXT Deep Reading
- **Smart Encoding Detection**: Automatically detects `UTF-8`, `UTF-16`/`UTF-32` (BOM), `GB18030`, and `Big5` without manual configuration.
- **Core Text Background Pagination**: Repaginates asynchronously when resizing or changing typography while keeping your exact reading anchor.
- **Rotation-Stable Landscape Dual Columns**: Landscape mode renders two columns while preserving the exact page range and page numbers.
- **Auto Chapter Parsing & Quick Translation**: Recognizes Chinese and English chapter headings automatically, with text highlights, notes, and instant selection translation.

### Hybrid Handwriting + Markdown Notebooks
- **5 Paper Templates × 5 Paper Tones**: `Blank`, `Lined`, `Grid`, `Dot Grid`, and `Cornell` across `Ivory`, `Warm Cream`, `Kraft`, `Sage`, and `Night Slate`.
- **Same-Page Handwriting & Markdown**:
  - **Markdown Mode**: Supports **Edit / Split / Preview** layouts, a top quick-insert toolbar (`H1`, `H2`, bold, italic, lists, checklists, quotes, code blocks, inline/display LaTeX, tables), CJK-safe bold parsing, and native LaTeX math rendering (`$...$` and `$$...$$`).
  - **Handwriting Mode**: Full-stage PDF-style zoom & pan, Apple Pencil support (with finger-drawing toggle), and a read-only Markdown underlay so you can circle or annotate directly over typed notes.
- **Three Flexible Form Factors**:
  1. **Standalone Full-Screen Editor** opened from the library.
  2. **Floating Card Overlay** while reading — draggable, resizable, and edge-dockable to either side of the screen.
  3. **Right-Sidebar Docked Panel** side-by-side with your book, linkable to either the whole book or a specific annotation.

### RSS Subscriptions
- **Native Feed Engine**: Supports **RSS 2.0**, **Atom**, and **RDF**, plus automatic feed URL discovery from website links.
- **Distraction-Free Reading**: Clean article reader with unread counters, one-click refresh, and iCloud synchronization of subscriptions and read states.

### AI Reading Assistant (BYOK)
- **Context-Aware Streaming Q&A**: Docked right sidebar capable of referencing the current book, page, or selected passages.
- **Multi-Protocol Support**:
  | Protocol | Built-in Presets |
  | --- | --- |
  | **OpenAI-Compatible** | OpenAI, DeepSeek, Qwen, Kimi, Local Ollama, Custom |
  | **Anthropic** | Claude (`x-api-key`, streaming SSE) |
  | **Google Gemini** | Gemini (`x-goog-api-key`, thinking-level control, `gemini-4-hydrogen` default) |
- **Rich Output Rendering**: Zero-dependency streaming Markdown renderer with syntax-framed copyable code blocks, tables, CJK-safe bold/italic, and native **LaTeX math** rendering.

---

## Git-like iCloud Sync & Privacy

Unlike traditional CloudKit apps that require paid entitlements or opaque databases, OpenReader implements a lightweight **Git-inspired content-addressable sync engine** (`ICloudGitSyncEngine`) over any user-selected **iCloud Drive** directory via Security-Scoped Bookmarks:

```text
<Selected iCloud Drive Folder>/
├── objects/<aa>/<sha256...>     # Deduplicated SHA-256 content blobs
├── commits/<commit-id>.json     # Immutable tree snapshots
├── refs/HEAD.json               # Current merged head pointer
└── refs/devices/<device>.json   # Per-device sync refs
```

- **Incremental & Deduplicated**: Only changed SHA-256 blobs are transferred; unchanged PDFs, books, and drawings are never re-uploaded.
- **3-Way Semantic Merging**: Automatically merges `library.json`, `categories.json`, `Notes/notes.json`, `RSS/feeds.json`, annotations, BibTeX entries, and AI conversation histories across Mac and iPad.
- **Strict Local-Only Boundaries**:

| Data | Synced to iCloud? | Location |
| --- | :---: | --- |
| Books (`PDF` / `TXT`), reading progress, categories, BibTeX | Yes | `Application Support/OpenReader/` |
| Notebooks (`.pkdrawing`, portable vector strokes, `page_*.md`) | Yes | `Notes/<notebook-id>/` |
| Annotations, PDF ink, RSS feeds & read state, AI chat history | Yes | `Annotations/`, `PDFAnnotations/`, `RSS/`, `AI/Chats/` |
| **LLM API Keys** | **Never** | `SyncState/ai_secrets.local.json` (local only) |
| **Library View Mode, Theme & Language** | **Never** | Local `UserDefaults` (device-local) |

---

## Keyboard & Trackpad Controls

| Input | Action |
| --- | --- |
| `←` / `→` / Swipe / Edge Tap | Previous / Next page |
| Trackpad Pinch / Zoom Buttons | Pointer-anchored zoom on PDFs & Notebooks |
| Two-Finger Scroll (macOS) | Smooth 2D pan when zoomed, or page turn at 100% |
| Click & Drag (macOS) | Direct text selection with dynamic I-beam cursor |
| Apple Pencil (iPadOS) | Direct handwriting on PDFs & Notebooks (finger drawing toggleable) |

---

## Build from Source

### Requirements
- **Xcode**: 27.2 or later
- **Deployment Targets**: macOS 27.2+, iPadOS / iOS 27.2+, visionOS 27.2+
- **Dependencies**: None (no Swift Package Manager / CocoaPods setup needed)

### Quick Start

```bash
git clone https://github.com/alfie010/OpenReader.git
cd OpenReader
open OpenReader.xcodeproj
```

1. Select the **`OpenReader`** scheme and your target device (`My Mac`, iPad, iPhone, or Simulator).
2. Under **Signing & Capabilities**, choose your Apple ID / Personal Team (no paid iCloud Container capability is required).
3. Press **`⌘R`** to build and run.

### Build a macOS Release Bundle via CLI

```bash
xcodebuild \
  -project OpenReader.xcodeproj \
  -scheme OpenReader \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/OpenReaderMacRelease \
  build
```

The built app will be located at `/tmp/OpenReaderMacRelease/Build/Products/Release/OpenReader.app`.

---

## Architecture

OpenReader uses Xcode's folder-synchronized project layout with strict `MainActor` default isolation and zero external packages:

```text
OpenReader/
├── OpenReaderApp.swift                # Multiplatform SwiftUI app entry point
├── ContentView.swift                  # Root navigation shell
├── Models/                            # Pure Sendable data models
│   ├── ReaderBook.swift               # Book metadata, categories & progress
│   ├── NotebookModels.swift           # Paper templates, tones & notebook records
│   ├── RSSModels.swift                # Feeds & articles
│   ├── AIModels.swift                 # LLM provider formats, presets & chat messages
│   ├── BibEntry.swift                 # Academic BibTeX model
│   ├── TextAnnotation.swift           # TXT highlights & notes
│   ├── PDFAnnotationItem.swift        # PDF highlights & ink metadata
│   └── ReaderTheme.swift              # Paper / Sage / Night themes
├── Services/                          # Persistence, engines & network clients
│   ├── LibraryStore.swift             # Unified root state & iCloud sync coordinator
│   ├── ICloudGitSyncEngine.swift      # SHA-256 CAS & 3-way semantic merge engine
│   ├── NotebookStore.swift            # Per-page PencilKit, vector strokes & Markdown (.md)
│   ├── TextFileLoader.swift           # Multi-encoding loader (UTF-8/16/32, GB18030, Big5)
│   ├── TextPaginator.swift            # Asynchronous Core Text pagination engine
│   ├── TextChapterParser.swift        # CJK / English chapter heading detector
│   ├── PDFDocumentRenderer.swift      # Page cache & PDF rendering pipeline
│   ├── BibTeXLookupService.swift      # arXiv, Crossref & DBLP metadata resolver
│   ├── RSSFeedService.swift           # RSS 2.0 / Atom / RDF parser & auto-discovery
│   ├── LLMClient.swift                # Streaming OpenAI / Anthropic / Gemini client
│   └── AIStore.swift                  # Provider configs & local-only secret isolation
├── Views/                             # SwiftUI & AppKit/UIKit views
│   ├── LibraryView.swift              # Compact cover bookshelf & unified filter bar
│   ├── ZoteroLibraryView.swift        # Liquid Glass compact reference table view
│   ├── ReaderView.swift               # Unified TXT / PDF reading stage & sidebars
│   ├── NotebookEditorView.swift       # Full-screen hybrid handwriting + Markdown editor
│   ├── NotebookMarkdownEditorView.swift # Split/edit/preview Markdown + LaTeX editor
│   ├── FloatingNotebookOverlay.swift  # Floating edge-docking & right-sidebar notes
│   ├── MarkdownContentView.swift      # Zero-dependency streaming Markdown renderer
│   ├── LaTeXMathRenderer.swift        # Native inline & display LaTeX math renderer
│   ├── AIQAViews.swift                # Context-aware AI Q&A sidebar
│   ├── RSSReaderView.swift            # RSS feed & article reader
│   └── ICloudSyncSheetView.swift      # Sync status, history & folder binding UI
└── Support/
    ├── Platform.swift                 # Cross-platform AppKit / UIKit shims
    └── ViewModifiers.swift            # Liquid Glass & panel surface modifiers
```

---

## Acknowledgements

- **[Zotero](https://www.zotero.org)** — Design inspiration for OpenReader's compact academic reference table and bibliography workflow.
- **[Git](https://git-scm.com)** — Architectural inspiration for content-addressable SHA-256 blob storage, index caching, and 3-way merging.
- **[arXiv API](https://info.arxiv.org/help/api/)**, **[Crossref REST API](https://www.crossref.org)**, and **[DBLP](https://dblp.org)** — Open academic bibliography APIs powering BibTeX lookup.
- **OpenAI / Anthropic / Google Gemini APIs** — Open streaming chat and reasoning protocols.
- **Apple Native Frameworks** — `SwiftUI`, `PDFKit`, `PencilKit`, `CoreText`, and `CryptoKit`.

---

## Contributing

Issues, feature suggestions, and Pull Requests are very welcome! Feel free to open an [Issue](https://github.com/alfie010/OpenReader/issues) to discuss bugs, UI refinements, or new format ideas.

---

## License

OpenReader is released under the [MIT License](LICENSE).
