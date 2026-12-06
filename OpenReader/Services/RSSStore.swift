import Foundation
import Observation

@Observable
@MainActor
final class RSSStore {
    private(set) var feeds: [RSSFeed] = []
    private(set) var articlesByFeed: [UUID: [RSSArticle]] = [:]
    private(set) var refreshingFeedIDs: Set<UUID> = []
    private(set) var lastErrorByFeed: [UUID: String] = [:]
    private(set) var revision = 0

    private let directoryURL: URL
    private let feedsIndexURL: URL
    private let fileManager = FileManager.default
    private var onMutation: (() -> Void)?

    private static let maxStoredArticlesPerFeed = 80

    init(directoryURL: URL) {
        self.directoryURL = directoryURL
        self.feedsIndexURL = directoryURL.appendingPathComponent("feeds.json", isDirectory: false)
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        loadAllFromDisk()
    }

    func attachMutationHandler(_ handler: @escaping () -> Void) {
        onMutation = handler
    }

    func reloadAllFromDisk() {
        feeds = []
        articlesByFeed = [:]
        lastErrorByFeed = [:]
        loadAllFromDisk()
        revision += 1
    }

    // MARK: - Queries

    func feed(id: UUID) -> RSSFeed? {
        feeds.first(where: { $0.id == id })
    }

    func articles(for feedID: UUID) -> [RSSArticle] {
        articlesByFeed[feedID] ?? []
    }

    func unreadCount(for feedID: UUID) -> Int {
        (articlesByFeed[feedID] ?? []).reduce(0) { $0 + ($1.isRead ? 0 : 1) }
    }

    var totalUnreadCount: Int {
        feeds.reduce(0) { $0 + unreadCount(for: $1.id) }
    }

    func latestHeadline(for feedID: UUID) -> String? {
        articlesByFeed[feedID]?.first?.title
    }

    func isRefreshing(_ feedID: UUID) -> Bool {
        refreshingFeedIDs.contains(feedID)
    }

    // MARK: - Subscription CRUD

    /// Subscribes to an already-fetched feed (or updates an existing subscription matching the same URL).
    @discardableResult
    func subscribe(
        parsed: ParsedRSSFeed,
        customTitle: String? = nil,
        accentHex: UInt32? = nil,
        categoryIDs: [UUID] = []
    ) -> RSSFeed {
        let normalizedKey = RSSFeed.normalizeFeedURL(parsed.resolvedFeedURL).lowercased()
        let now = Date()

        if let existingIdx = feeds.firstIndex(where: { $0.normalizedFeedURLKey == normalizedKey }) {
            let existingID = feeds[existingIdx].id
            if let customTitle, !customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                feeds[existingIdx].title = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let accentHex {
                feeds[existingIdx].accentHex = accentHex
            }
            if !categoryIDs.isEmpty {
                feeds[existingIdx].categoryIDs = Array(Set(feeds[existingIdx].categoryIDs).union(categoryIDs))
            }
            feeds[existingIdx].siteURL = parsed.siteURL ?? feeds[existingIdx].siteURL
            if !parsed.summary.isEmpty {
                feeds[existingIdx].summary = parsed.summary
            }
            feeds[existingIdx].lastFetchedAt = now
            feeds[existingIdx].updatedAt = now

            mergeFetchedArticles(parsed.articles, into: existingID)
            sortFeeds()
            revision += 1
            persistFeedsIndex()
            return feeds.first(where: { $0.id == existingID }) ?? feeds[0]
        }

        let resolvedTitle: String = {
            if let customTitle, !customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return parsed.title
        }()

        let chosenAccent = accentHex ?? RSSFeed.paletteHexes[feeds.count % RSSFeed.paletteHexes.count]
        let feed = RSSFeed(
            title: resolvedTitle,
            feedURL: parsed.resolvedFeedURL,
            siteURL: parsed.siteURL,
            summary: parsed.summary,
            accentHex: chosenAccent,
            categoryIDs: categoryIDs,
            createdAt: now,
            updatedAt: now,
            lastFetchedAt: now,
            lastOpenedAt: now
        )
        feeds.insert(feed, at: 0)
        articlesByFeed[feed.id] = Self.trimmedSortedArticles(parsed.articles)
        sortFeeds()
        revision += 1
        persistArticles(for: feed.id)
        persistFeedsIndex()
        return feed
    }

