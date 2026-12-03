import Foundation
import CoreGraphics
import os

nonisolated struct TextFileSignature: Hashable, Sendable {
    let fileSize: Int64
    let modificationTimestampMs: Int64

    static func read(from url: URL) -> TextFileSignature? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize
        else {
            return nil
        }
        let mtimeMs = Int64(((values.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000).rounded())
        return TextFileSignature(fileSize: Int64(size), modificationTimestampMs: mtimeMs)
    }
}

nonisolated struct CachedTextContent: @unchecked Sendable {
    let bookID: UUID
    let signature: TextFileSignature?
    let nsText: NSString
    let contentHash: UInt64
    let hasReadableContent: Bool
    let chapters: [TextChapter]

    var characterCount: Int {
        nsText.length
    }
}

nonisolated struct TextPaginationCacheKey: Hashable, Sendable {
    let bookID: UUID
    let width: Int
    let height: Int
    let fontSizeTenths: Int
    let lineSpacingTenths: Int

    init(bookID: UUID, layout: TextPageLayout, style: TextLayoutStyle) {
        self.bookID = bookID
        self.width = max(1, Int(layout.size.width.rounded(.down)))
        self.height = max(1, Int(layout.size.height.rounded(.down)))
        self.fontSizeTenths = Int((style.fontSize * 10).rounded())
        self.lineSpacingTenths = Int((style.lineSpacing * 10).rounded())
    }

    var fileName: String {
        "\(bookID.uuidString)_\(width)x\(height)_f\(fontSizeTenths)_l\(lineSpacingTenths).orpg"
    }
}

