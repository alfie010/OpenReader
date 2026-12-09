import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Block AST & Parser

nonisolated enum MarkdownTableAlignment: Equatable, Sendable {
    case leading
    case center
    case trailing

    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

nonisolated struct MarkdownListItem: Equatable, Sendable {
    enum Marker: Equatable, Sendable {
        case bullet
        case ordered(String)
        case task(checked: Bool)
    }

    let indentLevel: Int
    let marker: Marker
    let text: String
}

nonisolated enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case codeBlock(language: String?, code: String)
    case mathBlock(String)
    case blockquote(String)
    case list([MarkdownListItem])
    case table(headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case divider
}

/// Fast, streaming-safe, zero-dependency Markdown block parser tailored for LLM responses.
nonisolated enum MarkdownBlockParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 1. Fenced code block (``` or ~~~) — streaming-safe when closing fence hasn't arrived yet
            if let fence = parseFenceOpening(trimmed) {
                i += 1
                var codeLines: [String] = []
                while i < lines.count {
                    let candidate = lines[i].trimmingCharacters(in: .whitespaces)
                    if isFenceClosing(candidate, marker: fence.marker, minLength: fence.length) {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(language: fence.language, code: codeLines.joined(separator: "\n")))
                continue
            }

            // 1.5. Display math block ($$ ... $$ or \[ ... \]) — streaming-safe
            if let mathBlock = parseDisplayMathBlock(lines: lines, startIndex: i) {
                blocks.append(.mathBlock(mathBlock.latex))
                i = mathBlock.nextIndex
                continue
            }

            // 2. Horizontal rule (---, ***, ___)
            if isHorizontalRule(trimmed) {
                blocks.append(.divider)
                i += 1
                continue
            }

            // 3. ATX Heading (# to ######)
            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                i += 1
                continue
            }

            // 4. Markdown Table (header row + separator row)
            if i + 1 < lines.count,
               let alignments = parseTableSeparator(lines[i + 1]),
               let headers = parseTableRow(line),
               !headers.isEmpty {
                let colCount = max(headers.count, alignments.count)
                let paddedHeaders = padRow(headers, to: colCount)
                let paddedAlignments = padAlignments(alignments, to: colCount)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") {
                        break
                    }
                    if isHorizontalRule(rowTrimmed) || parseFenceOpening(rowTrimmed) != nil {
                        break
                    }
                    if let cells = parseTableRow(lines[i]), !cells.isEmpty {
                        rows.append(padRow(cells, to: colCount))
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.table(headers: paddedHeaders, alignments: paddedAlignments, rows: rows))
                continue
            }

            // 5. Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let qTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if qTrimmed.hasPrefix(">") {
                        var content = String(qTrimmed.dropFirst())
                        if content.hasPrefix(" ") {
                            content.removeFirst()
                        }
                        quoteLines.append(content)
                        i += 1
                    } else if qTrimmed.isEmpty {
                        break
                    } else {
                        break
                    }
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            // 6. Unordered / Ordered / Task List
            if let firstItem = parseListItem(line) {
                var items: [MarkdownListItem] = [firstItem]
                i += 1
                while i < lines.count {
                    let nextLine = lines[i]
                    let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty {
                        // Allow single blank line between list items if another list item follows
                        if i + 1 < lines.count, parseListItem(lines[i + 1]) != nil {
                            i += 1
                            continue
                        }
                        break
                    }
                    if parseFenceOpening(nextTrimmed) != nil
                        || isDisplayMathStart(nextTrimmed)
                        || isHorizontalRule(nextTrimmed)
                        || parseHeading(nextTrimmed) != nil
                        || nextTrimmed.hasPrefix(">") {
                        break
                    }
                    if let nextItem = parseListItem(nextLine) {
                        items.append(nextItem)
                        i += 1
                    } else if leadingSpacesCount(nextLine) >= 2, let last = items.popLast() {
                        // Indented continuation line for previous list item
                        let merged = last.text + "\n" + nextTrimmed
                        items.append(MarkdownListItem(indentLevel: last.indentLevel, marker: last.marker, text: merged))
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.list(items))
                continue
            }

            // 7. Paragraph — collect contiguous plain lines until another block starts
            var paragraphLines: [String] = [line]
            i += 1
            while i < lines.count {
                let nextLine = lines[i]
                let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty
                    || parseFenceOpening(nextTrimmed) != nil
                    || isDisplayMathStart(nextTrimmed)
                    || isHorizontalRule(nextTrimmed)
                    || parseHeading(nextTrimmed) != nil
                    || nextTrimmed.hasPrefix(">")
                    || parseListItem(nextLine) != nil {
                    break
                }
                if i + 1 < lines.count,
                   parseTableSeparator(lines[i + 1]) != nil,
                   parseTableRow(nextLine) != nil {
                    break
                }
                paragraphLines.append(nextLine)
                i += 1
            }
            blocks.append(.paragraph(paragraphLines.joined(separator: "\n")))
        }

        return blocks
    }

    // MARK: Helpers

    private static func isDisplayMathStart(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[")
    }

    private static func parseDisplayMathBlock(lines: [String], startIndex: Int) -> (latex: String, nextIndex: Int)? {
        let trimmed = lines[startIndex].trimmingCharacters(in: .whitespaces)
        let openDelim: String
        let closeDelim: String
        if trimmed.hasPrefix("$$") {
            openDelim = "$$"
            closeDelim = "$$"
        } else if trimmed.hasPrefix("\\[") {
            openDelim = "\\["
            closeDelim = "\\]"
        } else {
            return nil
        }

        let afterOpen = String(trimmed.dropFirst(openDelim.count))
        // Single-line display math: `$$ ... $$` or `\[ ... \]`
        if let closeRange = afterOpen.range(of: closeDelim),
           afterOpen[closeRange.upperBound...].trimmingCharacters(in: .whitespaces).isEmpty {
            let content = String(afterOpen[..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            return (content, startIndex + 1)
        }
        // Avoid hijacking a paragraph line like `$$x$$ 后面还有正文` (let inline math handle that)
        if openDelim == "$$", afterOpen.contains("$$") {
            return nil
        }
        if openDelim == "\\[", afterOpen.contains("\\]") {
            return nil
        }

        var bodyLines: [String] = []
        let trimmedAfter = afterOpen.trimmingCharacters(in: .whitespaces)
        if !trimmedAfter.isEmpty {
            bodyLines.append(trimmedAfter)
        }

        var i = startIndex + 1
        while i < lines.count {
            let lineTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if lineTrimmed == closeDelim {
                i += 1
                break
            }
            if lineTrimmed.hasSuffix(closeDelim) {
                let prefix = String(lineTrimmed.dropLast(closeDelim.count)).trimmingCharacters(in: .whitespaces)
                if !prefix.isEmpty {
                    bodyLines.append(prefix)
                }
                i += 1
                break
            }
            bodyLines.append(lines[i])
            i += 1
        }
        return (bodyLines.joined(separator: "\n"), i)
    }

    private static func parseFenceOpening(_ trimmed: String) -> (marker: Character, length: Int, language: String?)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        var count = 0
        for ch in trimmed {
            if ch == first { count += 1 } else { break }
        }
        guard count >= 3 else { return nil }
        let rest = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        // Inline backtick code spans like ```code``` on a single line are not fenced blocks
        if first == "`" && rest.contains("`") { return nil }
        let lang = rest.split(whereSeparator: { $0.isWhitespace }).first.map(String.init)
        return (first, count, (lang?.isEmpty == false) ? lang : nil)
    }

    private static func isFenceClosing(_ trimmed: String, marker: Character, minLength: Int) -> Bool {
        guard !trimmed.isEmpty else { return false }
        var count = 0
        for ch in trimmed {
            if ch == marker {
                count += 1
            } else {
                return false
            }
        }
        return count >= minLength
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let stripped = trimmed.filter { !$0.isWhitespace }
        guard stripped.count >= 3, let first = stripped.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return stripped.allSatisfy { $0 == first }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let afterHashes = trimmed.dropFirst(level)
        guard afterHashes.first == " " || afterHashes.first == "\t" else { return nil }
        var text = afterHashes.trimmingCharacters(in: .whitespaces)
        // Strip optional closing #'s
        while text.hasSuffix("#") {
            let withoutHash = text.dropLast()
            if withoutHash.last == " " || withoutHash.last == "#" || withoutHash.isEmpty {
                text = String(withoutHash)
            } else {
                break
            }
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (level, text)
    }

    private static func leadingSpacesCount(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " {
                count += 1
            } else if ch == "\t" {
                count += 4
            } else {
                break
            }
        }
        return count
    }

    private static func parseListItem(_ line: String) -> MarkdownListItem? {
        let spaces = leadingSpacesCount(line)
        let indentLevel = min(spaces / 2, 4)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Task list: - [ ] / - [x] / * [X]
        if trimmed.count >= 5,
           (trimmed.hasPrefix("- [") || trimmed.hasPrefix("* [") || trimmed.hasPrefix("+ [")) {
            let idx = trimmed.index(trimmed.startIndex, offsetBy: 3)
            let stateChar = trimmed[idx]
            let afterBracket = trimmed.index(trimmed.startIndex, offsetBy: 4)
            if trimmed[afterBracket] == "]",
               (stateChar == " " || stateChar == "x" || stateChar == "X") {
                let rest = String(trimmed[trimmed.index(after: afterBracket)...])
                    .trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty {
                    return MarkdownListItem(
                        indentLevel: indentLevel,
                        marker: .task(checked: stateChar != " "),
                        text: rest
                    )
                }
            }
        }

        // Unordered bullet: - / * / + / •
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") || trimmed.hasPrefix("• ") {
            let text = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                return MarkdownListItem(indentLevel: indentLevel, marker: .bullet, text: text)
            }
        }

        // Ordered list: 1. or 1)
        var digitCount = 0
        for ch in trimmed {
            if ch.isNumber { digitCount += 1 } else { break }
        }
        if digitCount > 0, digitCount <= 4, trimmed.count > digitCount + 1 {
            let sepIdx = trimmed.index(trimmed.startIndex, offsetBy: digitCount)
            let sep = trimmed[sepIdx]
            let spaceIdx = trimmed.index(after: sepIdx)
            if (sep == "." || sep == ")"), trimmed[spaceIdx] == " " {
                let num = String(trimmed[..<sepIdx]) + "."
                let text = String(trimmed[trimmed.index(after: spaceIdx)...])
                    .trimmingCharacters(in: .whitespaces)
                if !text.isEmpty {
                    return MarkdownListItem(indentLevel: indentLevel, marker: .ordered(num), text: text)
                }
            }
        }

        return nil
    }

    private static func parseTableRow(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        var body = trimmed
        if body.hasPrefix("|") { body.removeFirst() }
        if body.hasSuffix("|") && !body.hasSuffix("\\|") { body.removeLast() }

        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in body {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells.count >= 2 ? cells : nil
    }

    private static func parseTableSeparator(_ line: String) -> [MarkdownTableAlignment]? {
        guard let cells = parseTableRow(line), !cells.isEmpty else { return nil }
        var alignments: [MarkdownTableAlignment] = []
        for cell in cells {
            let cleaned = cell.trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { return nil }
            let leftColon = cleaned.hasPrefix(":")
            let rightColon = cleaned.hasSuffix(":")
            var dashes = cleaned
            if leftColon { dashes.removeFirst() }
            if rightColon && !dashes.isEmpty { dashes.removeLast() }
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }

            if leftColon && rightColon {
                alignments.append(.center)
            } else if rightColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func padRow(_ row: [String], to count: Int) -> [String] {
        if row.count >= count { return Array(row.prefix(count)) }
        return row + Array(repeating: "", count: count - row.count)
    }

    private static func padAlignments(_ alignments: [MarkdownTableAlignment], to count: Int) -> [MarkdownTableAlignment] {
        if alignments.count >= count { return Array(alignments.prefix(count)) }
        return alignments + Array(repeating: .leading, count: count - alignments.count)
    }
}

// MARK: - Rich Markdown View

struct MarkdownContentView: View {
    let markdown: String
    let theme: ReaderTheme
    var baseFontSize: CGFloat = 15
    var isCompact: Bool = false
    var depth: Int = 0
    /// When set (e.g. on lined/grid/dotGrid/cornell notebook paper), every text line uses
    /// an exact fixed line box of `ruledLinePitch` and block spacing snaps to integer multiples
    /// of `ruledLinePitch` so Markdown stays locked to paper lines at all sizes and zoom levels.
    var ruledLinePitch: CGFloat? = nil
    var allowsTextSelection: Bool = true

    private var blocks: [MarkdownBlock] {
        MarkdownBlockParser.parse(markdown)
    }

    private var bodyColor: Color {
        isCompact ? theme.secondaryInkColor : theme.inkColor
    }

    private var blockSpacing: CGFloat {
        if ruledLinePitch != nil { return 0 }
        return isCompact ? 6 : 10
    }

    private var lineSpacing: CGFloat {
        isCompact ? 3.5 : 5.5
    }

    private var ruledScale: CGFloat {
        guard let pitch = ruledLinePitch else { return 1.0 }
        return max(pitch / 28.0, 0.25)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: blockSpacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                if let pitch = ruledLinePitch {
                    let needsLeadingBlankLine: Bool = {
                        guard index > 0 else { return false }
                        if case .heading = blocks[index - 1] {
                            return false
                        }
                        return true
                    }()
                    blockView(block)
                        .padding(.top, needsLeadingBlankLine ? pitch : 0)
                } else {
                    blockView(block)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func styledText<V: View>(_ view: V, pitchOverride: CGFloat? = nil) -> some View {
        if let pitch = pitchOverride ?? ruledLinePitch {
            if allowsTextSelection {
                view
                    .lineHeight(.exact(points: pitch))
                    .textSelection(.enabled)
            } else {
                view
                    .lineHeight(.exact(points: pitch))
            }
        } else {
            if allowsTextSelection {
                view
                    .lineSpacing(lineSpacing)
                    .textSelection(.enabled)
            } else {
                view
                    .lineSpacing(lineSpacing)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            headingView(level: level, text: text)

        case .paragraph(let text):
            styledText(
                inlineMarkdownText(text, fontSize: baseFontSize)
                    .foregroundStyle(bodyColor)
            )
            .fixedSize(horizontal: false, vertical: true)

        case .codeBlock(let language, let code):
            if let pitch = ruledLinePitch {
                RuledGridSnapContainer(pitch: pitch) {
                    MarkdownCodeBlockView(
                        language: language,
                        code: code,
                        theme: theme,
                        fontSize: pitch * 0.45,
                        chromeScale: ruledScale,
                        allowsTextSelection: allowsTextSelection
                    )
                }
            } else {
                MarkdownCodeBlockView(
                    language: language,
                    code: code,
                    theme: theme,
                    fontSize: max(baseFontSize - 2, 11.5),
                    allowsTextSelection: allowsTextSelection
                )
            }

        case .mathBlock(let latex):
            if let pitch = ruledLinePitch {
                RuledGridSnapContainer(pitch: pitch) {
                    MarkdownMathBlockView(
                        latex: latex,
                        theme: theme,
                        fontSize: pitch * 0.56,
                        chromeScale: ruledScale,
                        allowsTextSelection: allowsTextSelection
                    )
                }
            } else {
                MarkdownMathBlockView(
                    latex: latex,
                    theme: theme,
                    fontSize: baseFontSize + 1,
                    allowsTextSelection: allowsTextSelection
                )
            }

        case .blockquote(let content):
            blockquoteView(content)

        case .list(let items):
            listView(items)

        case .table(let headers, let alignments, let rows):
            if let pitch = ruledLinePitch {
                RuledGridSnapContainer(pitch: pitch) {
                    tableView(headers: headers, alignments: alignments, rows: rows)
                }
            } else {
                tableView(headers: headers, alignments: alignments, rows: rows)
            }

        case .divider:
            if let pitch = ruledLinePitch {
                Divider()
                    .overlay(theme.inkColor.opacity(0.18))
                    .frame(height: pitch)
            } else {
                Divider()
                    .overlay(theme.inkColor.opacity(0.14))
                    .padding(.vertical, 3)
            }
        }
    }

    @ViewBuilder
    private func headingView(level: Int, text: String) -> some View {
        if let pitch = ruledLinePitch {
            let size: CGFloat = {
                switch level {
                case 1: return pitch * 0.68
                case 2: return pitch * 0.62
                case 3: return pitch * 0.58
                default: return pitch * 0.55
                }
            }()
            let weight: Font.Weight = level == 1 ? .bold : .semibold
            styledText(
                inlineMarkdownText(text, fontSize: size, fontWeight: weight, design: level <= 2 ? .serif : .default)
                    .foregroundStyle(theme.inkColor),
                pitchOverride: pitch
            )
            .fixedSize(horizontal: false, vertical: true)
        } else {
            let size: CGFloat = {
                switch level {
                case 1: return baseFontSize + 5
                case 2: return baseFontSize + 3
                case 3: return baseFontSize + 1.5
                default: return baseFontSize + 0.5
                }
            }()
            let weight: Font.Weight = .semibold
            let topPad: CGFloat = level <= 2 ? 6 : 4

            VStack(alignment: .leading, spacing: 5) {
                inlineMarkdownText(text, fontSize: size, fontWeight: weight, design: level <= 2 ? .serif : .default)
                    .foregroundStyle(theme.inkColor)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if level == 1 {
                    Rectangle()
                        .fill(theme.inkColor.opacity(0.11))
                        .frame(height: 0.7)
                }
            }
            .padding(.top, topPad)
        }
    }

    @ViewBuilder
    private func blockquoteView(_ content: String) -> some View {
        if let pitch = ruledLinePitch {
            HStack(alignment: .top, spacing: pitch * 0.28) {
                RoundedRectangle(cornerRadius: max(0.8, pitch * 0.045))
                    .fill(theme.accentColor.opacity(0.55))
                    .frame(width: max(1.5, pitch * 0.09))

                if depth < 2 {
                    MarkdownContentView(
                        markdown: content,
                        theme: theme,
                        baseFontSize: baseFontSize * 0.96,
                        isCompact: true,
                        depth: depth + 1,
                        ruledLinePitch: pitch,
                        allowsTextSelection: allowsTextSelection
                    )
                } else {
                    styledText(
                        inlineMarkdownText(content, fontSize: baseFontSize * 0.96)
                            .foregroundStyle(theme.secondaryInkColor),
                        pitchOverride: pitch
                    )
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, pitch * 0.22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                theme.inkColor.opacity(theme == .night ? 0.055 : 0.03),
                in: RoundedRectangle(cornerRadius: max(3, pitch * 0.22), style: .continuous)
            )
        } else {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(theme.accentColor.opacity(0.55))
                    .frame(width: 3)

                if depth < 2 {
                    MarkdownContentView(
                        markdown: content,
                        theme: theme,
                        baseFontSize: max(baseFontSize - 0.8, 12.5),
                        isCompact: true,
                        depth: depth + 1
                    )
                } else {
                    inlineMarkdownText(content, fontSize: max(baseFontSize - 0.8, 12.5))
                        .foregroundStyle(theme.secondaryInkColor)
                        .lineSpacing(lineSpacing)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                theme.inkColor.opacity(theme == .night ? 0.06 : 0.035),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
        }
    }

    private func listView(_ items: [MarkdownListItem]) -> some View {
        let itemSpacing: CGFloat = ruledLinePitch != nil ? 0 : (isCompact ? 4 : 6)
        let markerGap: CGFloat = ruledLinePitch.map { $0 * 0.26 } ?? 8
        let indentStep: CGFloat = ruledLinePitch.map { $0 * 0.75 } ?? 16

        return VStack(alignment: .leading, spacing: itemSpacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: markerGap) {
                    listMarkerView(item.marker)
                    styledText(
                        inlineMarkdownText(item.text, fontSize: baseFontSize)
                            .foregroundStyle(bodyColor)
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, CGFloat(item.indentLevel) * indentStep)
            }
        }
    }

    @ViewBuilder
    private func listMarkerView(_ marker: MarkdownListItem.Marker) -> some View {
        if let pitch = ruledLinePitch {
            switch marker {
            case .bullet:
                Text("•")
                    .font(.system(size: pitch * 0.48, weight: .bold))
                    .foregroundStyle(theme.accentColor.opacity(0.85))
                    .frame(minWidth: pitch * 0.44, alignment: .center)

            case .ordered(let number):
                Text(number)
                    .font(.system(size: pitch * 0.45, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.accentColor.opacity(0.9))
                    .monospacedDigit()
                    .frame(minWidth: pitch * 0.72, alignment: .trailing)

            case .task(let checked):
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: pitch * 0.44, weight: .medium))
                    .foregroundStyle(checked ? theme.accentColor : theme.secondaryInkColor)
                    .frame(minWidth: pitch * 0.56, alignment: .center)
            }
        } else {
            switch marker {
            case .bullet:
                Text("•")
                    .font(.system(size: baseFontSize, weight: .bold))
                    .foregroundStyle(theme.accentColor.opacity(0.85))
                    .frame(minWidth: 12, alignment: .center)

            case .ordered(let number):
                Text(number)
                    .font(.system(size: baseFontSize - 1, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.accentColor.opacity(0.9))
                    .monospacedDigit()
                    .frame(minWidth: 18, alignment: .trailing)

            case .task(let checked):
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: baseFontSize - 1.5, weight: .medium))
                    .foregroundStyle(checked ? theme.accentColor : theme.secondaryInkColor)
                    .frame(minWidth: 16, alignment: .center)
            }
        }
    }

    private func tableView(
        headers: [String],
        alignments: [MarkdownTableAlignment],
        rows: [[String]]
    ) -> some View {
        let isRuled = ruledLinePitch != nil
        let s = ruledScale
        let cellFontSize: CGFloat = isRuled ? (ruledLinePitch! * 0.46) : max(baseFontSize - 1.5, 12.5)
        let hPad: CGFloat = isRuled ? (9 * s) : 11
        let headerVPad: CGFloat = isRuled ? (6 * s) : 8
        let cellVPad: CGFloat = isRuled ? (5 * s) : 7
        let minColW: CGFloat = isRuled ? (56 * s) : 72
        let maxColW: CGFloat = isRuled ? (240 * s) : 260
        let cornerR: CGFloat = isRuled ? (8 * s) : 10
        let borderColor = theme.inkColor.opacity(theme == .night ? 0.16 : 0.11)
        let headerBg = theme.inkColor.opacity(theme == .night ? 0.09 : 0.055)
        let stripeBg = theme.inkColor.opacity(theme == .night ? 0.035 : 0.02)

        return ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { col, header in
                        let align = alignments.indices.contains(col) ? alignments[col] : .leading
                        let cellText = inlineMarkdownText(header, fontSize: cellFontSize, fontWeight: .semibold)
                            .foregroundStyle(theme.inkColor)
                            .multilineTextAlignment(align.textAlignment)
                        Group {
                            if allowsTextSelection {
                                cellText.textSelection(.enabled)
                            } else {
                                cellText
                            }
                        }
                        .padding(.horizontal, hPad)
                        .padding(.vertical, headerVPad)
                        .frame(minWidth: minColW, maxWidth: maxColW, alignment: align.frameAlignment)
                        .background(headerBg)
                    }
                }

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    Divider()
                        .overlay(borderColor)

                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { col, cell in
                            let align = alignments.indices.contains(col) ? alignments[col] : .leading
                            let cellText = inlineMarkdownText(cell, fontSize: cellFontSize)
                                .foregroundStyle(bodyColor)
                                .multilineTextAlignment(align.textAlignment)
                            Group {
                                if allowsTextSelection {
                                    cellText.textSelection(.enabled)
                                } else {
                                    cellText
                                }
                            }
                            .padding(.horizontal, hPad)
                            .padding(.vertical, cellVPad)
                            .frame(minWidth: minColW, maxWidth: maxColW, alignment: align.frameAlignment)
                            .background(rowIndex.isMultiple(of: 2) ? Color.clear : stripeBg)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: max(0.5, 0.8 * s))
            }
        }
    }

    private func inlineMarkdownText(
        _ raw: String,
        fontSize: CGFloat,
        fontWeight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Text {
        let attributed = MarkdownInlineRenderer.render(
            raw,
            fontSize: fontSize,
            baseWeight: fontWeight,
            design: design,
            accentColor: theme.accentColor,
            codeBackground: theme.inkColor.opacity(theme == .night ? 0.14 : 0.075),
            scaleProportionally: ruledLinePitch != nil
        )
        return Text(attributed)
    }
}

/// Snaps any tall block (code card, display math card, table) up to an integer multiple
/// of `pitch` so every paragraph or list after it returns cleanly to the ruled lines.
private struct RuledGridSnapContainer: Layout {
    let pitch: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first, pitch > 1 else { return .zero }
        let measured = first.sizeThatFits(proposal)
        let snappedHeight = max(pitch, ceil((measured.height - 0.5) / pitch) * pitch)
        return CGSize(width: proposal.width ?? measured.width, height: snappedHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let measured = first.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let yOffset = max(0, (bounds.height - measured.height) * 0.5)
        first.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + yOffset),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: measured.height)
        )
    }
}

// MARK: - CJK-Safe Inline Markdown & LaTeX Math Renderer

nonisolated enum MarkdownInlineRenderer {
    private struct StyleState: Sendable {
        var fontSize: CGFloat
        var baseWeight: Font.Weight
        var design: Font.Design
        var isBold: Bool
        var isItalic: Bool
        var isStrikethrough: Bool
        var accentColor: Color
        var codeBackground: Color
        var linkURL: URL?
        var scaleProportionally: Bool

        var effectiveWeight: Font.Weight {
            if isBold { return .bold }
            return baseWeight
        }

        var font: Font {
            let f = Font.system(size: fontSize, weight: effectiveWeight, design: design)
            return isItalic ? f.italic() : f
        }
    }

    static func render(
        _ source: String,
        fontSize: CGFloat,
        baseWeight: Font.Weight = .regular,
        design: Font.Design = .default,
        accentColor: Color,
        codeBackground: Color,
        scaleProportionally: Bool = false
    ) -> AttributedString {
        let state = StyleState(
            fontSize: fontSize,
            baseWeight: baseWeight,
            design: design,
            isBold: false,
            isItalic: false,
            isStrikethrough: false,
            accentColor: accentColor,
            codeBackground: codeBackground,
            linkURL: nil,
            scaleProportionally: scaleProportionally
        )
        var output = AttributedString()
        parseInto(&output, chars: Array(source), range: 0..<source.count, state: state, depth: 0)
        return output
    }

    private static func parseInto(
        _ output: inout AttributedString,
        chars: [Character],
        range: Range<Int>,
        state: StyleState,
        depth: Int
    ) {
        guard depth < 6 else {
            appendPlain(String(chars[range]), to: &output, state: state)
            return
        }

        var i = range.lowerBound
        let end = range.upperBound
        var plainBuffer = ""

        func flushPlain() {
            guard !plainBuffer.isEmpty else { return }
            appendPlain(plainBuffer, to: &output, state: state)
            plainBuffer = ""
        }

        while i < end {
            let ch = chars[i]

            // 1. Backslash escapes & LaTeX \(...\) inline math
            if ch == "\\" && i + 1 < end {
                let next = chars[i + 1]
                // LaTeX inline math: \( ... \)
                if next == "(" {
                    if let closeIdx = findSequence("\\)", in: chars, from: i + 2, end: end) {
                        flushPlain()
                        let latex = String(chars[(i + 2)..<closeIdx])
                        let mathAttr = LaTeXMathRenderer.render(
                            latex,
                            fontSize: state.fontSize,
                            baseWeight: state.effectiveWeight,
                            color: state.linkURL != nil ? state.accentColor : nil
                        )
                        output.append(mathAttr)
                        i = closeIdx + 2
                        continue
                    }
                }
                // Escaped Markdown/LaTeX punctuation
                if "*_`~$\\[]()#!+-".contains(next) {
                    plainBuffer.append(next)
                    i += 2
                    continue
                }
            }

            // 2. Inline code span (`...` or ``...``)
            if ch == "`" {
                var tickCount = 0
                while i + tickCount < end && chars[i + tickCount] == "`" {
                    tickCount += 1
                }
                let contentStart = i + tickCount
                if let closeIdx = findExactTicks(tickCount, in: chars, from: contentStart, end: end) {
                    flushPlain()
                    var codeText = String(chars[contentStart..<closeIdx])
                    if codeText.count >= 2 && codeText.hasPrefix(" ") && codeText.hasSuffix(" ")
                        && !codeText.trimmingCharacters(in: .whitespaces).isEmpty {
                        codeText = String(codeText.dropFirst().dropLast())
                    }
                    var codeAttr = AttributedString(codeText)
                    let codeWeight: Font.Weight = state.isBold ? .semibold : .regular
                    let codeSize = state.scaleProportionally
                        ? max(state.fontSize * 0.90, 4)
                        : max(state.fontSize - 1, 11.5)
                    codeAttr.font = .system(size: codeSize, weight: codeWeight, design: .monospaced)
                    codeAttr.backgroundColor = state.codeBackground
                    if let url = state.linkURL {
                        codeAttr.link = url
                        codeAttr.foregroundColor = state.accentColor
                    }
                    output.append(codeAttr)
                    i = closeIdx + tickCount
                    continue
                }
            }

            // 3. Inline LaTeX math: $$...$$ or $...$
            if ch == "$" {
                if i + 1 < end && chars[i + 1] == "$" {
                    if let closeIdx = findSequence("$$", in: chars, from: i + 2, end: end), closeIdx > i + 2 {
                        flushPlain()
                        let latex = String(chars[(i + 2)..<closeIdx])
                        let mathAttr = LaTeXMathRenderer.render(
                            latex,
                            fontSize: state.fontSize,
                            baseWeight: state.effectiveWeight,
                            color: state.linkURL != nil ? state.accentColor : nil
                        )
                        output.append(mathAttr)
                        i = closeIdx + 2
                        continue
                    }
                } else if let closeIdx = findInlineMathClose(in: chars, from: i + 1, end: end) {
                    flushPlain()
                    let latex = String(chars[(i + 1)..<closeIdx])
                    let mathAttr = LaTeXMathRenderer.render(
                        latex,
                        fontSize: state.fontSize,
                        baseWeight: state.effectiveWeight,
                        color: state.linkURL != nil ? state.accentColor : nil
                    )
                    output.append(mathAttr)
                    i = closeIdx + 1
                    continue
                }
            }

            // 4. Inline link: [label](url)
            if ch == "[" {
                if let parsed = parseLink(in: chars, from: i, end: end) {
                    flushPlain()
                    var linkState = state
                    linkState.linkURL = parsed.url
                    parseInto(&output, chars: chars, range: parsed.labelRange, state: linkState, depth: depth + 1)
                    i = parsed.nextIndex
                    continue
                }
            }

            // 5. Bold + Italic: ***...***
            if ch == "*", i + 2 < end, chars[i + 1] == "*", chars[i + 2] == "*" {
                if let closeIdx = findClosingDelimiter("***", in: chars, from: i + 3, end: end),
                   closeIdx > i + 3 {
                    flushPlain()
                    var nextState = state
                    nextState.isBold = true
                    nextState.isItalic = true
                    parseInto(&output, chars: chars, range: (i + 3)..<closeIdx, state: nextState, depth: depth + 1)
                    i = closeIdx + 3
                    continue
                }
            }

            // 6. Bold: **...** (CJK-safe: works with adjacent Chinese characters, quotes, parens, and math!)
            if ch == "*", i + 1 < end, chars[i + 1] == "*" {
                if let closeIdx = findClosingDelimiter("**", in: chars, from: i + 2, end: end),
                   closeIdx > i + 2 {
                    let inner = String(chars[(i + 2)..<closeIdx])
                    if !inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        flushPlain()
                        var nextState = state
                        nextState.isBold = true
                        parseInto(&output, chars: chars, range: (i + 2)..<closeIdx, state: nextState, depth: depth + 1)
                        i = closeIdx + 2
                        continue
                    }
                }
            }

            // 7. Bold via __...__ (avoid breaking snake_case inside words)
            if ch == "_", i + 1 < end, chars[i + 1] == "_" {
                let prevIsWord = i > range.lowerBound && (chars[i - 1].isASCII && (chars[i - 1].isLetter || chars[i - 1].isNumber))
                if !prevIsWord,
                   let closeIdx = findClosingDelimiter("__", in: chars, from: i + 2, end: end),
                   closeIdx > i + 2 {
                    let nextIsWord = closeIdx + 2 < end && (chars[closeIdx + 2].isASCII && (chars[closeIdx + 2].isLetter || chars[closeIdx + 2].isNumber))
                    if !nextIsWord {
                        flushPlain()
                        var nextState = state
                        nextState.isBold = true
                        parseInto(&output, chars: chars, range: (i + 2)..<closeIdx, state: nextState, depth: depth + 1)
                        i = closeIdx + 2
                        continue
                    }
                }
            }

            // 8. Strikethrough: ~~...~~
            if ch == "~", i + 1 < end, chars[i + 1] == "~" {
                if let closeIdx = findClosingDelimiter("~~", in: chars, from: i + 2, end: end),
                   closeIdx > i + 2 {
                    flushPlain()
                    var nextState = state
                    nextState.isStrikethrough = true
                    parseInto(&output, chars: chars, range: (i + 2)..<closeIdx, state: nextState, depth: depth + 1)
                    i = closeIdx + 2
                    continue
                }
            }

            // 9. Italic: *...* (require non-space after opening and non-space before closing)
            if ch == "*", i + 1 < end, chars[i + 1] != "*", !chars[i + 1].isWhitespace {
                if let closeIdx = findSingleItalicClose(in: chars, from: i + 1, end: end) {
                    flushPlain()
                    var nextState = state
                    nextState.isItalic = true
                    parseInto(&output, chars: chars, range: (i + 1)..<closeIdx, state: nextState, depth: depth + 1)
                    i = closeIdx + 1
                    continue
                }
            }

            plainBuffer.append(ch)
            i += 1
        }

        flushPlain()
    }

    private static func appendPlain(_ text: String, to output: inout AttributedString, state: StyleState) {
        var piece = AttributedString(text)
        piece.font = state.font
        if state.isStrikethrough {
            piece.strikethroughStyle = .single
        }
        if let url = state.linkURL {
            piece.link = url
            piece.foregroundColor = state.accentColor
            piece.underlineStyle = .single
        }
        output.append(piece)
    }

    private static func findSequence(_ seq: String, in chars: [Character], from start: Int, end: Int) -> Int? {
        let target = Array(seq)
        let len = target.count
        guard len > 0, start + len <= end else { return nil }
        var i = start
        while i + len <= end {
            if chars[i] == "\\" && target[0] != "\\" {
                i += 2
                continue
            }
            var matched = true
            for k in 0..<len {
                if chars[i + k] != target[k] {
                    matched = false
                    break
                }
            }
            if matched { return i }
            i += 1
        }
        return nil
    }

    private static func findExactTicks(_ count: Int, in chars: [Character], from start: Int, end: Int) -> Int? {
        var i = start
        while i < end {
            if chars[i] == "`" {
                var run = 0
                while i + run < end && chars[i + run] == "`" {
                    run += 1
                }
                if run == count {
                    return i
                }
                i += run
            } else {
                i += 1
            }
        }
        return nil
    }

    private static func findInlineMathClose(in chars: [Character], from start: Int, end: Int) -> Int? {
        guard start < end else { return nil }
        // Opening `$` cannot be followed by whitespace
        if chars[start].isWhitespace || chars[start] == "$" {
            return nil
        }

        var i = start
        while i < end {
            let ch = chars[i]
            if ch == "\n" {
                return nil
            }
            if ch == "\\" && i + 1 < end {
                i += 2
                continue
            }
            if ch == "$" {
                // Closing `$` cannot be preceded by whitespace
                if i > start && !chars[i - 1].isWhitespace {
                    // Reject currency like `$5 to $10` where closing `$` is immediately followed by a digit
                    if i + 1 < end && chars[i + 1].isNumber {
                        return nil
                    }
                    // Reject currency spans like `$50 to $80` (starts with digit, has spaces, no math syntax)
                    if chars[start].isNumber {
                        let span = chars[start..<i]
                        let hasSpace = span.contains { $0.isWhitespace }
                        let hasMathSyntax = span.contains { "\\_^=+-*/<>{}()[]%".contains($0) }
                        if hasSpace && !hasMathSyntax {
                            return nil
                        }
                    }
                    return i
                }
                return nil
            }
            i += 1
        }
        return nil
    }

    /// Finds closing `**`, `***`, `__`, or `~~` while skipping over nested inline code & math spans.
    private static func findClosingDelimiter(_ delim: String, in chars: [Character], from start: Int, end: Int) -> Int? {
        let target = Array(delim)
        let len = target.count
        guard start + len <= end else { return nil }

        var i = start
        while i + len <= end {
            let ch = chars[i]
            if ch == "\\" && i + 1 < end {
                i += 2
                continue
            }
            if ch == "`" {
                var ticks = 0
                while i + ticks < end && chars[i + ticks] == "`" { ticks += 1 }
                if let close = findExactTicks(ticks, in: chars, from: i + ticks, end: end) {
                    i = close + ticks
                    continue
                }
            }
            if ch == "$", target[0] != "$" {
                if let close = findInlineMathClose(in: chars, from: i + 1, end: end) {
                    i = close + 1
                    continue
                }
            }
            var matched = true
            for k in 0..<len {
                if chars[i + k] != target[k] {
                    matched = false
                    break
                }
            }
            if matched {
                return i
            }
            i += 1
        }
        return nil
    }

    private static func findSingleItalicClose(in chars: [Character], from start: Int, end: Int) -> Int? {
        var i = start
        while i < end {
            let ch = chars[i]
            if ch == "\n" { return nil }
            if ch == "\\" && i + 1 < end {
                i += 2
                continue
            }
            if ch == "`" {
                var ticks = 0
                while i + ticks < end && chars[i + ticks] == "`" { ticks += 1 }
                if let close = findExactTicks(ticks, in: chars, from: i + ticks, end: end) {
                    i = close + ticks
                    continue
                }
            }
            if ch == "$" {
                if let close = findInlineMathClose(in: chars, from: i + 1, end: end) {
                    i = close + 1
                    continue
                }
            }
            if ch == "*" {
                // Skip `**` inside `*...*`
                if i + 1 < end && chars[i + 1] == "*" {
                    i += 2
                    continue
                }
                if i > start && !chars[i - 1].isWhitespace {
                    return i
                }
            }
            i += 1
        }
        return nil
    }

    private static func parseLink(
        in chars: [Character],
        from start: Int,
        end: Int
    ) -> (labelRange: Range<Int>, url: URL, nextIndex: Int)? {
        var depth = 1
        var i = start + 1
        var labelEnd: Int?
        while i < end {
            let ch = chars[i]
            if ch == "\\" && i + 1 < end {
                i += 2
                continue
            }
            if ch == "[" { depth += 1 }
            else if ch == "]" {
                depth -= 1
                if depth == 0 {
                    labelEnd = i
                    break
                }
            }
            i += 1
        }
        guard let closeBracket = labelEnd,
              closeBracket + 1 < end,
              chars[closeBracket + 1] == "("
        else {
            return nil
        }

        var parenDepth = 1
        var j = closeBracket + 2
        var urlEnd: Int?
        while j < end {
            let ch = chars[j]
            if ch == "\\" && j + 1 < end {
                j += 2
                continue
            }
            if ch == "(" { parenDepth += 1 }
            else if ch == ")" {
                parenDepth -= 1
                if parenDepth == 0 {
                    urlEnd = j
                    break
                }
            }
            j += 1
        }
        guard let closeParen = urlEnd else { return nil }
        let urlString = String(chars[(closeBracket + 2)..<closeParen]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty, let url = URL(string: urlString) else { return nil }
        return ((start + 1)..<closeBracket, url, closeParen + 1)
    }
}