    /// Adds a subscription from OPML without requiring immediate network round-trip per entry.
    @discardableResult
    func addSubscriptionsFromOPML(_ entries: [OPMLSubscriptionEntry], categoryIDs: [UUID] = []) -> Int {
        let now = Date()
        var existingKeys = Set(feeds.map(\.normalizedFeedURLKey))
        var addedCount = 0

        for entry in entries {
            let key = RSSFeed.normalizeFeedURL(entry.feedURL).lowercased()
            guard !key.isEmpty, !existingKeys.contains(key) else { continue }
            existingKeys.insert(key)

            let accent = RSSFeed.paletteHexes[(feeds.count + addedCount) % RSSFeed.paletteHexes.count]
            let feed = RSSFeed(
                title: entry.title,
                feedURL: entry.feedURL,
                siteURL: entry.siteURL,
                summary: "",
                accentHex: accent,
                categoryIDs: categoryIDs,
                createdAt: now,
                updatedAt: now
            )
            feeds.append(feed)
            addedCount += 1
        }

        if addedCount > 0 {
            sortFeeds()
            revision += 1
            persistFeedsIndex()
        }
        return addedCount
    }

    func refreshFeed(_ feedID: UUID) async throws -> Int {
        guard let target = feed(id: feedID) else { return 0 }
        guard !refreshingFeedIDs.contains(feedID) else { return 0 }

        refreshingFeedIDs.insert(feedID)
        lastErrorByFeed.removeValue(forKey: feedID)
        defer { refreshingFeedIDs.remove(feedID) }

        do {
            let parsed = try await RSSFeedService.fetchFeed(from: target.feedURL, allowAutoDiscovery: true)
            let beforeCount = Set((articlesByFeed[feedID] ?? []).map(\.id)).count
            mergeFetchedArticles(parsed.articles, into: feedID)
            let afterCount = Set((articlesByFeed[feedID] ?? []).map(\.id)).count
            let newCount = max(0, afterCount - beforeCount)

            if let idx = feeds.firstIndex(where: { $0.id == feedID }) {
                let now = Date()
                feeds[idx].feedURL = parsed.resolvedFeedURL
                if feeds[idx].siteURL == nil || feeds[idx].siteURL?.isEmpty == true {
                    feeds[idx].siteURL = parsed.siteURL
                }
                if feeds[idx].summary.isEmpty && !parsed.summary.isEmpty {
                    feeds[idx].summary = parsed.summary
                }
                feeds[idx].lastFetchedAt = now
                if newCount > 0 {
                    feeds[idx].updatedAt = now
                }
                sortFeeds()
                persistFeedsIndex()
            }
            revision += 1
            return newCount
        } catch {
            lastErrorByFeed[feedID] = error.localizedDescription
            throw error
        }
    }

    func refreshAllFeeds() async -> (refreshed: Int, newArticles: Int, failed: Int) {
        let targets = feeds.map(\.id)
        var refreshed = 0
        var newArticles = 0
        var failed = 0
        for id in targets {
            do {
                let delta = try await refreshFeed(id)
                refreshed += 1
                newArticles += delta
            } catch {
                failed += 1
            }
        }
        return (refreshed, newArticles, failed)
    }

    func renameFeed(_ feedID: UUID, title: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let idx = feeds.firstIndex(where: { $0.id == feedID }),
              feeds[idx].title != cleaned
        else { return }
        feeds[idx].title = cleaned
        feeds[idx].updatedAt = .now
        revision += 1
        persistFeedsIndex()
    }

    func updateAccent(_ feedID: UUID, accentHex: UInt32) {
        guard let idx = feeds.firstIndex(where: { $0.id == feedID }),
              feeds[idx].accentHex != accentHex
        else { return }
        feeds[idx].accentHex = accentHex
        feeds[idx].updatedAt = .now
        revision += 1
        persistFeedsIndex()
    }

    func markOpened(_ feedID: UUID) {
        guard let idx = feeds.firstIndex(where: { $0.id == feedID }) else { return }
        feeds[idx].lastOpenedAt = .now
        sortFeeds()
        revision += 1
        persistFeedsIndex()
    }

    func toggleCategory(_ categoryID: UUID, for feedID: UUID) {
        guard let idx = feeds.firstIndex(where: { $0.id == feedID }) else { return }
        if let existing = feeds[idx].categoryIDs.firstIndex(of: categoryID) {
            feeds[idx].categoryIDs.remove(at: existing)
        } else {
            feeds[idx].categoryIDs.append(categoryID)
        }
        feeds[idx].updatedAt = .now
        revision += 1
        persistFeedsIndex()
    }

    func removeCategoryFromAll(_ categoryID: UUID) {
        var changed = false
        for i in feeds.indices {
            let before = feeds[i].categoryIDs.count
            feeds[i].categoryIDs.removeAll { $0 == categoryID }
            if feeds[i].categoryIDs.count != before {
                feeds[i].updatedAt = .now
                changed = true
            }
        }
        if changed {
            revision += 1
            persistFeedsIndex()
        }
    }

