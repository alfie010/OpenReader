import Foundation

nonisolated struct LoadedTextDocument: Sendable {
    let text: String
    let hasReadableContent: Bool
    let wasAlreadyNormalizedUTF8: Bool
}

enum TextFileLoader {
    nonisolated static func load(from url: URL) throws -> String {
        try loadDocument(from: url).text
    }

    nonisolated static func loadDocument(from url: URL) throws -> LoadedTextDocument {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard !data.isEmpty else { throw LibraryError.emptyDocument }
        return try decodeAndNormalize(data)
    }

    nonisolated static func loadNormalizedUTF8(from url: URL) throws -> LoadedTextDocument? {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return LoadedTextDocument(
            text: text,
            hasReadableContent: containsNonWhitespace(text),
            wasAlreadyNormalizedUTF8: true
        )
    }

    nonisolated static func decodeAndNormalize(_ data: Data) throws -> LoadedTextDocument {
        guard !data.isEmpty else { throw LibraryError.emptyDocument }

        // Fast path: clean UTF-8 without BOM, CR, NUL, or leading/trailing newlines.
        if !hasBOM(data),
           isCleanNormalizedUTF8Bytes(data),
           let utf8 = String(data: data, encoding: .utf8) {
            let (repaired, didRepair) = repairSpuriousAsciiLineBreaks(utf8)
            return LoadedTextDocument(
                text: repaired,
                hasReadableContent: containsNonWhitespace(repaired),
                wasAlreadyNormalizedUTF8: !didRepair
            )
        }

        let decoded: String
        if let bomString = decodeUsingBOM(data) {
            decoded = bomString
        } else if let utf8 = String(data: data, encoding: .utf8) {
            decoded = utf8
        } else if let detected = detectAndDecode(data) {
            decoded = detected
        } else if let gb18030 = String(data: data, encoding: Self.gb18030) {
            decoded = gb18030
        } else if let big5 = String(data: data, encoding: Self.big5) {
            decoded = big5
        } else {
            throw TextLoadingError.unsupportedEncoding
        }

        let normalized = normalize(decoded)
        let (repaired, _) = repairSpuriousAsciiLineBreaks(normalized)
        guard !repaired.isEmpty else { throw LibraryError.emptyDocument }
        return LoadedTextDocument(
            text: repaired,
            hasReadableContent: containsNonWhitespace(repaired),
            wasAlreadyNormalizedUTF8: false
        )
    }

    /// Repairs spurious hard `\n` line breaks commonly injected before/after ASCII letters
    /// and digits by TXT scrapers/PDF converters (e.g. `一位CIA\n的情报官员`, `To\nbe\nor\nnot\nto\nbe`,
    /// `将\n2005年定为`, `很简陋的\nTURBO\nC\n编的程序在\n286\n机上`), while leaving chapter headings,
    /// blank lines, metadata, and real paragraphs untouched.
    nonisolated static func repairSpuriousAsciiLineBreaks(_ text: String) -> (String, Bool) {
        // Quick scan: if no newline is adjacent to an ASCII letter/digit, skip allocating entirely.
        let utf8Bytes = Array(text.utf8)
        let byteCount = utf8Bytes.count
        var hasCandidate = false
        var idx = 0
        while idx < byteCount {
            if utf8Bytes[idx] == 0x0A {
                let prevIsAsciiAlnum = idx > 0 && isAsciiAlnum(utf8Bytes[idx - 1])
                let nextIsAsciiAlnum = (idx + 1) < byteCount && isAsciiAlnum(utf8Bytes[idx + 1])
                if prevIsAsciiAlnum || nextIsAsciiAlnum {
                    hasCandidate = true
                    break
                }
            }
            idx += 1
        }
        guard hasCandidate else { return (text, false) }

        let rawLines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard rawLines.count > 1 else { return (text, false) }

        var mergedLines: [String] = []
        mergedLines.reserveCapacity(rawLines.count)
        var didChange = false
        var activeLineWasMerged = false

        for rawSub in rawLines {
            let line = String(rawSub)
            guard let prev = mergedLines.last else {
                mergedLines.append(line)
                activeLineWasMerged = false
                continue
            }

            if let joiner = spuriousAsciiBreakJoiner(
                previous: prev,
                next: line,
                previousWasMerged: activeLineWasMerged
            ) {
                mergedLines[mergedLines.count - 1] = prev + joiner + line.trimmingCharacters(in: .whitespaces)
                didChange = true
                activeLineWasMerged = true
            } else {
                mergedLines.append(line)
                activeLineWasMerged = false
            }
        }

        guard didChange else { return (text, false) }
        return (mergedLines.joined(separator: "\n"), true)
    }

