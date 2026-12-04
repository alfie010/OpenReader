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

    private var blocks: [MarkdownBlock] {
        MarkdownBlockParser.parse(markdown)
    }

    private var bodyColor: Color {
        isCompact ? theme.secondaryInkColor : theme.inkColor
    }

    private var blockSpacing: CGFloat {
        isCompact ? 6 : 10
    }

    private var lineSpacing: CGFloat {
        isCompact ? 3.5 : 5.5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: blockSpacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            headingView(level: level, text: text)

        case .paragraph(let text):
            inlineMarkdownText(text, fontSize: baseFontSize)
                .foregroundStyle(bodyColor)
                .lineSpacing(lineSpacing)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        case .codeBlock(let language, let code):
            MarkdownCodeBlockView(
                language: language,
                code: code,
                theme: theme,
                fontSize: max(baseFontSize - 2, 11.5)
            )

        case .blockquote(let content):
            blockquoteView(content)

        case .list(let items):
            listView(items)

        case .table(let headers, let alignments, let rows):
            tableView(headers: headers, alignments: alignments, rows: rows)

        case .divider:
            Divider()
                .overlay(theme.inkColor.opacity(0.14))
                .padding(.vertical, 3)
        }
    }

    private func headingView(level: Int, text: String) -> some View {
        let size: CGFloat = {
            switch level {
            case 1: return baseFontSize + 5
            case 2: return baseFontSize + 3
            case 3: return baseFontSize + 1.5
            default: return baseFontSize + 0.5
            }
        }()
        let weight: Font.Weight = level <= 2 ? .semibold : .semibold
        let topPad: CGFloat = level <= 2 ? 6 : 4

        return VStack(alignment: .leading, spacing: 5) {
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

    private func blockquoteView(_ content: String) -> some View {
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

    private func listView(_ items: [MarkdownListItem]) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 4 : 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    listMarkerView(item.marker)
                    inlineMarkdownText(item.text, fontSize: baseFontSize)
                        .foregroundStyle(bodyColor)
                        .lineSpacing(lineSpacing)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, CGFloat(item.indentLevel) * 16)
            }
        }
    }

    @ViewBuilder
    private func listMarkerView(_ marker: MarkdownListItem.Marker) -> some View {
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

    private func tableView(
        headers: [String],
        alignments: [MarkdownTableAlignment],
        rows: [[String]]
    ) -> some View {
        let cellFontSize = max(baseFontSize - 1.5, 12.5)
        let borderColor = theme.inkColor.opacity(theme == .night ? 0.16 : 0.11)
        let headerBg = theme.inkColor.opacity(theme == .night ? 0.09 : 0.055)
        let stripeBg = theme.inkColor.opacity(theme == .night ? 0.035 : 0.02)

        return ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { col, header in
                        let align = alignments.indices.contains(col) ? alignments[col] : .leading
                        inlineMarkdownText(header, fontSize: cellFontSize, fontWeight: .semibold)
                            .foregroundStyle(theme.inkColor)
                            .multilineTextAlignment(align.textAlignment)
                            .textSelection(.enabled)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .frame(minWidth: 72, maxWidth: 260, alignment: align.frameAlignment)
                            .background(headerBg)
                    }
                }

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    Divider()
                        .overlay(borderColor)

                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { col, cell in
                            let align = alignments.indices.contains(col) ? alignments[col] : .leading
                            inlineMarkdownText(cell, fontSize: cellFontSize)
                                .foregroundStyle(bodyColor)
                                .multilineTextAlignment(align.textAlignment)
                                .textSelection(.enabled)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .frame(minWidth: 72, maxWidth: 260, alignment: align.frameAlignment)
                                .background(rowIndex.isMultiple(of: 2) ? Color.clear : stripeBg)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.8)
            }
        }
    }

    private func inlineMarkdownText(
        _ raw: String,
        fontSize: CGFloat,
        fontWeight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Text {
        let baseFont = Font.system(size: fontSize, weight: fontWeight, design: design)
        guard var attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) else {
            return Text(raw).font(baseFont)
        }

        let codeBg = theme.inkColor.opacity(theme == .night ? 0.14 : 0.075)
        let codeFont = Font.system(size: max(fontSize - 1, 11.5), weight: .regular, design: .monospaced)

        for run in attributed.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attributed[run.range].font = codeFont
                attributed[run.range].backgroundColor = codeBg
            }
            if run.link != nil {
                attributed[run.range].foregroundColor = theme.accentColor
                attributed[run.range].underlineStyle = .single
            }
        }

        return Text(attributed).font(baseFont)
    }
}

// MARK: - Code Block Card

private struct MarkdownCodeBlockView: View {
    let language: String?
    let code: String
    let theme: ReaderTheme
    let fontSize: CGFloat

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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text((language?.isEmpty == false ? language! : "代码").lowercased())
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.secondaryInkColor)

                Spacer()

                Button {
                    copyCode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(copied ? "已复制" : "复制代码")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(copied ? theme.accentColor : theme.secondaryInkColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.inkColor.opacity(0.055), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(headerColor)

            Divider()
                .overlay(borderColor)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: fontSize, weight: .regular, design: .monospaced))
                    .foregroundStyle(theme.inkColor.opacity(0.92))
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
        }
        .background(surfaceColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 0.8)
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
