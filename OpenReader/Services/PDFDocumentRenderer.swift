import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum PDFLoadingError: LocalizedError {
    case unreadable
    case locked
    case noPages

    var errorDescription: String? {
        switch self {
        case .unreadable: L10n.tr("无法读取这个 PDF 文件。")
        case .locked: L10n.tr("这份 PDF 已加密，暂不支持阅读。")
        case .noPages: L10n.tr("这份 PDF 没有可显示的页面。")
        }
    }
}

actor PDFDocumentRenderer {
    private final class ImageBox {
        let image: CGImage

        init(_ image: CGImage) {
            self.image = image
        }
    }

    nonisolated let pageSizes: [CGSize]

    private let document: CGPDFDocument
    // NSCache is documented thread-safe; marking nonisolated(unsafe) lets PDFPageView
    // synchronously read already-rendered pages on Frame 0 to prevent any page-turn flash.
    private nonisolated(unsafe) let cache = NSCache<NSString, ImageBox>()

    init(url: URL) throws {
        guard let document = CGPDFDocument(url as CFURL) else {
            throw PDFLoadingError.unreadable
        }
        guard document.isUnlocked else {
            throw PDFLoadingError.locked
        }
        guard document.numberOfPages > 0 else {
            throw PDFLoadingError.noPages
        }

        var sizes: [CGSize] = []
        sizes.reserveCapacity(document.numberOfPages)
        for pageIndex in 1...document.numberOfPages {
            guard let page = document.page(at: pageIndex) else {
                sizes.append(CGSize(width: 612, height: 792))
                continue
            }
            var box = page.getBoxRect(.cropBox)
            if box.width <= 1 || box.height <= 1 {
                box = page.getBoxRect(.mediaBox)
            }
            var size = box.size
            if size.width <= 1 || size.height <= 1 {
                size = CGSize(width: 612, height: 792)
            }
            let normalizedRotation = ((page.rotationAngle % 360) + 360) % 360
            if normalizedRotation == 90 || normalizedRotation == 270 {
                size = CGSize(width: size.height, height: size.width)
            }
            sizes.append(size)
        }

        self.document = document
        pageSizes = sizes
        cache.countLimit = 10
        cache.totalCostLimit = 160 * 1024 * 1024
    }

    nonisolated func cachedImage(at index: Int, maxPixelWidth: Int, maxPixelHeight: Int) -> CGImage? {
        guard pageSizes.indices.contains(index) else { return nil }
        let pageSize = pageSizes[index]
        let pixelScale = min(
            CGFloat(max(1, maxPixelWidth)) / pageSize.width,
            CGFloat(max(1, maxPixelHeight)) / pageSize.height
        )
        let pixelWidth = max(1, Int((pageSize.width * pixelScale).rounded(.down)))
        let pixelHeight = max(1, Int((pageSize.height * pixelScale).rounded(.down)))
        let cacheKey = "\(index)-\(pixelWidth)x\(pixelHeight)" as NSString
        return cache.object(forKey: cacheKey)?.image
    }

    func image(at index: Int, maxPixelWidth: Int, maxPixelHeight: Int) -> CGImage? {
        guard pageSizes.indices.contains(index),
              let page = document.page(at: index + 1)
        else {
            return nil
        }

        let pageSize = pageSizes[index]
        let pixelScale = min(
            CGFloat(max(1, maxPixelWidth)) / pageSize.width,
            CGFloat(max(1, maxPixelHeight)) / pageSize.height
        )
        let pixelWidth = max(1, Int((pageSize.width * pixelScale).rounded(.down)))
        let pixelHeight = max(1, Int((pageSize.height * pixelScale).rounded(.down)))
        let cacheKey = "\(index)-\(pixelWidth)x\(pixelHeight)" as NSString

        if let cached = cache.object(forKey: cacheKey) {
            return cached.image
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.interpolationQuality = .high
        context.saveGState()

        let scaleX = CGFloat(pixelWidth) / pageSize.width
        let scaleY = CGFloat(pixelHeight) / pageSize.height
        context.scaleBy(x: scaleX, y: scaleY)

        let pageRect = CGRect(origin: .zero, size: pageSize)
        let transform = page.getDrawingTransform(
            .cropBox,
            rect: pageRect,
            rotate: 0,
            preserveAspectRatio: true
        )
        context.concatenate(transform)
        context.drawPDFPage(page)
        context.restoreGState()

        guard let image = context.makeImage() else { return nil }
        let cost = pixelWidth * pixelHeight * 4
        cache.setObject(ImageBox(image), forKey: cacheKey, cost: cost)
        return image
    }

    /// Renders a high-DPI vector crop directly from the PDF page for notebook screenshots.
    /// `normalizedRect` uses top-left normalized coordinates (`0...1` for x, y, width, height).
    func croppedImage(
        at index: Int,
        normalizedRect: CGRect,
        maxOutputPixels: Int = 2200
    ) -> CGImage? {
        guard pageSizes.indices.contains(index),
              let page = document.page(at: index + 1)
        else {
            return nil
        }

        let clampedX = min(max(normalizedRect.origin.x, 0), 0.99)
        let clampedY = min(max(normalizedRect.origin.y, 0), 0.99)
        let clampedW = min(max(normalizedRect.size.width, 0.01), 1.0 - clampedX)
        let clampedH = min(max(normalizedRect.size.height, 0.01), 1.0 - clampedY)

        let pageSize = pageSizes[index]
        let cropPtW = pageSize.width * clampedW
        let cropPtH = pageSize.height * clampedH
        guard cropPtW > 1, cropPtH > 1 else { return nil }

        let vectorScale = min(3.5, CGFloat(maxOutputPixels) / max(cropPtW, cropPtH))
        let outW = max(1, Int((cropPtW * vectorScale).rounded()))
        let outH = max(1, Int((cropPtH * vectorScale).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        context.interpolationQuality = .high
        context.saveGState()

        // CoreGraphics origin is bottom-left; translate so the selected top-left region fills `(0, 0, outW, outH)`.
        let cropLeftPt = pageSize.width * clampedX
        let cropBottomPt = pageSize.height * (1.0 - clampedY - clampedH)
        context.scaleBy(x: CGFloat(outW) / cropPtW, y: CGFloat(outH) / cropPtH)
        context.translateBy(x: -cropLeftPt, y: -cropBottomPt)

        let pageRect = CGRect(origin: .zero, size: pageSize)
        let transform = page.getDrawingTransform(
            .cropBox,
            rect: pageRect,
            rotate: 0,
            preserveAspectRatio: true
        )
        context.concatenate(transform)
        context.drawPDFPage(page)
        context.restoreGState()

        return context.makeImage()
    }

    nonisolated static func writeCover(from pdfURL: URL, to destinationURL: URL) async {
        let renderer = await Task.detached(priority: .utility) {
            try? PDFDocumentRenderer(url: pdfURL)
        }.value

        guard let renderer,
              let image = await renderer.image(
                at: 0,
                maxPixelWidth: 900,
                maxPixelHeight: 1200
              )
        else {
            return
        }

        let type = UTType.jpeg.identifier as CFString
        let options = [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary
        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            type,
            1,
            nil
        ) else {
            return
        }
        CGImageDestinationAddImage(destination, image, options)
        CGImageDestinationFinalize(destination)
    }
}
