import SwiftUI

/// Zero-dependency native LaTeX math-to-AttributedString renderer for academic reading.
/// Supports Greek letters, operators, blackboard/calligraphic fonts, accents, fractions,
/// square roots, and true typographic subscripts/superscripts via `baselineOffset`.
nonisolated enum LaTeXMathRenderer {

    private enum MathStyle: Sendable {
        case mathItalic
        case upright
        case bold
        case boldItalic
        case monospaced
    }

    // MARK: - Public Entry Point

    static func render(
        _ rawLatex: String,
        fontSize: CGFloat,
        baseWeight: Font.Weight = .regular,
        color: Color? = nil
    ) -> AttributedString {
        let trimmed = rawLatex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return AttributedString("") }

        var parser = Parser(source: trimmed)
        let nodes = parser.parseSequence(stopAt: nil)

        var output = AttributedString()
        let defaultStyle: MathStyle = baseWeight == .bold || baseWeight == .semibold ? .boldItalic : .mathItalic
        renderNodes(
            nodes,
            into: &output,
            fontSize: fontSize,
            baselineOffset: 0,
            style: defaultStyle,
            color: color
        )
        return output
    }

    // MARK: - AST

    private indirect enum MathNode: Sendable {
        case text(String, forceStyle: MathStyle?)
        case scripted(base: MathNode, sub: MathNode?, sup: MathNode?)
        case fraction(numerator: MathNode, denominator: MathNode)
        case sqrt(index: MathNode?, radicand: MathNode)
        case accent(combining: String, body: MathNode)
        case styled(style: MathStyle, body: MathNode)
        case transform(TransformKind, body: MathNode)
        case group([MathNode])
    }

    private enum TransformKind: Sendable {
        case blackboardBold
        case calligraphic
    }

    // MARK: - Recursive Descent Parser

    private struct Parser {
        private let chars: [Character]
        private var index: Int = 0

        init(source: String) {
            self.chars = Array(source)
        }

        private var isAtEnd: Bool { index >= chars.count }
        private var current: Character { chars[index] }

        mutating func parseSequence(stopAt closing: Character?) -> [MathNode] {
            var nodes: [MathNode] = []

            while !isAtEnd {
                let ch = current
                if let closing, ch == closing {
                    index += 1
                    break
                }

                if ch == " " || ch == "\t" || ch == "\n" {
                    index += 1
                    if !nodes.isEmpty {
                        // Preserve subtle spacing between adjacent word tokens
                        if case .text(let prev, _) = nodes.last,
                           !prev.hasSuffix(" "),
                           !isAtEnd,
                           let next = peekNonSpace(),
                           next != "_" && next != "^" && next != "}" && next != ")" && next != "]" && next != "," && next != "." {
                            // Keep minimal space only when needed (e.g. between identifiers/operators)
                            if shouldInsertSpace(after: prev, before: next) {
                                nodes.append(.text(" ", forceStyle: .upright))
                            }
                        }
                    }
                    continue
                }

                if ch == "_" || ch == "^" {
                    // Attach subscript / superscript to previous node (or empty base)
                    let base = nodes.popLast() ?? .text("", forceStyle: .upright)
                    nodes.append(parseScripts(attachedTo: base))
                    continue
                }

                if let atom = parseAtom() {
                    if !isAtEnd, (current == "_" || current == "^") {
                        nodes.append(parseScripts(attachedTo: atom))
                    } else {
                        nodes.append(atom)
                    }
                }
            }

            return nodes
        }

        private func peekNonSpace() -> Character? {
            var i = index
            while i < chars.count {
                if chars[i] != " " && chars[i] != "\t" && chars[i] != "\n" {
                    return chars[i]
                }
                i += 1
            }
            return nil
        }

        private func shouldInsertSpace(after prev: String, before next: Character) -> Bool {
            guard let last = prev.last else { return false }
            let prevIsWord = last.isLetter || last.isNumber
            let nextIsWord = next.isLetter || next.isNumber || next == "\\"
            return prevIsWord && nextIsWord
        }

        private mutating func parseScripts(attachedTo base: MathNode) -> MathNode {
            var sub: MathNode?
            var sup: MathNode?

            while !isAtEnd {
                skipWhitespace()
                if isAtEnd { break }
                if current == "_" {
                    index += 1
                    skipWhitespace()
                    let arg = parseScriptArgument()
                    sub = sub.map { .group([$0, arg]) } ?? arg
                } else if current == "^" {
                    index += 1
                    skipWhitespace()
                    let arg = parseScriptArgument()
                    sup = sup.map { .group([$0, arg]) } ?? arg
                } else if current == "'" {
                    index += 1
                    let prime = MathNode.text("′", forceStyle: .upright)
                    sup = sup.map { .group([$0, prime]) } ?? prime
                } else {
                    break
                }
            }

            return .scripted(base: base, sub: sub, sup: sup)
        }

        private mutating func parseScriptArgument() -> MathNode {
            guard !isAtEnd else { return .text("", forceStyle: .upright) }
            if current == "{" {
                index += 1
                return .group(parseSequence(stopAt: "}"))
            }
            return parseAtom() ?? .text("", forceStyle: .upright)
        }

        private mutating func parseRequiredGroup() -> MathNode {
            skipWhitespace()
            guard !isAtEnd else { return .text("", forceStyle: .upright) }
            if current == "{" {
                index += 1
                return .group(parseSequence(stopAt: "}"))
            }
            return parseAtom() ?? .text("", forceStyle: .upright)
        }

        private mutating func parseRawBracedText() -> String {
            skipWhitespace()
            guard !isAtEnd else { return "" }
            if current == "{" {
                index += 1
                var depth = 1
                var result = ""
                while !isAtEnd && depth > 0 {
                    let ch = current
                    index += 1
                    if ch == "{" {
                        depth += 1
                        result.append(ch)
                    } else if ch == "}" {
                        depth -= 1
                        if depth > 0 { result.append(ch) }
                    } else {
                        result.append(ch)
                    }
                }
                return result
            }
            let ch = current
            index += 1
            return String(ch)
        }

        private mutating func parseOptionalBracketGroup() -> MathNode? {
            skipWhitespace()
            guard !isAtEnd, current == "[" else { return nil }
            index += 1
            return .group(parseSequence(stopAt: "]"))
        }

        private mutating func skipWhitespace() {
            while !isAtEnd && (current == " " || current == "\t" || current == "\n") {
                index += 1
            }
        }

        private mutating func parseAtom() -> MathNode? {
            guard !isAtEnd else { return nil }
            let ch = current

            if ch == "{" {
                index += 1
                return .group(parseSequence(stopAt: "}"))
            }

            if ch == "}" {
                index += 1
                return nil
            }

            if ch == "\\" {
                return parseCommand()
            }

            if ch == "'" {
                index += 1
                return .text("′", forceStyle: .upright)
            }

            if ch == "-" {
                index += 1
                return .text("−", forceStyle: .upright)
            }

            if ch == "*" {
                index += 1
                return .text("∗", forceStyle: .upright)
            }

            if ch == "~" {
                index += 1
                return .text(" ", forceStyle: .upright)
            }

            // Support bare "pi" (e.g. `$pi_{0}$`, `$pi_{0.5}$`) as Greek π in math mode
            if ch == "p",
               index + 1 < chars.count,
               chars[index + 1] == "i",
               (index == 0 || !chars[index - 1].isLetter),
               (index + 2 >= chars.count || !chars[index + 2].isLetter) {
                index += 2
                return .text("π", forceStyle: .mathItalic)
            }

            // Binary / relation spacing polish
            if ch == "=" || ch == "+" || ch == "<" || ch == ">" {
                index += 1
                return .text(" \(ch) ", forceStyle: .upright)
            }

            if ch == "," || ch == ";" {
                index += 1
                return .text("\(ch) ", forceStyle: .upright)
            }

            // Digits stay upright
            if ch.isNumber {
                var num = ""
                while !isAtEnd && (current.isNumber || (current == "." && index + 1 < chars.count && chars[index + 1].isNumber)) {
                    num.append(current)
                    index += 1
                }
                return .text(num, forceStyle: .upright)
            }

            // Punctuation / delimiters stay upright
            if "()[]|:!/?.".contains(ch) {
                index += 1
                return .text(String(ch), forceStyle: .upright)
            }

            // Single letter variable (italic in math mode)
            index += 1
            return .text(String(ch), forceStyle: nil)
        }

        private mutating func parseCommand() -> MathNode? {
            // Consume leading backslash
            index += 1
            guard !isAtEnd else { return .text("\\", forceStyle: .upright) }

            let first = current
            // Single non-letter control symbols: \, \; \: \! \{ \} \| \\ \% \_ \$
            if !first.isLetter {
                index += 1
                switch first {
                case ",", ";", ":", " ": return .text(" ", forceStyle: .upright)
                case "!": return .text("", forceStyle: .upright)
                case "{", "}", "%", "_", "$", "&", "#": return .text(String(first), forceStyle: .upright)
                case "|": return .text("‖", forceStyle: .upright)
                case "\\": return .text("\n", forceStyle: .upright)
                default: return .text(String(first), forceStyle: .upright)
                }
            }

            var name = ""
            while !isAtEnd && current.isLetter {
                name.append(current)
                index += 1
            }

            // Sizing prefixes (consume and let next delimiter render cleanly)
            switch name {
            case "left", "right", "middle", "big", "Big", "bigg", "Bigg",
                 "bigl", "bigr", "Bigl", "Bigr", "biggl", "biggr", "Biggl", "Biggr",
                 "displaystyle", "textstyle", "scriptstyle", "limits", "nolimits":
                skipWhitespace()
                if !isAtEnd && current == "." {
                    // Invisible delimiter `\left.` or `\right.`
                    index += 1
                }
                return nil
            default:
                break
            }

            // Environments like \begin{aligned} ... \end{aligned}
            if name == "begin" || name == "end" {
                let env = parseRawBracedText()
                if name == "begin" && env.contains("matrix") {
                    return .text("[", forceStyle: .upright)
                }
                if name == "end" && env.contains("matrix") {
                    return .text("]", forceStyle: .upright)
                }
                return nil
            }

            // Structured commands
            switch name {
            case "frac", "dfrac", "tfrac", "cfrac":
                let num = parseRequiredGroup()
                let den = parseRequiredGroup()
                return .fraction(numerator: num, denominator: den)

            case "sqrt":
                let opt = parseOptionalBracketGroup()
                let body = parseRequiredGroup()
                return .sqrt(index: opt, radicand: body)

            case "text", "textrm", "mathrm", "operatorname", "mbox", "hbox":
                let raw = parseRawBracedText()
                return .text(raw, forceStyle: .upright)

            case "mathsf":
                let body = parseRequiredGroup()
                return .styled(style: .upright, body: body)

            case "texttt", "mathtt":
                let raw = parseRawBracedText()
                return .text(raw, forceStyle: .monospaced)

            case "mathbf", "textbf", "boldsymbol", "bm", "pmb":
                let body = parseRequiredGroup()
                return .styled(style: .bold, body: body)

            case "mathit", "textit":
                let body = parseRequiredGroup()
                return .styled(style: .mathItalic, body: body)

            case "mathbb":
                let body = parseRequiredGroup()
                return .transform(.blackboardBold, body: body)

            case "mathcal", "mathscr":
                let body = parseRequiredGroup()
                return .transform(.calligraphic, body: body)

            case "hat", "widehat":
                return .accent(combining: "\u{0302}", body: parseRequiredGroup())
            case "bar", "overline":
                return .accent(combining: "\u{0304}", body: parseRequiredGroup())
            case "tilde", "widetilde":
                return .accent(combining: "\u{0303}", body: parseRequiredGroup())
            case "vec":
                return .accent(combining: "\u{20D7}", body: parseRequiredGroup())
            case "dot":
                return .accent(combining: "\u{0307}", body: parseRequiredGroup())
            case "ddot":
                return .accent(combining: "\u{0308}", body: parseRequiredGroup())
            case "underline":
                return .accent(combining: "\u{0332}", body: parseRequiredGroup())
            case "substack":
                return parseRequiredGroup()
            default:
                break
            }

            // Standard upright operator names
            if Self.uprightOperators.contains(name) {
                return .text(name, forceStyle: .upright)
            }

            // Spaced relations & binary operators
            if let spaced = Self.spacedOperators[name] {
                return .text(" \(spaced) ", forceStyle: .upright)
            }

            // Greek letters (lowercase italic, uppercase upright)
            if let greekLower = Self.lowercaseGreek[name] {
                return .text(greekLower, forceStyle: .mathItalic)
            }
            if let greekUpper = Self.uppercaseGreek[name] {
                return .text(greekUpper, forceStyle: .upright)
            }

            // Other symbols
            if let symbol = Self.miscSymbols[name] {
                return .text(symbol, forceStyle: .upright)
            }

            // Fallback: render command name cleanly without raw backslash
            return .text(name, forceStyle: .upright)
        }

        private static let uprightOperators: Set<String> = [
            "sin", "cos", "tan", "cot", "sec", "csc",
            "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
            "log", "ln", "lg", "exp", "max", "min", "sup", "inf",
            "lim", "limsup", "liminf", "arg", "argmax", "argmin",
            "det", "dim", "ker", "hom", "deg", "gcd", "Pr", "Tr",
            "softmax", "sigmoid", "ReLU", "KL", "MSE", "MAE"
        ]

        private static let lowercaseGreek: [String: String] = [
            "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
            "epsilon": "ϵ", "varepsilon": "ε", "zeta": "ζ", "eta": "η",
            "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
            "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ",
            "pi": "π", "varpi": "ϖ", "rho": "ρ", "varrho": "ϱ",
            "sigma": "σ", "varsigma": "ς", "tau": "τ", "upsilon": "υ",
            "phi": "ϕ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
            "ell": "ℓ"
        ]

        private static let uppercaseGreek: [String: String] = [
            "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ",
            "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ",
            "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω"
        ]

        private static let spacedOperators: [String: String] = [
            "times": "×", "cdot": "·", "div": "÷", "pm": "±", "mp": "∓",
            "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥",
            "neq": "≠", "ne": "≠", "approx": "≈", "equiv": "≡",
            "sim": "∼", "simeq": "≃", "cong": "≅", "propto": "∝",
            "in": "∈", "notin": "∉", "ni": "∋",
            "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇",
            "cup": "∪", "cap": "∩", "setminus": "∖",
            "to": "→", "rightarrow": "→", "leftarrow": "←",
            "leftrightarrow": "↔", "Rightarrow": "⇒", "Leftarrow": "⇐",
            "Leftrightarrow": "⇔", "iff": "⇔", "implies": "⇒",
            "mapsto": "↦", "longrightarrow": "⟶",
            "mid": "|", "parallel": "∥", "perp": "⊥",
            "oplus": "⊕", "otimes": "⊗", "odot": "⊙",
            "land": "∧", "wedge": "∧", "lor": "∨", "vee": "∨",
            "ll": "≪", "gg": "≫", "triangleq": "≜"
        ]

        private static let miscSymbols: [String: String] = [
            "infty": "∞", "nabla": "∇", "partial": "∂",
            "forall": "∀", "exists": "∃", "nexists": "∄",
            "emptyset": "∅", "varnothing": "∅", "neg": "¬", "lnot": "¬",
            "sum": "∑", "prod": "∏", "coprod": "∐",
            "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮",
            "bigcup": "⋃", "bigcap": "⋂", "bigoplus": "⨁", "bigotimes": "⨂",
            "ldots": "…", "dots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱",
            "langle": "⟨", "rangle": "⟩",
            "lfloor": "⌊", "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉",
            "lbrace": "{", "rbrace": "}", "Vert": "‖", "vert": "|",
            "hbar": "ℏ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ",
            "prime": "′", "circ": "∘", "bullet": "•", "star": "⋆",
            "dagger": "†", "ddagger": "‡", "top": "⊤", "bot": "⊥",
            "angle": "∠", "triangle": "△", "square": "□",
            "checkmark": "✓", "degree": "°",
            "quad": "  ", "qquad": "    ", "enspace": " ", "thinspace": " "
        ]
    }

    // MARK: - AttributedString Renderer

    private static func renderNodes(
        _ nodes: [MathNode],
        into output: inout AttributedString,
        fontSize: CGFloat,
        baselineOffset: CGFloat,
        style: MathStyle,
        color: Color?
    ) {
        for node in nodes {
            renderNode(
                node,
                into: &output,
                fontSize: fontSize,
                baselineOffset: baselineOffset,
                style: style,
                color: color
            )
        }
    }

    private static func renderNode(
        _ node: MathNode,
        into output: inout AttributedString,
        fontSize: CGFloat,
        baselineOffset: CGFloat,
        style: MathStyle,
        color: Color?
    ) {
        switch node {
        case .text(let str, let forceStyle):
            guard !str.isEmpty else { return }
            let effectiveStyle: MathStyle
            if let forceStyle {
                effectiveStyle = combineStyle(parent: style, child: forceStyle)
            } else {
                effectiveStyle = style
            }
            var piece = AttributedString(str)
            piece.font = font(for: effectiveStyle, size: fontSize)
            if baselineOffset != 0 {
                piece.baselineOffset = baselineOffset
            }
            if let color {
                piece.foregroundColor = color
            }
            output.append(piece)

        case .group(let children):
            renderNodes(
                children,
                into: &output,
                fontSize: fontSize,
                baselineOffset: baselineOffset,
                style: style,
                color: color
            )

        case .styled(let childStyle, let body):
            renderNode(
                body,
                into: &output,
                fontSize: fontSize,
                baselineOffset: baselineOffset,
                style: combineStyle(parent: style, child: childStyle),
                color: color
            )

        case .transform(let kind, let body):
            var temp = AttributedString()
            renderNode(body, into: &temp, fontSize: fontSize, baselineOffset: baselineOffset, style: .upright, color: color)
            let transformed = transformUnicode(String(temp.characters), kind: kind)
            var piece = AttributedString(transformed)
            piece.font = font(for: .upright, size: fontSize)
            if baselineOffset != 0 {
                piece.baselineOffset = baselineOffset
            }
            if let color {
                piece.foregroundColor = color
            }
            output.append(piece)

        case .accent(let combining, let body):
            var temp = AttributedString()
            renderNode(body, into: &temp, fontSize: fontSize, baselineOffset: baselineOffset, style: style, color: color)
            let raw = String(temp.characters)
            if let first = raw.first {
                let accented = String(first) + combining + String(raw.dropFirst())
                var piece = AttributedString(accented)
                piece.font = font(for: style, size: fontSize)
                if baselineOffset != 0 {
                    piece.baselineOffset = baselineOffset
                }
                if let color {
                    piece.foregroundColor = color
                }
                output.append(piece)
            }

        case .scripted(let base, let sub, let sup):
            renderNode(
                base,
                into: &output,
                fontSize: fontSize,
                baselineOffset: baselineOffset,
                style: style,
                color: color
            )
            let scriptSize = max(fontSize * 0.72, 9.5)
            if let sub {
                renderNode(
                    sub,
                    into: &output,
                    fontSize: scriptSize,
                    baselineOffset: baselineOffset - fontSize * 0.22,
                    style: style,
                    color: color
                )
            }
            if let sup {
                renderNode(
                    sup,
                    into: &output,
                    fontSize: scriptSize,
                    baselineOffset: baselineOffset + fontSize * 0.34,
                    style: style,
                    color: color
                )
            }

        case .fraction(let numerator, let denominator):
            let fracSize = max(fontSize * 0.86, 10.5)
            let numNeedsParens = isCompound(numerator)
            let denNeedsParens = isCompound(denominator)
            if numNeedsParens {
                renderNode(.text("(", forceStyle: .upright), into: &output, fontSize: fracSize, baselineOffset: baselineOffset, style: .upright, color: color)
            }
            renderNode(numerator, into: &output, fontSize: fracSize, baselineOffset: baselineOffset + fontSize * 0.14, style: style, color: color)
            if numNeedsParens {
                renderNode(.text(")", forceStyle: .upright), into: &output, fontSize: fracSize, baselineOffset: baselineOffset, style: .upright, color: color)
            }
            renderNode(.text(" ⁄ ", forceStyle: .upright), into: &output, fontSize: fontSize, baselineOffset: baselineOffset, style: .upright, color: color)
            if denNeedsParens {
                renderNode(.text("(", forceStyle: .upright), into: &output, fontSize: fracSize, baselineOffset: baselineOffset, style: .upright, color: color)
            }
            renderNode(denominator, into: &output, fontSize: fracSize, baselineOffset: baselineOffset - fontSize * 0.12, style: style, color: color)
            if denNeedsParens {
                renderNode(.text(")", forceStyle: .upright), into: &output, fontSize: fracSize, baselineOffset: baselineOffset, style: .upright, color: color)
            }

        case .sqrt(let optIndex, let radicand):
            if let optIndex {
                let idxSize = max(fontSize * 0.65, 9)
                renderNode(optIndex, into: &output, fontSize: idxSize, baselineOffset: baselineOffset + fontSize * 0.35, style: .upright, color: color)
            }
            renderNode(.text("√", forceStyle: .upright), into: &output, fontSize: fontSize, baselineOffset: baselineOffset, style: .upright, color: color)
            let needsParens = isCompound(radicand)
            if needsParens {
                renderNode(.text("(", forceStyle: .upright), into: &output, fontSize: fontSize, baselineOffset: baselineOffset, style: .upright, color: color)
            }
            renderNode(radicand, into: &output, fontSize: fontSize, baselineOffset: baselineOffset, style: style, color: color)
            if needsParens {
                renderNode(.text(")", forceStyle: .upright), into: &output, fontSize: fontSize, baselineOffset: baselineOffset, style: .upright, color: color)
            }
        }
    }

    private static func isCompound(_ node: MathNode) -> Bool {
        switch node {
        case .group(let children):
            return children.count > 1
        case .fraction:
            return true
        default:
            return false
        }
    }

    private static func combineStyle(parent: MathStyle, child: MathStyle) -> MathStyle {
        switch (parent, child) {
        case (.bold, .mathItalic), (.boldItalic, .mathItalic), (.mathItalic, .bold), (.boldItalic, .bold):
            return .boldItalic
        case (.bold, .upright), (.boldItalic, .upright):
            return .bold
        default:
            return child
        }
    }

    private static func font(for style: MathStyle, size: CGFloat) -> Font {
        switch style {
        case .mathItalic:
            return .system(size: size, weight: .regular, design: .serif).italic()
        case .upright:
            return .system(size: size, weight: .regular, design: .serif)
        case .bold:
            return .system(size: size, weight: .semibold, design: .serif)
        case .boldItalic:
            return .system(size: size, weight: .semibold, design: .serif).italic()
        case .monospaced:
            return .system(size: max(size - 1, 10.5), weight: .regular, design: .monospaced)
        }
    }

    private static func transformUnicode(_ text: String, kind: TransformKind) -> String {
        let table: [Character: String]
        switch kind {
        case .blackboardBold:
            table = [
                "A": "𝔸", "B": "𝔹", "C": "ℂ", "D": "𝔻", "E": "𝔼", "F": "𝔽",
                "G": "𝔾", "H": "ℍ", "I": "𝕀", "J": "𝕁", "K": "𝕂", "L": "𝕃",
                "M": "𝕄", "N": "ℕ", "O": "𝕆", "P": "ℙ", "Q": "ℚ", "R": "ℝ",
                "S": "𝕊", "T": "𝕋", "U": "𝕌", "V": "𝕍", "W": "𝕎", "X": "𝕏",
                "Y": "𝕐", "Z": "ℤ", "1": "𝟙"
            ]
        case .calligraphic:
            table = [
                "A": "𝒜", "B": "ℬ", "C": "𝒞", "D": "𝒟", "E": "ℰ", "F": "ℱ",
                "G": "𝒢", "H": "ℋ", "I": "ℐ", "J": "𝒥", "K": "𝒦", "L": "ℒ",
                "M": "ℳ", "N": "𝒩", "O": "𝒪", "P": "𝒫", "Q": "𝒬", "R": "ℛ",
                "S": "𝒮", "T": "𝒯", "U": "𝒰", "V": "𝒱", "W": "𝒲", "X": "𝒳",
                "Y": "𝒴", "Z": "𝒵"
            ]
        }
        return text.map { table[$0] ?? String($0) }.joined()
    }
}