    func deleteFeed(_ feedID: UUID) {
        let before = feeds.count
        feeds.removeAll { $0.id == feedID }
        guard feeds.count != before else { return }
        articlesByFeed.removeValue(forKey: feedID)
        lastErrorByFeed.removeValue(forKey: feedID)
        try? fileManager.removeItem(at: articlesURL(for: feedID))
        revision += 1
        persistFeedsIndex()
    }

    // MARK: - Article Read / Star State

    func markArticleRead(_ articleID: String, in feedID: UUID, isRead: Bool = true) {
        guard var list = articlesByFeed[feedID],
              let idx = list.firstIndex(where: { $0.id == articleID }),
              list[idx].isRead != isRead
        else { return }
        list[idx].isRead = isRead
        list[idx].stateUpdatedAt = .now
        articlesByFeed[feedID] = list
        revision += 1
        persistArticles(for: feedID)
    }

    func toggleArticleStar(_ articleID: String, in feedID: UUID) {
        guard var list = articlesByFeed[feedID],
              let idx = list.firstIndex(where: { $0.id == articleID })
        else { return }
        list[idx].isStarred.toggle()
        list[idx].stateUpdatedAt = .now
        articlesByFeed[feedID] = list
        revision += 1
        persistArticles(for: feedID)
    }

    func markAllRead(in feedID: UUID) {
        guard var list = articlesByFeed[feedID] else { return }
        let now = Date()
        var changed = false
        for idx in list.indices where !list[idx].isRead {
            list[idx].isRead = true
            list[idx].stateUpdatedAt = now
            changed = true
        }
        guard changed else { return }
        articlesByFeed[feedID] = list
        revision += 1
        persistArticles(for: feedID)
    }

    // MARK: - Merge & Persistence Helpers

    private func mergeFetchedArticles(_ incoming: [RSSArticle], into feedID: UUID) {
        let existing = articlesByFeed[feedID] ?? []
        var map: [String: RSSArticle] = [:]
        for old in existing {
            map[old.id] = old
        }
        for fresh in incoming {
            if let old = map[fresh.id] {
                var merged = fresh
                // Preserve user's read & star status across refreshes
                merged.isRead = old.isRead
                merged.isStarred = old.isStarred
                merged.stateUpdatedAt = old.stateUpdatedAt
                if merged.contentMarkdown.count < old.contentMarkdown.count {
                    merged.contentMarkdown = old.contentMarkdown
                }
                if merged.imageURL == nil {
                    merged.imageURL = old.imageURL
                }
                map[fresh.id] = merged
            } else {
                map[fresh.id] = fresh
            }
        }
        articlesByFeed[feedID] = Self.trimmedSortedArticles(Array(map.values))
        persistArticles(for: feedID)
    }

    nonisolated static func trimmedSortedArticles(_ articles: [RSSArticle]) -> [RSSArticle] {
        let sorted = articles.sorted { lhs, rhs in
            if lhs.sortDate != rhs.sortDate {
                return lhs.sortDate > rhs.sortDate
            }
            return lhs.id < rhs.id
        }
        if sorted.count <= maxStoredArticlesPerFeed {
            return sorted
        }
        // Keep latest N articles plus any older starred articles
        let head = Array(sorted.prefix(maxStoredArticlesPerFeed))
        let headIDs = Set(head.map(\.id))
        let extraStarred = sorted.dropFirst(maxStoredArticlesPerFeed).filter { $0.isStarred && !headIDs.contains($0.id) }
        return head + extraStarred
    }

    private func articlesURL(for feedID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(feedID.uuidString).articles.json", isDirectory: false)
    }

    private func loadAllFromDisk() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if fileManager.fileExists(atPath: feedsIndexURL.path),
           let data = try? Data(contentsOf: feedsIndexURL),
           let decoded = try? decoder.decode([RSSFeed].self, from: data) {
            feeds = decoded
            sortFeeds()
        }

        for feed in feeds {
            let url = articlesURL(for: feed.id)
            if fileManager.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url),
               let payload = try? decoder.decode(RSSFeedArticlesPayload.self, from: data) {
                articlesByFeed[feed.id] = Self.trimmedSortedArticles(payload.articles)
            }
        }
    }

    private func persistFeedsIndex() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(feeds) else { return }
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try? data.write(to: feedsIndexURL, options: .atomic)
        onMutation?()
    }

    private func persistArticles(for feedID: UUID) {
        let payload = RSSFeedArticlesPayload(
            feedID: feedID,
            articles: articlesByFeed[feedID] ?? [],
            updatedAt: .now
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload) else { return }
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try? data.write(to: articlesURL(for: feedID), options: .atomic)
        onMutation?()
    }

    private func sortFeeds() {
        feeds.sort { lhs, rhs in
            if lhs.activityDate != rhs.activityDate {
                return lhs.activityDate > rhs.activityDate
            }
            return lhs.createdAt > rhs.createdAt
        }
    }
}
