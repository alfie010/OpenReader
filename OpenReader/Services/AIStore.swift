import Foundation
import Observation

/// Local-only secret storage for LLM API keys (`SyncState/ai_secrets.local.json`).
/// Kept strictly outside iCloud sync so `AI/providers.json` never contains plaintext API keys.
nonisolated enum AISecretsFileStore {
    static let fileName = "ai_secrets.local.json"

    static func secretsURL(forLocalRoot localRoot: URL) -> URL {
        localRoot
            .appendingPathComponent("SyncState", isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    static func loadSecrets(from url: URL) -> [UUID: String] {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let rawMap = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        var result: [UUID: String] = [:]
        for (k, v) in rawMap {
            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if let uuid = UUID(uuidString: k), !trimmed.isEmpty {
                result[uuid] = trimmed
            }
        }
        return result
    }

    static func saveSecrets(_ secrets: [UUID: String], to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var rawMap: [String: String] = [:]
        for (id, key) in secrets {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                rawMap[id.uuidString] = trimmed
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(rawMap) else { return }

        #if os(iOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #endif
    }

    static func sanitizedProviders(_ providers: [LLMProviderConfig]) -> [LLMProviderConfig] {
        providers.map { provider in
            var clean = provider
            clean.apiKey = ""
            return clean
        }
    }

    static func sanitizeProvidersJSONData(_ data: Data) -> (data: Data, didStripKeys: Bool)? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(AIProvidersPayload.self, from: data) else {
            return nil
        }
        let hasAnyKey = payload.providers.contains {
            !$0.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard hasAnyKey else {
            return (data, false)
        }
        let cleanPayload = AIProvidersPayload(
            providers: sanitizedProviders(payload.providers),
            activeProviderID: payload.activeProviderID
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let cleanData = try? encoder.encode(cleanPayload) else {
            return nil
        }
        return (cleanData, true)
    }

    /// Migrates any legacy plaintext API keys found in `AI/providers.json` into
    /// `SyncState/ai_secrets.local.json`, then rewrites `AI/providers.json` with empty `apiKey` fields.
    static func migrateAndSanitizeProvidersFile(localRoot: URL) {
        let providersURL = localRoot
            .appendingPathComponent("AI", isDirectory: true)
            .appendingPathComponent("providers.json", isDirectory: false)
        guard FileManager.default.fileExists(atPath: providersURL.path),
              let data = try? Data(contentsOf: providersURL)
        else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(AIProvidersPayload.self, from: data) else {
            return
        }

        let legacyKeys = payload.providers.compactMap { provider -> (UUID, String)? in
            let key = provider.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty ? nil : (provider.id, key)
        }
        guard !legacyKeys.isEmpty else { return }

        let sURL = secretsURL(forLocalRoot: localRoot)
        var secrets = loadSecrets(from: sURL)
        var didUpdateSecrets = false
        for (id, key) in legacyKeys {
            if secrets[id]?.isEmpty ?? true {
                secrets[id] = key
                didUpdateSecrets = true
            }
        }
        if didUpdateSecrets {
            saveSecrets(secrets, to: sURL)
        }

        let cleanPayload = AIProvidersPayload(
            providers: sanitizedProviders(payload.providers),
            activeProviderID: payload.activeProviderID
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let cleanData = try? encoder.encode(cleanPayload) {
            #if os(iOS)
            try? cleanData.write(to: providersURL, options: [.atomic, .completeFileProtection])
            #else
            try? cleanData.write(to: providersURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: providersURL.path)
            #endif
        }
    }
}

@Observable
@MainActor
final class AIStore {
    private(set) var providers: [LLMProviderConfig] = []
    private(set) var activeProviderID: UUID?
    private(set) var revision = 0

    private let rootDirectory: URL
    private let localRootDirectory: URL
    private let providersURL: URL
    private let secretsURL: URL
    private let chatsDirectory: URL
    private let fileManager = FileManager.default
    private var loadedBooks: Set<UUID> = []
    private var conversationsByBook: [UUID: BookAIConversation] = [:]

    init(directoryURL: URL) {
        self.rootDirectory = directoryURL
        self.localRootDirectory = directoryURL.deletingLastPathComponent()
        self.providersURL = directoryURL.appendingPathComponent("providers.json", isDirectory: false)
        self.secretsURL = AISecretsFileStore.secretsURL(forLocalRoot: localRootDirectory)
        self.chatsDirectory = directoryURL.appendingPathComponent("Chats", isDirectory: true)
        try? fileManager.createDirectory(at: chatsDirectory, withIntermediateDirectories: true)
        loadProviders()
    }

    var activeProvider: LLMProviderConfig? {
        if let activeProviderID,
           let matched = providers.first(where: { $0.id == activeProviderID }) {
            return matched
        }
        return providers.first
    }

    var hasConfiguredProvider: Bool {
        providers.contains { $0.isReady }
    }

    // MARK: - Provider CRUD

    @discardableResult
    func saveProvider(_ config: LLMProviderConfig) -> LLMProviderConfig {
        var normalized = config
        normalized.name = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.baseURL = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.apiKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.systemPrompt = config.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.updatedAt = .now

        if let index = providers.firstIndex(where: { $0.id == normalized.id }) {
            let existing = providers[index]
            let metadataChanged = existing.name != normalized.name
                || existing.apiFormat != normalized.apiFormat
                || existing.baseURL != normalized.baseURL
                || existing.model != normalized.model
                || existing.systemPrompt != normalized.systemPrompt
            if !metadataChanged {
                // Local-only API key update should not dirty synced metadata timestamps.
                normalized.updatedAt = existing.updatedAt
            }
            providers[index] = normalized
        } else {
            providers.append(normalized)
            if activeProviderID == nil {
                activeProviderID = normalized.id
            }
        }
        revision += 1
        persistProviders()
        return normalized
    }

    func deleteProvider(id: UUID) {
        let before = providers.count
        providers.removeAll { $0.id == id }
        guard providers.count != before else { return }
        if activeProviderID == id {
            activeProviderID = providers.first?.id
        }
        revision += 1
        persistProviders()
    }

    func setActiveProvider(id: UUID) {
        guard providers.contains(where: { $0.id == id }) else { return }
        guard activeProviderID != id else { return }
        activeProviderID = id
        revision += 1
        persistProviders()
    }

    // MARK: - Per-Book Persistent Q&A Conversations

    func messages(for bookID: UUID) -> [AIChatMessage] {
        conversationsByBook[bookID]?.messages ?? []
    }

    func hasConversation(for bookID: UUID) -> Bool {
        if let loaded = conversationsByBook[bookID] {
            return !loaded.messages.isEmpty
        }
        return fileManager.fileExists(atPath: chatURL(for: bookID).path)
    }

    func loadConversationIfNeeded(for bookID: UUID) async {
        guard !loadedBooks.contains(bookID) else { return }
        let url = chatURL(for: bookID)

        let decoded: BookAIConversation? = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url)
            else {
                return nil
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try? decoder.decode(BookAIConversation.self, from: data)
        }.value

        guard !loadedBooks.contains(bookID) else { return }
        loadedBooks.insert(bookID)
        if let decoded, !decoded.messages.isEmpty {
            conversationsByBook[bookID] = decoded
            revision += 1
        }
    }

    @discardableResult
    func appendMessage(
        role: AIChatRole,
        content: String,
        thinkingContent: String? = nil,
        thinkingLevel: AIThinkingLevel? = nil,
        modelName: String? = nil,
        images: [AIAttachedImage]? = nil,
        to bookID: UUID,
        persistImmediately: Bool = true
    ) -> AIChatMessage {
        loadedBooks.insert(bookID)
        let message = AIChatMessage(
            role: role,
            content: content,
            thinkingContent: thinkingContent,
            thinkingLevel: thinkingLevel,
            modelName: modelName,
            images: images
        )
        var conversation = conversationsByBook[bookID] ?? BookAIConversation(bookID: bookID)
        conversation.messages.append(message)
        conversation.updatedAt = .now
        conversationsByBook[bookID] = conversation
        revision += 1
        if persistImmediately {
            persistConversation(conversation)
        }
        return message
    }

    func updateMessage(
        id: UUID,
        content: String,
        thinkingContent: String? = nil,
        in bookID: UUID,
        persistImmediately: Bool = false
    ) {
        guard var conversation = conversationsByBook[bookID],
              let index = conversation.messages.firstIndex(where: { $0.id == id })
        else {
            return
        }
        conversation.messages[index].content = content
        if let thinkingContent {
            conversation.messages[index].thinkingContent = thinkingContent.isEmpty ? nil : thinkingContent
        }
        conversation.updatedAt = .now
        conversationsByBook[bookID] = conversation
        revision += 1
        if persistImmediately {
            persistConversation(conversation)
        }
    }

    func persistConversation(for bookID: UUID) {
        guard let conversation = conversationsByBook[bookID] else { return }
        persistConversation(conversation)
    }

    func deleteMessage(id: UUID, in bookID: UUID) {
        guard var conversation = conversationsByBook[bookID] else { return }
        let before = conversation.messages.count
        conversation.messages.removeAll { $0.id == id }
        guard conversation.messages.count != before else { return }
        conversation.updatedAt = .now
        if conversation.messages.isEmpty {
            conversationsByBook.removeValue(forKey: bookID)
            removeChatFile(for: bookID)
        } else {
            conversationsByBook[bookID] = conversation
            persistConversation(conversation)
        }
        revision += 1
    }

    func clearConversation(for bookID: UUID) {
        loadedBooks.insert(bookID)
        conversationsByBook.removeValue(forKey: bookID)
        revision += 1
        removeChatFile(for: bookID)
    }

    func removeAll(for bookID: UUID) {
        loadedBooks.remove(bookID)
        conversationsByBook.removeValue(forKey: bookID)
        revision += 1
        removeChatFile(for: bookID)
    }

    func reloadAllFromDisk() {
        let previouslyLoaded = loadedBooks
        providers = []
        activeProviderID = nil
        loadProviders()

        loadedBooks.removeAll()
        conversationsByBook.removeAll()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for bookID in previouslyLoaded {
            let url = chatURL(for: bookID)
            if fileManager.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url),
               let decoded = try? decoder.decode(BookAIConversation.self, from: data),
               !decoded.messages.isEmpty {
                conversationsByBook[bookID] = decoded
            }
            loadedBooks.insert(bookID)
        }
        revision += 1
    }

    // MARK: - Persistence Helpers

    private func chatURL(for bookID: UUID) -> URL {
        chatsDirectory.appendingPathComponent("\(bookID.uuidString).json", isDirectory: false)
    }

    private func loadProviders() {
        AISecretsFileStore.migrateAndSanitizeProvidersFile(localRoot: localRootDirectory)

        guard fileManager.fileExists(atPath: providersURL.path),
              let data = try? Data(contentsOf: providersURL)
        else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(AIProvidersPayload.self, from: data) {
            let localSecrets = AISecretsFileStore.loadSecrets(from: secretsURL)
            providers = payload.providers.map { provider in
                var hydrated = provider
                hydrated.apiKey = localSecrets[provider.id] ?? ""
                return hydrated
            }
            if let activeID = payload.activeProviderID,
               providers.contains(where: { $0.id == activeID }) {
                activeProviderID = activeID
            } else {
                activeProviderID = providers.first?.id
            }
        }
    }

    private func persistProviders() {
        // 1. Save API keys strictly in local-only SyncState (never synced to iCloud).
        var secrets: [UUID: String] = [:]
        for provider in providers {
            let key = provider.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                secrets[provider.id] = key
            }
        }
        AISecretsFileStore.saveSecrets(secrets, to: secretsURL)

        // 2. Write sanitized provider metadata (apiKey always stripped) to AI/providers.json.
        let cleanPayload = AIProvidersPayload(
            providers: AISecretsFileStore.sanitizedProviders(providers),
            activeProviderID: activeProviderID
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(cleanPayload) else { return }

        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        if let existing = try? Data(contentsOf: providersURL), existing == data {
            return
        }
        #if os(iOS)
        try? data.write(to: providersURL, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: providersURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: providersURL.path)
        #endif
    }

    private func persistConversation(_ conversation: BookAIConversation) {
        let url = chatURL(for: conversation.bookID)
        let dir = chatsDirectory
        Task.detached(priority: .utility) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(conversation) else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private func removeChatFile(for bookID: UUID) {
        let url = chatURL(for: bookID)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
