<div align="center">

<img src="OpenReader/Assets.xcassets/AppIcon.appiconset/AppIcon-mac-256.png" width="128" height="128" alt="OpenReader App Icon" />

# OpenReader

**A native, local-first reading & research workspace for Apple platforms.**  
Read **PDF**, **TXT**, **Hybrid Notebooks**, and **RSS** in one cohesive Liquid Glass app — with Apple Pencil handwriting, line-aligned Markdown + LaTeX, live reader screenshot capture, built-in web search with one-tap PDF/TXT import, BYOK AI Q&A, BibTeX lookup, and Git-like iCloud sync.

<p>
  <strong>English</strong> · <a href="README_CN.md">简体中文</a> · <a href="https://alfie010.github.io/OpenReader/">Website ↗</a> · <a href="https://github.com/alfie010/OpenReader/releases/latest">Download v1.1 ↗</a>
</p>

<p>
  <a href="https://github.com/alfie010/OpenReader/releases/latest"><img src="https://img.shields.io/badge/Release-v1.1-C78652?style=flat-square" alt="Release v1.1" /></a>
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

- **100% Native, Zero Third-Party Dependencies** — Built purely on `SwiftUI`, `PDFKit`, `PencilKit`, `CoreText`, `WebKit`, and `CryptoKit`. Fast cold start, native Liquid Glass visuals (including macOS native window toolbars), and zero external SDK tracking.
- **Unified Research & Reading Hub** — Manage **PDF papers**, **TXT ebooks**, **Handwriting + Markdown Notebooks**, and **RSS Subscriptions** as first-class items in one library — plus **built-in web search** with automatic PDF/TXT link detection and one-tap import.
- **Device-Local Dual Library Views** — Switch between **Compact Cover Grid** and a **Liquid Glass Reference Table** independently on each device (e.g., dense reference table on Mac, spacious covers on iPad).
- **Live Split Markdown + Handwriting + Images on the Same Page** — Sketch with Apple Pencil on 5 vector paper templates, type **ruled-line-aligned Markdown + LaTeX** with a live interactive handwritten page right beside it, and insert images from Photos, files, clipboard, or **live reader screenshot capture**.
- **Adaptive Across Every Apple Screen & Posture** — Native macOS window chrome & drag-and-drop import, iPad split sidebars, compact iPhone layouts, and full-posture **iPhone Duo** foldable adaptation (folded/unfolded, portrait/landscape, right-edge Liquid Glass action rail).
- **Git-like iCloud Sync Without Paid Entitlements** — Incremental SHA-256 content-addressable sync with 3-way semantic merging over any user-selected iCloud Drive folder — works even with a free Personal Team signing certificate.
- **Privacy-First BYOK AI** — Connect OpenAI-compatible APIs, Anthropic Claude, Google Gemini, or local Ollama across PDF, TXT, and RSS. API keys are strictly isolated in a local-only file and **never** synced to iCloud.

---

## Features

### Unified Library & Web Import
- **First-Class Item Types**: Filter seamlessly across `All`, `PDF`, `TXT`, `Notebooks`, and `RSS`, plus custom categories/tags and instant search across titles, authors, years, BibTeX keys, notes, and feeds.
- **Local-First Search + Built-in Web Browser**: Search prioritizes your local library and lets you jump straight into an in-app WebView; automatically detects PDF / arXiv / OpenReview / TXT links for one-tap download and import.
- **macOS Drag-and-Drop**: Drag PDF or TXT files directly onto the OpenReader window to import immediately.
- **Two Tailored Layouts** (stored locally per device):
  - **Compact Cover Grid**: Uniform visual bookshelf with live PDF cover thumbnails and reading progress.
  - **Detailed Reference Table**: High-density Liquid Glass metadata list displaying type, title, authors/source, year, status/progress, and quick actions (BibTeX, categories, copy, refresh, rename).
- **Three Curated Themes** (stored locally per device): **Paper**, **Sage**, and **Night** with automatic light/dark Liquid Glass adaptation across the library, reader, Markdown editor, sidebars, and sheets.

### PDF & Academic Research
- **Persistent Zoom & Pan Across Pages**: Pinch/button zoom and 2D pan stay seamlessly preserved when flipping pages (with instant pre-scaled rendering and zero snap-back flash), plus adjacent-page caching and automatic page-rotation handling.
- **macOS Native Window Toolbar**: Reader and RSS controls integrate directly into the native macOS window title bar, with the left library sidebar open by default for PDF reading.
- **Annotations & Direct PDF Ink**: Text highlights/underlines, in-document search, plus **direct handwriting on PDF pages** (`PencilKit` on iPadOS/iOS, crisp high-DPI vector ink on macOS, synced cross-platform).
- **Built-in Academic BibTeX**: Automatic metadata & BibTeX lookup from **arXiv**, **Crossref (DOI)**, and **DBLP**, with editable citation fields, one-click copy, and batch `.bib` library export.

