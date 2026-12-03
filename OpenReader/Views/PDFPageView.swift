import SwiftUI

struct PDFPageView: View {
    let bookID: UUID
    let renderer: PDFDocumentRenderer
    let pageIndex: Int
    let canonicalPageSize: CGSize
    let displaySize: CGSize
    var renderZoomScale: CGFloat = 1.0
    var annotations: [PDFAnnotationItem] = []
    var activeSelection: PDFActiveSelection? = nil
    var focusedAnnotationID: UUID? = nil
    var searchHighlightRects: [NormalizedRect] = []
    var activeSearchRects: [NormalizedRect] = []
    var accentColor: Color = .accentColor
    var drawingStore: PDFDrawingStore? = nil
    var showStaticHandwriting: Bool = true

    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?
    @State private var loadedPageIndex: Int?
    @State private var didFail = false

    private var pixelTarget: PixelTarget {
        let points = displaySize
        guard points.width > 1, points.height > 1 else {
            return PixelTarget(width: 1, height: 1)
        }
        let zoomFactor = min(max(renderZoomScale, 1.0), 4.0)
        let scale = min(
            displayScale * zoomFactor,
            4200 / max(points.width, 1),
            5400 / max(points.height, 1)
        )
        return PixelTarget(
            width: max(1, Int((points.width * scale).rounded())),
            height: max(1, Int((points.height * scale).rounded()))
        )
    }

    var body: some View {
        let target = pixelTarget
        let displayedImage = (loadedPageIndex == pageIndex ? image : nil)
            ?? renderer.cachedImage(
                at: pageIndex,
                maxPixelWidth: target.width,
                maxPixelHeight: target.height
            )

        ZStack {
            Color.white

            if let displayedImage {
                Image(decorative: displayedImage, scale: 1, orientation: .up)
                    .resizable()
                    .interpolation(.high)
            } else if didFail {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Color.black.opacity(0.25))
            } else {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.black.opacity(0.35))
            }

            // Saved PDF text highlights, underlines, search matches, and active selection overlay.
            if !annotations.isEmpty || activeSelection != nil || !searchHighlightRects.isEmpty || !activeSearchRects.isEmpty {
                pdfAnnotationsOverlay
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(Color.black.opacity(0.07), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.22), radius: 24, x: 0, y: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PDF 第 \(pageIndex + 1) 页")
        .task(id: RenderKey(pageIndex: pageIndex, pixel: target)) {
            if let hit = renderer.cachedImage(
                at: pageIndex,
                maxPixelWidth: target.width,
                maxPixelHeight: target.height
            ) {
                image = hit
                loadedPageIndex = pageIndex
                didFail = false
                return
            }
            if loadedPageIndex != pageIndex {
                image = nil
            }
            didFail = false
            let rendered = await renderer.image(
                at: pageIndex,
                maxPixelWidth: target.width,
                maxPixelHeight: target.height
            )
            guard !Task.isCancelled else { return }
            if let rendered {
                image = rendered
                loadedPageIndex = pageIndex
                didFail = false
            } else if loadedPageIndex != pageIndex {
                didFail = true
            }
        }
    }

    private var pdfAnnotationsOverlay: some View {
        Canvas { context, size in
            for item in annotations {
                let isFocused = (item.id == focusedAnnotationID)
                let viewRects = item.rects.map { $0.rect(in: size) }
                guard !viewRects.isEmpty else { continue }

                switch item.style {
                case .highlight:
                    let fillColor = item.color.swatchColor.opacity(0.32)
                    for rect in viewRects {
                        let padded = rect.insetBy(dx: -1.5, dy: -1.0)
                        let path = Path(roundedRect: padded, cornerRadius: 2.5)
                        context.fill(path, with: .color(fillColor))
                        if isFocused {
                            context.stroke(path, with: .color(item.color.swatchColor.opacity(0.9)), lineWidth: 1.2)
                        }
                    }
                case .underline:
                    if isFocused {
                        for rect in viewRects {
                            let path = Path(roundedRect: rect.insetBy(dx: -1, dy: -0.5), cornerRadius: 2.5)
                            context.fill(path, with: .color(item.color.swatchColor.opacity(0.24)))
                        }
                    }
                    let strokeColor = item.color.swatchColor.opacity(0.90)
                    for rect in viewRects {
                        var line = Path()
                        let y = rect.maxY + 1.0
                        line.move(to: CGPoint(x: rect.minX, y: y))
                        line.addLine(to: CGPoint(x: rect.maxX, y: y))
                        context.stroke(
                            line,
                            with: .color(strokeColor),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )
                    }
                }

                if item.hasNote, let last = viewRects.last {
                    let r: CGFloat = 2.8
                    let cx = min(size.width - r, last.maxX + 3.5)
                    let cy = max(r, last.minY + 3.5)
                    let dot = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                    context.fill(dot, with: .color(item.color.swatchColor.opacity(0.95)))
                }
            }

            if !searchHighlightRects.isEmpty {
                let matchFill = Color(hex: 0xF5B82E).opacity(0.34)
                for normRect in searchHighlightRects {
                    let rect = normRect.rect(in: size).insetBy(dx: -1.5, dy: -1.0)
                    let path = Path(roundedRect: rect, cornerRadius: 2.5)
                    context.fill(path, with: .color(matchFill))
                }
            }

            if !activeSearchRects.isEmpty {
                let activeFill = Color(hex: 0xE67E22).opacity(0.42)
                let activeStroke = Color(hex: 0xD35400).opacity(0.92)
                for normRect in activeSearchRects {
                    let rect = normRect.rect(in: size).insetBy(dx: -2.0, dy: -1.2)
                    let path = Path(roundedRect: rect, cornerRadius: 3.0)
                    context.fill(path, with: .color(activeFill))
                    context.stroke(path, with: .color(activeStroke), lineWidth: 1.4)
                }
            }

            if let selection = activeSelection, selection.pageIndex == pageIndex {
                for normRect in selection.rects {
                    let rect = normRect.rect(in: size).insetBy(dx: -1, dy: -0.8)
                    let path = Path(roundedRect: rect, cornerRadius: 2.5)
                    context.fill(path, with: .color(accentColor.opacity(0.26)))
                }
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .allowsHitTesting(false)
    }

    private struct PixelTarget: Hashable {
        let width: Int
        let height: Int
    }

    private struct RenderKey: Hashable {
        let pageIndex: Int
        let pixel: PixelTarget
    }
}

enum PageGeometry {
    static func fittedSize(aspectRatio: CGFloat, in available: CGSize) -> CGSize {
        guard available.width > 1, available.height > 1 else { return .zero }
        let safeAspect = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 0.707
        let availableAspect = available.width / available.height
        if availableAspect > safeAspect {
            return CGSize(width: available.height * safeAspect, height: available.height)
        } else {
            return CGSize(width: available.width, height: available.width / safeAspect)
        }
    }
}