    private nonisolated static func spuriousAsciiBreakJoiner(
        previous: String,
        next: String,
        previousWasMerged: Bool
    ) -> String? {
        let prevTrimmed = previous.trimmingCharacters(in: .whitespaces)
        let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
        guard !prevTrimmed.isEmpty, !nextTrimmed.isEmpty else { return nil }

        // Never merge indented new paragraphs or lines starting with opening dialogue quotes.
        if next.hasPrefix("  ") || next.hasPrefix("\u{3000}") || next.hasPrefix("\t") {
            return nil
        }
        guard let prevLast = prevTrimmed.last, let nextFirst = nextTrimmed.first else {
            return nil
        }
        if nextFirst == "“" || nextFirst == "「" || nextFirst == "『" {
            return nil
        }

        // Never merge chapter headings, dividers, or metadata lines ("书名：...", "章节数：179").
        if TextChapterParser.isLikelyHeadingLine(prevTrimmed) ||
           TextChapterParser.isLikelyHeadingLine(nextTrimmed) ||
           isMetadataLine(prevTrimmed) ||
           isMetadataLine(nextTrimmed) ||
           isURLOrDateLine(prevTrimmed) ||
           isURLOrDateLine(nextTrimmed) {
            return nil
        }

        // Never merge if previous line ended a complete sentence or clause colon.
        if isHardParagraphEnding(prevLast) {
            return nil
        }

        let prevEndsAscii = prevLast.isASCII && (prevLast.isLetter || prevLast.isNumber)
        let nextStartsAscii = nextFirst.isASCII && (nextFirst.isLetter || nextFirst.isNumber)

        // Case 1: ASCII word/number followed by another ASCII word/number ("To\nbe", "TURBO\nC")
        if prevEndsAscii && nextStartsAscii {
            // Avoid merging standalone numbered list items like "1. ..." / "2) ..."
            if isNumberedListItem(nextTrimmed) {
                return nil
            }
            return " "
        }

        // Case 2: ASCII word/number followed by CJK or closing punctuation ("CIA\n的", "2004\n年", "286\n机上")
        if prevEndsAscii && (isCJK(nextFirst) || isClosingPunctuation(nextFirst)) {
            return ""
        }

        // Case 3: Mid-sentence CJK / opening punctuation followed by ASCII word/number ("将\n2005年", "新落成的\nCCTV")
        if (isCJK(prevLast) || isOpeningOrMidPunctuation(prevLast)) && nextStartsAscii {
            if isNumberedListItem(nextTrimmed) {
                return nil
            }
            // Guard against short standalone titles (e.g. "红岸基地原址\n1989.03.21" or "647号宇宙时间线"):
            // require previous line to look like a real body line or active merged fragment.
            guard prevTrimmed.count >= 10 || previousWasMerged else {
                return nil
            }
            return ""
        }

        return nil
    }

    private nonisolated static func isAsciiAlnum(_ byte: UInt8) -> Bool {
        (byte >= 0x30 && byte <= 0x39) ||
        (byte >= 0x41 && byte <= 0x5A) ||
        (byte >= 0x61 && byte <= 0x7A)
    }

