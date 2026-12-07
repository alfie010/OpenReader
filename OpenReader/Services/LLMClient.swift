import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers

nonisolated enum LLMClientError: LocalizedError, Sendable {
    case invalidConfiguration(String)
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse(String? = nil)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let msg):
            return msg
        case .invalidURL(let url):
            return L10n.fmt("接口地址无效：%@", url)
        case .httpError(let code, let message):
            let hint: String
            switch code {
            case 401: hint = L10n.tr("（请检查 API Key 是否正确）")
            case 403: hint = L10n.tr("（权限不足或地区受限）")
            case 404: hint = L10n.tr("（请检查 Base URL 或模型名称是否正确）")
            case 429: hint = L10n.tr("（请求过于频繁或额度不足）")
            default: hint = ""
            }
            if message.isEmpty {
                return L10n.fmt("请求失败（HTTP %lld）%@", code, hint)
            }
            return L10n.fmt("请求失败（HTTP %lld）%@：%@", code, hint, message)
        case .emptyResponse(let detail):
            if let detail, !detail.isEmpty {
                return L10n.fmt("模型未返回有效内容（%@）", detail)
            }
            return L10n.tr("模型未返回有效内容")
        case .cancelled:
            return L10n.tr("已停止生成")
        }
    }
}

nonisolated struct LLMRequestMessage: Sendable {
    let role: AIChatRole
    let content: String
    let images: [Data]

    init(role: AIChatRole, content: String, images: [Data] = []) {
        self.role = role
        self.content = content
        self.images = images
    }
}

