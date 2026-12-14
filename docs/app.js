(() => {
  const I18N = {
    en: {
      "nav.showcase": "Showcase",
      "nav.features": "Features",
      "nav.sync": "Sync & Privacy",
      "nav.build": "Build",
      "rail.overview": "Overview",
      "rail.showcase": "Showcase",
      "rail.features": "Features",
      "rail.sync": "Sync",
      "rail.build": "Build",
      "hero.scrollCue": "Scroll to flip chapters",
      "chapter.cap0": "One calm reference table for every PDF, book, note, and feed.",
      "chapter.cap1": "Type ruled-line Markdown & LaTeX, capture live reader screenshots, and ink right on the preview.",
      "chapter.cap2": "Stream multi-model AI answers across PDF, TXT, and RSS with adjustable reasoning effort.",
      "chapter.cap3": "SHA-256 Git-like iCloud sync — while API keys never leave your device.",
      "hero.badge": "v1.1 · Pure SwiftUI · Zero Dependencies · MIT Open Source",
      "hero.title1": "Read deeply.",
      "hero.title2": "Think on paper.",
      "hero.subtitle": "A calm, local-first reading and research workspace for macOS, iPadOS, iOS, iPhone Duo, and visionOS. Unite PDF papers, TXT books, handwriting + Markdown + image notebooks, built-in web & RSS import, BYOK AI Q&A, and Git-like iCloud sync in one native Liquid Glass app.",
      "hero.ctaPrimary": "Download v1.1",
      "hero.ctaSecondary": "Star on GitHub",
      "hero.liquidGlass": "Liquid Glass UI",
      "stage.tabLibrary": "Reference Library",
      "stage.tabNotebook": "Draw + Markdown",
      "stage.tabReader": "Reader + AI Q&A",
      "stage.tabSync": "Git iCloud Sync",
      "stage.tryThemes": "Try Paper · Sage · Night ↑",
      "mock.searchPlaceholder": "Search library, notes, RSS, or web…",
      "mock.notes": "Notes",
      "mock.import": "+ Import",
      "mock.all4": "All 4",
      "mock.notes1": "Notes 1",
      "mock.colTitle": "Title",
      "mock.colAuthor": "Author / Source",
      "mock.colYear": "Year",
      "mock.colStatus": "Status",
      "mock.noteTitle": "VLA Architecture & Policy Notes",
      "mock.noteSub": "Cornell · Handwriting + Markdown",
      "mock.linked2": "Linked 2",
      "mock.bookTitle": "The Three-Body Problem",
      "mock.bookSub": "Core Text Dual-Column · UTF-8 / GB18030",
      "mock.nbDraw": "Draw",
      "mock.nbSplit": "Split · Live Paper",
      "mock.nbCapture": "⊞ Capture",
      "mock.aiTitle": "AI Q&A · Gemini",
      "mock.aiThinking": "Balanced",
      "mock.aiQ": "Why does heterogeneous co-training matter here?",
      "mock.aiA1": "<strong>Two-level decomposition</strong> lets semantic reasoning generalize from web data while flow-matching handles smooth control:",
      "mock.aiSaved": "✦ Auto-saved as Page 7 annotation · Local API key only",
      "mock.syncMerge": "3-Way Semantic Merge",
      "mock.syncShield": "API keys (ai_secrets.local.json), layout, theme, and language stay strictly local on each device.",
      "metrics.deps": "Third-Party Dependencies",
      "metrics.formats": "First-Class Formats (PDF · TXT · Notes · RSS)",
      "metrics.papers": "Vector Paper Templates & Tones",
      "metrics.sync": "Deduplicated Git-like iCloud Sync",
      "features.eyebrow": "Crafted for Deep Focus",
      "features.title": "Everything you read, annotate, and write — unified natively.",
      "features.desc": "Built purely on SwiftUI, PDFKit, PencilKit, CoreText, and CryptoKit for effortless speed across every Apple screen.",
      "bento.nbTag": "Hybrid Notebooks",
      "bento.nbTitle": "Live split Markdown, Apple Pencil ink & reader screenshots.",
      "bento.nbDesc": "Type Markdown & LaTeX aligned cleanly to crisp vector paper lines while drawing directly on the live preview — now with full Night mode adaptation. Insert images from Photos, files, clipboard, or live region screenshots from your active book, with independent manual zoom when resizing floating or docked notes.",
      "bento.paperTones": "Paper Tone",
      "bento.libTag": "Dual Layouts & Web",
      "bento.libTitle": "Shelf, reference table & built-in web import.",
      "bento.libDesc": "Keep a dense Liquid Glass reference table on Mac and spacious covers on iPad — search locally first or jump into the built-in browser to auto-detect and import PDF / TXT files, or simply drag & drop files on macOS.",
      "bento.gridBtn": "Covers",
      "bento.tableBtn": "Reference Table",
      "bento.pdfTag": "Academic PDF",
      "bento.pdfTitle": "Persistent zoom, direct ink & instant BibTeX.",
      "bento.pdfDesc": "Zoom & pan stay locked across page turns without flash. Annotate directly with PencilKit or macOS vector ink, enjoy native macOS window toolbars, and auto-fetch citations from arXiv, Crossref, and DBLP with batch .bib export.",
      "bento.txtTag": "TXT Engine",
      "bento.txtTitle": "Book curl, dual vertical pages & foldable adaptation.",
      "bento.txtDesc": "Auto-detects UTF-8, UTF-16/32, GB18030, and Big5. Switch landscape between Split Single Page and Dual Full Pages with identical total page counts, auto single-column when sidebars open, end-of-book alerts, and full iPhone Duo posture adaptation.",
      "bento.txtDualPill": "Dual Pages",
      "bento.aiTag": "RSS & BYOK AI",
      "bento.aiTitle": "In-app RSS WebView with one-tap PDF import & unified multi-LLM AI.",
      "bento.aiDesc": "Subscribe to RSS 2.0, Atom, or JSON Feeds with OPML import, browse full articles in-app, and download detected PDF / arXiv / TXT files straight into your library. Ask streaming AI questions across PDF, TXT, and RSS with model switching and reasoning effort controls — or run 100% offline via Ollama.",
      "sync.eyebrow": "Architecture & Privacy",
      "sync.title": "Git-like iCloud sync. Strict local boundaries.",
      "sync.desc": "Point OpenReader at any folder in iCloud Drive via Security-Scoped Bookmarks — no paid Apple Developer CloudKit entitlement required.",
      "sync.syncedTitle": "Synced Incrementally (SHA-256)",
      "sync.s1": "PDF & TXT documents (content-deduplicated blobs)",
      "sync.s2": "Reading progress, highlights, underlines & PDF ink",
      "sync.s3": "Notebooks (.pkdrawing, portable vector strokes, page_*.md & embedded images)",
      "sync.s4": "Academic BibTeX metadata & custom categories",
      "sync.s5": "RSS subscriptions, articles & read/starred state",
      "sync.s6": "Per-book AI chat histories & model endpoint configs",
      "sync.localTitle": "Strictly Local on Each Device",
      "sync.l1": "<strong>LLM API Keys</strong> — isolated in <code>SyncState/ai_secrets.local.json</code>, never uploaded",
      "sync.l2": "<strong>Library Layout</strong> — Compact Covers vs. Detailed Reference Table per device",
      "sync.l3": "<strong>Reading Theme</strong> — Paper, Sage, or Night tailored to each screen",
      "sync.l4": "<strong>Interface Language</strong> — System, English, or Simplified Chinese",
      "sync.l5": "<strong>Rebuildable Caches</strong> — pagination & thumbnail caches excluded from sync",
      "ack.eyebrow": "Acknowledgements",
      "ack.title": "Standing on the shoulders of open research & engineering.",
      "ack.zotero": "Design inspiration for the dense academic reference table and bibliography workflow.",
      "ack.git": "Architectural inspiration for SHA-256 content-addressable blobs and 3-way semantic merge.",
      "ack.bib": "Open academic metadata APIs powering automatic citation & BibTeX lookup.",
      "ack.appleTitle": "Apple Native Frameworks",
      "ack.apple": "SwiftUI, PDFKit, PencilKit, CoreText, and CryptoKit — zero third-party binary dependencies.",
      "build.eyebrow": "Open Source · MIT License",
      "build.title": "Build OpenReader in seconds.",
      "build.desc": "Zero Swift packages to resolve. Zero paid entitlements needed. Clone, open in Xcode 27.2+, select your Apple ID, and press ⌘R.",
      "build.repoBtn": "View on GitHub",
      "build.docsBtn": "Read Documentation",
      "build.copy": "Copy",
      "build.copied": "Copied!"
    },
    zh: {
      "nav.showcase": "产品演进",
      "nav.features": "核心功能",
      "nav.sync": "同步与隐私",
      "nav.build": "源码构建",
      "rail.overview": "概览",
      "rail.showcase": "演示",
      "rail.features": "功能",
      "rail.sync": "同步",
      "rail.build": "构建",
      "hero.scrollCue": "向下滑动纵向翻阅",
      "chapter.cap0": "一张通透的 Liquid Glass 文献表，统筹所有 PDF、书籍、笔记与订阅。",
      "chapter.cap1": "横线对齐 Markdown 与 LaTeX，阅读中随时框选截图插图，在预览页直接落笔圈画。",
      "chapter.cap2": "跨 PDF、TXT 与 RSS 流式提问，自由切换模型与思考推理强度。",
      "chapter.cap3": "SHA-256 内容寻址三路合并同步——所有 API Key 严格留存本机。",
      "hero.badge": "v1.1 · 纯原生 SwiftUI · 零第三方依赖 · MIT 开源",
      "hero.title1": "沉静阅读，",
      "hero.title2": "落笔成思。",
      "hero.subtitle": "原生、本地优先的 Apple 生态深度阅读与研究工作台，全面适配 macOS、iPadOS、iOS、iPhone Duo 与 visionOS。统一管理 PDF 论文、TXT 电子书、手写 + Markdown + 插图笔记、网页与 RSS 一键入库、BYOK AI 问答与 Git 式 iCloud 增量同步。",
      "hero.ctaPrimary": "下载 v1.1 版本",
      "hero.ctaSecondary": "前往 GitHub 点亮 Star",
      "hero.liquidGlass": "Liquid Glass 视觉",
      "stage.tabLibrary": "文献库",
      "stage.tabNotebook": "手写 + Markdown",
      "stage.tabReader": "阅读 + AI 问答",
      "stage.tabSync": "Git 式 iCloud 同步",
      "stage.tryThemes": "点击右上角切换 纸张 · 青笺 · 夜色 ↑",
      "mock.searchPlaceholder": "搜索书库、笔记、RSS 或搜网页…",
      "mock.notes": "笔记",
      "mock.import": "+ 导入",
      "mock.all4": "全部 4",
      "mock.notes1": "笔记 1",
      "mock.colTitle": "标题",
      "mock.colAuthor": "作者 / 来源",
      "mock.colYear": "年份",
      "mock.colStatus": "状态",
      "mock.noteTitle": "VLA 架构与策略推导笔记",
      "mock.noteSub": "康奈尔纸 · 手写 + Markdown 同页共存",
      "mock.linked2": "已关联 2 本",
      "mock.bookTitle": "《三体》作者：刘慈欣",
      "mock.bookSub": "Core Text 横屏双栏 · UTF-8 / GB18030",
      "mock.nbDraw": "手写",
      "mock.nbSplit": "分栏 · 实时纸面",
      "mock.nbCapture": "⊞ 截图插图",
      "mock.aiTitle": "AI 问答 · Gemini",
      "mock.aiThinking": "均衡思考",
      "mock.aiQ": "为什么异构数据联合训练在这里至关重要？",
      "mock.aiA1": "<strong>双层分解架构</strong>让语义推理从海量图文泛化，同时由流匹配动作专家生成平滑控制：",
      "mock.aiSaved": "✦ 已自动存为第 7 页标注 · API Key 仅存本机",
      "mock.syncMerge": "三路语义合并",
      "mock.syncShield": "API Key（ai_secrets.local.json）、书库布局、主题背景与语言严格仅存本机，互不覆盖。",
      "metrics.deps": "第三方二进制依赖",
      "metrics.formats": "四大同级形态（PDF · TXT · 笔记 · RSS）",
      "metrics.papers": "矢量纸张材质与护眼色调",
      "metrics.sync": "内容寻址去重 Git 式同步",
      "features.eyebrow": "为深度思考而打造",
      "features.title": "你读过的、批注的、写下的，原生汇聚于一处。",
      "features.desc": "100% 基于 SwiftUI、PDFKit、PencilKit、CoreText 与 CryptoKit 构建，在每一块 Apple 屏幕上轻快顺滑。",
      "bento.nbTag": "混合笔记",
      "bento.nbTitle": "横线对齐 Markdown、实时手写与阅读截图插图。",
      "bento.nbDesc": "分栏左侧输入 Markdown 与 LaTeX 公式（夜色模式全适配），右侧即与纸张横线精准对齐的实时可手写预览页；支持相册、文件、剪贴板与阅读中实时框选截图插图。全屏、悬浮与停靠窗口缩放均不拉伸内容，保持独立手动缩放。",
      "bento.paperTones": "纸张色调",
      "bento.libTag": "双视图与网页导入",
      "bento.libTitle": "书架、文献表与内置网页搜索导入。",
      "bento.libDesc": "Mac 用高密度 Liquid Glass 文献表，iPad 用简洁封面书架——优先检索本地，也可直达内置浏览器自动识别并一键导入 PDF / TXT，macOS 还支持直接拖拽文件入库。",
      "bento.gridBtn": "简洁封面",
      "bento.tableBtn": "详细文献表",
      "bento.pdfTag": "学术 PDF",
      "bento.pdfTitle": "跨页保持缩放、原位手写与一键 BibTeX。",
      "bento.pdfDesc": "翻页无缝延续缩放比例与平移视野不闪回；在 PDF 上直接落笔手写与高亮，融入 macOS 原生窗口工具栏，并自动对接 arXiv、Crossref、DBLP 检索元数据与批量导出 .bib。",
      "bento.txtTag": "TXT 排版引擎",
      "bento.txtTitle": "仿真翻书、双页竖排与折叠屏全形态适配。",
      "bento.txtDesc": "自动识别 UTF-8、UTF-16/32、GB18030 与 Big5；横屏支持「单页分栏」与「双页竖排」切换且总页数恒定，开启侧栏自动切单列、末页弹窗提示，并深度适配 iPhone Duo 全部折展形态。",
      "bento.txtDualPill": "双页竖排",
      "bento.aiTag": "RSS 与自备密钥 AI",
      "bento.aiTitle": "内置 RSS 浏览器一键导 PDF，融合统一多模型 AI 问答。",
      "bento.aiDesc": "原生支持 RSS 2.0、Atom、JSON Feed 与 OPML 导入，应用内 WebView 阅读全文并自动识别 PDF / arXiv / TXT 文件一键下载入库；PDF、TXT、RSS 共享同款 AI 问答界面，支持切换模型、调节推理强度，也支持本地 Ollama 离线运行。",
      "sync.eyebrow": "架构与隐私",
      "sync.title": "Git 式 iCloud 同步，清晰的本地边界。",
      "sync.desc": "基于 Security-Scoped Bookmarks 直接绑定任意 iCloud 云盘目录，无需付费开发者 CloudKit 权限，个人免费签名即可多端同步。",
      "sync.syncedTitle": "SHA-256 增量同步至 iCloud",
      "sync.s1": "PDF / TXT 原文文档（按内容哈希自动去重，不重复上传）",
      "sync.s2": "阅读进度、文本高亮、下划线与 PDF 原位手写墨迹",
      "sync.s3": "笔记本数据（.pkdrawing、跨平台矢量墨迹、每页 page_*.md 与插图）",
      "sync.s4": "学术 BibTeX 文献条目与自定义分类标签",
      "sync.s5": "RSS 订阅列表、文章内容与已读/收藏状态",
      "sync.s6": "按书归档的 AI 问答记录与模型接口配置",
      "sync.localTitle": "严格留存本机，绝不上传",
      "sync.l1": "<strong>大模型 API Key</strong> — 隔离于 <code>SyncState/ai_secrets.local.json</code>，永不上传云端",
      "sync.l2": "<strong>书库布局</strong> — 简洁封面 / 详细文献表按设备独立保存",
      "sync.l3": "<strong>主题背景</strong> — 纸张、青笺、夜色按设备独立适配",
      "sync.l4": "<strong>界面语言</strong> — 跟随系统 / 简体中文 / English 实时切换",
      "sync.l5": "<strong>可重建缓存</strong> — 文本分页与封面缩略图自动排除同步",
      "ack.eyebrow": "致谢",
      "ack.title": "致敬优秀的开源生态与开放学术基础设施。",
      "ack.zotero": "紧凑型学术文献表与参考管理交互体验的灵感来源。",
      "ack.git": "SHA-256 内容寻址对象库与三路语义合并同步引擎的架构思想参考。",
      "ack.bib": "为自动论文元数据检索与 BibTeX 生成提供开放学术接口。",
      "ack.appleTitle": "Apple 原生系统框架",
      "ack.apple": "SwiftUI、PDFKit、PencilKit、CoreText 与 CryptoKit，零第三方二进制依赖。",
      "build.eyebrow": "开源发布 · MIT 协议",
      "build.title": "几秒钟即可从源码构建。",
      "build.desc": "零第三方包拉取，零付费权限配置。克隆仓库后用 Xcode 27.2+ 打开，选好你的 Apple ID 按 ⌘R 即可运行。",
      "build.repoBtn": "访问 GitHub 仓库",
      "build.docsBtn": "阅读中文文档",
      "build.copy": "复制",
      "build.copied": "已复制!"
    }
  };

  let currentLang = (navigator.language || "en").toLowerCase().startsWith("zh") ? "zh" : "en";

  function applyLanguage(lang) {
    currentLang = lang;
    document.documentElement.lang = lang === "zh" ? "zh-Hans" : "en";
    const dict = I18N[lang];
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (!dict[key]) return;
      if (dict[key].includes("<")) {
        el.innerHTML = dict[key];
      } else {
        el.textContent = dict[key];
      }
    });
    document.querySelectorAll(".lang-opt").forEach((el) => {
      el.classList.toggle("is-current", el.dataset.lang === lang);
    });
    const docsBtn = document.querySelector('[data-i18n="build.docsBtn"]');
    if (docsBtn) {
      docsBtn.href = lang === "zh"
        ? "https://github.com/alfie010/OpenReader/blob/main/README_CN.md"
        : "https://github.com/alfie010/OpenReader/blob/main/README.md";
    }
  }

  // Language Toggle
  document.getElementById("langToggle")?.addEventListener("click", () => {
    applyLanguage(currentLang === "en" ? "zh" : "en");
  });

  // Theme Switcher (Paper / Sage / Night)
  document.querySelectorAll("[data-theme-set]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const theme = btn.dataset.themeSet;
      document.documentElement.setAttribute("data-theme", theme);
      document.querySelectorAll("[data-theme-set]").forEach((b) => {
        b.classList.toggle("is-active", b === btn);
      });
    });
  });

  const CHAPTER_KEYS = ["library", "notebook", "reader", "sync"];
  let activeChapterIndex = 0;

  function updateChapterCaption(idx, animate) {
    const indexEl = document.getElementById("chapterIndex");
    const captionEl = document.getElementById("chapterCaption");
    if (indexEl) indexEl.textContent = `0${idx + 1} / 0${CHAPTER_KEYS.length}`;
    if (!captionEl) return;
    const key = `chapter.cap${idx}`;
    const nextText = I18N[currentLang][key] || "";
    captionEl.setAttribute("data-i18n", key);
    if (!animate) {
      captionEl.textContent = nextText;
      return;
    }
    captionEl.classList.add("is-turning");
    setTimeout(() => {
      captionEl.textContent = nextText;
      captionEl.classList.remove("is-turning");
    }, 140);
  }

  function setActiveChapter(idx, animateCaption = true) {
    const clamped = Math.max(0, Math.min(CHAPTER_KEYS.length - 1, idx));
    const changed = clamped !== activeChapterIndex;
    activeChapterIndex = clamped;

    document.querySelectorAll(".stage-tab").forEach((tab) => {
      const tIdx = Number(tab.dataset.index);
      const isAct = tIdx === clamped;
      tab.classList.toggle("is-active", isAct);
      tab.setAttribute("aria-selected", String(isAct));
    });

    document.querySelectorAll(".stage-panel").forEach((panel) => {
      const pIdx = Number(panel.dataset.index);
      panel.classList.remove("is-active", "is-above", "is-below");
      if (pIdx === clamped) {
        panel.classList.add("is-active");
      } else if (pIdx < clamped) {
        panel.classList.add("is-above");
      } else {
        panel.classList.add("is-below");
      }
    });

    if (changed) {
      updateChapterCaption(clamped, animateCaption);
    }
  }

  function isStickyScrollytellingActive() {
    return (
      window.innerWidth > 920 &&
      window.innerHeight > 700 &&
      !window.matchMedia("(prefers-reduced-motion: reduce)").matches
    );
  }

  // Hero Interactive Stage Tabs — smooth-scroll to chapter on desktop sticky track, or flip directly on mobile
  const showcaseTrack = document.getElementById("showcase");
  document.querySelectorAll(".stage-tab").forEach((tab) => {
    tab.addEventListener("click", () => {
      const targetIdx = Number(tab.dataset.index);
      if (showcaseTrack && isStickyScrollytellingActive()) {
        const trackTop = showcaseTrack.getBoundingClientRect().top + window.scrollY;
        const scrollable = Math.max(1, showcaseTrack.offsetHeight - window.innerHeight);
        const chapterProgress = (targetIdx + 0.12) / CHAPTER_KEYS.length;
        window.scrollTo({
          top: trackTop + scrollable * Math.min(chapterProgress, 0.96),
          behavior: "smooth"
        });
      } else {
        setActiveChapter(targetIdx, true);
      }
    });
  });

  // Apple-Style Vertical Scroll-Driven Page-Turn Engine (60/120fps rAF)
  const heroCopy = document.getElementById("heroCopy");
  const appWindow = document.getElementById("appWindow");
  const heroWrap = document.getElementById("heroStageWrap");
  const progressFill = document.getElementById("windowProgressFill");
  const orb1 = document.querySelector(".orb-1");
  const orb2 = document.querySelector(".orb-2");
  const railDots = Array.from(document.querySelectorAll(".rail-dot"));
  const railSections = ["top", "showcase", "features", "sync", "build"]
    .map((id) => ({ id, el: document.getElementById(id) }))
    .filter((s) => s.el);

  let pointerTiltX = 0;
  let pointerTiltY = 0;
  let scrollTiltX = 0;
  let scrollScale = 1;
  let scrollRafPending = false;

  function applyWindowTransform() {
    if (!appWindow) return;
    const rx = (scrollTiltX + pointerTiltX).toFixed(2);
    const ry = pointerTiltY.toFixed(2);
    const sc = scrollScale.toFixed(4);
    appWindow.style.transform = `scale(${sc}) rotateX(${rx}deg) rotateY(${ry}deg)`;
  }

  function updateScrollChoreography() {
    scrollRafPending = false;
    const sy = window.scrollY;
    const vh = window.innerHeight;
    const stickyEnabled = isStickyScrollytellingActive();

    // 1. Subtle Hero Receding Exit
    if (heroCopy && stickyEnabled) {
      const heroExit = Math.max(0, Math.min(1, sy / (vh * 0.72)));
      const opacity = 1 - heroExit * 0.85;
      const scale = 1 - heroExit * 0.055;
      const translateY = -heroExit * 34;
      heroCopy.style.opacity = opacity.toFixed(3);
      heroCopy.style.transform = `translate3d(0, ${translateY.toFixed(1)}px, 0) scale(${scale.toFixed(4)})`;
    } else if (heroCopy) {
      heroCopy.style.opacity = "";
      heroCopy.style.transform = "";
    }

    // 2. Sticky Vertical 4-Chapter Page-Turn Stage
    if (showcaseTrack && stickyEnabled) {
      const rect = showcaseTrack.getBoundingClientRect();
      const scrollable = Math.max(1, showcaseTrack.offsetHeight - vh);
      const rawProgress = -rect.top / scrollable;
      const clamped = Math.max(0, Math.min(1, rawProgress));

      // Entrance tilt & scale as window rises into sticky lock
      const entrance = Math.max(0, Math.min(1, (vh - rect.top) / (vh * 0.85)));
      scrollScale = 0.945 + entrance * 0.055;
      scrollTiltX = (1 - entrance) * 5.5;
      applyWindowTransform();

      // Drive active vertical page-turn chapter (0..3)
      const chapterIdx = Math.min(CHAPTER_KEYS.length - 1, Math.floor(clamped * CHAPTER_KEYS.length));
      if (chapterIdx !== activeChapterIndex) {
        setActiveChapter(chapterIdx, true);
      }

      if (progressFill) {
        const pct = Math.max(8, Math.min(100, (clamped * 0.78 + 0.22) * 100));
        progressFill.style.width = `${pct.toFixed(1)}%`;
      }
    } else {
      scrollScale = 1;
      scrollTiltX = 0;
      if (appWindow) appWindow.style.transform = "";
      if (progressFill) {
        progressFill.style.width = `${((activeChapterIndex + 1) / CHAPTER_KEYS.length) * 100}%`;
      }
    }

    // 3. Subtle Ambient Orb Parallax
    if (orb1 && orb2 && stickyEnabled) {
      orb1.style.transform = `translate3d(0, ${(sy * 0.06).toFixed(1)}px, 0)`;
      orb2.style.transform = `translate3d(0, ${(-sy * 0.05).toFixed(1)}px, 0)`;
    }

    // 4. Right-Side Vertical Chapter Rail Active State
    const probeY = sy + vh * 0.36;
    let activeRailId = "top";
    for (const sec of railSections) {
      const top = sec.el.getBoundingClientRect().top + sy;
      if (probeY >= top - 40) {
        activeRailId = sec.id;
      }
    }
    railDots.forEach((dot) => {
      dot.classList.toggle("is-active", dot.dataset.rail === activeRailId);
    });
  }

  function requestScrollUpdate() {
    if (!scrollRafPending) {
      scrollRafPending = true;
      requestAnimationFrame(updateScrollChoreography);
    }
  }

  window.addEventListener("scroll", requestScrollUpdate, { passive: true });
  window.addEventListener("resize", requestScrollUpdate, { passive: true });

  // Interactive Paper Tone Demo inside Bento Card
  document.querySelectorAll("[data-tone-set]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const demo = document.getElementById("paperDemo");
      if (demo) demo.setAttribute("data-tone", btn.dataset.toneSet);
      document.querySelectorAll("[data-tone-set]").forEach((b) => {
        b.classList.toggle("is-active", b === btn);
      });
    });
  });

  // Mini Layout Switcher inside Bento Card
  document.querySelectorAll("[data-mini-layout]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const stage = document.getElementById("miniLayoutStage");
      if (stage) stage.setAttribute("data-mode", btn.dataset.miniLayout);
      document.querySelectorAll("[data-mini-layout]").forEach((b) => {
        b.classList.toggle("is-active", b === btn);
      });
    });
  });

  // Copy Clone Command
  const copyBtn = document.getElementById("copyCloneBtn");
  copyBtn?.addEventListener("click", async () => {
    const code = document.getElementById("cloneCmd")?.textContent || "";
    try {
      await navigator.clipboard.writeText(code);
      copyBtn.textContent = I18N[currentLang]["build.copied"];
      setTimeout(() => {
        copyBtn.textContent = I18N[currentLang]["build.copy"];
      }, 1600);
    } catch {
      // Fallback ignored
    }
  });

  // Subtle 3D Pointer Tilt Combined with Scroll Perspective
  if (appWindow && heroWrap && window.matchMedia("(pointer: fine)").matches) {
    let tiltRaf = null;
    heroWrap.addEventListener("mousemove", (e) => {
      const rect = appWindow.getBoundingClientRect();
      const x = (e.clientX - rect.left) / rect.width - 0.5;
      const y = (e.clientY - rect.top) / rect.height - 0.5;
      if (tiltRaf) cancelAnimationFrame(tiltRaf);
      tiltRaf = requestAnimationFrame(() => {
        pointerTiltX = -y * 3.6;
        pointerTiltY = x * 4.4;
        applyWindowTransform();
      });
    });
    heroWrap.addEventListener("mouseleave", () => {
      if (tiltRaf) cancelAnimationFrame(tiltRaf);
      pointerTiltX = 0;
      pointerTiltY = 0;
      applyWindowTransform();
    });
  }

  // Choreographed Scroll Reveal
  const observer = new IntersectionObserver(
    (entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add("is-visible");
          observer.unobserve(entry.target);
        }
      });
    },
    { threshold: 0.12, rootMargin: "0px 0px -40px 0px" }
  );
  document.querySelectorAll(".reveal").forEach((el) => observer.observe(el));

  applyLanguage(currentLang);
  setActiveChapter(0, false);
  updateChapterCaption(0, false);
  updateScrollChoreography();
})();
