import Foundation

nonisolated enum LLMAPIFormat: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case openAICompatible
    case anthropic
    case gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openAICompatible: L10n.tr("OpenAI 兼容")
        case .anthropic: "Anthropic Claude"
        case .gemini: "Google Gemini"
        }
    }

    var shortTitle: String {
        switch self {
        case .openAICompatible: "OpenAI"
        case .anthropic: "Claude"
        case .gemini: "Gemini"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openAICompatible: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    var defaultModelPlaceholder: String {
        switch self {
        case .openAICompatible: "gpt-4o-mini"
        case .anthropic: "claude-sonnet-4-20250514"
        case .gemini: "gemini-4-hydrogen"
        }
    }

    var apiKeyPlaceholder: String {
        switch self {
        case .openAICompatible: "sk-..."
        case .anthropic: "sk-ant-..."
        case .gemini: "AIza..."
        }
    }
}

struct LLMPresetTemplate: Identifiable, Hashable {
    let id: String
    let title: String
    let apiFormat: LLMAPIFormat
    let baseURL: String
    let model: String

    static var all: [LLMPresetTemplate] {
        [
            LLMPresetTemplate(
                id: "deepseek",
                title: "DeepSeek",
                apiFormat: .openAICompatible,
                baseURL: "https://api.deepseek.com/v1",
                model: "deepseek-chat"
            ),
            LLMPresetTemplate(
                id: "openai",
                title: "OpenAI",
                apiFormat: .openAICompatible,
                baseURL: "https://api.openai.com/v1",
                model: "gpt-4o-mini"
            ),
            LLMPresetTemplate(
                id: "claude",
                title: "Claude",
                apiFormat: .anthropic,
                baseURL: "https://api.anthropic.com/v1",
                model: "claude-sonnet-4-20250514"
            ),
            LLMPresetTemplate(
                id: "gemini",
                title: "Gemini",
                apiFormat: .gemini,
                baseURL: "https://generativelanguage.googleapis.com/v1beta",
                model: "gemini-4-hydrogen"
            ),
            LLMPresetTemplate(
                id: "qwen",
                title: L10n.tr("通义千问"),
                apiFormat: .openAICompatible,
                baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                model: "qwen-plus"
            ),
            LLMPresetTemplate(
                id: "kimi",
                title: "Kimi",
                apiFormat: .openAICompatible,
                baseURL: "https://api.moonshot.cn/v1",
                model: "moonshot-v1-auto"
            ),
            LLMPresetTemplate(
                id: "ollama",
                title: L10n.tr("本地 Ollama"),
                apiFormat: .openAICompatible,
                baseURL: "http://127.0.0.1:11434/v1",
                model: "qwen2.5:7b"
            ),
            LLMPresetTemplate(
                id: "custom",
                title: L10n.tr("自定义"),
                apiFormat: .openAICompatible,
                baseURL: "",
                model: ""
            )
        ]
    }
}

nonisolated struct LLMProviderConfig: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var apiFormat: LLMAPIFormat
    var baseURL: String
    var apiKey: String
    var model: String
    var systemPrompt: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        apiFormat: LLMAPIFormat = .openAICompatible,
        baseURL: String,
        apiKey: String,
        model: String,
        systemPrompt: String = "",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.apiFormat = apiFormat
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.systemPrompt = systemPrompt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedModel.isEmpty ? apiFormat.title : trimmedModel
    }

    var isLocalEndpoint: Bool {
        let lower = baseURL.lowercased()
        return lower.contains("localhost") || lower.contains("127.0.0.1") || lower.contains("::1")
    }

    var isReady: Bool {
        let urlOK = !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let modelOK = !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let keyOK = isLocalEndpoint || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return urlOK && modelOK && keyOK
    }

    var hostSummary: String {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let host = URL(string: trimmed)?.host, !host.isEmpty {
            return host
        }
        return trimmed
    }

    static let defaultSystemPrompt = """
    你是 OpenReader 的智能阅读助手。请基于用户提供的书籍或论文内容，准确、清晰、有条理地回答问题。默认使用中文回答（如果用户使用其他语言提问，则使用相同语言）。回答时忠实于原文，必要时引用原文关键词或页码；若原文未提及，请坦诚说明。
    """
}

nonisolated enum AIThinkingLevel: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case off
    case low
    case medium
    case high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: L10n.tr("关闭")
        case .low: L10n.tr("轻度")
        case .medium: L10n.tr("均衡")
        case .high: L10n.tr("深度")
        }
    }

    var badgeTitle: String {
        switch self {
        case .off: L10n.tr("直出")
        case .low: L10n.tr("轻度思考")
        case .medium: L10n.tr("均衡思考")
        case .high: L10n.tr("深度思考")
        }
    }

    var openAIReasoningEffort: String? {
        switch self {
        case .off: nil
        case .low: "low"
        case .medium: "medium"
        case .high: "high"
        }
    }

    var anthropicBudgetTokens: Int? {
        switch self {
        case .off: nil
        case .low: 2048
        case .medium: 6144
        case .high: 14336
        }
    }

    var geminiThinkingLevel: String {
        switch self {
        case .off: "MINIMAL"
        case .low: "LOW"
        case .medium: "MEDIUM"
        case .high: "HIGH"
        }
    }

    var geminiThinkingBudget: Int? {
        switch self {
        case .off: nil
        case .low: 1024
        case .medium: 4096
        case .high: 12288
        }
    }
}