/// Zero-dependency async streaming client supporting OpenAI-compatible APIs,
/// Anthropic Messages API, and Google Gemini API.
nonisolated enum LLMClient {
    private struct StreamDelta: Sendable {
        let content: String?
        let thinking: String?

        var isEmpty: Bool {
            (content?.isEmpty ?? true) && (thinking?.isEmpty ?? true)
        }
    }

    static func testConnection(provider: LLMProviderConfig) async throws -> String {
        let useStream = provider.apiFormat != .gemini
        let reply = try await runWithThinkingFallback(
            provider: provider,
            systemPrompt: "You are a connectivity test endpoint. Reply briefly with OK.",
            messages: [LLMRequestMessage(role: .user, content: "Ping. Reply with OK.")],
            maxTokens: 1024,
            thinkingLevel: .off,
            stream: useStream,
            onThinkingDelta: nil,
            onDelta: { _ in }
        )
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "OK" : trimmed
    }

    static func streamChat(
        provider: LLMProviderConfig,
        systemPrompt: String,
        messages: [LLMRequestMessage],
        maxTokens: Int = 4096,
        thinkingLevel: AIThinkingLevel = .off,
        onThinkingDelta: (@Sendable (String) async -> Void)? = nil,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        try await runWithThinkingFallback(
            provider: provider,
            systemPrompt: systemPrompt,
            messages: messages,
            maxTokens: maxTokens,
            thinkingLevel: thinkingLevel,
            stream: true,
            onThinkingDelta: onThinkingDelta,
            onDelta: onDelta
        )
    }

    private static func runWithThinkingFallback(
        provider: LLMProviderConfig,
        systemPrompt: String,
        messages: [LLMRequestMessage],
        maxTokens: Int,
        thinkingLevel: AIThinkingLevel,
        stream: Bool,
        onThinkingDelta: (@Sendable (String) async -> Void)?,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        do {
            return try await executeChat(
                provider: provider,
                systemPrompt: systemPrompt,
                messages: messages,
                maxTokens: maxTokens,
                thinkingLevel: thinkingLevel,
                stream: stream,
                omitThinkingConfig: false,
                onThinkingDelta: onThinkingDelta,
                onDelta: onDelta
            )
        } catch LLMClientError.httpError(let statusCode, _)
            where (statusCode == 400 || statusCode == 422) && (thinkingLevel != .off || provider.apiFormat == .gemini) {
            // Automatic silent fallback for non-reasoning models or gateways that reject thinkingConfig / reasoning_effort.
            return try await executeChat(
                provider: provider,
                systemPrompt: systemPrompt,
                messages: messages,
                maxTokens: maxTokens,
                thinkingLevel: .off,
                stream: stream,
                omitThinkingConfig: true,
                onThinkingDelta: onThinkingDelta,
                onDelta: onDelta
            )
        }
    }

    private static func executeChat(
        provider: LLMProviderConfig,
        systemPrompt: String,
        messages: [LLMRequestMessage],
        maxTokens: Int,
        thinkingLevel: AIThinkingLevel,
        stream: Bool,
        omitThinkingConfig: Bool,
        onThinkingDelta: (@Sendable (String) async -> Void)?,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        guard provider.isReady else {
            throw LLMClientError.invalidConfiguration("请先完整配置接口地址、模型名称和 API Key。")
        }

        let request = try buildRequest(
            provider: provider,
            systemPrompt: systemPrompt,
            messages: messages,
            maxTokens: maxTokens,
            thinkingLevel: thinkingLevel,
            stream: stream,
            omitThinkingConfig: omitThinkingConfig
        )

        let session = makeSession()
        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch is CancellationError {
            throw LLMClientError.cancelled
        } catch let err as URLError where err.code == .cancelled {
            throw LLMClientError.cancelled
        }

        guard let http = response as? HTTPURLResponse else {
            throw LLMClientError.emptyResponse()
        }

        if !(200...299).contains(http.statusCode) {
            var errorData = Data()
            for try await byte in bytes {
                errorData.append(byte)
                if errorData.count > 16_384 { break }
            }
            let message = extractErrorMessage(from: errorData)
            throw LLMClientError.httpError(statusCode: http.statusCode, message: message)
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let isEventStream = stream && (contentType.contains("text/event-stream") || contentType.contains("event-stream"))

        if !isEventStream {
            // Non-streaming response or graceful fallback when a proxy responds with plain JSON instead of SSE.
            var fullData = Data()
            for try await byte in bytes {
                if Task.isCancelled { throw LLMClientError.cancelled }
                fullData.append(byte)
            }
            let parsed = extractFullResponse(from: fullData, format: provider.apiFormat)
            if let thinking = parsed.thinking, !thinking.isEmpty {
                await onThinkingDelta?(thinking)
            }
            guard let text = parsed.content, !text.isEmpty else {
                let errMsg = extractErrorMessage(from: fullData)
                if !errMsg.isEmpty {
                    throw LLMClientError.httpError(statusCode: http.statusCode, message: errMsg)
                }
                let diag = extractDiagnostics(from: fullData, format: provider.apiFormat)
                throw LLMClientError.emptyResponse(diag)
            }
            await onDelta(text)
            return text
        }

        var accumulated = ""
        var rawLinesFallback: [String] = []
        var lastDiagnostics: String?

        do {
            for try await line in bytes.lines {
                if Task.isCancelled { throw LLMClientError.cancelled }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { continue }

                if trimmed.hasPrefix("data:") {
                    let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" { break }
                    if let delta = extractStreamDelta(from: payload, format: provider.apiFormat), !delta.isEmpty {
                        if let thinking = delta.thinking, !thinking.isEmpty {
                            await onThinkingDelta?(thinking)
                        }
                        if let content = delta.content, !content.isEmpty {
                            accumulated += content
                            await onDelta(content)
                        }
                    } else if let data = payload.data(using: .utf8),
                              let diag = extractDiagnostics(from: data, format: provider.apiFormat) {
                        lastDiagnostics = diag
                    }
                } else if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                    rawLinesFallback.append(trimmed)
                }
            }
        } catch is CancellationError {
            throw LLMClientError.cancelled
        } catch let err as URLError where err.code == .cancelled {
            throw LLMClientError.cancelled
        }

        if accumulated.isEmpty, !rawLinesFallback.isEmpty {
            let joined = rawLinesFallback.joined(separator: "\n")
            if let data = joined.data(using: .utf8) {
                let parsed = extractFullResponse(from: data, format: provider.apiFormat)
                if let thinking = parsed.thinking, !thinking.isEmpty {
                    await onThinkingDelta?(thinking)
                }
                if let text = parsed.content, !text.isEmpty {
                    accumulated = text
                    await onDelta(text)
                } else if lastDiagnostics == nil {
                    lastDiagnostics = extractDiagnostics(from: data, format: provider.apiFormat)
                }
            }
        }

        if accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw LLMClientError.emptyResponse(lastDiagnostics)
        }
        return accumulated
    }

    // MARK: - Request Builders

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }

    private static func buildRequest(
        provider: LLMProviderConfig,
        systemPrompt: String,
        messages: [LLMRequestMessage],
        maxTokens: Int,
        thinkingLevel: AIThinkingLevel,
        stream: Bool,
        omitThinkingConfig: Bool = false
    ) throws -> URLRequest {
        let trimmedBase = provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = provider.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        switch provider.apiFormat {
        case .openAICompatible:
            let endpointString: String
            if trimmedBase.hasSuffix("/chat/completions") {
                endpointString = trimmedBase
            } else {
                endpointString = "\(trimmedBase)/chat/completions"
            }
            guard let url = URL(string: endpointString) else {
                throw LLMClientError.invalidURL(endpointString)
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }

            var payloadMessages: [[String: Any]] = []
            if !systemPrompt.isEmpty {
                payloadMessages.append(["role": "system", "content": systemPrompt])
            }
            for msg in messages {
                if msg.images.isEmpty {
                    payloadMessages.append(["role": msg.role.rawValue, "content": msg.content])
                } else {
                    var parts: [[String: Any]] = []
                    if !msg.content.isEmpty {
                        parts.append(["type": "text", "text": msg.content])
                    }
                    for jpeg in msg.images {
                        let b64 = jpeg.base64EncodedString()
                        parts.append([
                            "type": "image_url",
                            "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
                        ])
                    }
                    payloadMessages.append(["role": msg.role.rawValue, "content": parts])
                }
            }

            var body: [String: Any] = [
                "model": model,
                "messages": payloadMessages,
                "stream": stream,
                "temperature": 0.4
            ]
            if !omitThinkingConfig, let effort = thinkingLevel.openAIReasoningEffort {
                body["reasoning_effort"] = effort
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .anthropic:
            let endpointString: String
            if trimmedBase.hasSuffix("/messages") {
                endpointString = trimmedBase
            } else if trimmedBase.hasSuffix("/v1") {
                endpointString = "\(trimmedBase)/messages"
            } else {
                endpointString = "\(trimmedBase)/v1/messages"
            }
            guard let url = URL(string: endpointString) else {
                throw LLMClientError.invalidURL(endpointString)
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            if !apiKey.isEmpty {
                req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            }

            let payloadMessages: [[String: Any]] = messages.map { msg in
                if msg.images.isEmpty {
                    return ["role": msg.role.rawValue, "content": msg.content]
                }
                var blocks: [[String: Any]] = msg.images.map { jpeg in
                    [
                        "type": "image",
                        "source": [
                            "type": "base64",
                            "media_type": "image/jpeg",
                            "data": jpeg.base64EncodedString()
                        ]
                    ]
                }
                if !msg.content.isEmpty {
                    blocks.append(["type": "text", "text": msg.content])
                }
                return ["role": msg.role.rawValue, "content": blocks]
            }
            let effectiveMaxTokens: Int
            var body: [String: Any] = [
                "model": model,
                "messages": payloadMessages,
                "stream": stream
            ]
            if !omitThinkingConfig, let budget = thinkingLevel.anthropicBudgetTokens {
                effectiveMaxTokens = max(maxTokens, budget + 4096)
                body["thinking"] = [
                    "type": "enabled",
                    "budget_tokens": budget
                ]
            } else {
                effectiveMaxTokens = maxTokens
            }
            body["max_tokens"] = effectiveMaxTokens
            if !systemPrompt.isEmpty {
                body["system"] = systemPrompt
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .gemini:
            let cleanModel = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
            let encodedModel = cleanModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanModel
            let action = stream ? "streamGenerateContent" : "generateContent"
            let endpointString: String
            if trimmedBase.contains(":generateContent") || trimmedBase.contains(":streamGenerateContent") {
                endpointString = trimmedBase
            } else if trimmedBase.hasSuffix("/models") {
                endpointString = "\(trimmedBase)/\(encodedModel):\(action)"
            } else if trimmedBase.hasSuffix("/v1beta")
                        || trimmedBase.hasSuffix("/v1")
                        || trimmedBase.hasSuffix("/v1alpha")
                        || trimmedBase.contains("/v1beta/")
                        || trimmedBase.contains("/v1/")
                        || trimmedBase.contains("/v1alpha/") {
                endpointString = "\(trimmedBase)/models/\(encodedModel):\(action)"
            } else {
                endpointString = "\(trimmedBase)/v1beta/models/\(encodedModel):\(action)"
            }

            guard var components = URLComponents(string: endpointString) else {
                throw LLMClientError.invalidURL(endpointString)
            }
            if stream && components.path.contains(":streamGenerateContent") {
                var queryItems = components.queryItems ?? []
                if !queryItems.contains(where: { $0.name == "alt" }) {
                    queryItems.append(URLQueryItem(name: "alt", value: "sse"))
                }
                components.queryItems = queryItems
            }
            guard let url = components.url else {
                throw LLMClientError.invalidURL(endpointString)
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(
                stream ? "text/event-stream, application/json" : "application/json",
                forHTTPHeaderField: "Accept"
            )
            if !apiKey.isEmpty {
                req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            }

            let contents: [[String: Any]] = messages.map { msg in
                var parts: [[String: Any]] = msg.images.map { jpeg in
                    [
                        "inlineData": [
                            "mimeType": "image/jpeg",
                            "data": jpeg.base64EncodedString()
                        ]
                    ]
                }
                if !msg.content.isEmpty {
                    parts.append(["text": msg.content])
                }
                return [
                    "role": msg.role == .assistant ? "model" : "user",
                    "parts": parts
                ]
            }

            let lowerModel = cleanModel.lowercased()
            let isLegacyNonThinking = lowerModel.contains("gemini-1.")
                || (lowerModel.contains("gemini-2.0") && !lowerModel.contains("thinking"))
            let isGemini25 = lowerModel.contains("gemini-2.5")

            let effectiveMaxTokens = thinkingLevel == .off
                ? max(maxTokens, 1024)
                : max(maxTokens, 16384)
            var generationConfig: [String: Any] = [
                "maxOutputTokens": effectiveMaxTokens
            ]
            if isLegacyNonThinking {
                generationConfig["temperature"] = 0.4
            }

            if !omitThinkingConfig && !isLegacyNonThinking {
                if isGemini25 {
                    if let budget = thinkingLevel.geminiThinkingBudget {
                        generationConfig["thinkingConfig"] = [
                            "thinkingBudget": budget,
                            "includeThoughts": true
                        ]
                    } else if !lowerModel.contains("pro") {
                        generationConfig["thinkingConfig"] = [
                            "thinkingBudget": 0,
                            "includeThoughts": false
                        ]
                    }
                } else {
                    // Gemini 3.x / 4.x (including gemini-4-hydrogen) use thinkingLevel.
                    generationConfig["thinkingConfig"] = [
                        "thinkingLevel": thinkingLevel.geminiThinkingLevel,
                        "includeThoughts": thinkingLevel != .off
                    ]
                }
            }

            var body: [String: Any] = [
                "contents": contents,
                "generationConfig": generationConfig
            ]
            if !systemPrompt.isEmpty {
                body["systemInstruction"] = [
                    "parts": [["text": systemPrompt]]
                ]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req
        }
    }

    // MARK: - Response Parsing

    private static func extractStreamDelta(from jsonString: String, format: LLMAPIFormat) -> StreamDelta? {
        guard let data = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        switch format {
        case .openAICompatible:
            guard let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first
            else {
                return nil
            }
            if let delta = first["delta"] as? [String: Any] {
                let content = delta["content"] as? String
                let thinking = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String)
                if (content?.isEmpty == false) || (thinking?.isEmpty == false) {
                    return StreamDelta(content: content, thinking: thinking)
                }
            }
            if let message = first["message"] as? [String: Any] {
                let content = message["content"] as? String
                let thinking = (message["reasoning_content"] as? String) ?? (message["reasoning"] as? String)
                if (content?.isEmpty == false) || (thinking?.isEmpty == false) {
                    return StreamDelta(content: content, thinking: thinking)
                }
            }
            return nil

        case .anthropic:
            if let type = json["type"] as? String, type == "content_block_delta",
               let delta = json["delta"] as? [String: Any] {
                let content = delta["text"] as? String
                let thinking = delta["thinking"] as? String
                if (content?.isEmpty == false) || (thinking?.isEmpty == false) {
                    return StreamDelta(content: content, thinking: thinking)
                }
            }
            return nil

        case .gemini:
            return extractGeminiDelta(from: json)
        }
    }

    private static func extractFullResponse(from data: Data, format: LLMAPIFormat) -> StreamDelta {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return StreamDelta(content: nil, thinking: nil)
        }

        if format == .gemini, let chunks = object as? [[String: Any]] {
            var answers: [String] = []
            var thoughts: [String] = []
            for chunk in chunks {
                if let delta = extractGeminiDelta(from: chunk) {
                    if let c = delta.content, !c.isEmpty { answers.append(c) }
                    if let t = delta.thinking, !t.isEmpty { thoughts.append(t) }
                }
            }
            let joinedAnswer = answers.joined()
            let joinedThinking = thoughts.joined()
            return StreamDelta(
                content: joinedAnswer.isEmpty ? nil : joinedAnswer,
                thinking: joinedThinking.isEmpty ? nil : joinedThinking
            )
        }

        guard let json = object as? [String: Any] else {
            return StreamDelta(content: nil, thinking: nil)
        }

        switch format {
        case .openAICompatible:
            if let choices = json["choices"] as? [[String: Any]],
               let first = choices.first,
               let message = first["message"] as? [String: Any] {
                let content = message["content"] as? String
                let thinking = (message["reasoning_content"] as? String) ?? (message["reasoning"] as? String)
                return StreamDelta(content: content, thinking: thinking)
            }
            return StreamDelta(content: nil, thinking: nil)

        case .anthropic:
            if let blocks = json["content"] as? [[String: Any]] {
                let text = blocks.compactMap { $0["text"] as? String }.joined()
                let thinking = blocks.compactMap { $0["thinking"] as? String }.joined()
                return StreamDelta(
                    content: text.isEmpty ? nil : text,
                    thinking: thinking.isEmpty ? nil : thinking
                )
            }
            return StreamDelta(content: nil, thinking: nil)

        case .gemini:
            return extractGeminiDelta(from: json) ?? StreamDelta(content: nil, thinking: nil)
        }
    }

    private static func extractGeminiDelta(from json: [String: Any]) -> StreamDelta? {
        guard let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]]
        else {
            return nil
        }
        var answerParts: [String] = []
        var thinkingParts: [String] = []
        for part in parts {
            guard let text = part["text"] as? String, !text.isEmpty else { continue }
            if (part["thought"] as? Bool) == true {
                thinkingParts.append(text)
            } else {
                answerParts.append(text)
            }
        }
        let joinedAnswer = answerParts.joined()
        let joinedThinking = thinkingParts.joined()
        if joinedAnswer.isEmpty && joinedThinking.isEmpty {
            return nil
        }
        return StreamDelta(
            content: joinedAnswer.isEmpty ? nil : joinedAnswer,
            thinking: joinedThinking.isEmpty ? nil : joinedThinking
        )
    }

    private static func extractDiagnostics(from data: Data, format: LLMAPIFormat) -> String? {
        guard format == .gemini,
              let object = try? JSONSerialization.jsonObject(with: data)
        else {
            return nil
        }
        let dicts: [[String: Any]]
        if let single = object as? [String: Any] {
            dicts = [single]
        } else if let array = object as? [[String: Any]] {
            dicts = array
        } else {
            return nil
        }

        for json in dicts.reversed() {
            if let err = json["error"] as? [String: Any],
               let msg = err["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let feedback = json["promptFeedback"] as? [String: Any],
               let blockReason = feedback["blockReason"] as? String, !blockReason.isEmpty {
                return "请求被安全策略拦截：\(blockReason)"
            }
            if let candidates = json["candidates"] as? [[String: Any]],
               let first = candidates.first,
               let finishReason = first["finishReason"] as? String,
               finishReason != "STOP" && finishReason != "FINISH_REASON_UNSPECIFIED" {
                switch finishReason {
                case "MAX_TOKENS":
                    return "输出达到 Token 上限（MAX_TOKENS）"
                case "SAFETY":
                    return "回复触发安全过滤（SAFETY）"
                case "RECITATION":
                    return "回复触发版权/引用过滤（RECITATION）"
                default:
                    return "结束原因：\(finishReason)"
                }
            }
        }
        return nil
    }

    private static func extractErrorMessage(from data: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) {
            if let json = object as? [String: Any] {
                if let err = json["error"] as? [String: Any],
                   let message = err["message"] as? String, !message.isEmpty {
                    return message
                }
                if let message = json["message"] as? String, !message.isEmpty {
                    return message
                }
            } else if let array = object as? [[String: Any]] {
                // Gemini :streamGenerateContent returns HTTP 4xx errors wrapped in a JSON array.
                for item in array {
                    if let err = item["error"] as? [String: Any],
                       let message = err["message"] as? String, !message.isEmpty {
                        return message
                    }
                    if let message = item["message"] as? String, !message.isEmpty {
                        return message
                    }
                }
            }
        }
        if let raw = String(data: data, encoding: .utf8) {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                return String(cleaned.prefix(240))
            }
        }
        return ""
    }
}

