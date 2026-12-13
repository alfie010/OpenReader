import Foundation
import CryptoKit
import Observation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Git-Like Sync Models

nonisolated struct SyncBlobRef: Codable, Hashable, Sendable {
    let sha256: String
    let size: Int64
    let modifiedAt: Date
}

nonisolated enum SyncMode: String, Codable, Hashable, Sendable {
    case incremental
    case fullPush
    case fullPull

    var title: String {
        switch self {
        case .incremental: L10n.tr("增量同步")
        case .fullPush: L10n.tr("全量推送")
        case .fullPull: L10n.tr("全量拉取")
        }
    }
}

nonisolated struct SyncCommitStats: Codable, Hashable, Sendable {
    var added: Int = 0
    var modified: Int = 0
    var deleted: Int = 0
    var uploadedBlobs: Int = 0
    var downloadedBlobs: Int = 0
    var transferredBytes: Int64 = 0
    var mergedConflicts: Int = 0

    var totalChangedFiles: Int {
        added + modified + deleted
    }
}

nonisolated struct SyncCommit: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let parentIDs: [String]
    let deviceID: String
    let deviceName: String
    let createdAt: Date
    let mode: SyncMode
    let summary: String
    let stats: SyncCommitStats
    let tree: [String: SyncBlobRef]

    var shortHash: String {
        String(id.prefix(7))
    }
}

nonisolated struct SyncHeadRef: Codable, Hashable, Sendable {
    let commitID: String
    let updatedAt: Date
    let deviceID: String
    let deviceName: String
}

nonisolated struct CachedFileHash: Codable, Hashable, Sendable {
    let size: Int64
    let modifiedAt: Date
    let sha256: String
}

nonisolated struct LocalSyncIndex: Codable, Hashable, Sendable {
    var baseCommitID: String?
    var baseTree: [String: SyncBlobRef] = [:]
    var lastSyncedAt: Date?
    var cachedHashes: [String: CachedFileHash] = [:]
}

nonisolated struct SyncedPreferences: Codable, Hashable, Sendable {
    /// Legacy optional field kept for decoding older snapshots; theme stays device-local.
    var theme: String?
    var typographyPreset: String
    var annotationColor: String
    var annotationStyle: String
    var thinkingLevel: String
    /// Legacy optional field kept for decoding older snapshots; no longer synced across devices.
    var libraryViewMode: String?
    var selectedCategory: String
    var updatedAt: Date
}

nonisolated struct WorkingTreeDiffSummary: Equatable, Sendable {
    var added: Int = 0
    var modified: Int = 0
    var deleted: Int = 0
    var totalTrackedFiles: Int = 0
    var totalTrackedBytes: Int64 = 0

    var hasChanges: Bool {
        added > 0 || modified > 0 || deleted > 0
    }

    var badgeText: String {
        guard hasChanges else { return L10n.tr("工作区干净") }
        var parts: [String] = []
        if added > 0 { parts.append("+\(added)") }
        if modified > 0 { parts.append("~\(modified)") }
        if deleted > 0 { parts.append("-\(deleted)") }
        return parts.joined(separator: " ")
    }
}

nonisolated enum ICloudSyncBackendInfo: Equatable, Sendable {
    case unavailable
    case ubiquityContainer(name: String)
    case iCloudDriveFolder(name: String)

    var isConfigured: Bool {
        switch self {
        case .unavailable: false
        case .ubiquityContainer, .iCloudDriveFolder: true
        }
    }

    var title: String {
        switch self {
        case .unavailable: L10n.tr("未绑定 iCloud 同步目录")
        case .ubiquityContainer(let name): L10n.fmt("iCloud 原生容器（%@）", name)
        case .iCloudDriveFolder(let name): L10n.fmt("iCloud 云盘 · %@", name)
        }
    }
}

nonisolated enum ICloudSyncStatus: Equatable, Sendable {
    case idle
    case syncing(stage: String, progress: Double)
    case succeeded(String)
    case failed(String)

    var isSyncing: Bool {
        if case .syncing = self { return true }
        return false
    }
}

nonisolated enum ICloudGitSyncError: LocalizedError, Sendable {
    case repositoryNotConfigured
    case bookmarkAccessDenied
    case remoteHeadMissing
    case remoteCommitMissing(String)
    case remoteBlobMissing(String)
    case fileOperationFailed(String)

    var errorDescription: String? {
        switch self {
        case .repositoryNotConfigured:
            return L10n.tr("尚未配置 iCloud 同步仓库。请先在下方选择一个 iCloud 云盘目录，或在 Xcode 中开启 iCloud Documents 能力。")
        case .bookmarkAccessDenied:
            return L10n.tr("无法访问已绑定的 iCloud 目录，请重新选择同步目录。")
        case .remoteHeadMissing:
            return L10n.tr("云端仓库尚无任何提交记录，请先在已有数据的设备上执行一次「增量同步」或「全量推送」。")
        case .remoteCommitMissing(let id):
            return L10n.fmt("云端提交对象尚未下载完成（%@），请稍候重试。", String(id.prefix(7)))
        case .remoteBlobMissing(let sha):
            return L10n.fmt("云端数据块尚未下载完成（%@），请确认 iCloud 网络正常后重试。", String(sha.prefix(8)))
        case .fileOperationFailed(let msg):
            return L10n.fmt("同步读写失败：%@", msg)
        }
    }
}

// MARK: - Observable MainActor Coordinator

@Observable
@MainActor
final class ICloudGitSyncEngine {
    static let ubiquityContainerID = "iCloud.com.alfie.OpenReader"
    private static let folderBookmarkDefaultsKey = "sync.icloud.folderBookmark"
    private static let folderNameDefaultsKey = "sync.icloud.folderName"
    private static let autoSyncDefaultsKey = "sync.icloud.autoIncremental"
    private static let deviceIDDefaultsKey = "sync.icloud.deviceID"

