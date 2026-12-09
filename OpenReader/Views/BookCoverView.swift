import SwiftUI

struct BookCoverView: View {
    let book: ReaderBook
    let coverURL: URL?

    @State private var coverImage: PlatformImage?

    private var palette: CoverPalette {
        CoverPalette.palette(for: book.id)
    }

    var body: some View {
        // Use a fixed 0.72 aspect-ratio base frame and render the cover inside `.overlay`
        // so high-resolution PDF cover images (`.scaledToFill()`) NEVER expand the card
        // beyond the exact same cover dimensions as TXT books, notebooks, and RSS cards.
        Color.clear
            .aspectRatio(0.72, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(palette.startColor)
            .overlay {
                ZStack {
                    GeneratedBookCover(book: book, palette: palette)

                    if let coverImage {
                        coverImageElement(coverImage)
                            .scaledToFill()
                            .transition(.opacity)
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.7)
        }
        .overlay(alignment: .topTrailing) {
            Text(book.format.title)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.26), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.6)
                }
                .padding(10)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(0.08), .clear, .black.opacity(0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 9)
        .task(id: book.id) {
            guard let coverURL else { return }
            #if canImport(UIKit)
            if let image = UIImage(contentsOfFile: coverURL.path) {
                withAnimation(.easeOut(duration: 0.25)) {
                    coverImage = image
                }
            }
            #elseif canImport(AppKit)
            if let image = NSImage(contentsOf: coverURL) {
                withAnimation(.easeOut(duration: 0.25)) {
                    coverImage = image
                }
            }
            #endif
        }
    }

    @ViewBuilder
    private func coverImageElement(_ image: PlatformImage) -> some View {
        #if canImport(UIKit)
        Image(uiImage: image)
            .resizable()
        #elseif canImport(AppKit)
        Image(nsImage: image)
            .resizable()
        #endif
    }
}

private struct GeneratedBookCover: View {
    let book: ReaderBook
    let palette: CoverPalette

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height

            ZStack {
                LinearGradient(
                    colors: [palette.startColor, palette.endColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .stroke(.white.opacity(0.10), lineWidth: 1)
                    .frame(width: width * 1.1)
                    .offset(x: width * 0.42, y: -height * 0.28)

                Circle()
                    .stroke(.white.opacity(0.07), lineWidth: 1)
                    .frame(width: width * 0.76)
                    .offset(x: width * 0.42, y: -height * 0.28)

                Circle()
                    .fill(.white.opacity(0.055))
                    .frame(width: width * 0.42)
                    .offset(x: -width * 0.32, y: height * 0.38)

                LinearGradient(
                    colors: [.black.opacity(0.18), .clear, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: width * 0.26)
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 0) {
                    Text(book.title)
                        .font(.system(
                            size: max(17, width * 0.135),
                            weight: .medium,
                            design: .serif
                        ))
                        .foregroundStyle(Color(hex: 0xFFF8EC))
                        .lineSpacing(2)
                        .lineLimit(4)
                        .minimumScaleFactor(0.56)
                        .multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.16), radius: 1, x: 0, y: 1)

                    Spacer(minLength: 8)

                    Rectangle()
                        .fill(.white.opacity(0.34))
                        .frame(width: max(20, width * 0.18), height: 1)

                    Spacer()
                        .frame(height: 10)

                    Text("OPENREADER")
                        .font(.system(size: max(6, width * 0.046), weight: .semibold, design: .rounded))
                        .tracking(1.7)
                        .foregroundStyle(.white.opacity(0.62))
                }
                .padding(.horizontal, max(13, width * 0.11))
                .padding(.vertical, max(16, height * 0.095))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(.black.opacity(0.10))
                    .frame(width: 5)
                    .padding(.vertical, 8)
                    .padding(.leading, 1)
            }
        }
    }
}

private struct CoverPalette {
    let start: RGB
    let end: RGB

    var startColor: Color { start.color() }
    var endColor: Color { end.color() }

    static let options: [CoverPalette] = [
        CoverPalette(start: RGB(0xA96243), end: RGB(0x69392C)),
        CoverPalette(start: RGB(0x526A7A), end: RGB(0x2C3E4B)),
        CoverPalette(start: RGB(0x747C58), end: RGB(0x424A32)),
        CoverPalette(start: RGB(0x7C5968), end: RGB(0x4B313D)),
        CoverPalette(start: RGB(0xA78346), end: RGB(0x6D5227)),
        CoverPalette(start: RGB(0x5C6964), end: RGB(0x333E3B))
    ]

    static func palette(for id: UUID) -> CoverPalette {
        var hash: UInt64 = 1469598103934665603
        for byte in id.uuidString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return options[Int(hash % UInt64(options.count))]
    }
}
