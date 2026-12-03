import Foundation

nonisolated struct TextChapter: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let subtitle: String?
    let characterOffset: Int
    /// 0 = major part/book/volume divider (e.g. 第一部), 1 = regular chapter.
    let level: Int
}

enum TextChapterParser {
    private nonisolated static let maxHeadingLength = 42
    private nonisolated static let maxFallbackHeadingLength = 34

    // High-confidence structural heading patterns:
    // 1. Standard Chinese chapters/volumes/parts: 第一部, 第1章 科学边界, 第1章引子..., 第一章宙斯珠宝店, 第十二回 ...
    private nonisolated static let chineseChapterRegex = try! NSRegularExpression(
        pattern: #"^第\s*[零一二三四五六七八九十百千万两〇0-9]+\s*[部卷篇回章节幕集话].*$"#
    )
    private nonisolated static let majorPartRegex = try! NSRegularExpression(
        pattern: #"^第\s*[零一二三四五六七八九十百千万两〇0-9]+\s*[部卷篇](?:\s*|\s+\S.*)$"#
    )
    // 2. Standalone front/back matter headings: 前言, 序, 序言, 序章, 引子, 楔子, 尾声, 后记, 番外, 附录, 终章
    private nonisolated static let standaloneMatterRegex = try! NSRegularExpression(
        pattern: #"^(?:前言|序|序言|序章|序幕|引子|楔子|尾声|后记|跋|番外|附录|终章|大结局|结语)(?:[\s:：·\-—].{0,24})?$"#
    )
    // 3. Colon-prefixed series/book headings (e.g. "：黑暗森林 上部 面壁者 一", "：死神永生 第六卷 九", "：黑暗森林  序章")
    private nonisolated static let colonSeriesHeadingRegex = try! NSRegularExpression(
        pattern: #"^[:：]\s*\S.{0,36}(?:第[零一二三四五六七八九十百千万两〇0-9]+[部卷篇回章节]|[上中下]部|序章?|尾声|后记|番外|\s+[零一二三四五六七八九十百千万两〇0-9]+)$"#
    )
    // 4. English book/chapter headings
    private nonisolated static let englishChapterRegex = try! NSRegularExpression(
        pattern: #"^(?:(?:Chapter|CHAPTER|Part|PART|Book|BOOK|Section|SECTION)\s+[0-9IVXLCDM]+(?:[\s:.\-—].*)?|(?:Prologue|PROLOGUE|Epilogue|EPILOGUE|Preface|PREFACE|Introduction|INTRODUCTION)(?:[\s:.\-—].*)?)$"#
    )
    // 5. Fallback numeric/Chinese-numeral headings (only used when tier-1 finds < 3 chapters)
    private nonisolated static let fallbackNumberedRegex = try! NSRegularExpression(
        pattern: #"^(?:[零一二三四五六七八九十百千万两〇]+|[0-9]{1,4})[、.．]\s*\S.{0,28}$"#
    )
    // Subtitle directly following a chapter heading, e.g. 【危机纪元元年，生命选项】
    private nonisolated static let bracketSubtitleRegex = try! NSRegularExpression(
        pattern: #"^【([^【】]{1,36})】$"#
    )

    nonisolated static func parse(nsText: NSString) -> [TextChapter] {
        let totalLength = nsText.length
        guard totalLength > 0 else { return [] }

        struct RawLine {
            let offset: Int
            let trimmed: String
            let precededByBlank: Bool
        }

        // Single fast pass scanning lines via UTF-16 newline search.
        var lines: [RawLine] = []
        lines.reserveCapacity(max(64, totalLength / 48))

        var cursor = 0
        var previousWasBlank = true
        let newlineChar: unichar = 0x0A

        while cursor < totalLength {
            var lineEnd = cursor
            while lineEnd < totalLength && nsText.character(at: lineEnd) != newlineChar {
                lineEnd += 1
            }

            let rawLen = lineEnd - cursor
            if rawLen == 0 {
                previousWasBlank = true
            } else {
                // Trim leading/trailing whitespace without allocating huge strings for long body paragraphs.
                var trimStart = cursor
                var trimEnd = lineEnd
                while trimStart < trimEnd && isWhitespace(nsText.character(at: trimStart)) {
                    trimStart += 1
                }
                while trimEnd > trimStart && isWhitespace(nsText.character(at: trimEnd - 1)) {
                    trimEnd -= 1
                }

                let trimmedLen = trimEnd - trimStart
                if trimmedLen == 0 {
                    previousWasBlank = true
                } else {
                    if trimmedLen <= maxHeadingLength + 4 {
                        let str = nsText.substring(with: NSRange(location: trimStart, length: trimmedLen))
                        lines.append(
                            RawLine(
                                offset: trimStart,
                                trimmed: str,
                                precededByBlank: previousWasBlank
                            )
                        )
                    }
                    previousWasBlank = false
                }
            }

            cursor = lineEnd + 1
        }

        // Tier 1: High-confidence chapter headings
        var chapters: [TextChapter] = []
        var lineIndex = 0
        while lineIndex < lines.count {
            let line = lines[lineIndex]
            if let match = matchPrimaryHeading(line.trimmed, precededByBlank: line.precededByBlank) {
                var subtitle: String?
                if lineIndex + 1 < lines.count {
                    let next = lines[lineIndex + 1]
                    if !next.precededByBlank, let extracted = extractBracketSubtitle(next.trimmed) {
                        subtitle = extracted
                    }
                }
                chapters.append(
                    TextChapter(
                        id: chapters.count,
                        title: match.title,
                        subtitle: subtitle,
                        characterOffset: line.offset,
                        level: match.level
                    )
                )
            }
            lineIndex += 1
        }

        if chapters.count >= 3 {
            return chapters
        }

        // Tier 2 fallback: conservative numbered headings preceded by a blank line.
        var fallbackChapters = chapters
        for line in lines where line.precededByBlank && line.trimmed.count <= maxFallbackHeadingLength {
            guard !endsWithSentencePunctuation(line.trimmed),
                  !fallbackChapters.contains(where: { $0.characterOffset == line.offset }),
                  matches(fallbackNumberedRegex, in: line.trimmed)
            else {
                continue
            }
            fallbackChapters.append(
                TextChapter(
                    id: fallbackChapters.count,
                    title: line.trimmed,
                    subtitle: nil,
                    characterOffset: line.offset,
                    level: 1
                )
            )
        }

        fallbackChapters.sort { $0.characterOffset < $1.characterOffset }
        return fallbackChapters.enumerated().map { idx, item in
            TextChapter(
                id: idx,
                title: item.title,
                subtitle: item.subtitle,
                characterOffset: item.characterOffset,
                level: item.level
            )
        }
    }