    private(set) var backend: ICloudSyncBackendInfo = .unavailable
    private(set) var status: ICloudSyncStatus = .idle
    private(set) var workingDiff = WorkingTreeDiffSummary()
    private(set) var lastSyncedAt: Date?
    private(set) var currentHeadCommitID: String?
    private(set) var recentCommits: [SyncCommit] = []
    var autoIncrementalSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoIncrementalSyncEnabled, forKey: Self.autoSyncDefaultsKey)
        }
    }

    private let localRootURL: URL
    private let localIndexURL: URL
    private let preferencesFileURL: URL
    private let deviceID: String
    private let deviceName: String
    private var autoSyncTask: Task<Void, Never>?
    private var onDidPullLocalChanges: (@MainActor () -> Void)?

    init(localRootURL: URL) {
        self.localRootURL = localRootURL
        let syncStateDir = localRootURL.appendingPathComponent("SyncState", isDirectory: true)
        try? FileManager.default.createDirectory(at: syncStateDir, withIntermediateDirectories: true)
        self.localIndexURL = syncStateDir.appendingPathComponent("local_index.json", isDirectory: false)
        self.preferencesFileURL = localRootURL.appendingPathComponent("preferences.json", isDirectory: false)

        if let existing = UserDefaults.standard.string(forKey: Self.deviceIDDefaultsKey), !existing.isEmpty {
            self.deviceID = existing
        } else {
            let fresh = UUID().uuidString
            UserDefaults.standard.set(fresh, forKey: Self.deviceIDDefaultsKey)
            self.deviceID = fresh
        }

        #if canImport(UIKit)
        self.deviceName = UIDevice.current.name
        #else
        self.deviceName = Host.current().localizedName ?? "Mac"
        #endif

        self.autoIncrementalSyncEnabled = UserDefaults.standard.object(forKey: Self.autoSyncDefaultsKey) as? Bool ?? true

        if let index = ICloudGitSyncWorker.readLocalIndex(from: localIndexURL) {
            self.lastSyncedAt = index.lastSyncedAt
            self.currentHeadCommitID = index.baseCommitID
        }

        Task {
            await refreshRepositoryStatus()
        }
    }

    func attachReloadHandler(_ handler: @escaping @MainActor () -> Void) {
        self.onDidPullLocalChanges = handler
    }

    // MARK: - Repository Binding

    func bindICloudDriveFolder(_ folderURL: URL) throws {
        let didAccess = folderURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }

        let bookmarkData: Data
        #if os(macOS)
        if let scoped = try? folderURL.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            bookmarkData = scoped
        } else {
            bookmarkData = try folderURL.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
        #else
        bookmarkData = try folderURL.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #endif

        UserDefaults.standard.set(bookmarkData, forKey: Self.folderBookmarkDefaultsKey)
        UserDefaults.standard.set(folderURL.lastPathComponent, forKey: Self.folderNameDefaultsKey)
        backend = .iCloudDriveFolder(name: folderURL.lastPathComponent)
        status = .idle

        Task {
            await refreshRepositoryStatus()
        }
    }

    func unbindICloudDriveFolder() {
        UserDefaults.standard.removeObject(forKey: Self.folderBookmarkDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.folderNameDefaultsKey)
        status = .idle
        recentCommits = []
        Task {
            await refreshRepositoryStatus()
        }
    }

    // MARK: - Auto-Sync Trigger

    func scheduleAutoIncrementalSync() {
        guard autoIncrementalSyncEnabled, backend.isConfigured, !status.isSyncing else { return }
        autoSyncTask?.cancel()
        autoSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self else { return }
            guard self.autoIncrementalSyncEnabled, self.backend.isConfigured, !self.status.isSyncing else { return }
            await self.syncIncremental(silent: true)
        }
    }

    // MARK: - Status & Git Log

    func refreshRepositoryStatus() async {
        exportPreferencesSnapshotIfChanged()

        let localRoot = localRootURL
        let indexURL = localIndexURL
        let bookmark = UserDefaults.standard.data(forKey: Self.folderBookmarkDefaultsKey)
        let folderName = UserDefaults.standard.string(forKey: Self.folderNameDefaultsKey)

        let result = await Task.detached(priority: .utility) {
            let resolved = ICloudGitSyncWorker.resolveRepository(
                bookmarkData: bookmark,
                savedFolderName: folderName
            )
            let diff = ICloudGitSyncWorker.computeWorkingDiff(
                localRoot: localRoot,
                localIndexURL: indexURL
            )
            var commits: [SyncCommit] = []
            var headID: String?
            if let repo = resolved.repoURL {
                let didStart = resolved.needsStopAccess ? resolved.accessURL?.startAccessingSecurityScopedResource() ?? false : false
                defer {
                    if didStart { resolved.accessURL?.stopAccessingSecurityScopedResource() }
                }
                headID = ICloudGitSyncWorker.readHeadRef(in: repo)?.commitID
                commits = ICloudGitSyncWorker.readRecentCommits(in: repo, limit: 12)
            }
            let localIndex = ICloudGitSyncWorker.readLocalIndex(from: indexURL)
            return (resolved.info, diff, commits, headID ?? localIndex?.baseCommitID, localIndex?.lastSyncedAt)
        }.value

        backend = result.0
        workingDiff = result.1
        recentCommits = result.2
        currentHeadCommitID = result.3
        lastSyncedAt = result.4
    }

    // MARK: - Sync Actions (Incremental / Full Push / Full Pull)

    func syncIncremental(silent: Bool = false) async {
        await performSync(mode: .incremental, silent: silent)
    }

    func syncFullPush() async {
        await performSync(mode: .fullPush, silent: false)
    }

    func syncFullPull() async {
        await performSync(mode: .fullPull, silent: false)
    }

    private func performSync(mode: SyncMode, silent: Bool) async {
        guard !status.isSyncing else { return }
        autoSyncTask?.cancel()

        if mode != .fullPull {
            exportPreferencesSnapshotIfChanged()
        }

        status = .syncing(stage: mode == .incremental ? "正在计算增量差异…" : "正在准备\(mode.title)…", progress: 0.08)

        let localRoot = localRootURL
        let indexURL = localIndexURL
        let bookmark = UserDefaults.standard.data(forKey: Self.folderBookmarkDefaultsKey)
        let folderName = UserDefaults.standard.string(forKey: Self.folderNameDefaultsKey)
        let devID = deviceID
        let devName = deviceName

        let onProgress: @Sendable (String, Double) -> Void = { [weak self] stage, progress in
            Task { @MainActor [weak self] in
                self?.status = .syncing(stage: stage, progress: progress)
            }
        }

        do {
            let outcome = try await Task.detached(priority: .userInitiated) {
                try ICloudGitSyncWorker.runSync(
                    mode: mode,
                    localRoot: localRoot,
                    localIndexURL: indexURL,
                    bookmarkData: bookmark,
                    savedFolderName: folderName,
                    deviceID: devID,
                    deviceName: devName,
                    onProgress: onProgress
                )
            }.value

            if outcome.didModifyLocalFiles {
                importPreferencesSnapshotIfPresent()
                onDidPullLocalChanges?()
            }

            backend = outcome.backendInfo
            workingDiff = outcome.postDiff
            recentCommits = outcome.recentCommits
            currentHeadCommitID = outcome.headCommitID
            lastSyncedAt = outcome.syncedAt

            if silent && outcome.stats.totalChangedFiles == 0 && outcome.stats.downloadedBlobs == 0 && outcome.stats.uploadedBlobs == 0 {
                status = .idle
            } else {
                status = .succeeded(outcome.message)
            }
        } catch {
            if silent {
                status = .idle
            } else {
                status = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Synced UserDefaults Snapshot (`preferences.json`)

    private func exportPreferencesSnapshotIfChanged() {
        let defaults = UserDefaults.standard
        let current = SyncedPreferences(
            theme: nil,
            typographyPreset: defaults.string(forKey: ReaderSettingsKeys.typographyPreset) ?? ReaderTypographyPreset.normal.rawValue,
            annotationColor: defaults.string(forKey: "reader.annotationColor") ?? AnnotationColor.amber.rawValue,
            annotationStyle: defaults.string(forKey: "reader.annotationStyle") ?? AnnotationStyle.highlight.rawValue,
            thinkingLevel: defaults.string(forKey: "reader.ai.thinkingLevel") ?? AIThinkingLevel.medium.rawValue,
            libraryViewMode: nil,
            selectedCategory: defaults.string(forKey: "library.selectedCategory") ?? "all",
            updatedAt: .now
        )

        if let existingData = try? Data(contentsOf: preferencesFileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let existing = try? decoder.decode(SyncedPreferences.self, from: existingData),
               existing.typographyPreset == current.typographyPreset,
               existing.annotationColor == current.annotationColor,
               existing.annotationStyle == current.annotationStyle,
               existing.thinkingLevel == current.thinkingLevel,
               existing.selectedCategory == current.selectedCategory {
                return
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(current) {
            try? data.write(to: preferencesFileURL, options: .atomic)
        }
    }

    private func importPreferencesSnapshotIfPresent() {
        guard let data = try? Data(contentsOf: preferencesFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let prefs = try? decoder.decode(SyncedPreferences.self, from: data) else { return }
        let defaults = UserDefaults.standard
        // Intentionally do NOT sync `reader.theme` or `library.viewMode` so each device keeps its own look.
        defaults.set(prefs.typographyPreset, forKey: ReaderSettingsKeys.typographyPreset)
        defaults.set(prefs.annotationColor, forKey: "reader.annotationColor")
        defaults.set(prefs.annotationStyle, forKey: "reader.annotationStyle")
        defaults.set(prefs.thinkingLevel, forKey: "reader.ai.thinkingLevel")
        defaults.set(prefs.selectedCategory, forKey: "library.selectedCategory")
    }
}

// MARK: - Background Git-Like Sync Engine Worker

nonisolated private enum ICloudGitSyncWorker {
    struct ResolvedRepo {
        let info: ICloudSyncBackendInfo
        let repoURL: URL?
        let accessURL: URL?
        let needsStopAccess: Bool
    }

    struct SyncOutcome: Sendable {
        let backendInfo: ICloudSyncBackendInfo
        let headCommitID: String?
        let syncedAt: Date
        let stats: SyncCommitStats
        let message: String
        let didModifyLocalFiles: Bool
        let postDiff: WorkingTreeDiffSummary
        let recentCommits: [SyncCommit]
    }

    private static let repoFolderName = "OpenReaderGitRepo"
    private static let excludedTopLevelNames: Set<String> = ["Cache", "SyncState"]

    // MARK: - Repository Resolution

    static func resolveRepository(
        bookmarkData: Data?,
        savedFolderName: String?
    ) -> ResolvedRepo {
        // 1. Native iCloud Ubiquity Container (automatic when iCloud Documents capability is provisioned).
        if let container = FileManager.default.url(forUbiquityContainerIdentifier: ICloudGitSyncEngine.ubiquityContainerID)
            ?? FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            let docs = container.appendingPathComponent("Documents", isDirectory: true)
            let repo = docs.appendingPathComponent(repoFolderName, isDirectory: true)
            return ResolvedRepo(
                info: .ubiquityContainer(name: "OpenReader"),
                repoURL: repo,
                accessURL: nil,
                needsStopAccess: false
            )
        }

        // 2. User-selected iCloud Drive folder via Security-Scoped Bookmark.
        if let bookmarkData {
            var isStale = false
            #if os(macOS)
            let resolvedURL = (try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )) ?? (try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ))
            #else
            let resolvedURL = try? URL(
                resolvingBookmarkData: bookmarkData,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            #endif

            if let resolvedURL {
                let name = savedFolderName ?? resolvedURL.lastPathComponent
                let repo = resolvedURL.appendingPathComponent(repoFolderName, isDirectory: true)
                return ResolvedRepo(
                    info: .iCloudDriveFolder(name: name),
                    repoURL: repo,
                    accessURL: resolvedURL,
                    needsStopAccess: true
                )
            }
        }

        return ResolvedRepo(info: .unavailable, repoURL: nil, accessURL: nil, needsStopAccess: false)
    }

    // MARK: - Local Working Tree Scanner (.git/index stat-cached)

    static func readLocalIndex(from url: URL) -> LocalSyncIndex? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(LocalSyncIndex.self, from: data)
    }

    static func writeLocalIndex(_ index: LocalSyncIndex, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(index)
        try data.write(to: url, options: .atomic)
    }

    static func scanWorkingTree(
        localRoot: URL,
        cachedHashes: [String: CachedFileHash],
        forceRehash: Bool
    ) -> (tree: [String: SyncBlobRef], updatedCache: [String: CachedFileHash]) {
        let fm = FileManager.default
        var tree: [String: SyncBlobRef] = [:]
        var nextCache: [String: CachedFileHash] = [:]

        guard let enumerator = fm.enumerator(
            at: localRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (tree, nextCache)
        }

        let rootPath = localRoot.standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"

        for case let fileURL as URL in enumerator {
            let stdPath = fileURL.standardizedFileURL.path
            guard stdPath.hasPrefix(rootPrefix) else { continue }
            let relPath = String(stdPath.dropFirst(rootPrefix.count))
            guard !relPath.isEmpty else { continue }

            let topComponent = relPath.split(separator: "/").first.map(String.init) ?? relPath
            if excludedTopLevelNames.contains(topComponent) {
                enumerator.skipDescendants()
                continue
            }
            if fileURL.lastPathComponent.hasSuffix(".local.json") {
                continue
            }

            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
            guard values?.isRegularFile == true else { continue }

            let size = Int64(values?.fileSize ?? 0)
            let mtime = values?.contentModificationDate ?? .now

            let sha: String
            if !forceRehash,
               let cached = cachedHashes[relPath],
               cached.size == size,
               abs(cached.modifiedAt.timeIntervalSince(mtime)) < 0.01 {
                sha = cached.sha256
            } else if let computed = sha256Hex(ofFileAt: fileURL) {
                sha = computed
            } else {
                continue
            }

            tree[relPath] = SyncBlobRef(sha256: sha, size: size, modifiedAt: mtime)
            nextCache[relPath] = CachedFileHash(size: size, modifiedAt: mtime, sha256: sha)
        }

        return (tree, nextCache)
    }

    static func computeWorkingDiff(localRoot: URL, localIndexURL: URL) -> WorkingTreeDiffSummary {
        AISecretsFileStore.migrateAndSanitizeProvidersFile(localRoot: localRoot)
        let index = readLocalIndex(from: localIndexURL) ?? LocalSyncIndex()
        let scanned = scanWorkingTree(localRoot: localRoot, cachedHashes: index.cachedHashes, forceRehash: false)
        let localTree = scanned.tree
        let baseTree = index.baseTree

        var summary = WorkingTreeDiffSummary()
        summary.totalTrackedFiles = localTree.count
        summary.totalTrackedBytes = localTree.values.reduce(0) { $0 + $1.size }

        let allPaths = Set(localTree.keys).union(baseTree.keys)
        for path in allPaths {
            let l = localTree[path]
            let b = baseTree[path]
            switch (b, l) {
            case (nil, .some):
                summary.added += 1
            case (.some, nil):
                summary.deleted += 1
            case (.some(let bv), .some(let lv)):
                if bv.sha256 != lv.sha256 {
                    summary.modified += 1
                }
            case (nil, nil):
                break
            }
        }
        return summary
    }

    // MARK: - Core Sync Execution

    static func runSync(
        mode: SyncMode,
        localRoot: URL,
        localIndexURL: URL,
        bookmarkData: Data?,
        savedFolderName: String?,
        deviceID: String,
        deviceName: String,
        onProgress: @Sendable (String, Double) -> Void
    ) throws -> SyncOutcome {
        let resolved = resolveRepository(bookmarkData: bookmarkData, savedFolderName: savedFolderName)
        guard let repoURL = resolved.repoURL else {
            throw ICloudGitSyncError.repositoryNotConfigured
        }

        let didAccess: Bool
        if resolved.needsStopAccess {
            guard let accessURL = resolved.accessURL, accessURL.startAccessingSecurityScopedResource() else {
                throw ICloudGitSyncError.bookmarkAccessDenied
            }
            didAccess = true
        } else {
            didAccess = false
        }
        defer {
            if didAccess {
                resolved.accessURL?.stopAccessingSecurityScopedResource()
            }
        }

        try ensureRepositoryLayout(at: repoURL)

        var localIndex = readLocalIndex(from: localIndexURL) ?? LocalSyncIndex()
        onProgress("正在扫描本地内容…", 0.14)
        AISecretsFileStore.migrateAndSanitizeProvidersFile(localRoot: localRoot)

        let scanned = scanWorkingTree(
            localRoot: localRoot,
            cachedHashes: localIndex.cachedHashes,
            forceRehash: mode == .fullPush
        )
        var localTree = scanned.tree
        var updatedCache = scanned.updatedCache

        onProgress("正在检查 iCloud 远端 HEAD…", 0.26)
        let remoteHead = readHeadRef(in: repoURL)
        let remoteCommit: SyncCommit?
        if let headID = remoteHead?.commitID {
            remoteCommit = try readCommit(id: headID, in: repoURL)
        } else {
            remoteCommit = nil
        }
        let remoteTree = remoteCommit?.tree ?? [:]

        var stats = SyncCommitStats()
        var mergedTree: [String: SyncBlobRef] = [:]
        var didModifyLocal = false
        var finalCommitID = remoteCommit?.id

        switch mode {
        case .incremental:
            let baseTree = localIndex.baseTree
            let allPaths = Set(baseTree.keys).union(localTree.keys).union(remoteTree.keys).sorted()
            let total = max(1, allPaths.count)

            for (idx, path) in allPaths.enumerated() {
                if idx % 8 == 0 {
                    let frac = 0.28 + 0.54 * (Double(idx) / Double(total))
                    onProgress("正在增量同步（\(idx + 1)/\(total)）…", frac)
                }

                let baseRef = baseTree[path]
                let localRef = localTree[path]
                let remoteRef = remoteTree[path]
                let localChanged = localRef?.sha256 != baseRef?.sha256
                let remoteChanged = remoteRef?.sha256 != baseRef?.sha256

                if !localChanged && !remoteChanged {
                    if let ref = localRef ?? remoteRef {
                        mergedTree[path] = ref
                    }
                    continue
                }

                if localChanged && !remoteChanged {
                    if let localRef {
                        let uploaded = try uploadBlobIfNeeded(
                            localRoot: localRoot,
                            relPath: path,
                            ref: localRef,
                            repoURL: repoURL
                        )
                        if uploaded {
                            stats.uploadedBlobs += 1
                            stats.transferredBytes += localRef.size
                        }
                        if baseRef == nil { stats.added += 1 } else { stats.modified += 1 }
                        mergedTree[path] = localRef
                    } else {
                        stats.deleted += 1
                    }
                    continue
                }

                if !localChanged && remoteChanged {
                    if let remoteRef {
                        try downloadBlobToLocal(
                            ref: remoteRef,
                            relPath: path,
                            repoURL: repoURL,
                            localRoot: localRoot,
                            updatedCache: &updatedCache
                        )
                        stats.downloadedBlobs += 1
                        stats.transferredBytes += remoteRef.size
                        if baseRef == nil { stats.added += 1 } else { stats.modified += 1 }
                        mergedTree[path] = remoteRef
                        didModifyLocal = true
                    } else {
                        removeLocalFile(localRoot: localRoot, relPath: path)
                        updatedCache.removeValue(forKey: path)
                        stats.deleted += 1
                        didModifyLocal = true
                    }
                    continue
                }

                // Both local and remote changed since base!
                if let localRef, let remoteRef, localRef.sha256 == remoteRef.sha256 {
                    mergedTree[path] = localRef
                    continue
                }

                if let localRef, let remoteRef {
                    stats.mergedConflicts += 1
                    let resolvedRef = try mergeConflictingFile(
                        relPath: path,
                        localRef: localRef,
                        remoteRef: remoteRef,
                        localRoot: localRoot,
                        repoURL: repoURL,
                        updatedCache: &updatedCache,
                        stats: &stats
                    )
                    mergedTree[path] = resolvedRef
                    didModifyLocal = true
                    stats.modified += 1
                } else if let localRef {
                    // Deleted remotely, modified locally -> keep local changes safely.
                    let uploaded = try uploadBlobIfNeeded(localRoot: localRoot, relPath: path, ref: localRef, repoURL: repoURL)
                    if uploaded {
                        stats.uploadedBlobs += 1
                        stats.transferredBytes += localRef.size
                    }
                    mergedTree[path] = localRef
                    stats.modified += 1
                } else if let remoteRef {
                    // Deleted locally, modified remotely -> pull remote safely.
                    try downloadBlobToLocal(
                        ref: remoteRef,
                        relPath: path,
                        repoURL: repoURL,
                        localRoot: localRoot,
                        updatedCache: &updatedCache
                    )
                    stats.downloadedBlobs += 1
                    stats.transferredBytes += remoteRef.size
                    mergedTree[path] = remoteRef
                    didModifyLocal = true
                    stats.modified += 1
                }
            }

            let needsNewCommit = remoteCommit == nil || mergedTree != remoteTree
            if needsNewCommit {
                onProgress("正在写入增量提交记录…", 0.88)
                let parents = Array(Set([remoteCommit?.id, localIndex.baseCommitID].compactMap { $0 })).sorted()
                let commit = makeCommit(
                    parentIDs: parents,
                    deviceID: deviceID,
                    deviceName: deviceName,
                    mode: .incremental,
                    stats: stats,
                    tree: mergedTree
                )
                try writeCommitAndAdvanceHead(commit, in: repoURL)
                finalCommitID = commit.id
            }

        case .fullPush:
            let paths = localTree.keys.sorted()
            let total = max(1, paths.count)
            for (idx, path) in paths.enumerated() {
                let frac = 0.28 + 0.56 * (Double(idx) / Double(total))
                onProgress("正在全量校验并推送（\(idx + 1)/\(total)）…", frac)
                guard let ref = localTree[path] else { continue }
                let uploaded = try uploadBlobIfNeeded(
                    localRoot: localRoot,
                    relPath: path,
                    ref: ref,
                    repoURL: repoURL
                )
                if uploaded {
                    stats.uploadedBlobs += 1
                    stats.transferredBytes += ref.size
                }
                if let remoteRef = remoteTree[path] {
                    if remoteRef.sha256 != ref.sha256 { stats.modified += 1 }
                } else {
                    stats.added += 1
                }
                mergedTree[path] = ref
            }
            for oldPath in remoteTree.keys where localTree[oldPath] == nil {
                stats.deleted += 1
            }

            onProgress("正在写入全量快照提交…", 0.88)
            let parents = [remoteCommit?.id].compactMap { $0 }
            let commit = makeCommit(
                parentIDs: parents,
                deviceID: deviceID,
                deviceName: deviceName,
                mode: .fullPush,
                stats: stats,
                tree: mergedTree
            )
            try writeCommitAndAdvanceHead(commit, in: repoURL)
            finalCommitID = commit.id

        case .fullPull:
            guard let remoteCommit else {
                throw ICloudGitSyncError.remoteHeadMissing
            }
            let paths = remoteTree.keys.sorted()
            let total = max(1, paths.count)
            for (idx, path) in paths.enumerated() {
                let frac = 0.28 + 0.56 * (Double(idx) / Double(total))
                onProgress("正在全量拉取（\(idx + 1)/\(total)）…", frac)
                guard let remoteRef = remoteTree[path] else { continue }
                if localTree[path]?.sha256 != remoteRef.sha256 {
                    try downloadBlobToLocal(
                        ref: remoteRef,
                        relPath: path,
                        repoURL: repoURL,
                        localRoot: localRoot,
                        updatedCache: &updatedCache
                    )
                    stats.downloadedBlobs += 1
                    stats.transferredBytes += remoteRef.size
                    if localTree[path] == nil { stats.added += 1 } else { stats.modified += 1 }
                    didModifyLocal = true
                }
                mergedTree[path] = remoteRef
            }

            for extraPath in localTree.keys where remoteTree[extraPath] == nil {
                removeLocalFile(localRoot: localRoot, relPath: extraPath)
                updatedCache.removeValue(forKey: extraPath)
                stats.deleted += 1
                didModifyLocal = true
            }
            finalCommitID = remoteCommit.id
        }

        // Persist updated local Git index
        let now = Date()
        localIndex.baseCommitID = finalCommitID
        localIndex.baseTree = mergedTree
        localIndex.lastSyncedAt = now
        localIndex.cachedHashes = updatedCache
        try writeLocalIndex(localIndex, to: localIndexURL)

        onProgress("正在刷新提交历史…", 0.96)
        let postDiff = computeWorkingDiff(localRoot: localRoot, localIndexURL: localIndexURL)
        let commits = readRecentCommits(in: repoURL, limit: 12)

        let message = formatOutcomeMessage(mode: mode, stats: stats, commitID: finalCommitID)
        return SyncOutcome(
            backendInfo: resolved.info,
            headCommitID: finalCommitID,
            syncedAt: now,
            stats: stats,
            message: message,
            didModifyLocalFiles: didModifyLocal,
            postDiff: postDiff,
            recentCommits: commits
        )
    }

    // MARK: - Semantic 3-Way JSON Merge

    private static func mergeConflictingFile(
        relPath: String,
        localRef: SyncBlobRef,
        remoteRef: SyncBlobRef,
        localRoot: URL,
        repoURL: URL,
        updatedCache: inout [String: CachedFileHash],
        stats: inout SyncCommitStats
    ) throws -> SyncBlobRef {
        let localURL = localRoot.appendingPathComponent(relPath, isDirectory: false)
        let localData = try Data(contentsOf: localURL)
        let remoteData = try readBlobData(sha256: remoteRef.sha256, in: repoURL)

        let mergedData: Data
        if let semantic = trySemanticJSONMerge(relPath: relPath, localData: localData, remoteData: remoteData) {
            mergedData = semantic
        } else {
            mergedData = localRef.modifiedAt >= remoteRef.modifiedAt ? localData : remoteData
        }

        try FileManager.default.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try mergedData.write(to: localURL, options: .atomic)

        let sha = sha256Hex(of: mergedData)
        let mtime = (try? localURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
        let ref = SyncBlobRef(sha256: sha, size: Int64(mergedData.count), modifiedAt: mtime)
        updatedCache[relPath] = CachedFileHash(size: ref.size, modifiedAt: mtime, sha256: sha)

        let uploaded = try uploadBlobDataIfNeeded(data: mergedData, sha256: sha, repoURL: repoURL)
        if uploaded {
            stats.uploadedBlobs += 1
            stats.transferredBytes += ref.size
        }
        return ref
    }

    private static func trySemanticJSONMerge(relPath: String, localData: Data, remoteData: Data) -> Data? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        if relPath == "library.json",
           let localBooks = try? decoder.decode([ReaderBook].self, from: localData),
           let remoteBooks = try? decoder.decode([ReaderBook].self, from: remoteData) {
            var map: [UUID: ReaderBook] = [:]
            for b in remoteBooks { map[b.id] = b }
            for lb in localBooks {
                if let rb = map[lb.id] {
                    var winner = lb.activityDate >= rb.activityDate ? lb : rb
                    let other = lb.activityDate >= rb.activityDate ? rb : lb
                    let mergedCats = Array(Set(lb.categoryIDs).union(rb.categoryIDs))
                    winner.categoryIDs = mergedCats
                    if winner.linkedNotebookID == nil, let otherLink = other.linkedNotebookID {
                        winner.linkedNotebookID = otherLink
                    }
                    map[lb.id] = winner
                } else {
                    map[lb.id] = lb
                }
            }
            let sorted = map.values.sorted {
                if $0.activityDate != $1.activityDate { return $0.activityDate > $1.activityDate }
                return $0.importedAt > $1.importedAt
            }
            return try? encoder.encode(sorted)
        }

        if relPath == "categories.json",
           let localCats = try? decoder.decode([ReaderCategory].self, from: localData),
           let remoteCats = try? decoder.decode([ReaderCategory].self, from: remoteData) {
            var map: [UUID: ReaderCategory] = [:]
            for c in remoteCats { map[c.id] = c }
            for c in localCats { map[c.id] = c }
            let sorted = map.values.sorted { $0.createdAt < $1.createdAt }
            return try? encoder.encode(sorted)
        }

        if relPath == "Notes/notes.json",
           let localNotes = try? decoder.decode([ReaderNotebook].self, from: localData),
           let remoteNotes = try? decoder.decode([ReaderNotebook].self, from: remoteData) {
            var map: [UUID: ReaderNotebook] = [:]
            for n in remoteNotes { map[n.id] = n }
            for ln in localNotes {
                if let rn = map[ln.id] {
                    var winner = ln.activityDate >= rn.activityDate ? ln : rn
                    winner.pageCount = max(ln.pageCount, rn.pageCount)
                    winner.categoryIDs = Array(Set(ln.categoryIDs).union(rn.categoryIDs))
                    map[ln.id] = winner
                } else {
                    map[ln.id] = ln
                }
            }
            let sorted = map.values.sorted {
                if $0.activityDate != $1.activityDate { return $0.activityDate > $1.activityDate }
                return $0.createdAt > $1.createdAt
            }
            return try? encoder.encode(sorted)
        }

        if relPath.hasPrefix("Notes/") && relPath.hasSuffix(".strokes.json"),
           let localStrokes = try? decoder.decode([PortableInkStroke].self, from: localData),
           let remoteStrokes = try? decoder.decode([PortableInkStroke].self, from: remoteData) {
            var seen = Set<UUID>()
            var merged: [PortableInkStroke] = []
            for s in remoteStrokes where seen.insert(s.id).inserted { merged.append(s) }
            for s in localStrokes where seen.insert(s.id).inserted { merged.append(s) }
            return try? encoder.encode(merged)
        }

        if relPath.hasPrefix("Notes/") && relPath.hasSuffix(".images.json"),
           let localImgs = try? decoder.decode([NotebookImageItem].self, from: localData),
           let remoteImgs = try? decoder.decode([NotebookImageItem].self, from: remoteData) {
            var byID: [UUID: NotebookImageItem] = [:]
            for img in remoteImgs { byID[img.id] = img }
            for img in localImgs {
                if let existing = byID[img.id] {
                    byID[img.id] = img.updatedAt >= existing.updatedAt ? img : existing
                } else {
                    byID[img.id] = img
                }
            }
            let sorted = byID.values.sorted { $0.createdAt < $1.createdAt }
            return try? encoder.encode(sorted)
        }

        if relPath == "RSS/feeds.json",
           let localFeeds = try? decoder.decode([RSSFeed].self, from: localData),
           let remoteFeeds = try? decoder.decode([RSSFeed].self, from: remoteData) {
            var map: [UUID: RSSFeed] = [:]
            var urlToID: [String: UUID] = [:]
            for rf in remoteFeeds {
                map[rf.id] = rf
                urlToID[rf.normalizedFeedURLKey] = rf.id
            }
            for lf in localFeeds {
                let targetID = map[lf.id] != nil ? lf.id : (urlToID[lf.normalizedFeedURLKey] ?? lf.id)
                if let rf = map[targetID] {
                    var winner = lf.activityDate >= rf.activityDate ? lf : rf
                    winner.categoryIDs = Array(Set(lf.categoryIDs).union(rf.categoryIDs))
                    if let lFetch = lf.lastFetchedAt, let rFetch = rf.lastFetchedAt {
                        winner.lastFetchedAt = max(lFetch, rFetch)
                    } else {
                        winner.lastFetchedAt = lf.lastFetchedAt ?? rf.lastFetchedAt
                    }
                    map[targetID] = winner
                } else {
                    map[lf.id] = lf
                    urlToID[lf.normalizedFeedURLKey] = lf.id
                }
            }
            let sorted = map.values.sorted {
                if $0.activityDate != $1.activityDate { return $0.activityDate > $1.activityDate }
                return $0.createdAt > $1.createdAt
            }
            return try? encoder.encode(sorted)
        }

        if relPath.hasPrefix("RSS/") && relPath.hasSuffix(".articles.json"),
           let localPayload = try? decoder.decode(RSSFeedArticlesPayload.self, from: localData),
           let remotePayload = try? decoder.decode(RSSFeedArticlesPayload.self, from: remoteData) {
            var map: [String: RSSArticle] = [:]
            for ra in remotePayload.articles { map[ra.id] = ra }
            for la in localPayload.articles {
                if let ra = map[la.id] {
                    var winner = la.contentMarkdown.count >= ra.contentMarkdown.count ? la : ra
                    if la.stateUpdatedAt > ra.stateUpdatedAt {
                        winner.isRead = la.isRead
                        winner.isStarred = la.isStarred
                        winner.stateUpdatedAt = la.stateUpdatedAt
                    } else if ra.stateUpdatedAt > la.stateUpdatedAt {
                        winner.isRead = ra.isRead
                        winner.isStarred = ra.isStarred
                        winner.stateUpdatedAt = ra.stateUpdatedAt
                    } else {
                        winner.isRead = la.isRead || ra.isRead
                        winner.isStarred = la.isStarred || ra.isStarred
                    }
                    map[la.id] = winner
                } else {
                    map[la.id] = la
                }
            }
            let merged = RSSFeedArticlesPayload(
                feedID: localPayload.feedID,
                articles: RSSStore.trimmedSortedArticles(Array(map.values)),
                updatedAt: max(localPayload.updatedAt, remotePayload.updatedAt)
            )
            return try? encoder.encode(merged)
        }

        if relPath.hasPrefix("Annotations/") && relPath.hasSuffix(".json"),
           let localItems = try? decoder.decode([TextAnnotation].self, from: localData),
           let remoteItems = try? decoder.decode([TextAnnotation].self, from: remoteData) {
            var map: [UUID: TextAnnotation] = [:]
            for item in remoteItems { map[item.id] = item }
            for item in localItems {
                if let existing = map[item.id] {
                    map[item.id] = item.updatedAt >= existing.updatedAt ? item : existing
                } else {
                    map[item.id] = item
                }
            }
            let sorted = map.values.sorted {
                if $0.range.location != $1.range.location { return $0.range.location < $1.range.location }
                return $0.createdAt < $1.createdAt
            }
            return try? encoder.encode(sorted)
        }

        if relPath.hasPrefix("PDFAnnotations/") && relPath.hasSuffix(".json"),
           let localItems = try? decoder.decode([PDFAnnotationItem].self, from: localData),
           let remoteItems = try? decoder.decode([PDFAnnotationItem].self, from: remoteData) {
            var map: [UUID: PDFAnnotationItem] = [:]
            for item in remoteItems { map[item.id] = item }
            for item in localItems {
                if let existing = map[item.id] {
                    map[item.id] = item.updatedAt >= existing.updatedAt ? item : existing
                } else {
                    map[item.id] = item
                }
            }
            let sorted = map.values.sorted {
                if $0.pageIndex != $1.pageIndex { return $0.pageIndex < $1.pageIndex }
                return $0.createdAt < $1.createdAt
            }
            return try? encoder.encode(sorted)
        }

        if relPath.hasPrefix("BibTeX/") && relPath.hasSuffix(".json"),
           let localEntry = try? decoder.decode(BibEntry.self, from: localData),
           let remoteEntry = try? decoder.decode(BibEntry.self, from: remoteData) {
            let winner = localEntry.updatedAt >= remoteEntry.updatedAt ? localEntry : remoteEntry
            return try? encoder.encode(winner)
        }

        if relPath == "AI/providers.json",
           let localPayload = try? decoder.decode(AIProvidersPayload.self, from: localData),
           let remotePayload = try? decoder.decode(AIProvidersPayload.self, from: remoteData) {
            var map: [UUID: LLMProviderConfig] = [:]
            for p in remotePayload.providers { map[p.id] = p }
            for p in localPayload.providers {
                if let existing = map[p.id] {
                    map[p.id] = p.updatedAt >= existing.updatedAt ? p : existing
                } else {
                    map[p.id] = p
                }
            }
            let mergedProviders = AISecretsFileStore.sanitizedProviders(
                map.values.sorted { $0.createdAt < $1.createdAt }
            )
            let activeID = localPayload.activeProviderID ?? remotePayload.activeProviderID ?? mergedProviders.first?.id
            return try? encoder.encode(AIProvidersPayload(providers: mergedProviders, activeProviderID: activeID))
        }

        if relPath.hasPrefix("AI/Chats/") && relPath.hasSuffix(".json"),
           let localChat = try? decoder.decode(BookAIConversation.self, from: localData),
           let remoteChat = try? decoder.decode(BookAIConversation.self, from: remoteData) {
            var map: [UUID: AIChatMessage] = [:]
            for msg in remoteChat.messages { map[msg.id] = msg }
            for msg in localChat.messages { map[msg.id] = msg }
            let mergedMessages = map.values.sorted { $0.createdAt < $1.createdAt }
            let merged = BookAIConversation(
                bookID: localChat.bookID,
                messages: mergedMessages,
                updatedAt: max(localChat.updatedAt, remoteChat.updatedAt)
            )
            return try? encoder.encode(merged)
        }

        if relPath == "preferences.json",
           let localPrefs = try? decoder.decode(SyncedPreferences.self, from: localData),
           let remotePrefs = try? decoder.decode(SyncedPreferences.self, from: remoteData) {
            let winner = localPrefs.updatedAt >= remotePrefs.updatedAt ? localPrefs : remotePrefs
            return try? encoder.encode(winner)
        }

        return nil
    }

    // MARK: - Git Object / Commit / Ref Storage Helpers

    private static func ensureRepositoryLayout(at repoURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: repoURL.appendingPathComponent("objects", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: repoURL.appendingPathComponent("commits", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: repoURL.appendingPathComponent("refs/devices", isDirectory: true), withIntermediateDirectories: true)
    }

    private static func blobURL(for sha256: String, in repoURL: URL) -> URL {
        let prefix = String(sha256.prefix(2))
        let rest = String(sha256.dropFirst(2))
        return repoURL
            .appendingPathComponent("objects", isDirectory: true)
            .appendingPathComponent(prefix, isDirectory: true)
            .appendingPathComponent(rest, isDirectory: false)
    }

    private static func uploadBlobIfNeeded(
        localRoot: URL,
        relPath: String,
        ref: SyncBlobRef,
        repoURL: URL
    ) throws -> Bool {
        let dest = blobURL(for: ref.sha256, in: repoURL)
        if FileManager.default.fileExists(atPath: dest.path) {
            return false
        }
        let source = localRoot.appendingPathComponent(relPath, isDirectory: false)
        let data = try Data(contentsOf: source)
        return try uploadBlobDataIfNeeded(data: data, sha256: ref.sha256, repoURL: repoURL)
    }

    private static func uploadBlobDataIfNeeded(
        data: Data,
        sha256: String,
        repoURL: URL
    ) throws -> Bool {
        let dest = blobURL(for: sha256, in: repoURL)
        if FileManager.default.fileExists(atPath: dest.path) {
            return false
        }
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try coordinatedWrite(data: data, to: dest)
        return true
    }

    private static func readBlobData(sha256: String, in repoURL: URL) throws -> Data {
        let source = blobURL(for: sha256, in: repoURL)
        ensureUbiquitousDownloaded(at: source)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw ICloudGitSyncError.remoteBlobMissing(sha256)
        }
        return try coordinatedRead(from: source)
    }

    private static func downloadBlobToLocal(
        ref: SyncBlobRef,
        relPath: String,
        repoURL: URL,
        localRoot: URL,
        updatedCache: inout [String: CachedFileHash]
    ) throws {
        var data = try readBlobData(sha256: ref.sha256, in: repoURL)
        var effectiveSha = ref.sha256
        if relPath == "AI/providers.json",
           let sanitized = AISecretsFileStore.sanitizeProvidersJSONData(data),
           sanitized.didStripKeys {
            data = sanitized.data
            effectiveSha = sha256Hex(of: data)
        }
        let localURL = localRoot.appendingPathComponent(relPath, isDirectory: false)
        try FileManager.default.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: localURL, options: .atomic)
        let mtime = (try? localURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
        updatedCache[relPath] = CachedFileHash(size: Int64(data.count), modifiedAt: mtime, sha256: effectiveSha)
    }

    private static func removeLocalFile(localRoot: URL, relPath: String) {
        let localURL = localRoot.appendingPathComponent(relPath, isDirectory: false)
        try? FileManager.default.removeItem(at: localURL)
    }

    private static func makeCommit(
        parentIDs: [String],
        deviceID: String,
        deviceName: String,
        mode: SyncMode,
        stats: SyncCommitStats,
        tree: [String: SyncBlobRef]
    ) -> SyncCommit {
        let now = Date()
        var seed = "\(mode.rawValue)|\(deviceID)|\(now.timeIntervalSince1970)|\(parentIDs.joined(separator: ","))|"
        for key in tree.keys.sorted() {
            if let ref = tree[key] {
                seed += "\(key):\(ref.sha256);"
            }
        }
        let commitID = sha256Hex(of: Data(seed.utf8))
        let summary = formatCommitSummary(mode: mode, stats: stats)
        return SyncCommit(
            id: commitID,
            parentIDs: parentIDs,
            deviceID: deviceID,
            deviceName: deviceName,
            createdAt: now,
            mode: mode,
            summary: summary,
            stats: stats,
            tree: tree
        )
    }

    private static func writeCommitAndAdvanceHead(_ commit: SyncCommit, in repoURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let commitURL = repoURL
            .appendingPathComponent("commits", isDirectory: true)
            .appendingPathComponent("\(commit.id).json", isDirectory: false)
        let commitData = try encoder.encode(commit)
        try coordinatedWrite(data: commitData, to: commitURL)

        let headRef = SyncHeadRef(
            commitID: commit.id,
            updatedAt: commit.createdAt,
            deviceID: commit.deviceID,
            deviceName: commit.deviceName
        )
        let headData = try encoder.encode(headRef)

        let deviceRefURL = repoURL
            .appendingPathComponent("refs/devices", isDirectory: true)
            .appendingPathComponent("\(commit.deviceID).json", isDirectory: false)
        try coordinatedWrite(data: headData, to: deviceRefURL)

        let headURL = repoURL.appendingPathComponent("refs/HEAD.json", isDirectory: false)
        try coordinatedWrite(data: headData, to: headURL)
    }

    static func readHeadRef(in repoURL: URL) -> SyncHeadRef? {
        let headURL = repoURL.appendingPathComponent("refs/HEAD.json", isDirectory: false)
        ensureUbiquitousDownloaded(at: headURL)
        guard let data = try? coordinatedRead(from: headURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SyncHeadRef.self, from: data)
    }

    private static func readCommit(id: String, in repoURL: URL) throws -> SyncCommit {
        let commitURL = repoURL
            .appendingPathComponent("commits", isDirectory: true)
            .appendingPathComponent("\(id).json", isDirectory: false)
        ensureUbiquitousDownloaded(at: commitURL)
        guard FileManager.default.fileExists(atPath: commitURL.path) else {
            throw ICloudGitSyncError.remoteCommitMissing(id)
        }
        let data = try coordinatedRead(from: commitURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SyncCommit.self, from: data)
    }

    static func readRecentCommits(in repoURL: URL, limit: Int) -> [SyncCommit] {
        let commitsDir = repoURL.appendingPathComponent("commits", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: commitsDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let jsonFiles = files
            .filter { $0.pathExtension == "json" }
            .sorted { lhs, rhs in
                let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d1 > d2
            }
            .prefix(limit)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var commits: [SyncCommit] = []
        for url in jsonFiles {
            ensureUbiquitousDownloaded(at: url)
            if let data = try? coordinatedRead(from: url),
               let commit = try? decoder.decode(SyncCommit.self, from: data) {
                commits.append(commit)
            }
        }
        return commits.sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - Coordinated iCloud File I/O

    private static func ensureUbiquitousDownloaded(at url: URL) {
        let fm = FileManager.default
        if fm.isUbiquitousItem(at: url) {
            try? fm.startDownloadingUbiquitousItem(at: url)
            for _ in 0..<15 {
                if let vals = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
                   vals.ubiquitousItemDownloadingStatus == .current {
                    return
                }
                Thread.sleep(forTimeInterval: 0.12)
            }
        } else if !fm.fileExists(atPath: url.path) {
            // Check for hidden `.filename.icloud` evicted placeholder.
            let placeholder = url.deletingLastPathComponent()
                .appendingPathComponent(".\(url.lastPathComponent).icloud", isDirectory: false)
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: placeholder)
                for _ in 0..<20 {
                    if fm.fileExists(atPath: url.path) {
                        return
                    }
                    Thread.sleep(forTimeInterval: 0.15)
                }
            }
        }
    }

    private static func coordinatedRead(from url: URL) throws -> Data {
        var coordinationError: NSError?
        var readResult: Result<Data, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordURL in
            readResult = Result { try Data(contentsOf: coordURL) }
        }
        if let coordinationError {
            throw ICloudGitSyncError.fileOperationFailed(coordinationError.localizedDescription)
        }
        guard let readResult else {
            throw ICloudGitSyncError.fileOperationFailed("读取协调未返回结果")
        }
        return try readResult.get()
    }

    private static func coordinatedWrite(data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var writeResult: Result<Void, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: [.forReplacing], error: &coordinationError) { coordURL in
            writeResult = Result {
                try FileManager.default.createDirectory(at: coordURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: coordURL, options: .atomic)
            }
        }
        if let coordinationError {
            throw ICloudGitSyncError.fileOperationFailed(coordinationError.localizedDescription)
        }
        if case .failure(let error) = writeResult {
            throw ICloudGitSyncError.fileOperationFailed(error.localizedDescription)
        }
    }

    // MARK: - CryptoKit SHA-256 Streaming Hasher

    private static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let stream = InputStream(url: url) else { return nil }
        stream.open()
        defer { stream.close() }

        var hasher = SHA256()
        let bufferSize = 65_536
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: bufferSize)
            if count < 0 { return nil }
            if count == 0 { break }
            hasher.update(data: Data(bytesNoCopy: buffer, count: count, deallocator: .none))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Human-Readable Commit & Sync Summaries

    private static func formatCommitSummary(mode: SyncMode, stats: SyncCommitStats) -> String {
        var parts: [String] = []
        if stats.added > 0 { parts.append(L10n.fmt("+%lld 新增", stats.added)) }
        if stats.modified > 0 { parts.append(L10n.fmt("~%lld 更新", stats.modified)) }
        if stats.deleted > 0 { parts.append(L10n.fmt("-%lld 删除", stats.deleted)) }
        if stats.mergedConflicts > 0 { parts.append(L10n.fmt("%lld 合并", stats.mergedConflicts)) }
        if parts.isEmpty {
            return L10n.fmt("%@快照", mode.title)
        }
        return L10n.fmt("%@（%@）", mode.title, parts.joined(separator: " · "))
    }

    private static func formatOutcomeMessage(mode: SyncMode, stats: SyncCommitStats, commitID: String?) -> String {
        let short = commitID.map { " · #\($0.prefix(7))" } ?? ""
        if stats.totalChangedFiles == 0 && stats.uploadedBlobs == 0 && stats.downloadedBlobs == 0 {
            return L10n.fmt("已是最新版本，无需传输%@", short)
        }
        let byteText = ByteCountFormatter.string(fromByteCount: stats.transferredBytes, countStyle: .file)
        var detail: [String] = []
        if stats.uploadedBlobs > 0 { detail.append(L10n.fmt("上传 %lld 块", stats.uploadedBlobs)) }
        if stats.downloadedBlobs > 0 { detail.append(L10n.fmt("下载 %lld 块", stats.downloadedBlobs)) }
        if stats.deleted > 0 { detail.append(L10n.fmt("清理 %lld 项", stats.deleted)) }
        if stats.mergedConflicts > 0 { detail.append(L10n.fmt("智能合并 %lld 处", stats.mergedConflicts)) }
        let suffix = detail.isEmpty ? "" : L10n.fmt("（%@，%@）", detail.joined(separator: L10n.tr("，")), byteText)
        return L10n.fmt("%@完成%@%@", mode.title, suffix, short)
    }
}
