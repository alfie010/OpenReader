import Foundation
import Observation

@Observable
@MainActor
final class AIStore {
    private(set) var providers: [LLMProviderConfig] = []
    private(set) var activeProviderID: UUID?
    private(set) var revision = 0

    private let rootDirectory: URL
    private let providersURL: URL
    private let chatsDirectory: URL
    private let fileManager = FileManager.default
    private var loadedBooks: Set<UUID> = []
    private var conversationsByBook: [UUID: BookAIConversation] = [:]

    init(directoryURL: URL) {
        self.rootDirectory = directoryURL
        self.providersURL = directoryURL.appendingPathComponent("providers.json", isDirectory: false)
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
        guard fileManager.fileExists(atPath: providersURL.path),
              let data = try? Data(contentsOf: providersURL)
        else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(AIProvidersPayload.self, from: data) {
            providers = payload.providers
            if let activeID = payload.activeProviderID,
               providers.contains(where: { $0.id == activeID }) {
                activeProviderID = activeID
            } else {
                activeProviderID = providers.first?.id
            }
        }
    }

    private func persistProviders() {
        let payload = AIProvidersPayload(providers: providers, activeProviderID: activeProviderID)
        let url = providersURL
        let dir = rootDirectory
        Task.detached(priority: .utility) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(payload) else { return }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            #if os(iOS)
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            #endif
        }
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