// MARK: - Display Math Block Card

private struct MarkdownMathBlockView: View {
    let latex: String
    let theme: ReaderTheme
    let fontSize: CGFloat
    var chromeScale: CGFloat = 1.0
    var allowsTextSelection: Bool = true

    private var surfaceColor: Color {
        theme == .night
            ? Color.white.opacity(0.055)
            : theme.inkColor.opacity(0.038)
    }

    private var borderColor: Color {
        theme.inkColor.opacity(theme == .night ? 0.13 : 0.085)
    }

    var body: some View {
        let mathText = Text(LaTeXMathRenderer.render(latex, fontSize: fontSize))
            .foregroundStyle(theme.inkColor)
            .lineSpacing(6 * chromeScale)

        ScrollView(.horizontal, showsIndicators: false) {
            Group {
                if allowsTextSelection {
                    mathText.textSelection(.enabled)
                } else {
                    mathText
                }
            }
            .padding(.horizontal, 16 * chromeScale)
            .padding(.vertical, 10 * chromeScale)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity)
        .background(surfaceColor, in: RoundedRectangle(cornerRadius: 10 * chromeScale, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10 * chromeScale, style: .continuous)
                .strokeBorder(borderColor, lineWidth: max(0.5, 0.7 * chromeScale))
        }
    }
}

