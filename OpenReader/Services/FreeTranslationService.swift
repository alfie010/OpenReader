import Foundation

nonisolated struct FreeTranslationResult: Sendable, Equatable {
    let translatedText: String
    let providerName: String
    let detectedLanguage: String?
}

nonisolated enum FreeTranslationError: LocalizedError, Sendable {
    case emptyInput
    case allProvidersFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return L10n.tr("未选中可翻译的文本")
        case .allProvidersFailed(let detail):
            if detail.isEmpty {
                return L10n.tr("翻译服务暂时不可用，请检查网络连接后重试")
            }
            return L10n.fmt("翻译失败（%@），请检查网络连接后重试", detail)
        }
    }
}

/// Free, zero-API-key Chinese translation service with automatic multi-provider failover:
/// 1. Microsoft Edge Translate (fast, high quality, works directly in Mainland China & globally)
/// 2. Google Translate free `gtx` endpoint
/// 3. MyMemory open translation API
actor FreeTranslationService {
    static let shared = FreeTranslationService()

    private var cachedEdgeToken: String?
    private var edgeTokenExpiry: Date = .distantPast
    private var memoryCache: [String: FreeTranslationResult] = [:]

    func translateToChinese(_ rawText: String) async throws -> FreeTranslationResult {
        let cleaned = Self.normalizeForTranslation(rawText)
        guard !cleaned.isEmpty else {
            throw FreeTranslationError.emptyInput
        }
        if let cached = memoryCache[cleaned] {
            return cached
        }

        var lastError = ""

        // 1. Microsoft Edge Translate (free, China-friendly & global)
        do {
            let result = try await translateWithMicrosoftEdge(cleaned)
            storeCache(key: cleaned, value: result)
            return result
        } catch {
            lastError = error.localizedDescription
        }

        if Task.isCancelled { throw CancellationError() }

        // 2. Google Translate free gtx endpoint
        do {
            let result = try await translateWithGoogleGTX(cleaned)
            storeCache(key: cleaned, value: result)
            return result
        } catch {
            if lastError.isEmpty { lastError = error.localizedDescription }
        }

        if Task.isCancelled { throw CancellationError() }

        // 3. MyMemory open API fallback
        do {
            let result = try await translateWithMyMemory(cleaned)
            storeCache(key: cleaned, value: result)
            return result
        } catch {
            if lastError.isEmpty { lastError = error.localizedDescription }
        }

        throw FreeTranslationError.allProvidersFailed(lastError)
    }

    private func storeCache(key: String, value: FreeTranslationResult) {
        if memoryCache.count > 80 {
            memoryCache.removeAll()
        }
        memoryCache[key] = value
    }

    // MARK: - Provider 1: Microsoft Edge Free Translator

    private func fetchEdgeAuthToken() async throws -> String {
        if let token = cachedEdgeToken, Date() < edgeTokenExpiry {
            return token
        }
        guard let url = URL(string: "https://edge.microsoft.com/translate/auth") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, response) = try await makeSession().data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty
        else {
            throw URLError(.userAuthenticationRequired)
        }
        cachedEdgeToken = token
        edgeTokenExpiry = Date().addingTimeInterval(480) // 8 minutes
        return token
    }

    private func translateWithMicrosoftEdge(_ text: String) async throws -> FreeTranslationResult {
        let token = try await fetchEdgeAuthToken()
        guard let url = URL(string: "https://api-edge.cognitive.microsofttranslator.com/translate?from=&to=zh-Hans&api-version=3.0&includeSentenceLength=false") else {
            throw URLError(.badURL)
        }

        let chunks = Self.splitIntoChunks(text, maxLength: 3_500)
        var translatedParts: [String] = []
        var detected: String?

        for chunk in chunks {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 10
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [["Text": chunk]])

            let (data, response) = try await makeSession().data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            if http.statusCode == 401 {
                cachedEdgeToken = nil
                edgeTokenExpiry = .distantPast
                throw URLError(.userAuthenticationRequired)
            }
            guard (200...299).contains(http.statusCode),
                  let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = array.first,
                  let translations = first["translations"] as? [[String: Any]],
                  let translated = translations.first?["text"] as? String,
                  !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw URLError(.cannotParseResponse)
            }

            if detected == nil,
               let langDict = first["detectedLanguage"] as? [String: Any],
               let lang = langDict["language"] as? String {
                detected = lang
            }
            translatedParts.append(translated)
        }

        return FreeTranslationResult(
            translatedText: translatedParts.joined(separator: "\n"),
            providerName: "微软翻译",
            detectedLanguage: detected
        )
    }

    // MARK: - Provider 2: Google Translate Free GTX

    private func translateWithGoogleGTX(_ text: String) async throws -> FreeTranslationResult {
        let chunks = Self.splitIntoChunks(text, maxLength: 1_600)
        var translatedParts: [String] = []
        var detected: String?

        for chunk in chunks {
            var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
            components?.queryItems = [
                URLQueryItem(name: "client", value: "gtx"),
                URLQueryItem(name: "sl", value: "auto"),
                URLQueryItem(name: "tl", value: "zh-CN"),
                URLQueryItem(name: "dt", value: "t"),
                URLQueryItem(name: "q", value: chunk)
            ]
            guard let url = components?.url else {
                throw URLError(.badURL)
            }

            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

            let (data, response) = try await makeSession().data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  let segments = root.first as? [Any]
            else {
                throw URLError(.cannotParseResponse)
            }

            var joined = ""
            for seg in segments {
                if let pair = seg as? [Any], let piece = pair.first as? String {
                    joined += piece
                }
            }
            guard !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            if detected == nil, root.count > 2, let lang = root[2] as? String {
                detected = lang
            }
            translatedParts.append(joined)
        }

        return FreeTranslationResult(
            translatedText: translatedParts.joined(separator: "\n"),
            providerName: "Google 翻译",
            detectedLanguage: detected
        )
    }

    // MARK: - Provider 3: MyMemory Open API

    private func translateWithMyMemory(_ text: String) async throws -> FreeTranslationResult {
        let truncated = text.count > 480 ? String(text.prefix(480)) : text
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")
        components?.queryItems = [
            URLQueryItem(name: "q", value: truncated),
            URLQueryItem(name: "langpair", value: "en|zh-CN")
        ]
        guard let url = components?.url else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        let (data, response) = try await makeSession().data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responseData = json["responseData"] as? [String: Any],
              let translated = responseData["translatedText"] as? String,
              !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw URLError(.cannotParseResponse)
        }

        return FreeTranslationResult(
            translatedText: translated,
            providerName: "MyMemory",
            detectedLanguage: nil
        )
    }

    // MARK: - Helpers

    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }

    private static func normalizeForTranslation(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // De-hyphenate PDF line breaks (e.g., "general-\nization" -> "generalization").
        text = text.replacingOccurrences(of: "-\n", with: "")
        // Collapse soft single line breaks inside paragraphs into spaces, while preserving blank lines.
        text = text.replacingOccurrences(of: "\n\n+", with: "§PARA§", options: .regularExpression)
        text = text.replacingOccurrences(of: "\n", with: " ")
        text = text.replacingOccurrences(of: "§PARA§", with: "\n\n")
        text = text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitIntoChunks(_ text: String, maxLength: Int) -> [String] {
        guard text.count > maxLength else { return [text] }
        var chunks: [String] = []
        var current = ""
        for paragraph in text.components(separatedBy: "\n") {
            if current.isEmpty {
                if paragraph.count <= maxLength {
                    current = paragraph
                } else {
                    var start = paragraph.startIndex
                    while start < paragraph.endIndex {
                        let end = paragraph.index(start, offsetBy: maxLength, limitedBy: paragraph.endIndex) ?? paragraph.endIndex
                        chunks.append(String(paragraph[start..<end]))
                        start = end
                    }
                }
            } else if current.count + 1 + paragraph.count <= maxLength {
                current += "\n" + paragraph
            } else {
                chunks.append(current)
                current = paragraph
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }
}