    private nonisolated static func isCJK(_ char: Character) -> Bool {
        guard let scalar = char.unicodeScalars.first else { return false }
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
    }

    private nonisolated static func isHardParagraphEnding(_ char: Character) -> Bool {
        switch char {
        case "。", "！", "？", "…", "”", "’", "」", "』", "：", ":", ".", "!", "?":
            return true
        default:
            return false
        }
    }

    private nonisolated static func isClosingPunctuation(_ char: Character) -> Bool {
        switch char {
        case "，", "。", "！", "？", "、", "；", "：", "”", "’", "）", "】", "》", ")", "]", ",", ".", "!", "?":
            return true
        default:
            return false
        }
    }

    private nonisolated static func isOpeningOrMidPunctuation(_ char: Character) -> Bool {
        switch char {
        case "，", "、", "（", "【", "《", "“", "‘", "「", "(", "[":
            return true
        default:
            return false
        }
    }

    private nonisolated static func isMetadataLine(_ line: String) -> Bool {
        guard line.count <= 40 else { return false }
        if let colonIndex = line.firstIndex(where: { $0 == "：" || $0 == ":" }) {
            let prefixCount = line.distance(from: line.startIndex, to: colonIndex)
            if prefixCount >= 1 && prefixCount <= 6 {
                return true
            }
        }
        return false
    }