### TXT Deep Reading
- **Smart Encoding Detection**: Automatically detects `UTF-8`, `UTF-16`/`UTF-32` (BOM), `GB18030`, and `Big5` without manual configuration.
- **Core Text Background Pagination & Natural Book Curl**: Native Apple Books-style page curl on iOS & iPadOS, crisp vector rendering, and end-of-book alert when flipping past the final page.
- **Two Landscape Reading Modes (Identical Page Count)**:
  - **Split Single Page**: Displays one canonical page across two balanced columns in landscape.
  - **Dual Full Pages**: Displays two full vertical pages side-by-side in landscape while preserving the exact portrait total page count and auto-scaling typography & line spacing.
  - **Smart Sidebar Adaptation**: Automatically switches TXT to centered single-column whenever a left or right panel is opened in landscape, and restores two-column / dual-page layout when closed.
- **Auto Chapter Parsing & Quick Translation**: Recognizes Chinese and English chapter headings automatically, with text highlights, notes, direct page handwriting, and instant selection translation.

### Hybrid Handwriting + Markdown + Image Notebooks
- **5 Vector Paper Templates × 5 Paper Tones**: `Blank`, `Lined`, `Grid`, `Dot Grid`, and `Cornell` across `Ivory`, `Warm Cream`, `Kraft`, `Sage`, and `Night Slate` — always razor-sharp at any zoom level.
- **Split Markdown & Live Interactive Paper**:
  - **Split Markdown Mode**: Left pane edits Markdown with a quick-insert toolbar (`H1`, `H2`, bold, italic, lists, checklists, quotes, code blocks, inline/display LaTeX, tables) and full **Night theme** adaptation; right pane displays the **exact same interactive handwritten page** with Markdown locked cleanly to the paper's ruled lines — supporting live drawing, erasing, zooming, and panning right inside the preview.
  - **Handwriting Mode**: Full-stage PDF-style zoom & pan to every edge, Apple Pencil support (with finger-drawing toggle), and crisp vector cross-platform ink sync between macOS and iPadOS/iOS.
- **Image Insertion & Live Reader Screenshot Capture**: Insert images from Photos, local files, or clipboard — or capture any region directly from your active PDF/TXT reading screen while taking floating or docked notes. Freely move, resize, and sync images across devices.
- **Three Flexible Form Factors** (resizing floating/docked windows never rescales note content — zoom stays independently manual):
  1. **Standalone Full-Screen Editor** opened from the library.
  2. **Floating Card Overlay** while reading — draggable, resizable, and edge-dockable.
  3. **Right-Sidebar Docked Panel** side-by-side with your book, linkable to either the whole book or a specific annotation.

### RSS Subscriptions
- **Native Feed Engine**: Supports **RSS 2.0**, **Atom**, **RDF**, and **JSON Feed**, plus **OPML** import and automatic feed URL discovery from website links.
- **In-App WebView & One-Tap PDF Import**: Read clean formatted articles or switch to the built-in WebView to view full pages and automatically detect & import linked PDF / arXiv papers straight into your library.
- **Unified RSS AI Q&A**: Uses the exact same multi-model AI assistant interface as PDF and TXT with model switching and reasoning effort controls.

### AI Reading Assistant (BYOK)
- **Context-Aware Streaming Q&A**: Docked right sidebar across PDF, TXT, and RSS capable of referencing the current book, page, article, or selected passages.
- **Multi-Protocol Support**:
  | Protocol | Built-in Presets |
  | --- | --- |
  | **OpenAI-Compatible** | OpenAI, DeepSeek, Qwen, Kimi, Local Ollama, Custom |
  | **Anthropic** | Claude (`x-api-key`, streaming SSE, thinking budget) |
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

- **Incremental & Deduplicated**: Only changed SHA-256 blobs are transferred; unchanged PDFs, books, images, and drawings are never re-uploaded.
- **3-Way Semantic Merging**: Automatically merges `library.json`, `categories.json`, `Notes/notes.json`, `RSS/feeds.json`, annotations, BibTeX entries, and AI conversation histories across Mac, iPad, and iPhone.
- **Strict Local-Only Boundaries**:

| Data | Synced to iCloud? | Location |
| --- | :---: | --- |
| Books (`PDF` / `TXT`), reading progress, categories, BibTeX | Yes | `Application Support/OpenReader/` |
| Notebooks (`.pkdrawing`, portable vector strokes, `page_*.md`, embedded images) | Yes | `Notes/<notebook-id>/` |
| Annotations, PDF/TXT ink, RSS feeds & read state, AI chat history | Yes | `Annotations/`, `PDFAnnotations/`, `RSS/`, `AI/Chats/` |
| **LLM API Keys** | **Never** | `SyncState/ai_secrets.local.json` (local only) |
| **Library View Mode, Theme & Language** | **Never** | Local `UserDefaults` (device-local) |

---

## Keyboard & Trackpad Controls