nonisolated enum AIChatRole: String, Codable, Hashable, Sendable {
    case user
    case assistant
}

nonisolated struct AIAttachedImage: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var jpegData: Data
    var caption: String?

    init(id: UUID = UUID(), jpegData: Data, caption: String? = nil) {
        self.id = id
        self.jpegData = jpegData
        self.caption = caption
    }
}

nonisolated struct AIChatMessage: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var role: AIChatRole
    var content: String
    var thinkingContent: String?
    var thinkingLevel: AIThinkingLevel?
    var modelName: String?
    var images: [AIAttachedImage]?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        role: AIChatRole,
        content: String,
        thinkingContent: String? = nil,
        thinkingLevel: AIThinkingLevel? = nil,
        modelName: String? = nil,
        images: [AIAttachedImage]? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.thinkingContent = (thinkingContent?.isEmpty == false) ? thinkingContent : nil
        self.thinkingLevel = thinkingLevel
        self.modelName = modelName
        self.images = (images?.isEmpty == false) ? images : nil
        self.createdAt = createdAt
    }

    var attachedImages: [AIAttachedImage] {
        images ?? []
    }

    var trimmedThinking: String {
        (thinkingContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

nonisolated enum AIPageScope: Equatable, Hashable, Sendable {
    case all
    /// 0-based page indices explicitly chosen by the user.
    case selected(Set<Int>)

    var selectedIndices: Set<Int>? {
        switch self {
        case .all:
            return nil
        case .selected(let set):
            return set.isEmpty ? nil : set
        }
    }

    func summaryLabel(totalPages: Int, isPDF: Bool) -> String {
        switch self {
        case .all:
            return isPDF ? L10n.fmt("全部 %lld 页", totalPages) : L10n.tr("全书内容")
        case .selected(let set):
            let sorted = set.filter { $0 >= 0 && $0 < totalPages }.sorted()
            guard !sorted.isEmpty else {
                return isPDF ? L10n.fmt("全部 %lld 页", totalPages) : L10n.tr("全书内容")
            }
            if sorted.count == totalPages {
                return isPDF ? L10n.fmt("全部 %lld 页", totalPages) : L10n.tr("全书内容")
            }
            let ranges = Self.compactRangeStrings(from: sorted)
            let joined = ranges.joined(separator: ", ")
            if joined.count <= 16 {
                return L10n.fmt("第 %@ 页", joined)
            }
            return L10n.fmt("已选 %lld 页", sorted.count)
        }
    }

    static func compactRangeStrings(from sortedZeroBased: [Int]) -> [String] {
        guard !sortedZeroBased.isEmpty else { return [] }
        var result: [String] = []
        var start = sortedZeroBased[0]
        var prev = start
        for idx in sortedZeroBased.dropFirst() {
            if idx == prev + 1 {
                prev = idx
            } else {
                result.append(start == prev ? "\(start + 1)" : "\(start + 1)–\(prev + 1)")
                start = idx
                prev = idx
            }
        }
        result.append(start == prev ? "\(start + 1)" : "\(start + 1)–\(prev + 1)")
        return result
    }

    /// Parses user input like "1, 3-5, 10" or "1，3～5、10" into 0-based page indices.
    static func parsePageExpression(_ raw: String, pageCount: Int) -> Set<Int> {
        guard pageCount > 0 else { return [] }
        let normalized = raw
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "、", with: ",")
            .replacingOccurrences(of: "；", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "～", with: "-")
            .replacingOccurrences(of: "~", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "到", with: "-")

        var result = Set<Int>()
        for part in normalized.split(separator: ",") {
            let token = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if token.isEmpty { continue }
            if token.contains("-") {
                let bounds = token.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
                if bounds.count == 2, let a = Int(bounds[0]), let b = Int(bounds[1]) {
                    let lo = max(1, min(a, b))
                    let hi = min(pageCount, max(a, b))
                    if lo <= hi {
                        for p in lo...hi {
                            result.insert(p - 1)
                        }
                    }
                }
            } else if let single = Int(token), single >= 1, single <= pageCount {
                result.insert(single - 1)
            }
        }
        return result
    }
}

nonisolated struct BookAIConversation: Codable, Hashable, Sendable {
    var bookID: UUID
    var messages: [AIChatMessage]
    var updatedAt: Date

    init(bookID: UUID, messages: [AIChatMessage] = [], updatedAt: Date = .now) {
        self.bookID = bookID
        self.messages = messages
        self.updatedAt = updatedAt
    }
}

nonisolated struct AIProvidersPayload: Codable, Sendable {
    var providers: [LLMProviderConfig]
    var activeProviderID: UUID?
}

struct AISelectionQAContext: Identifiable, Equatable {
    enum Target: Equatable {
        case text(range: TextRange, existingAnnotationID: UUID?)
        case pdf(pageIndex: Int, rects: [NormalizedRect], existingAnnotationID: UUID?)
    }

    let id = UUID()
    let target: Target
    let quote: String
    let pageNumber: Int
    let surroundingContext: String
    let existingNote: String?

    var isPDF: Bool {
        if case .pdf = target { return true }
        return false
    }
}