// MARK: - Code Block Card

private struct MarkdownCodeBlockView: View {
    let language: String?
    let code: String
    let theme: ReaderTheme
    let fontSize: CGFloat
    var chromeScale: CGFloat = 1.0
    var allowsTextSelection: Bool = true

    @State private var copied = false

    private var surfaceColor: Color {
        theme == .night
            ? Color.white.opacity(0.065)
            : theme.inkColor.opacity(0.048)
    }

    private var headerColor: Color {
        theme == .night
            ? Color.white.opacity(0.045)
            : theme.inkColor.opacity(0.035)
    }

    private var borderColor: Color {
        theme.inkColor.opacity(theme == .night ? 0.14 : 0.09)
    }

    var body: some View {
        let codeText = Text(code)
            .font(.system(size: fontSize, weight: .regular, design: .monospaced))
            .foregroundStyle(theme.inkColor.opacity(0.92))
            .lineSpacing(3.5 * chromeScale)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8 * chromeScale) {
                Text((language?.isEmpty == false ? language! : "代码").lowercased())
                    .font(.system(size: 11 * chromeScale, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.secondaryInkColor)

                Spacer()

                if allowsTextSelection {
                    Button {
                        copyCode()
                    } label: {
                        HStack(spacing: 4 * chromeScale) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10 * chromeScale, weight: .semibold))
                            Text(copied ? "已复制" : "复制代码")
                                .font(.system(size: 10.5 * chromeScale, weight: .medium))
                        }
                        .foregroundStyle(copied ? theme.accentColor : theme.secondaryInkColor)
                        .padding(.horizontal, 7 * chromeScale)
                        .padding(.vertical, 3 * chromeScale)
                        .background(theme.inkColor.opacity(0.055), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11 * chromeScale)
            .padding(.vertical, 6 * chromeScale)
            .background(headerColor)

            Divider()
                .overlay(borderColor)

            ScrollView(.horizontal, showsIndicators: false) {
                Group {
                    if allowsTextSelection {
                        codeText.textSelection(.enabled)
                    } else {
                        codeText
                    }
                }
                .fixedSize(horizontal: true, vertical: true)
                .padding(.horizontal, 12 * chromeScale)
                .padding(.vertical, 10 * chromeScale)
            }
        }
        .background(surfaceColor, in: RoundedRectangle(cornerRadius: 10 * chromeScale, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10 * chromeScale, style: .continuous)
                .strokeBorder(borderColor, lineWidth: max(0.5, 0.8 * chromeScale))
        }
    }

    private func copyCode() {
        #if canImport(UIKit)
        UIPasteboard.general.string = code
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        #endif
        withAnimation(.snappy(duration: 0.16)) {
            copied = true
        }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.snappy(duration: 0.16)) {
                copied = false
            }
        }
    }
}
