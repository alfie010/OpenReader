import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var path = NavigationPath()
    @State private var isImporterPresented = false
    @State private var isImporting = false
    @State private var activeAlert: LibraryAlert?

    private var columns: [GridItem] {
        let compact = horizontalSizeClass == .compact
        return [
            GridItem(
                .adaptive(
                    minimum: compact ? 136 : 176,
                    maximum: compact ? 188 : 230
                ),
                spacing: 18,
                alignment: .top
            )
        ]
    }

    private var palette: LibraryPalette {
        LibraryPalette(colorScheme: colorScheme)
    }

    private var horizontalPadding: CGFloat {
        horizontalSizeClass == .compact ? 20 : 44
    }

    var body: some View {
        GeometryReader { screen in
            NavigationStack(path: $path) {
                ZStack {
                    LibraryBackground(palette: palette)

                    ScrollView {
                        libraryPage(width: screen.size.width)
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: screen.size.width)
                }
                .readerHiddenNavigationBar()
                .navigationDestination(for: ReaderBook.self) { book in
                    ReaderView(book: book)
                }
                .fileImporter(
                    isPresented: $isImporterPresented,
                    allowedContentTypes: [.pdf, .plainText],
                    allowsMultipleSelection: false,
                    onCompletion: handleImportResult
                )
                .alert(item: $activeAlert) { alert in
                    makeAlert(alert)
                }
                .overlay {
                    if isImporting {
                        importingOverlay
                            .transition(.opacity)
                    }
                }
                .onChange(of: library.storageError) { _, newValue in
                    guard let newValue else { return }
                    activeAlert = .storage(newValue)
                    library.clearError()
                }
            }
            .frame(width: screen.size.width, height: screen.size.height)
        }
        .tint(palette.accent)
    }

    private func libraryPage(width: CGFloat) -> some View {
        let contentWidth = min(
            1120,
            max(280, width - horizontalPadding * 2)
        )

        return VStack(alignment: .leading, spacing: 0) {
            masthead
                .padding(.bottom, 42)

            if library.books.isEmpty {
                emptyState
            } else {
                libraryContent
            }

            footer
                .padding(.top, 38)
        }
        .frame(width: contentWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .padding(.bottom, 24)
    }

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(palette.accent)
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)

                Text("OpenReader")
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.ink)

                Spacer(minLength: 16)

                Button {
                    isImporterPresented = true
                } label: {
                    HStack(spacing: 7) {
                        PlusGlyph(size: 10)
                        Text("打开文件")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .foregroundStyle(.white)
                    .background(palette.accent, in: Capsule())
                    .shadow(color: palette.accent.opacity(0.22), radius: 10, x: 0, y: 5)
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("打开文件")
                .accessibilityHint("选择 TXT 或 PDF 文件")
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("书库")
                    .font(.system(size: 52, weight: .regular, design: .serif))
                    .tracking(-1.4)
                    .foregroundStyle(palette.ink)

                Text(heroSubtitle)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private var heroSubtitle: String {
        if library.books.isEmpty {
            return "把想读的，留在这里。"
        }
        return "共 \(library.books.count) 本 · 在字里行间，慢慢读。"
    }

    private var libraryContent: some View {
        VStack(alignment: .leading, spacing: 23) {
            HStack(alignment: .firstTextBaseline) {
                Text("最近阅读")
                    .font(.system(size: 22, weight: .medium, design: .serif))
                    .foregroundStyle(palette.ink)

                Spacer()

                Text("按最近打开排序")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.secondaryInk.opacity(0.8))
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 26) {
                ForEach(library.books) { book in
                    bookButton(book)
                }
            }
        }
    }

    private func bookButton(_ book: ReaderBook) -> some View {
        Button {
            path.append(book)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                BookCoverView(book: book, coverURL: library.coverURL(for: book))

                VStack(alignment: .leading, spacing: 6) {
                    Text(book.title)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if book.wasOpened {
                            Text(progressLabel(for: book))
                                .foregroundStyle(palette.accent)
                        } else {
                            Text("未读")
                                .foregroundStyle(palette.secondaryInk)
                        }

                        Spacer(minLength: 4)

                        Text(book.format.title)
                            .foregroundStyle(palette.secondaryInk.opacity(0.72))
                    }
                    .font(.system(size: 10.5, weight: .medium))

                    Capsule()
                        .fill(palette.secondaryInk.opacity(0.12))
                        .frame(height: 2.5)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(palette.accent)
                                    .frame(width: proxy.size.width * book.progress)
                            }
                        }
                        .opacity(book.wasOpened ? 1 : 0.45)
                }
                .padding(.horizontal, 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            Button {
                path.append(book)
            } label: {
                Label(book.wasOpened ? "继续阅读" : "开始阅读", systemImage: "book")
            }

            Divider()

            Button(role: .destructive) {
                activeAlert = .delete(book)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.title)，\(book.format.title)，\(book.wasOpened ? progressLabel(for: book) : "未读")")
        .accessibilityHint("打开阅读")
    }

    private func progressLabel(for book: ReaderBook) -> String {
        let percent = Int((book.progress * 100).rounded())
        if percent >= 100 { return "已读完" }
        if percent <= 0 { return "继续阅读" }
        return "已读 \(percent)%"
    }

    private var emptyState: some View {
        VStack(spacing: 26) {
            EmptyLibraryArtwork(palette: palette)
                .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text("还没有书")
                    .font(.system(size: 27, weight: .medium, design: .serif))
                    .foregroundStyle(palette.ink)

                Text("导入一本 TXT 或 PDF，开始安静地读一会儿。")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.center)
            }

            Button {
                isImporterPresented = true
            } label: {
                HStack(spacing: 8) {
                    PlusGlyph(size: 11)
                    Text("选择文件")
                        .font(.system(size: 14, weight: .semibold))
                }
                .padding(.horizontal, 22)
                .frame(height: 44)
                .foregroundStyle(.white)
                .background(palette.accent, in: Capsule())
                .shadow(color: palette.accent.opacity(0.24), radius: 12, x: 0, y: 6)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("选择文件")

            HStack(spacing: 10) {
                FormatBadge(title: "TXT", palette: palette)
                FormatBadge(title: "PDF", palette: palette)
                Text("文件仅保存在本机")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryInk.opacity(0.82))
                    .padding(.leading, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, 20)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(palette.panel)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [5, 6]))
                }
        )
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock")
                .font(.system(size: 9, weight: .semibold))
                .accessibilityHidden(true)
            Text("所有文档都保存在本机，不会上传。")
                .font(.system(size: 10.5))
        }
        .foregroundStyle(palette.secondaryInk.opacity(0.68))
        .frame(maxWidth: .infinity)
    }

    private var importingOverlay: some View {
        ZStack {
            Color.black.opacity(0.16)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(palette.accent)
                Text("正在导入…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.ink)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.14), radius: 24, x: 0, y: 12)
            .accessibilityElement(children: .combine)
        }
        .transition(.opacity)
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            importDocument(at: url)
        case .failure(let error):
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
                return
            }
            activeAlert = .importFailure(error.localizedDescription)
        }
    }

    private func importDocument(at url: URL) {
        guard !isImporting else { return }
        isImporting = true

        Task {
            defer { isImporting = false }
            do {
                let book = try await library.importFile(from: url)
                path.append(book)
            } catch {
                activeAlert = .importFailure(error.localizedDescription)
            }
        }
    }

    private func makeAlert(_ alert: LibraryAlert) -> Alert {
        switch alert.kind {
        case .importFailure(let message):
            return Alert(
                title: Text("无法打开文件"),
                message: Text(message),
                dismissButton: .default(Text("好"))
            )
        case .delete(let book):
            return Alert(
                title: Text("删除《\(book.title)》？"),
                message: Text("文件会从 OpenReader 中移除，此操作无法撤销。"),
                primaryButton: .destructive(Text("删除")) {
                    library.delete(book)
                },
                secondaryButton: .cancel(Text("取消"))
            )
        case .storage(let message):
            return Alert(
                title: Text("书库保存失败"),
                message: Text(message),
                dismissButton: .default(Text("好"))
            )
        }
    }
}