    private nonisolated static func isURLOrDateLine(_ line: String) -> Bool {
        if line.contains("http://") || line.contains("https://") || line.contains("www.") {
            return true
        }
        let hasDateSeparator = line.contains(".") || line.contains("-") || line.contains("/") || line.contains("～") || line.contains("~")
        if hasDateSeparator,
           line.count <= 16,
           line.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" || $0 == "/" || $0 == "～" || $0 == "~" || $0 == "(" || $0 == ")" }) {
            return true
        }
        return false
    }

    private nonisolated static func isNumberedListItem(_ line: String) -> Bool {
        var sawDigit = false
        for ch in line.prefix(5) {
            if ch.isNumber {
                sawDigit = true
            } else if sawDigit && (ch == "." || ch == "、" || ch == ")" || ch == "）") {
                return true
            } else {
                return false
            }
        }
        return false
    }

    /// Scans UTF-8 bytes in a single pass to see if any normalization is needed.
    /// Returns false if the data contains `\r` (0x0D), `\0` (0x00), UTF-8 BOM/FEFF
    /// (0xEF 0xBB 0xBF), or leading/trailing newline characters.
    private nonisolated static func isCleanNormalizedUTF8Bytes(_ data: Data) -> Bool {
        data.withUnsafeBytes { rawBuffer -> Bool in
            guard let bytes = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return false
            }
            let count = rawBuffer.count
            guard count > 0 else { return false }

            // Check leading/trailing ASCII newlines and non-ASCII Unicode newlines
            // (U+0085 NEL, U+2028/U+2029 line/paragraph separators).
            let first = bytes[0]
            let last = bytes[count - 1]
            if first == 0x0A || first == 0x0B || first == 0x0C || first == 0x0D ||
               last == 0x0A || last == 0x0B || last == 0x0C || last == 0x0D {
                return false
            }
            if count >= 2 {
                // U+0085 in UTF-8 is 0xC2 0x85
                if (bytes[0] == 0xC2 && bytes[1] == 0x85) ||
                   (bytes[count - 2] == 0xC2 && bytes[count - 1] == 0x85) {
                    return false
                }
            }
            if count >= 3 {
                // U+2028 / U+2029 in UTF-8 is 0xE2 0x80 0xA8 / 0xA9
                if (bytes[0] == 0xE2 && bytes[1] == 0x80 && (bytes[2] == 0xA8 || bytes[2] == 0xA9)) ||
                   (bytes[count - 3] == 0xE2 && bytes[count - 2] == 0x80 && (bytes[count - 1] == 0xA8 || bytes[count - 1] == 0xA9)) {
                    return false
                }
            }

            var i = 0
            while i < count {
                let b = bytes[i]
                if b == 0x0D || b == 0x00 {
                    return false
                }
                if b == 0xEF, i + 2 < count, bytes[i + 1] == 0xBB, bytes[i + 2] == 0xBF {
                    return false
                }
                i += 1
            }
            return true
        }
    }

    private nonisolated static func hasBOM(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return true }
        if bytes.starts(with: [0xFF, 0xFE]) { return true }
        if bytes.starts(with: [0xFE, 0xFF]) { return true }
        if bytes.starts(with: [0x00, 0x00, 0xFE, 0xFF]) { return true }
        return false
    }

    private nonisolated static func containsNonWhitespace(_ string: String) -> Bool {
        for scalar in string.unicodeScalars {
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                return true
            }
        }
        return false
    }

    private nonisolated static func decodeUsingBOM(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(4))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if bytes.starts(with: [0xFF, 0xFE, 0x00, 0x00]) {
            return String(data: data.dropFirst(4), encoding: .utf32LittleEndian)
        }
        if bytes.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            return String(data: data.dropFirst(4), encoding: .utf32BigEndian)
        }
        if bytes.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if bytes.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        return nil
    }

    private nonisolated static func detectAndDecode(_ data: Data) -> String? {
        var convertedString: NSString?
        var usedLossyConversion: ObjCBool = false
        let rawEncoding = NSString.stringEncoding(
            for: data,
            encodingOptions: nil,
            convertedString: &convertedString,
            usedLossyConversion: &usedLossyConversion
        )
        guard rawEncoding != 0,
              !usedLossyConversion.boolValue,
              let convertedString
        else {
            return nil
        }
        return convertedString as String
    }

    private nonisolated static func normalize(_ string: String) -> String {
        // Single-pass UTF-8 normalization avoids 4 full-book string copies.
        var output: [UInt8] = []
        output.reserveCapacity(string.utf8.count)

        var needsScan = false
        for byte in string.utf8 {
            if byte == 0x0D || byte == 0x00 || byte == 0xEF {
                needsScan = true
                break
            }
        }

        let cleaned: String
        if !needsScan {
            cleaned = string
        } else {
            let utf8 = Array(string.utf8)
            let count = utf8.count
            var i = 0
            while i < count {
                let b = utf8[i]
                if b == 0x0D { // \r or \r\n -> \n
                    output.append(0x0A)
                    if i + 1 < count && utf8[i + 1] == 0x0A {
                        i += 2
                    } else {
                        i += 1
                    }
                } else if b == 0x00 { // NUL
                    i += 1
                } else if b == 0xEF, i + 2 < count, utf8[i + 1] == 0xBB, utf8[i + 2] == 0xBF { // U+FEFF
                    i += 3
                } else {
                    output.append(b)
                    i += 1
                }
            }
            cleaned = String(decoding: output, as: UTF8.self)
        }

        return trimNewlines(cleaned)
    }

    private nonisolated static func trimNewlines(_ string: String) -> String {
        let scalars = string.unicodeScalars
        guard let first = scalars.firstIndex(where: { !CharacterSet.newlines.contains($0) }),
              let last = scalars.lastIndex(where: { !CharacterSet.newlines.contains($0) })
        else {
            return ""
        }
        if first == scalars.startIndex && scalars.index(after: last) == scalars.endIndex {
            return string
        }
        return String(scalars[first...last])
    }

    private nonisolated static var gb18030: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
    }

    private nonisolated static var big5: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5.rawValue)
            )
        )
    }
}

enum TextLoadingError: LocalizedError {
    case unsupportedEncoding

    var errorDescription: String? {
        switch self {
        case .unsupportedEncoding:
            L10n.tr("无法识别这个文本文件的编码。请将文件另存为 UTF-8 后重试。")
        }
    }
}