| Input | Action |
| --- | --- |
| `←` / `→` / `Space` / Swipe / Edge Tap | Previous / Next page (with end-of-book prompt on final TXT page) |
| `+` / `-` / `0` / Trackpad Pinch | Pointer-anchored zoom & reset on PDFs & Notebooks |
| Two-Finger Scroll (macOS) | Smooth 2D pan when zoomed, or page turn at 100% |
| Click & Drag (macOS) | Direct text selection with dynamic I-beam cursor |
| Drag Files to Window (macOS) | Instant PDF / TXT import into library |
| Apple Pencil (iPadOS / iOS) | Direct handwriting on PDFs, TXT pages & Notebooks (finger drawing toggleable) |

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
├── OpenReaderApp.swift                  # Multiplatform SwiftUI app entry point
├── ContentView.swift                    # Root navigation shell
├── Models/                              # Pure Sendable data models
│   ├── ReaderBook.swift                 # Book metadata, categories & progress
│   ├── NotebookModels.swift             # Paper templates, tones, images & notebook records
│   ├── RSSModels.swift                  # Feeds & articles
│   ├── AIModels.swift                   # LLM provider formats, presets & chat messages
│   ├── BibEntry.swift                   # Academic BibTeX model
│   ├── TextAnnotation.swift             # TXT highlights & notes
│   ├── PDFAnnotationItem.swift          # PDF highlights & ink metadata
│   └── ReaderTheme.swift                # Paper / Sage / Night themes & TXT layout modes
├── Services/                            # Persistence, engines & network clients
│   ├── LibraryStore.swift               # Unified root state & iCloud sync coordinator
│   ├── ICloudGitSyncEngine.swift        # SHA-256 CAS & 3-way semantic merge engine
│   ├── NotebookStore.swift              # Per-page PencilKit, vector strokes, Markdown & images
│   ├── TextFileLoader.swift             # Multi-encoding loader (UTF-8/16/32, GB18030, Big5)
│   ├── TextPaginator.swift              # Asynchronous Core Text pagination engine
│   ├── TextChapterParser.swift          # CJK / English chapter heading detector
│   ├── PDFDocumentRenderer.swift        # Page cache & PDF rendering pipeline
│   ├── BibTeXLookupService.swift        # arXiv, Crossref & DBLP metadata resolver
│   ├── RSSFeedService.swift             # RSS 2.0 / Atom / RDF / JSON Feed & OPML parser
│   ├── LLMClient.swift                  # Streaming OpenAI / Anthropic / Gemini client
│   └── AIStore.swift                    # Provider configs & local-only secret isolation
├── Views/                               # SwiftUI & AppKit/UIKit views
│   ├── LibraryView.swift                # Compact cover bookshelf, unified search & drag-drop
│   ├── ZoteroLibraryView.swift          # Liquid Glass compact reference table view
│   ├── ReaderView.swift                 # Unified TXT / PDF reading stage, sidebars & capture
│   ├── InteractivePager.swift           # Native Apple Books page curl & macOS flip pager
│   ├── NotebookEditorView.swift         # Full-screen hybrid handwriting + Markdown editor
│   ├── NotebookMarkdownEditorView.swift # Split Markdown + live interactive paper editor
│   ├── NotebookCanvasView.swift         # Vector paper, ruled Markdown, ink & image canvas
│   ├── FloatingNotebookOverlay.swift    # Floating edge-docking & right-sidebar notes
│   ├── DuoLayoutSupport.swift           # All-posture foldable / iPhone Duo adaptive shell
│   ├── MarkdownContentView.swift        # Zero-dependency streaming Markdown renderer
│   ├── LaTeXMathRenderer.swift          # Native inline & display LaTeX math renderer
│   ├── AIQAViews.swift                  # Unified context-aware AI Q&A sidebar
│   ├── RSSReaderView.swift              # RSS feed & article reader
│   ├── RSSWebView.swift                 # In-app WebView, web search & PDF/TXT auto-importer
│   └── ICloudSyncSheetView.swift        # Sync status, history & folder binding UI
└── Support/
    ├── Platform.swift                   # Cross-platform AppKit / UIKit shims
    └── ViewModifiers.swift              # Liquid Glass, macOS toolbar & surface modifiers
```

---

## Acknowledgements

- **[Zotero](https://www.zotero.org)** — Design inspiration for OpenReader's compact academic reference table and bibliography workflow.
- **[Git](https://git-scm.com)** — Architectural inspiration for content-addressable SHA-256 blob storage, index caching, and 3-way merging.
- **[arXiv API](https://info.arxiv.org/help/api/)**, **[Crossref REST API](https://www.crossref.org)**, and **[DBLP](https://dblp.org)** — Open academic bibliography APIs powering BibTeX lookup.
- **OpenAI / Anthropic / Google Gemini APIs** — Open streaming chat and reasoning protocols.
- **Apple Native Frameworks** — `SwiftUI`, `PDFKit`, `PencilKit`, `CoreText`, `WebKit`, and `CryptoKit`.

---

## Contributing

Issues, feature suggestions, and Pull Requests are very welcome! Feel free to open an [Issue](https://github.com/alfie010/OpenReader/issues) to discuss bugs, UI refinements, or new format ideas.

---

## License

OpenReader is released under the [MIT License](LICENSE).
