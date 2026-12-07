import Foundation
import CryptoKit

nonisolated struct RSSFeed: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    var title: String
    var feedURL: String
    var siteURL: String?
    var summary: String
    var accentHex: UInt32
    var categoryIDs: [UUID]
    var createdAt: Date
    var updatedAt: Date
    var lastFetchedAt: Date?
    var lastOpenedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        feedURL: String,
        siteURL: String? = nil,
        summary: String = "",
        accentHex: UInt32 = RSSFeed.paletteHexes[0],
        categoryIDs: [UUID] = [],
        createdAt: Date = .now,
        updatedAt: Date = .now,
        lastFetchedAt: Date? = nil,
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.feedURL = feedURL
        self.siteURL = siteURL
        self.summary = summary
        self.accentHex = accentHex
        self.categoryIDs = categoryIDs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastFetchedAt = lastFetchedAt
        self.lastOpenedAt = lastOpenedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, feedURL, siteURL, summary, accentHex, categoryIDs, createdAt, updatedAt, lastFetchedAt, lastOpenedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        feedURL = try container.decode(String.self, forKey: .feedURL)
        siteURL = try container.decodeIfPresent(String.self, forKey: .siteURL)
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        accentHex = try container.decodeIfPresent(UInt32.self, forKey: .accentHex) ?? Self.paletteHexes[0]
        categoryIDs = try container.decodeIfPresent([UUID].self, forKey: .categoryIDs) ?? []
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        lastFetchedAt = try container.decodeIfPresent(Date.self, forKey: .lastFetchedAt)
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
    }

    var activityDate: Date {
        max(lastOpenedAt ?? createdAt, updatedAt)
    }

    var hostDisplay: String {
        let candidate = (siteURL?.isEmpty == false ? siteURL! : feedURL)
        if let host = URL(string: candidate)?.host, !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return feedURL
    }

    var normalizedFeedURLKey: String {
        Self.normalizeFeedURL(feedURL).lowercased()
    }

    static func normalizeFeedURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if !trimmed.contains("://") {
            trimmed = "https://" + trimmed
        }
        if trimmed.hasSuffix("/") && trimmed.count > 10 {
            trimmed.removeLast()
        }
        return trimmed
    }

    /// Curated warm editorial magazine palette harmonizing with OpenReader's library covers.
    static let paletteHexes: [UInt32] = [
        0xB55A38, // Terracotta
        0x36556B, // Deep Ink Blue
        0x486A54, // Sage Forest
        0x7D4353, // Editorial Burgundy
        0xA67834, // Ochre Amber
        0x4E5166  // Warm Slate
    ]
}

nonisolated struct RSSArticle: Codable, Hashable, Identifiable, Sendable {
    let id: String
    var title: String
    var link: String
    var author: String
    var publishedAt: Date?
    var summary: String
    var contentMarkdown: String
    var imageURL: String?
    var isRead: Bool
    var isStarred: Bool
    var stateUpdatedAt: Date

    init(
        id: String,
        title: String,
        link: String,
        author: String = "",
        publishedAt: Date? = nil,
        summary: String = "",
        contentMarkdown: String = "",
        imageURL: String? = nil,
        isRead: Bool = false,
        isStarred: Bool = false,
        stateUpdatedAt: Date = .distantPast
    ) {
        self.id = id
        self.title = title
        self.link = link
        self.author = author
        self.publishedAt = publishedAt
        self.summary = summary
        self.contentMarkdown = contentMarkdown
        self.imageURL = imageURL
        self.isRead = isRead
        self.isStarred = isStarred
        self.stateUpdatedAt = stateUpdatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, link, author, publishedAt, summary, contentMarkdown, imageURL, isRead, isStarred, stateUpdatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        link = try container.decodeIfPresent(String.self, forKey: .link) ?? ""
        author = try container.decodeIfPresent(String.self, forKey: .author) ?? ""
        publishedAt = try container.decodeIfPresent(Date.self, forKey: .publishedAt)
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        contentMarkdown = try container.decodeIfPresent(String.self, forKey: .contentMarkdown) ?? ""
        imageURL = try container.decodeIfPresent(String.self, forKey: .imageURL)
        isRead = try container.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
        isStarred = try container.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
        stateUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .stateUpdatedAt) ?? .distantPast
    }

    /// Deterministic article ID so Mac and iPad fetching the same feed merge cleanly without duplicates.
    static func deterministicID(guid: String?, link: String, title: String) -> String {
        let seed: String
        if let guid, !guid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            seed = "guid:\(guid.trimmingCharacters(in: .whitespacesAndNewlines))"
        } else if !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            seed = "link:\(link.trimmingCharacters(in: .whitespacesAndNewlines))"
        } else {
            seed = "title:\(title.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
        let digest = SHA256.hash(data: Data(seed.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    var readableBodyMarkdown: String {
        let trimmed = contentMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return summary.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var sortDate: Date {
        publishedAt ?? .distantPast
    }

    /// Deterministic UUID for persisting per-article AI Q&A conversations in `AIStore` (and syncing via iCloud).
    var aiConversationID: UUID {
        let digest = Array(SHA256.hash(data: Data("rss-article-ai:\(id)".utf8)))
        let bytes: uuid_t = (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], (digest[6] & 0x0F) | 0x50, digest[7],
            (digest[8] & 0x3F) | 0x80, digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        )
        return UUID(uuid: bytes)
    }
}

nonisolated struct RSSFeedArticlesPayload: Codable, Hashable, Sendable {
    var feedID: UUID
    var articles: [RSSArticle]
    var updatedAt: Date

    init(feedID: UUID, articles: [RSSArticle] = [], updatedAt: Date = .now) {
        self.feedID = feedID
        self.articles = articles
        self.updatedAt = updatedAt
    }
}

struct RSSPresetFeed: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let feedURL: String
    let accentHex: UInt32

    static var curated: [RSSPresetFeed] {
        [
            RSSPresetFeed(
                id: "arxiv-ai",
                title: "arXiv cs.AI",
                subtitle: L10n.tr("人工智能最新预印本论文"),
                feedURL: "https://rss.arxiv.org/rss/cs.AI",
                accentHex: 0x36556B
            ),
            RSSPresetFeed(
                id: "arxiv-ro",
                title: "arXiv cs.RO",
                subtitle: L10n.tr("机器人与具身智能最新论文"),
                feedURL: "https://rss.arxiv.org/rss/cs.RO",
                accentHex: 0x486A54
            ),
            RSSPresetFeed(
                id: "hn",
                title: "Hacker News",
                subtitle: L10n.tr("技术与创业精选热榜"),
                feedURL: "https://hnrss.org/frontpage",
                accentHex: 0xB55A38
            ),
            RSSPresetFeed(
                id: "ruanyifeng",
                title: "阮一峰的网络日志",
                subtitle: L10n.tr("科技爱好者周刊与技术随笔"),
                feedURL: "https://www.ruanyifeng.com/blog/atom.xml",
                accentHex: 0x7D4353
            ),
            RSSPresetFeed(
                id: "sspai",
                title: "少数派",
                subtitle: L10n.tr("数字生活、效率工具与深度评测"),
                feedURL: "https://sspai.com/feed",
                accentHex: 0xA67834
            ),
            RSSPresetFeed(
                id: "simon",
                title: "Simon Willison's Weblog",
                subtitle: L10n.tr("LLM 工程实践与开源动态"),
                feedURL: "https://simonwillison.net/atom/everything/",
                accentHex: 0x4E5166
            )
        ]
    }
}