// MARK: - Smart Document Context Extraction (Whole TXT / Whole PDF / Selection)

nonisolated enum AIDocumentContextBuilder {
    /// Generous 160K-character budget (~45K–55K tokens), comfortably fitting an entire
    /// 20–40 page academic PDF paper verbatim on modern LLMs.
    private static let maxContextChars = 160_000

    static func buildPDFContext(
        fileURL: URL,
        title: String,
        currentPage: Int,
        selectedPages: Set<Int>? = nil,
        question: String
    ) async -> String {
        await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(url: fileURL) else {
                return "文档标题：《\(title)》（未能读取 PDF 文本层）"
            }
            let pageCount = doc.pageCount
            guard pageCount > 0 else {
                return "文档标题：《\(title)》"
            }

            // 1. Explicit user-selected pages mode
            if let explicit = selectedPages?.filter({ $0 >= 0 && $0 < pageCount }), !explicit.isEmpty {
                let sortedPages = explicit.sorted()
                let rangeLabel = AIPageScope.compactRangeStrings(from: sortedPages).joined(separator: ", ")
                var out = "PDF 文档：《\(title)》（共 \(pageCount) 页；用户指定仅参考第 \(rangeLabel) 页）：\n\n"
                var used = out.count
                var extractedAny = false
                for idx in sortedPages {
                    let cleaned = normalizeWhitespace(doc.page(at: idx)?.string ?? "")
                    let body = cleaned.isEmpty ? "（该页无文本层，可能为纯图片/图表页）" : cleaned
                    let section = "[第 \(idx + 1) 页]\n\(body)\n\n"
                    if !cleaned.isEmpty { extractedAny = true }
                    if used + section.count > maxContextChars {
                        let remaining = max(0, maxContextChars - used)
                        if remaining > 300 {
                            out += String(section.prefix(remaining)) + "…\n"
                        }
                        break
                    }
                    out += section
                    used += section.count
                }
                if !extractedAny {
                    out += "提示：所选页面未检测到可提取文字，若附带了页面截图请直接依据图片作答。"
                }
                return out
            }

            // 2. Whole-PDF extraction
            var pageTexts: [(index: Int, text: String)] = []
            pageTexts.reserveCapacity(pageCount)
            var totalChars = 0

            for i in 0..<pageCount {
                let raw = doc.page(at: i)?.string ?? ""
                let cleaned = normalizeWhitespace(raw)
                if !cleaned.isEmpty {
                    pageTexts.append((i, cleaned))
                    totalChars += cleaned.count + 16
                }
            }

            guard !pageTexts.isEmpty else {
                return "文档标题：《\(title)》（共 \(pageCount) 页，但该 PDF 不含可提取文本层，可能是扫描版图片 PDF；请结合用户附带的页面截图作答）"
            }

            // Entire PDF fits within 160K budget -> send 100% of EVERY page verbatim!
            if totalChars <= maxContextChars {
                var out = "PDF 文档：《\(title)》（共 \(pageCount) 页，当前阅读第 \(currentPage + 1) 页，以下为全部 \(pageCount) 页完整全文）：\n\n"
                for item in pageTexts {
                    out += "[第 \(item.index + 1) 页]\n\(item.text)\n\n"
                }
                return out
            }

            // Very long PDF book (> 160K chars): guarantee full-book coverage across ALL pages
            // (opening + current reading window + keyword matches + per-page excerpts for every other page).
            var priorityIndices = Set<Int>()
            for i in 0..<min(4, pageCount) {
                priorityIndices.insert(i)
            }
            let windowStart = max(0, currentPage - 2)
            let windowEnd = min(pageCount - 1, currentPage + 2)
            for i in windowStart...windowEnd {
                priorityIndices.insert(i)
            }
            if pageCount > 4 {
                // Always include closing/conclusion pages too.
                priorityIndices.insert(pageCount - 1)
                priorityIndices.insert(pageCount - 2)
            }

            let keywords = extractKeywords(from: question)
            if !keywords.isEmpty {
                let scored: [(index: Int, score: Int)] = pageTexts
                    .filter { !priorityIndices.contains($0.index) }
                    .map { item in
                        (item.index, relevanceScore(text: item.text, keywords: keywords))
                    }
                    .filter { $0.score > 0 }
                    .sorted { $0.score > $1.score }

                for match in scored.prefix(10) {
                    priorityIndices.insert(match.index)
                }
            }

            let priorityChars = pageTexts
                .filter { priorityIndices.contains($0.index) }
                .reduce(0) { $0 + $1.text.count + 18 }
            let remainingCount = max(1, pageTexts.count - priorityIndices.count)
            let remainingBudget = max(0, maxContextChars - priorityChars - 600)
            let excerptPerOtherPage = min(2_200, max(320, remainingBudget / remainingCount))

            var out = "PDF 文档：《\(title)》（共 \(pageCount) 页，当前阅读第 \(currentPage + 1) 页；全文超过单次上下文上限，以下包含重点页面的完整全文及全书其余每一页的摘要节选）：\n\n"
            var used = out.count
            for item in pageTexts {
                let isPriority = priorityIndices.contains(item.index)
                let body: String
                if isPriority || item.text.count <= excerptPerOtherPage {
                    body = item.text
                } else {
                    body = String(item.text.prefix(excerptPerOtherPage)) + "…（本页后续省略）"
                }
                let section = "[第 \(item.index + 1) 页]\n\(body)\n\n"
                if used + section.count > maxContextChars {
                    let remaining = max(0, maxContextChars - used)
                    if remaining > 300 {
                        out += String(section.prefix(remaining)) + "…\n"
                    }
                    break
                }
                out += section
                used += section.count
            }
            return out
        }.value
    }

    static func buildTXTContext(
        fullText: String,
        title: String,
        chapterTitles: [(title: String, offset: Int)],
        currentOffset: Int,
        selectedPages: Set<Int>? = nil,
        pageRanges: [NSRange]? = nil,
        question: String
    ) async -> String {
        await Task.detached(priority: .userInitiated) {
            let nsText = fullText as NSString
            let totalLength = nsText.length
            guard totalLength > 0 else {
                return "TXT 书籍：《\(title)》"
            }

            // 1. Explicit user-selected pages mode
            if let explicit = selectedPages,
               let pageRanges,
               !pageRanges.isEmpty {
                let validPages = explicit.filter { $0 >= 0 && $0 < pageRanges.count }.sorted()
                if !validPages.isEmpty {
                    let rangeLabel = AIPageScope.compactRangeStrings(from: validPages).joined(separator: ", ")
                    var out = "TXT 书籍：《\(title)》（共 \(pageRanges.count) 页；用户指定仅参考第 \(rangeLabel) 页）：\n\n"
                    var used = out.count
                    for idx in validPages {
                        let r = pageRanges[idx]
                        let safeLoc = min(max(r.location, 0), totalLength)
                        let safeLen = min(max(r.length, 0), totalLength - safeLoc)
                        let pageText = nsText.substring(with: NSRange(location: safeLoc, length: safeLen))
                        let section = "[第 \(idx + 1) 页]\n\(pageText)\n\n"
                        if used + section.count > maxContextChars {
                            let remaining = max(0, maxContextChars - used)
                            if remaining > 300 {
                                out += String(section.prefix(remaining)) + "…\n"
                            }
                            break
                        }
                        out += section
                        used += section.count
                    }
                    return out
                }
            }

            // 2. Entire book fits within context budget -> provide full text verbatim!
            if totalLength <= maxContextChars {
                return "TXT 书籍：《\(title)》（共 \(totalLength) 字，以下为完整全文）：\n\n\(fullText)"
            }

            var out = "TXT 书籍：《\(title)》（全书约 \(totalLength) 字，当前阅读进度约 \(Int(Double(currentOffset) / Double(max(1, totalLength)) * 100))%）。\n"

            if !chapterTitles.isEmpty {
                let tocSample = chapterTitles.prefix(60).map(\.title).joined(separator: " / ")
                out += "章节目录概览：\(tocSample)\(chapterTitles.count > 60 ? " …（共 \(chapterTitles.count) 章）" : "")\n\n"
            }

            // 1. Generous window around current reading position (~32,000 chars).
            let halfWindow = 16_000
            let clampedOffset = min(max(currentOffset, 0), totalLength)
            let winStart = max(0, clampedOffset - halfWindow)
            let winEnd = min(totalLength, clampedOffset + halfWindow)
            let windowSlice = nsText.substring(with: NSRange(location: winStart, length: winEnd - winStart))
            out += "=== 当前阅读位置附近内容 ===\n\(windowSlice)\n\n"

            // 2. Book opening (~5,000 chars) if not already covered.
            if winStart > 2_000 {
                let headLen = min(5_000, winStart)
                let headSlice = nsText.substring(with: NSRange(location: 0, length: headLen))
                out += "=== 全书开头节选 ===\n\(headSlice)\n\n"
            }

            // 3. Keyword-matched passages across the ENTIRE book for whole-book questions.
            let keywords = extractKeywords(from: question)
            let remainingBudget = max(0, maxContextChars - out.count - 400)
            if !keywords.isEmpty, remainingBudget > 2_000 {
                let chunkSize = 2_800
                let stride = 2_400
                var candidates: [(offset: Int, score: Int, text: String)] = []
                var pos = 0
                while pos < totalLength {
                    let len = min(chunkSize, totalLength - pos)
                    if pos + len < winStart || pos > winEnd {
                        let chunk = nsText.substring(with: NSRange(location: pos, length: len))
                        let score = relevanceScore(text: chunk, keywords: keywords)
                        if score > 0 {
                            candidates.append((pos, score, chunk))
                        }
                    }
                    pos += stride
                }

                let topChunks = candidates
                    .sorted { $0.score > $1.score }
                    .prefix(16)
                    .sorted { $0.offset < $1.offset }

                if !topChunks.isEmpty {
                    out += "=== 全书与提问最相关的检索片段 ===\n"
                    var added = 0
                    for chunk in topChunks {
                        let pct = Int(Double(chunk.offset) / Double(max(1, totalLength)) * 100)
                        let block = "[约全书 \(pct)% 处]\n\(chunk.text)\n\n"
                        if added + block.count > remainingBudget { break }
                        out += block
                        added += block.count
                    }
                }
            }

            return out
        }.value
    }

    /// Renders a PDF page (or an optional top-left normalized crop rect `[0, 1]`) as a crisp JPEG image
    /// suitable for sending to multimodal vision LLMs.
    static func renderPDFPageJPEG(
        fileURL: URL,
        pageIndex: Int,
        maxDimension: CGFloat = 1536,
        cropNormalizedRect: CGRect? = nil
    ) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(url: fileURL),
                  pageIndex >= 0,
                  pageIndex < doc.pageCount,
                  let page = doc.page(at: pageIndex)
            else {
                return nil
            }
            let mediaBounds = page.bounds(for: .mediaBox)
            let rotation = ((page.rotation % 360) + 360) % 360
            let uprightSize = (rotation == 90 || rotation == 270)
                ? CGSize(width: mediaBounds.height, height: mediaBounds.width)
                : mediaBounds.size
            guard uprightSize.width > 1, uprightSize.height > 1 else { return nil }

            let renderLongest: CGFloat = cropNormalizedRect != nil ? 2200 : maxDimension
            let scale = min(3.0, max(1.0, renderLongest / max(uprightSize.width, uprightSize.height)))
            let pixelW = max(1, Int((uprightSize.width * scale).rounded()))
            let pixelH = max(1, Int((uprightSize.height * scale).rounded()))

            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                      data: nil,
                      width: pixelW,
                      height: pixelH,
                      bitsPerComponent: 8,
                      bytesPerRow: 0,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else {
                return nil
            }

            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
            ctx.scaleBy(x: scale, y: scale)
            let drawTransform = page.transform(for: .mediaBox)
            ctx.concatenate(drawTransform)
            page.draw(with: .mediaBox, to: ctx)

            guard var cgImage = ctx.makeImage() else { return nil }

            if let norm = cropNormalizedRect {
                let x = min(max(norm.origin.x, 0), 1) * CGFloat(cgImage.width)
                let y = min(max(norm.origin.y, 0), 1) * CGFloat(cgImage.height)
                let w = min(max(norm.size.width, 0.02), 1 - norm.origin.x) * CGFloat(cgImage.width)
                let h = min(max(norm.size.height, 0.02), 1 - norm.origin.y) * CGFloat(cgImage.height)
                let cropRect = CGRect(x: x, y: y, width: w, height: h).integral
                if cropRect.width >= 8, cropRect.height >= 8, let cropped = cgImage.cropping(to: cropRect) {
                    cgImage = cropped
                }
            }

            return encodeJPEG(cgImage: cgImage, maxDimension: maxDimension, quality: 0.82)
        }.value
    }

    static func compressImageDataToJPEG(_ rawData: Data, maxDimension: CGFloat = 1536) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(rawData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else {
                return nil
            }
            return encodeJPEG(cgImage: cgImage, maxDimension: maxDimension, quality: 0.80)
        }.value
    }

    private static func encodeJPEG(cgImage: CGImage, maxDimension: CGFloat, quality: CGFloat) -> Data? {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        guard w > 0, h > 0 else { return nil }

        let finalImage: CGImage
        let longest = max(w, h)
        if longest > maxDimension {
            let ratio = maxDimension / longest
            let newW = max(1, Int((w * ratio).rounded()))
            let newH = max(1, Int((h * ratio).rounded()))
            if let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
               let ctx = CGContext(
                   data: nil,
                   width: newW,
                   height: newH,
                   bitsPerComponent: 8,
                   bytesPerRow: 0,
                   space: colorSpace,
                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ) {
                ctx.interpolationQuality = .high
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: newW, height: newH))
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: newW, height: newH))
                finalImage = ctx.makeImage() ?? cgImage
            } else {
                finalImage = cgImage
            }
        } else {
            finalImage = cgImage
        }

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, finalImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutableData as Data
    }

    static func extractPDFPageText(fileURL: URL, pageIndex: Int) async -> String {
        await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(url: fileURL) else { return "" }
            var chunks: [String] = []
            for idx in max(0, pageIndex - 1)...min(doc.pageCount - 1, pageIndex + 1) {
                let raw = normalizeWhitespace(doc.page(at: idx)?.string ?? "")
                if !raw.isEmpty {
                    chunks.append("[第 \(idx + 1) 页]\n\(raw)")
                }
            }
            let joined = chunks.joined(separator: "\n\n")
            return joined.count > 4_500 ? String(joined.prefix(4_500)) : joined
        }.value
    }

    static func extractTXTSurroundingText(fullText: String, range: TextRange) -> String {
        let nsText = fullText as NSString
        let total = nsText.length
        guard total > 0 else { return "" }
        let start = max(0, range.location - 1_200)
        let end = min(total, range.end + 1_200)
        guard end > start else { return "" }
        return nsText.substring(with: NSRange(location: start, length: end - start))
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractKeywords(from question: String) -> [String] {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var tokens: [String] = []
        // Latin/alphanumeric words >= 2 chars
        let asciiParts = trimmed.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        tokens.append(contentsOf: asciiParts)

        // Chinese 2-char bigrams for strong CJK substring matching without external tokenizers
        let cjkScalars = trimmed.unicodeScalars.filter {
            (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
        }
        let cjkChars = cjkScalars.map { Character($0) }
        let stopWords: Set<String> = [
            "什么", "怎么", "为什么", "如何", "哪些", "这个", "那个", "一下", "帮我",
            "总结", "分析", "解释", "介绍", "内容", "问题", "关于", "本书", "这篇",
            "文章", "论文", "章节", "里面", "主要", "可以", "请问"
        ]
        if cjkChars.count >= 2 {
            for i in 0..<(cjkChars.count - 1) {
                let bigram = String([cjkChars[i], cjkChars[i + 1]])
                if !stopWords.contains(bigram) {
                    tokens.append(bigram)
                }
            }
        }

        // Deduplicate preserving order
        var seen = Set<String>()
        return tokens.filter { seen.insert($0).inserted }.prefix(24).map { $0 }
    }

    private static func relevanceScore(text: String, keywords: [String]) -> Int {
        let lowered = text.lowercased()
        var score = 0
        for kw in keywords {
            if lowered.contains(kw) {
                score += kw.count >= 4 ? 3 : 2
            }
        }
        return score
    }
}