nonisolated final class TextBookCache: @unchecked Sendable {
    private static let binaryMagic: UInt32 = 0x4750524F // "ORPG"
    private static let binaryVersion: UInt32 = 4
    private static let normalizedSidecarVersion = "v2"
    private static let binaryHeaderSize = 28
    private static let maxMemoryTextCount = 2
    private static let maxMemoryPaginationCount = 4
    private static let maxDiskPaginationFilesPerBook = 4

    private struct MemoryState {
        var texts: [CachedTextContent] = []
        var paginations: [MemoryPaginationEntry] = []
    }

    private struct MemoryPaginationEntry {
        let key: TextPaginationCacheKey
        let characterCount: Int
        let contentHash: UInt64
        let ranges: [NSRange]
    }

    private let normalizedTextDirectory: URL
    private let paginationDirectory: URL
    private let state = OSAllocatedUnfairLock(initialState: MemoryState())

    init(cacheRootURL: URL) {
        normalizedTextDirectory = cacheRootURL.appendingPathComponent("NormalizedText", isDirectory: true)
        paginationDirectory = cacheRootURL.appendingPathComponent("Pagination", isDirectory: true)
        let fm = FileManager.default
        try? fm.createDirectory(at: normalizedTextDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: paginationDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Text Loading & Memory/Sidecar Cache

    func cachedTextSync(bookID: UUID, sourceURL: URL) -> CachedTextContent? {
        let signature = TextFileSignature.read(from: sourceURL)
        return state.withLock { mem in
            guard let index = mem.texts.firstIndex(where: { $0.bookID == bookID }) else {
                return nil
            }
            let entry = mem.texts[index]
            if let signature, let cachedSig = entry.signature, cachedSig != signature {
                mem.texts.remove(at: index)
                return nil
            }
            if index != 0 {
                mem.texts.remove(at: index)
                mem.texts.insert(entry, at: 0)
            }
            return entry
        }
    }

    func loadText(bookID: UUID, sourceURL: URL) throws -> CachedTextContent {
        let signature = TextFileSignature.read(from: sourceURL)

        if let cached = cachedTextSync(bookID: bookID, sourceURL: sourceURL) {
            return cached
        }

        // Check normalized UTF-8 sidecar cache (for legacy non-UTF-8 or CRLF books).
        if let signature,
           let sidecarURL = normalizedSidecarURL(bookID: bookID, signature: signature),
           FileManager.default.fileExists(atPath: sidecarURL.path),
           let loaded = try? TextFileLoader.loadNormalizedUTF8(from: sidecarURL) {
            let content = makeCachedTextContent(
                bookID: bookID,
                signature: signature,
                text: loaded.text,
                hasReadableContent: loaded.hasReadableContent
            )
            storeMemoryText(content)
            return content
        }

        let loaded = try TextFileLoader.loadDocument(from: sourceURL)
        let content = makeCachedTextContent(
            bookID: bookID,
            signature: signature,
            text: loaded.text,
            hasReadableContent: loaded.hasReadableContent
        )
        storeMemoryText(content)

        // Only persist a normalized sidecar when the original file required decoding/normalization.
        if !loaded.wasAlreadyNormalizedUTF8, let signature {
            writeNormalizedSidecar(text: loaded.text, bookID: bookID, signature: signature)
        }

        return content
    }

    // MARK: - Pagination Ranges Cache (Memory + Binary Disk)

    func cachedRangesSync(
        key: TextPaginationCacheKey,
        characterCount: Int,
        contentHash: UInt64
    ) -> [NSRange]? {
        state.withLock { mem in
            guard let index = mem.paginations.firstIndex(where: { $0.key == key }) else {
                return nil
            }
            let entry = mem.paginations[index]
            guard entry.characterCount == characterCount,
                  entry.contentHash == contentHash
            else {
                mem.paginations.remove(at: index)
                return nil
            }
            if index != 0 {
                mem.paginations.remove(at: index)
                mem.paginations.insert(entry, at: 0)
            }
            return entry.ranges
        }
    }

    func loadDiskRanges(
        key: TextPaginationCacheKey,
        characterCount: Int,
        contentHash: UInt64
    ) -> [NSRange]? {
        if let memRanges = cachedRangesSync(
            key: key,
            characterCount: characterCount,
            contentHash: contentHash
        ) {
            return memRanges
        }

        let fileURL = paginationDirectory.appendingPathComponent(key.fileName, isDirectory: false)
        guard let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]),
              let ranges = Self.decodeBinaryRanges(
                data,
                expectedCharacterCount: characterCount,
                expectedContentHash: contentHash
              )
        else {
            return nil
        }

        storeMemoryRanges(
            key: key,
            characterCount: characterCount,
            contentHash: contentHash,
            ranges: ranges
        )
        return ranges
    }

    func storeRanges(
        key: TextPaginationCacheKey,
        characterCount: Int,
        contentHash: UInt64,
        ranges: [NSRange]
    ) {
        storeMemoryRanges(
            key: key,
            characterCount: characterCount,
            contentHash: contentHash,
            ranges: ranges
        )

        guard let data = Self.encodeBinaryRanges(
            ranges,
            characterCount: characterCount,
            contentHash: contentHash
        ) else {
            return
        }

        let fileURL = paginationDirectory.appendingPathComponent(key.fileName, isDirectory: false)
        try? FileManager.default.createDirectory(at: paginationDirectory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        pruneDiskPaginationFiles(for: key.bookID, keeping: key.fileName)
    }

    // MARK: - Invalidation & Cleanup

    func removeAll(for bookID: UUID) {
        state.withLock { mem in
            mem.texts.removeAll { $0.bookID == bookID }
            mem.paginations.removeAll { $0.key.bookID == bookID }
        }

        let prefix = bookID.uuidString
        let fm = FileManager.default
        for directory in [normalizedTextDirectory, paginationDirectory] {
            guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
                continue
            }
            for item in items where item.lastPathComponent.hasPrefix(prefix) {
                try? fm.removeItem(at: item)
            }
        }
    }

    // MARK: - Private Helpers

    private func makeCachedTextContent(
        bookID: UUID,
        signature: TextFileSignature?,
        text: String,
        hasReadableContent: Bool
    ) -> CachedTextContent {
        let nsText = text as NSString
        let chapters = TextChapterParser.parse(nsText: nsText)
        let hash = Self.mixChaptersFingerprint(
            base: Self.contentFingerprint(nsText),
            chapters: chapters
        )
        return CachedTextContent(
            bookID: bookID,
            signature: signature,
            nsText: nsText,
            contentHash: hash,
            hasReadableContent: hasReadableContent,
            chapters: chapters
        )
    }

    private static func mixChaptersFingerprint(base: UInt64, chapters: [TextChapter]) -> UInt64 {
        var h = base ^ UInt64(bitPattern: Int64(chapters.count))
        for chapter in chapters {
            h ^= UInt64(bitPattern: Int64(chapter.characterOffset))
            h &*= 1_099_511_628_211
        }
        return h
    }

    private func storeMemoryText(_ content: CachedTextContent) {
        state.withLock { mem in
            mem.texts.removeAll { $0.bookID == content.bookID }
            mem.texts.insert(content, at: 0)
            if mem.texts.count > Self.maxMemoryTextCount {
                mem.texts.removeLast(mem.texts.count - Self.maxMemoryTextCount)
            }
        }
    }

    private func storeMemoryRanges(
        key: TextPaginationCacheKey,
        characterCount: Int,
        contentHash: UInt64,
        ranges: [NSRange]
    ) {
        let entry = MemoryPaginationEntry(
            key: key,
            characterCount: characterCount,
            contentHash: contentHash,
            ranges: ranges
        )
        state.withLock { mem in
            mem.paginations.removeAll { $0.key == key }
            mem.paginations.insert(entry, at: 0)
            if mem.paginations.count > Self.maxMemoryPaginationCount {
                mem.paginations.removeLast(mem.paginations.count - Self.maxMemoryPaginationCount)
            }
        }
    }

    private func normalizedSidecarURL(bookID: UUID, signature: TextFileSignature) -> URL? {
        let name = "\(bookID.uuidString)_\(Self.normalizedSidecarVersion)_\(signature.fileSize)_\(signature.modificationTimestampMs).txt"
        return normalizedTextDirectory.appendingPathComponent(name, isDirectory: false)
    }

    private func writeNormalizedSidecar(text: String, bookID: UUID, signature: TextFileSignature) {
        guard let url = normalizedSidecarURL(bookID: bookID, signature: signature),
              let data = text.data(using: .utf8)
        else {
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: normalizedTextDirectory, withIntermediateDirectories: true)

        let prefix = bookID.uuidString
        if let items = try? fm.contentsOfDirectory(at: normalizedTextDirectory, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix(prefix) && item.lastPathComponent != url.lastPathComponent {
                try? fm.removeItem(at: item)
            }
        }
        try? data.write(to: url, options: .atomic)
    }

    private func pruneDiskPaginationFiles(for bookID: UUID, keeping activeFileName: String) {
        let fm = FileManager.default
        let prefix = bookID.uuidString
        guard let items = try? fm.contentsOfDirectory(
            at: paginationDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else {
            return
        }

        let bookFiles = items.filter { $0.lastPathComponent.hasPrefix(prefix) }
        guard bookFiles.count > Self.maxDiskPaginationFilesPerBook else { return }

        let sorted = bookFiles.sorted { lhs, rhs in
            if lhs.lastPathComponent == activeFileName { return true }
            if rhs.lastPathComponent == activeFileName { return false }
            let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lhsDate > rhsDate
        }

        for obsolete in sorted.dropFirst(Self.maxDiskPaginationFilesPerBook) {
            try? fm.removeItem(at: obsolete)
        }
    }

    /// Fast 64-bit FNV-1a fingerprint over length plus head, middle, and tail samples.
    static func contentFingerprint(_ nsText: NSString) -> UInt64 {
        let length = nsText.length
        var hash: UInt64 = 14695981039346656037
        let prime: UInt64 = 1099511628211

        func mix(_ value: UInt64) {
            hash ^= value
            hash &*= prime
        }

        mix(UInt64(length))
        guard length > 0 else { return hash }

        let sampleSize = 512
        let offsets: [Int]
        if length <= sampleSize * 3 {
            offsets = [0]
        } else {
            offsets = [0, (length - sampleSize) / 2, length - sampleSize]
        }

        var buffer = [unichar](repeating: 0, count: min(length, sampleSize))
        for start in offsets {
            let count = min(length - start, buffer.count)
            guard count > 0 else { continue }
            nsText.getCharacters(&buffer, range: NSRange(location: start, length: count))
            for i in 0..<count {
                mix(UInt64(buffer[i]))
            }
        }
        return hash
    }

    // MARK: - Binary Encoding

    private static func encodeBinaryRanges(
        _ ranges: [NSRange],
        characterCount: Int,
        contentHash: UInt64
    ) -> Data? {
        guard ranges.count <= Int(UInt32.max),
              characterCount >= 0
        else {
            return nil
        }

        var data = Data()
        data.reserveCapacity(binaryHeaderSize + ranges.count * 8)

        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendLE(binaryMagic)
        appendLE(binaryVersion)
        appendLE(UInt64(characterCount))
        appendLE(contentHash)
        appendLE(UInt32(ranges.count))

        for range in ranges {
            guard range.location >= 0,
                  range.length >= 0,
                  range.location <= Int(UInt32.max),
                  range.length <= Int(UInt32.max)
            else {
                return nil
            }
            appendLE(UInt32(range.location))
            appendLE(UInt32(range.length))
        }

        return data
    }

    private static func decodeBinaryRanges(
        _ data: Data,
        expectedCharacterCount: Int,
        expectedContentHash: UInt64
    ) -> [NSRange]? {
        guard data.count >= binaryHeaderSize else { return nil }

        return data.withUnsafeBytes { rawBuffer -> [NSRange]? in
            guard let base = rawBuffer.baseAddress else { return nil }

            func readU32(at offset: Int) -> UInt32 {
                var value: UInt32 = 0
                memcpy(&value, base.advanced(by: offset), 4)
                return UInt32(littleEndian: value)
            }

            func readU64(at offset: Int) -> UInt64 {
                var value: UInt64 = 0
                memcpy(&value, base.advanced(by: offset), 8)
                return UInt64(littleEndian: value)
            }

            let magic = readU32(at: 0)
            let version = readU32(at: 4)
            let charCount = readU64(at: 8)
            let hash = readU64(at: 16)
            let rangeCount = Int(readU32(at: 24))

            guard magic == binaryMagic,
                  version == binaryVersion,
                  charCount == UInt64(expectedCharacterCount),
                  hash == expectedContentHash,
                  rangeCount > 0,
                  data.count == binaryHeaderSize + rangeCount * 8
            else {
                return nil
            }

            var ranges: [NSRange] = []
            ranges.reserveCapacity(rangeCount)
            var offset = binaryHeaderSize
            for _ in 0..<rangeCount {
                let loc = Int(readU32(at: offset))
                let len = Int(readU32(at: offset + 4))
                guard loc >= 0, len >= 0, loc + len <= expectedCharacterCount else {
                    return nil
                }
                ranges.append(NSRange(location: loc, length: len))
                offset += 8
            }
            return ranges
        }
    }
}