    nonisolated static func isLikelyHeadingLine(_ trimmed: String) -> Bool {
        guard !trimmed.isEmpty, trimmed.count <= maxHeadingLength else { return false }
        if matchPrimaryHeading(trimmed, precededByBlank: true) != nil {
            return true
        }
        if extractBracketSubtitle(trimmed) != nil {
            return true
        }
        if trimmed.hasPrefix("====") || trimmed.hasPrefix("----") || trimmed.hasPrefix("****") {
            return true
        }
        return false
    }

    private nonisolated static func matchPrimaryHeading(
        _ text: String,
        precededByBlank: Bool
    ) -> (title: String, level: Int)? {
        guard !text.isEmpty, text.count <= maxHeadingLength else { return nil }
        guard let first = text.first, !startsWithQuote(text) else { return nil }

        // Exclude prose sentences containing a full-stop period or ending with hard prose punctuation.
        // Note: Chinese chapter headings legitimately end with ！, ？, ”, ’, 」, 』, … (e.g. "第六章信、玥、赫拉！", "第二十四章他不喜欢女人？").
        if text.contains("。") || endsWithHardProsePunctuation(text) {
            return nil
        }

        if first == "第", matches(chineseChapterRegex, in: text) {
            // Distinguish major part/book dividers ("第一部", "第二部") from regular chapters ("第1章 ...")
            let isPureMajor = matches(majorPartRegex, in: text) &&
                !text.contains("章") &&
                !text.contains("节") &&
                !text.contains("回") &&
                text.count <= 16
            return (cleanDisplayTitle(text), isPureMajor ? 0 : 1)
        }

        if endsWithSentencePunctuation(text) {
            return nil
        }

        if (first == "：" || first == ":"), matches(colonSeriesHeadingRegex, in: text) {
            return (cleanDisplayTitle(text), 1)
        }

        if first.isASCII && first.isLetter, matches(englishChapterRegex, in: text) {
            let lower = text.lowercased()
            let level = (lower.hasPrefix("part ") || lower.hasPrefix("book ")) ? 0 : 1
            return (cleanDisplayTitle(text), level)
        }

        if precededByBlank && isMatterLeadCharacter(first) && matches(standaloneMatterRegex, in: text) {
            return (cleanDisplayTitle(text), 1)
        }

        return nil
    }

    private nonisolated static func isMatterLeadCharacter(_ ch: Character) -> Bool {
        switch ch {
        case "前", "序", "引", "楔", "尾", "后", "跋", "番", "附", "终", "大", "结":
            return true
        default:
            return false
        }
    }

    private nonisolated static func extractBracketSubtitle(_ text: String) -> String? {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = bracketSubtitleRegex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 2
        else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private nonisolated static func cleanDisplayTitle(_ raw: String) -> String {
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Trim stray leading colons left by TXT scrapers (e.g. "：黑暗森林 上部 面壁者 一")
        while result.hasPrefix("：") || result.hasPrefix(":") {
            result.removeFirst()
            result = result.trimmingCharacters(in: .whitespaces)
        }
        // Collapse consecutive spaces into one for cleaner display.
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result
    }

    private nonisolated static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private nonisolated static func isWhitespace(_ ch: unichar) -> Bool {
        ch == 0x20 || ch == 0x09 || ch == 0x0D || ch == 0x3000 || ch == 0x00A0
    }

    private nonisolated static func startsWithQuote(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        return first == "“" || first == "「" || first == "『" || first == "\"" || first == "‘"
    }

    private nonisolated static func endsWithHardProsePunctuation(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        switch last {
        case "。", "，", "；", "：", ".", ",", ";":
            return true
        default:
            return false
        }
    }

    private nonisolated static func endsWithSentencePunctuation(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        switch last {
        case "。", "！", "？", "，", "；", "：", "”", "’", "」", "』", "…", ".", "!", "?", ",", ";":
            return true
        default:
            return false
        }
    }
}