private struct LibraryAlert: Identifiable {
    enum Kind {
        case importFailure(String)
        case delete(ReaderBook)
        case storage(String)
    }

    let id = UUID()
    let kind: Kind

    static func importFailure(_ message: String) -> LibraryAlert {
        LibraryAlert(kind: .importFailure(message))
    }

    static func delete(_ book: ReaderBook) -> LibraryAlert {
        LibraryAlert(kind: .delete(book))
    }

    static func storage(_ message: String) -> LibraryAlert {
        LibraryAlert(kind: .storage(message))
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

private struct PlusGlyph: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Capsule().frame(width: size, height: max(1.4, size * 0.16))
            Capsule().frame(width: max(1.4, size * 0.16), height: size)
        }
        .accessibilityHidden(true)
    }
}

private struct FormatBadge: View {
    let title: String
    let palette: LibraryPalette

    var body: some View {
        Text(title)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(palette.secondaryInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(palette.chip, in: Capsule())
    }
}

private struct EmptyLibraryArtwork: View {
    let palette: LibraryPalette

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [palette.accent.opacity(0.55), palette.accent.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 94, height: 130)
                .rotationEffect(.degrees(-10))
                .offset(x: -45, y: 8)
                .shadow(color: .black.opacity(0.12), radius: 9, x: 0, y: 6)

            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x747C58), Color(hex: 0x424A32)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 94, height: 130)
                .rotationEffect(.degrees(9))
                .offset(x: 43, y: 10)
                .shadow(color: .black.opacity(0.12), radius: 9, x: 0, y: 6)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette.paperCard)

                VStack(alignment: .leading, spacing: 8) {
                    Text("从一章开始")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(palette.ink)
                        .padding(.bottom, 4)

                    ForEach(0..<5, id: \.self) { index in
                        Capsule()
                            .fill(palette.secondaryInk.opacity(index == 4 ? 0.18 : 0.26))
                            .frame(width: index == 4 ? 42 : 78, height: 3)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 22)

                Rectangle()
                    .fill(palette.accent)
                    .frame(width: 13, height: 34)
                    .offset(x: 104, y: 0)
            }
            .frame(width: 122, height: 152)
            .shadow(color: .black.opacity(0.16), radius: 13, x: 0, y: 9)
        }
        .frame(width: 250, height: 175)
    }
}

