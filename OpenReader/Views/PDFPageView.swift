import SwiftUI

struct PDFPageView: View {
    let renderer: PDFDocumentRenderer
    let pageIndex: Int
    let displaySize: CGSize

    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?
    @State private var didFail = false

    private var pixelTarget: PixelTarget {
        let points = displaySize
        guard points.width > 1, points.height > 1 else {
            return PixelTarget(width: 1, height: 1)
        }
        let scale = min(
            displayScale,
            2800 / max(points.width, 1),
            3400 / max(points.height, 1)
        )
        return PixelTarget(
            width: max(1, Int((points.width * scale).rounded())),
            height: max(1, Int((points.height * scale).rounded()))
        )
    }

    var body: some View {
        ZStack {
            Color.white

            if let image {
                Image(decorative: image, scale: 1, orientation: .up)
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
        .task(id: RenderKey(pageIndex: pageIndex, pixel: pixelTarget)) {
            image = nil
            didFail = false
            let rendered = await renderer.image(
                at: pageIndex,
                maxPixelWidth: pixelTarget.width,
                maxPixelHeight: pixelTarget.height
            )
            guard !Task.isCancelled else { return }
            image = rendered
            didFail = rendered == nil
        }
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
