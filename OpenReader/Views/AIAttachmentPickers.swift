import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Page Scope Picker Sheet (Select Specific Pages / Ranges to Send to AI)

struct AIPageScopePickerSheet: View {
    let totalPages: Int
    let currentPage: Int
    let isPDF: Bool
    let theme: ReaderTheme
    let initialScope: AIPageScope
    let onApply: (AIPageScope, Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedPages: Set<Int>
    @State private var isAllPages: Bool
    @State private var rangeInputText: String
    @State private var attachPageImages: Bool = false

    init(
        totalPages: Int,
        currentPage: Int,
        isPDF: Bool,
        theme: ReaderTheme,
        initialScope: AIPageScope,
        onApply: @escaping (AIPageScope, Bool) -> Void
    ) {
        self.totalPages = max(1, totalPages)
        self.currentPage = min(max(0, currentPage), max(0, totalPages - 1))
        self.isPDF = isPDF
        self.theme = theme
        self.initialScope = initialScope
        self.onApply = onApply

        switch initialScope {
        case .all:
            _isAllPages = State(initialValue: true)
            _selectedPages = State(initialValue: [])
            _rangeInputText = State(initialValue: "")
        case .selected(let set):
            let valid = set.filter { $0 >= 0 && $0 < max(1, totalPages) }
            _isAllPages = State(initialValue: valid.isEmpty)
            _selectedPages = State(initialValue: valid)
            let formatted = AIPageScope.compactRangeStrings(from: valid.sorted()).joined(separator: ", ")
            _rangeInputText = State(initialValue: formatted)
        }
    }

    private var visibleGridPages: [Int] {
        if totalPages <= 240 {
            return Array(0..<totalPages)
        }
        let lo = max(0, currentPage - 40)
        let hi = min(totalPages - 1, currentPage + 40)
        var set = Set(lo...hi)
        set.formUnion(selectedPages)
        return set.sorted()
    }

    private var effectiveScope: AIPageScope {
        if isAllPages || selectedPages.isEmpty || selectedPages.count == totalPages {
            return .all
        }
        return .selected(selectedPages)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("选择发给 AI 的页面")
                        .font(.system(size: 19, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("共 \(totalPages) 页 · 当前第 \(currentPage + 1) 页")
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
            .padding(.horizontal, 20)
            .padding(.vertical, 15)

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Quick presets
                    VStack(alignment: .leading, spacing: 8) {
                        Text("快捷范围")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.secondaryInkColor)

                        ScrollView(.horizontal, showsIndicators: false) {
                            GlassEffectContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    quickChip("全部 \(totalPages) 页", isActive: isAllPages) {
                                        isAllPages = true
                                        selectedPages.removeAll()
                                        rangeInputText = ""
                                    }

                                    quickChip("仅当前页 (P.\(currentPage + 1))", isActive: !isAllPages && selectedPages == [currentPage]) {
                                        applySelection([currentPage])
                                    }

                                    let nearbyLo = max(0, currentPage - 2)
                                    let nearbyHi = min(totalPages - 1, currentPage + 2)
                                    let nearbySet = Set(nearbyLo...nearbyHi)
                                    quickChip("当前页附近 (P.\(nearbyLo + 1)–\(nearbyHi + 1))", isActive: !isAllPages && selectedPages == nearbySet) {
                                        applySelection(nearbySet)
                                    }

                                    if totalPages > 5 {
                                        let firstFive = Set(0..<5)
                                        quickChip("前 5 页", isActive: !isAllPages && selectedPages == firstFive) {
                                            applySelection(firstFive)
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }

                    // Range text expression input
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("输入页码范围")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor)
                            Spacer()
                            Text("例如：1, 3-5, 10")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.secondaryInkColor.opacity(0.8))
                        }

                        HStack(spacing: 8) {
                            TextField("输入页码，如 1, 5-8, 12", text: $rangeInputText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(theme.inkColor)
                                #if os(iOS)
                                .keyboardType(.numbersAndPunctuation)
                                #endif
                                .onChange(of: rangeInputText) { _, newValue in
                                    let parsed = AIPageScope.parsePageExpression(newValue, pageCount: totalPages)
                                    if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        isAllPages = true
                                        selectedPages.removeAll()
                                    } else if !parsed.isEmpty {
                                        isAllPages = false
                                        selectedPages = parsed
                                    }
                                }

                            if !rangeInputText.isEmpty {
                                Button {
                                    rangeInputText = ""
                                    isAllPages = true
                                    selectedPages.removeAll()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(theme.secondaryInkColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(theme.inkColor.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }

                    // Optional visual page-image attach toggle for PDFs when 1–4 pages are selected
                    if isPDF, !isAllPages, (1...4).contains(selectedPages.count) {
                        Toggle(isOn: $attachPageImages) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("同时附带所选页截图（视觉识图）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.inkColor)
                                Text("适合分析页面中的图表、公式、结构图或扫描版 PDF")
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.secondaryInkColor)
                            }
                        }
                        .tint(theme.accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(theme.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // Interactive tappable page grid
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(totalPages <= 240 ? "点选页面（可多选）" : "当前进度附近页面（可多选）")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.secondaryInkColor)
                            Spacer()
                            if !isAllPages && !selectedPages.isEmpty {
                                Button("清空") {
                                    isAllPages = true
                                    selectedPages.removeAll()
                                    rangeInputText = ""
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.accentColor)
                                .buttonStyle(.plain)
                            }
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 52, maximum: 68), spacing: 8)],
                            spacing: 8
                        ) {
                            ForEach(visibleGridPages, id: \.self) { pageIdx in
                                let isChosen = !isAllPages && selectedPages.contains(pageIdx)
                                let isCurrent = pageIdx == currentPage
                                Button {
                                    togglePage(pageIdx)
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        Text("\(pageIdx + 1)")
                                            .font(.system(size: 13, weight: isChosen ? .semibold : .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(isChosen ? theme.pageColor : theme.inkColor)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 36)
                                            .background(
                                                isChosen ? theme.accentColor : theme.inkColor.opacity(0.06),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            )

                                        if isCurrent {
                                            Circle()
                                                .fill(isChosen ? theme.pageColor : theme.accentColor)
                                                .frame(width: 5, height: 5)
                                                .padding(5)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            HStack(spacing: 12) {
                Text(effectiveScope.summaryLabel(totalPages: totalPages, isPDF: isPDF))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.inkColor)
                    .lineLimit(1)

                Spacer()

                Button {
                    let shouldAttach = isPDF && !isAllPages && (1...4).contains(selectedPages.count) && attachPageImages
                    onApply(effectiveScope, shouldAttach)
                    dismiss()
                } label: {
                    Text("确认范围")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.pageColor)
                        .padding(.horizontal, 22)
                        .frame(height: 40)
                        .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
    }

    private func quickChip(_ title: LocalizedStringKey, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? theme.pageColor : theme.inkColor)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .liquidGlassCapsule(tint: isActive ? theme.inkColor : nil, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func applySelection(_ pages: Set<Int>) {
        isAllPages = false
        selectedPages = pages
        rangeInputText = AIPageScope.compactRangeStrings(from: pages.sorted()).joined(separator: ", ")
    }

    private func togglePage(_ pageIdx: Int) {
        if isAllPages {
            isAllPages = false
            selectedPages = [pageIdx]
        } else if selectedPages.contains(pageIdx) {
            selectedPages.remove(pageIdx)
            if selectedPages.isEmpty {
                isAllPages = true
            }
        } else {
            selectedPages.insert(pageIdx)
        }
        rangeInputText = isAllPages
            ? ""
            : AIPageScope.compactRangeStrings(from: selectedPages.sorted()).joined(separator: ", ")
    }
}

// MARK: - Interactive PDF Region / Figure Crop Sheet ("框选图给 AI")

struct PDFRegionCaptureSheet: View {
    let fileURL: URL
    let pageCount: Int
    let initialPage: Int
    let theme: ReaderTheme
    let onCaptured: (AIAttachedImage) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var pageIndex: Int
    @State private var previewImageData: Data?
    @State private var isRendering = false
    @State private var isExporting = false
    /// Normalized crop rectangle in top-left `[0, 1] x [0, 1]` coordinates.
    @State private var cropRect = CGRect(x: 0.10, y: 0.12, width: 0.80, height: 0.42)
    @State private var dragStartPoint: CGPoint?
    @State private var moveStartRect: CGRect?
    @State private var activeCorner: Corner?

    private enum Corner {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    init(
        fileURL: URL,
        pageCount: Int,
        initialPage: Int,
        theme: ReaderTheme,
        onCaptured: @escaping (AIAttachedImage) -> Void
    ) {
        self.fileURL = fileURL
        self.pageCount = max(1, pageCount)
        self.initialPage = min(max(0, initialPage), max(0, pageCount - 1))
        self.theme = theme
        self.onCaptured = onCaptured
        _pageIndex = State(initialValue: min(max(0, initialPage), max(0, pageCount - 1)))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header with page switcher
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("框选 PDF 图片 / 图表")
                        .font(.system(size: 18, weight: .medium, design: .serif))
                        .foregroundStyle(theme.inkColor)
                    Text("拖动画面任意区域框选图表、公式或表格")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInkColor)
                }

                Spacer()

                HStack(spacing: 2) {
                    Button {
                        if pageIndex > 0 { pageIndex -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .disabled(pageIndex <= 0)
                    .opacity(pageIndex <= 0 ? 0.3 : 1)

                    Text("第 \(pageIndex + 1)/\(pageCount) 页")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.inkColor)
                        .padding(.horizontal, 4)

                    Button {
                        if pageIndex + 1 < pageCount { pageIndex += 1 }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .disabled(pageIndex + 1 >= pageCount)
                    .opacity(pageIndex + 1 >= pageCount ? 0.3 : 1)
                }
                .padding(.horizontal, 6)
                .liquidGlassCapsule()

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
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            // Interactive PDF page canvas + crop rectangle
            GeometryReader { outer in
                ZStack {
                    if let previewImageData, let platformImage = makeSwiftUIImage(from: previewImageData) {
                        let aspect = imageAspectRatio(from: previewImageData)
                        let fitSize = aspectFitSize(aspect: aspect, in: CGSize(width: max(1, outer.size.width - 28), height: max(1, outer.size.height - 24)))

                        ZStack {
                            platformImage
                                .resizable()
                                .interpolation(.high)
                                .frame(width: fitSize.width, height: fitSize.height)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 6)

                            cropOverlay(in: fitSize)
                        }
                        .frame(width: fitSize.width, height: fitSize.height)
                    } else if isRendering {
                        ProgressView("正在渲染第 \(pageIndex + 1) 页…")
                            .foregroundStyle(theme.secondaryInkColor)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
                .overlay(theme.inkColor.opacity(0.08))

            // Footer actions
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        captureAndDismiss(cropped: false)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.viewfinder")
                                .font(.system(size: 13, weight: .semibold))
                            Text("整页附给 AI")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.inkColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(isExporting)

                    Button {
                        captureAndDismiss(cropped: true)
                    } label: {
                        HStack(spacing: 5) {
                            if isExporting {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "crop")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(isExporting ? "裁剪中…" : "裁剪此图附给 AI")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(theme.pageColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .liquidGlassCapsule(tint: theme.accentColor, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(isExporting)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .readerGlassSheetBackground(theme: theme)
        .preferredColorScheme(theme.preferredColorScheme)
        .tint(theme.accentColor)
        .task(id: pageIndex) {
            isRendering = true
            previewImageData = await AIDocumentContextBuilder.renderPDFPageJPEG(
                fileURL: fileURL,
                pageIndex: pageIndex,
                maxDimension: 1400,
                cropNormalizedRect: nil
            )
            isRendering = false
        }
    }

    private func cropOverlay(in size: CGSize) -> some View {
        let pxRect = CGRect(
            x: cropRect.origin.x * size.width,
            y: cropRect.origin.y * size.height,
            width: cropRect.width * size.width,
            height: cropRect.height * size.height
        )

        return ZStack {
            // Dim outside crop rectangle
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRect(pxRect)
            }
            .fill(Color.black.opacity(0.42), style: FillStyle(eoFill: true))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Crop box border + subtle rule-of-thirds guides
            Rectangle()
                .strokeBorder(theme.accentColor, lineWidth: 2)
                .frame(width: pxRect.width, height: pxRect.height)
                .position(x: pxRect.midX, y: pxRect.midY)

            // Corner handles
            cornerHandle(at: CGPoint(x: pxRect.minX, y: pxRect.minY))
            cornerHandle(at: CGPoint(x: pxRect.maxX, y: pxRect.minY))
            cornerHandle(at: CGPoint(x: pxRect.minX, y: pxRect.maxY))
            cornerHandle(at: CGPoint(x: pxRect.maxX, y: pxRect.maxY))
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let start = CGPoint(
                        x: min(max(value.startLocation.x / size.width, 0), 1),
                        y: min(max(value.startLocation.y / size.height, 0), 1)
                    )
                    let current = CGPoint(
                        x: min(max(value.location.x / size.width, 0), 1),
                        y: min(max(value.location.y / size.height, 0), 1)
                    )

                    if dragStartPoint == nil {
                        dragStartPoint = start
                        moveStartRect = cropRect
                        activeCorner = hitTestCorner(normPoint: start, in: cropRect)
                    }

                    guard let baseRect = moveStartRect else { return }

                    if let corner = activeCorner {
                        cropRect = resizedRect(base: baseRect, corner: corner, to: current)
                    } else if baseRect.contains(start) {
                        let dx = current.x - start.x
                        let dy = current.y - start.y
                        let newX = min(max(baseRect.origin.x + dx, 0), 1 - baseRect.width)
                        let newY = min(max(baseRect.origin.y + dy, 0), 1 - baseRect.height)
                        cropRect = CGRect(x: newX, y: newY, width: baseRect.width, height: baseRect.height)
                    } else {
                        let minX = min(start.x, current.x)
                        let minY = min(start.y, current.y)
                        let w = max(0.06, abs(current.x - start.x))
                        let h = max(0.06, abs(current.y - start.y))
                        cropRect = CGRect(
                            x: min(minX, 1 - w),
                            y: min(minY, 1 - h),
                            width: min(w, 1),
                            height: min(h, 1)
                        )
                    }
                }
                .onEnded { _ in
                    dragStartPoint = nil
                    moveStartRect = nil
                    activeCorner = nil
                }
        )
    }

    private func cornerHandle(at point: CGPoint) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 14, height: 14)
            .overlay {
                Circle().strokeBorder(theme.accentColor, lineWidth: 2.5)
            }
            .shadow(color: .black.opacity(0.28), radius: 3, x: 0, y: 1)
            .position(point)
    }

    private func hitTestCorner(normPoint: CGPoint, in rect: CGRect) -> Corner? {
        let threshold: CGFloat = 0.065
        let corners: [(Corner, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY))
        ]
        for (corner, pt) in corners {
            if hypot(normPoint.x - pt.x, normPoint.y - pt.y) <= threshold {
                return corner
            }
        }
        return nil
    }

    private func resizedRect(base: CGRect, corner: Corner, to pt: CGPoint) -> CGRect {
        let minSize: CGFloat = 0.06
        var minX = base.minX
        var minY = base.minY
        var maxX = base.maxX
        var maxY = base.maxY

        switch corner {
        case .topLeft:
            minX = min(max(0, pt.x), maxX - minSize)
            minY = min(max(0, pt.y), maxY - minSize)
        case .topRight:
            maxX = max(min(1, pt.x), minX + minSize)
            minY = min(max(0, pt.y), maxY - minSize)
        case .bottomLeft:
            minX = min(max(0, pt.x), maxX - minSize)
            maxY = max(min(1, pt.y), minY + minSize)
        case .bottomRight:
            maxX = max(min(1, pt.x), minX + minSize)
            maxY = max(min(1, pt.y), minY + minSize)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func captureAndDismiss(cropped: Bool) {
        isExporting = true
        let targetPage = pageIndex
        let rectToCrop: CGRect? = cropped ? cropRect : nil
        Task {
            if let jpeg = await AIDocumentContextBuilder.renderPDFPageJPEG(
                fileURL: fileURL,
                pageIndex: targetPage,
                maxDimension: 1536,
                cropNormalizedRect: rectToCrop
            ) {
                let caption = cropped ? "第 \(targetPage + 1) 页框选图" : "第 \(targetPage + 1) 页整页"
                onCaptured(AIAttachedImage(jpegData: jpeg, caption: caption))
                dismiss()
            }
            isExporting = false
        }
    }

    private func aspectFitSize(aspect: CGFloat, in container: CGSize) -> CGSize {
        let safeAspect = max(0.2, min(aspect, 5.0))
        let w = min(container.width, container.height * safeAspect)
        let h = w / safeAspect
        return CGSize(width: max(1, w), height: max(1, h))
    }

    private func imageAspectRatio(from data: Data) -> CGFloat {
        #if canImport(UIKit)
        if let img = UIImage(data: data), img.size.height > 0 {
            return img.size.width / img.size.height
        }
        #elseif canImport(AppKit)
        if let img = NSImage(data: data), img.size.height > 0 {
            return img.size.width / img.size.height
        }
        #endif
        return 0.75
    }

    private func makeSwiftUIImage(from data: Data) -> Image? {
        #if canImport(UIKit)
        guard let img = UIImage(data: data) else { return nil }
        return Image(uiImage: img)
        #elseif canImport(AppKit)
        guard let img = NSImage(data: data) else { return nil }
        return Image(nsImage: img)
        #else
        return nil
        #endif
    }
}