private struct LibraryPalette {
    let ink: Color
    let secondaryInk: Color
    let accent: Color
    let panel: Color
    let chip: Color
    let hairline: Color
    let paperCard: Color
    let backgroundTop: Color
    let backgroundBottom: Color
    let glow: Color

    init(colorScheme: ColorScheme) {
        if colorScheme == .dark {
            ink = Color(hex: 0xEEE8DD)
            secondaryInk = Color(hex: 0xA39E93)
            accent = Color(hex: 0xC68E5C)
            panel = Color.white.opacity(0.035)
            chip = Color.white.opacity(0.07)
            hairline = Color.white.opacity(0.10)
            paperCard = Color(hex: 0xF5EDDD)
            backgroundTop = Color(hex: 0x161814)
            backgroundBottom = Color(hex: 0x0D0F0C)
            glow = Color(hex: 0x9A6338)
        } else {
            ink = Color(hex: 0x2D2922)
            secondaryInk = Color(hex: 0x82796B)
            accent = Color(hex: 0xA45E3C)
            panel = Color.white.opacity(0.32)
            chip = Color(hex: 0x2D2922).opacity(0.055)
            hairline = Color(hex: 0x4A4032).opacity(0.13)
            paperCard = Color(hex: 0xFBF6EC)
            backgroundTop = Color(hex: 0xF7F2E8)
            backgroundBottom = Color(hex: 0xEBE1D0)
            glow = Color(hex: 0xC78652)
        }
    }
}

private struct LibraryBackground: View {
    let palette: LibraryPalette

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [palette.backgroundTop, palette.backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(palette.glow.opacity(0.12))
                .frame(width: 520, height: 520)
                .blur(radius: 120)
                .offset(x: 210, y: -250)

            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 380, height: 380)
                .blur(radius: 100)
                .offset(x: -240, y: 300)

            LinearGradient(
                colors: [Color.white.opacity(0.05), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }
}

#Preview {
    LibraryView()
        .environment(LibraryStore())
}
