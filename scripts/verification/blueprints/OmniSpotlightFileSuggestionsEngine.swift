import Foundation
import CoreServices
import CoreSpotlight
import Darwin
import UniformTypeIdentifiers

// MARK: - Private Objective-C SPI Protocols

@objc private protocol _SPSpotlightRecentsCacheSPI {
    static func recentResultsWithOptions(_ options: [String: Any]?, rankAndDeduplicate comparator: (@convention(block) (AnyObject, AnyObject) -> ComparisonResult)?) -> [AnyObject]?
    static func recentResults() -> [AnyObject]?
}

@objc private protocol _CSSearchQueryContextSPI {
    var queryID: Int64 { get set }
    var userQueryOptions: UInt64 { get set }
    var options: [String: Any]? { get set }
}

@objc private protocol _CSSearchQuerySPI {
    init(queryString: String, context: AnyObject)
    func start()
    func cancel()
    var foundItemCount: Int { get }
}

// MARK: - Sendable Data Models

public enum SuggestionSourceKind: String, Sendable {
    case biomeStream = "Biome.App.DocumentInteraction"
    case spotlightRecentsCache = "SPSpotlightRecentsCache"
    case csFilesSearchQuery = "CSFilesSearchQuery"
    case filesystemCatalog = "Darwin.fsgetpath"
}

public enum SuggestionsDisplayStyle: String, Sendable {
    case horizontalCarousel
    case compactGrid
    case verticalRow
}

public enum SuggestionsQueryMode: Sendable {
    case zeroQuery
    case activeQuery(String)
}

public struct OmniFileSuggestionCandidate: Sendable, Identifiable {
    public var id: String { url.path }
    public let url: URL
    public let displayName: String
    public let utiType: String
    public let lastUsedDate: Date
    public let modificationDate: Date
    public let accessCount: Int
    public let frecencyScore: Float
    public let sourceKind: SuggestionSourceKind

    public init(
        url: URL,
        displayName: String,
        utiType: String,
        lastUsedDate: Date,
        modificationDate: Date,
        accessCount: Int,
        frecencyScore: Float,
        sourceKind: SuggestionSourceKind
    ) {
        self.url = url
        self.displayName = displayName
        self.utiType = utiType
        self.lastUsedDate = lastUsedDate
        self.modificationDate = modificationDate
        self.accessCount = accessCount
        self.frecencyScore = frecencyScore
        self.sourceKind = sourceKind
    }
}

public struct OmniFileSuggestionsRow: Sendable {
    public let title: String
    public let items: [OmniFileSuggestionCandidate]
    public let displayStyle: SuggestionsDisplayStyle
    public let queryMode: SuggestionsQueryMode

    public init(
        title: String,
        items: [OmniFileSuggestionCandidate],
        displayStyle: SuggestionsDisplayStyle = .horizontalCarousel,
        queryMode: SuggestionsQueryMode
    ) {
        self.title = title
        self.items = items
        self.displayStyle = displayStyle
        self.queryMode = queryMode
    }
}

// MARK: - Public Engine Protocol

public protocol OmniSpotlightFileSuggestionsEngineProtocol: Actor {
    func loadZeroQuerySuggestions(limit: Int) async -> OmniFileSuggestionsRow
    func filterSuggestions(query: String, limit: Int) async -> OmniFileSuggestionsRow
    func recordFileEngagement(url: URL) async
    func invalidateCache() async
}

// MARK: - Actor-Isolated Production Engine

public actor OmniSpotlightFileSuggestionsEngine: OmniSpotlightFileSuggestionsEngineProtocol {
    
    // Empirical Constants from SSMixedRankingConfig
    private static let engagementDecayRate: Double = 4.407987e-08      // half-life ~182 days
    private static let engagementConfidencePoints: Double = 5.0
    private static let engagementBaseline: Double = 0.709805
    private static let freshnessPivotPointDays: Double = 120.0
    private static let freshnessPower: Double = 1.50
    private static let freshnessStrength: Double = 0.30
    private let maxLocalSuggestions: Int = 7                   // SPUISFilesBrowseSectionBuilder 7-column cap
    private let onenessDedupeEnabled: Bool = true               // SSMixedRankingConfig.onenessDedupe = 1

    private let biomeRestrictedPath: String
    private var cachedSuggestions: [OmniFileSuggestionCandidate] = []
    private var lastCacheUpdate: Date = .distantPast
    private let cacheTTL: TimeInterval = 10.0 // 10-second cache invalidation window

    public init() {
        self.biomeRestrictedPath = NSString(string: "~/Library/Biome/streams/restricted/App.DocumentInteraction/local").expandingTildeInPath
        self.loadRequiredFrameworks()
    }

    nonisolated private func loadRequiredFrameworks() {
        let frameworks = [
            "/System/Library/PrivateFrameworks/SpotlightServices.framework",
            "/System/Library/PrivateFrameworks/SpotlightFoundation.framework",
            "/System/Library/PrivateFrameworks/SpotlightUIServices.framework",
            "/System/Library/Frameworks/CoreSpotlight.framework"
        ]
        for path in frameworks {
            if let bundle = Bundle(path: path) {
                bundle.load()
            }
        }
    }

    // MARK: - Public Pipeline API

    public func loadZeroQuerySuggestions(limit: Int = 7) async -> OmniFileSuggestionsRow {
        let effectiveLimit = min(limit, maxLocalSuggestions)
        let candidates = await getOrRefreshCandidates()
        
        // Zero-query: sorted strictly by composite frecency score
        let topSuggestions = Array(candidates.prefix(effectiveLimit))
        
        return OmniFileSuggestionsRow(
            title: "Suggested Files",
            items: topSuggestions,
            displayStyle: .horizontalCarousel,
            queryMode: .zeroQuery
        )
    }

    public func filterSuggestions(query: String, limit: Int = 7) async -> OmniFileSuggestionsRow {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return await loadZeroQuerySuggestions(limit: limit)
        }

        let effectiveLimit = min(limit, maxLocalSuggestions)
        let candidates = await getOrRefreshCandidates()

        // Active-query: evaluate prefix and word-boundary matching on displayName
        var matched: [(item: OmniFileSuggestionCandidate, score: Float)] = []
        let queryLower = trimmed.lowercased()

        for item in candidates {
            let nameLower = item.displayName.lowercased()
            var textBonus: Float = 0.0

            if nameLower == queryLower {
                textBonus = 1.00 // Full exact match
            } else if nameLower.hasPrefix(queryLower) {
                textBonus = 0.80 // Exact prefix match
            } else if nameLower.contains(" " + queryLower) || nameLower.contains("-" + queryLower) || nameLower.contains("_" + queryLower) {
                textBonus = 0.60 // Word boundary prefix match
            } else if nameLower.contains(queryLower) {
                textBonus = 0.30 // Substring match
            }

            if textBonus > 0.0 {
                let combinedScore = (item.frecencyScore * 0.40) + (textBonus * 0.60)
                matched.append((item, combinedScore))
            }
        }

        matched.sort { $0.score > $1.score }
        let filteredItems = matched.prefix(effectiveLimit).map { $0.item }

        return OmniFileSuggestionsRow(
            title: "File Suggestions",
            items: filteredItems,
            displayStyle: .horizontalCarousel,
            queryMode: .activeQuery(trimmed)
        )
    }

    public func recordFileEngagement(url: URL) async {
        guard let recentsCls = objc_getClass("SPSpotlightRecentsCache") as? NSObject.Type else { return }
        let sel = sel_registerName("cacheLocalResult:identifier:bundleIdentifier:protectionClass:searchString:")
        if recentsCls.responds(to: sel) {
            typealias CacheFunc = @convention(c) (AnyObject, Selector, NSString, NSString, NSString?, NSString?, NSString?) -> Void
            if let m = class_getClassMethod(recentsCls, sel) {
                let f = unsafeBitCast(method_getImplementation(m), to: CacheFunc.self)
                f(recentsCls, sel, url.path as NSString, url.lastPathComponent as NSString, "com.apple.finder" as NSString, nil, "" as NSString)
            }
        }
        await invalidateCache()
    }

    public func invalidateCache() async {
        self.cachedSuggestions.removeAll()
        self.lastCacheUpdate = .distantPast
    }

    // MARK: - Ingestion Pipelines (Restricted > Private > Public)

    private func getOrRefreshCandidates() async -> [OmniFileSuggestionCandidate] {
        if !cachedSuggestions.isEmpty && Date().timeIntervalSince(lastCacheUpdate) < cacheTTL {
            return cachedSuggestions
        }

        var candidates: [OmniFileSuggestionCandidate] = []
        var seenURLs: Set<URL> = []

        // Feed 1: Private SPI - SPSpotlightRecentsCache
        let recents = fetchFromRecentsCache()
        for item in recents {
            if !seenURLs.contains(item.url) {
                seenURLs.insert(item.url)
                candidates.append(item)
            }
        }

        // Feed 2: Restricted API - Biome App.DocumentInteraction Stream
        let biomeFiles = parseBiomeStreamRecents()
        for item in biomeFiles {
            if !seenURLs.contains(item.url) {
                seenURLs.insert(item.url)
                candidates.append(item)
            }
        }

        // Feed 3: Private SPI - CSFilesSearchQuery Fast Catalog Recents
        let csRecents = await fetchCSFilesRecents(limit: 15)
        for item in csRecents {
            if !seenURLs.contains(item.url) {
                seenURLs.insert(item.url)
                candidates.append(item)
            }
        }

        // Sort by composite frecency score descending
        candidates.sort { $0.frecencyScore > $1.frecencyScore }

        self.cachedSuggestions = candidates
        self.lastCacheUpdate = Date()
        return candidates
    }

    // MARK: - Feed 1: SPSpotlightRecentsCache SPI
    private func fetchFromRecentsCache() -> [OmniFileSuggestionCandidate] {
        guard let recentsCls = objc_getClass("SPSpotlightRecentsCache") as? NSObject.Type else { return [] }
        let sel = sel_registerName("recentResultsWithOptions:rankAndDeduplicate:")
        guard recentsCls.responds(to: sel) else { return [] }

        typealias FetchFunc = @convention(c) (AnyObject, Selector, NSDictionary?, (@convention(block) (AnyObject, AnyObject) -> ComparisonResult)?) -> NSArray?
        guard let m = class_getClassMethod(recentsCls, sel) else { return [] }
        let f = unsafeBitCast(method_getImplementation(m), to: FetchFunc.self)
        
        guard let results = f(recentsCls, sel, nil, nil) as? [NSObject] else { return [] }

        var candidates: [OmniFileSuggestionCandidate] = []
        let now = Date()

        for obj in results {
            guard let path = obj.value(forKey: "identifier") as? String ?? obj.value(forKey: "path") as? String else { continue }
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }

            let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
            let modDate = attrs[.modificationDate] as? Date ?? now
            let lastUsed = (obj.value(forKey: "lastUsedDate") as? Date) ?? modDate

            let frecency = Self.computeFrecencyScore(modificationDate: modDate, lastUsedDate: lastUsed, launchCount: 5)

            candidates.append(OmniFileSuggestionCandidate(
                url: url,
                displayName: url.lastPathComponent,
                utiType: (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.identifier) ?? "public.item",
                lastUsedDate: lastUsed,
                modificationDate: modDate,
                accessCount: 5,
                frecencyScore: frecency,
                sourceKind: .spotlightRecentsCache
            ))
        }

        return candidates
    }

    // MARK: - Feed 2: Restricted Biome SEGB Stream Ingestion
    private func parseBiomeStreamRecents() -> [OmniFileSuggestionCandidate] {
        guard let enumerator = FileManager.default.enumerator(atPath: biomeRestrictedPath) else { return [] }
        var segmentPaths: [String] = []
        while let file = enumerator.nextObject() as? String {
            if !file.contains("tombstone") && !file.hasSuffix("lock") {
                segmentPaths.append((biomeRestrictedPath as NSString).appendingPathComponent(file))
            }
        }
        segmentPaths.sort()

        var discoveredURLs: [URL: Date] = [:]

        // Read the most recent 2 SEGB ring buffer segments
        for segPath in segmentPaths.suffix(2) {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: segPath)) else { continue }
            data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                let length = rawBuffer.count
                // Verify SEGB magic header: 0x53 0x45 0x47 0x42
                guard length >= 32, base[0] == 0x53, base[1] == 0x45, base[2] == 0x47, base[3] == 0x42 else { return }

                var offset = 32
                while offset < length - 68 {
                    // Protobuf Tag 0x0a (itemURL in fileIdentity), Tag 0x12, or Tag 0x32
                    if base[offset] == 0x0a || base[offset] == 0x12 || base[offset] == 0x32 {
                        let strLen = Int(base[offset + 1])
                        if strLen > 10 && strLen < 256 && offset + 2 + strLen <= length {
                            let strData = Data(bytes: base + offset + 2, count: strLen)
                            if let candidateString = String(data: strData, encoding: .utf8) {
                                let u: URL?
                                if candidateString.hasPrefix("file://") {
                                    u = URL(string: candidateString)
                                } else if candidateString.hasPrefix("/") && !candidateString.contains("/.") {
                                    u = URL(fileURLWithPath: candidateString)
                                } else {
                                    u = nil
                                }
                                if let u = u, FileManager.default.fileExists(atPath: u.path) {
                                    discoveredURLs[u] = Date()
                                }
                            }
                        }
                    }
                    offset += 1
                }
            }
        }

        return discoveredURLs.map { url, date in
            let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
            let modDate = attrs[.modificationDate] as? Date ?? date
            let score = Self.computeFrecencyScore(modificationDate: modDate, lastUsedDate: date, launchCount: 3)
            return OmniFileSuggestionCandidate(
                url: url,
                displayName: url.lastPathComponent,
                utiType: (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.identifier) ?? "public.item",
                lastUsedDate: date,
                modificationDate: modDate,
                accessCount: 3,
                frecencyScore: score,
                sourceKind: .biomeStream
            )
        }
    }

    // MARK: - Feed 3: CSFilesSearchQuery Fast Catalog Recents

    private final class CSQueryStateBox: @unchecked Sendable {
        private let lock = NSLock()
        private var candidates: [OmniFileSuggestionCandidate] = []
        private var isResumed = false

        func append(_ newCandidates: [OmniFileSuggestionCandidate]) {
            lock.lock()
            defer { lock.unlock() }
            candidates.append(contentsOf: newCandidates)
        }

        func finish(continuation: CheckedContinuation<[OmniFileSuggestionCandidate], Never>) {
            lock.lock()
            defer { lock.unlock() }
            guard !isResumed else { return }
            isResumed = true
            continuation.resume(returning: candidates)
        }
    }

    private func fetchCSFilesRecents(limit: Int) async -> [OmniFileSuggestionCandidate] {
        let state = CSQueryStateBox()
        return await withCheckedContinuation { continuation in
            guard let queryCls = objc_getClass("CSFilesSearchQuery") as? NSObject.Type,
                  let contextCls = objc_getClass("CSFilesSearchQueryContext") as? NSObject.Type else {
                state.finish(continuation: continuation)
                return
            }

            let ctx = contextCls.init()
            // Bitmask flag: 0x200080 (kCSFilesSearchQueryOptionFastPath | kCSFilesSearchQueryOptionFilenameOnly)
            ctx.setValue(UInt64(0x200080), forKey: "flags")

            // Query recents across User Library & Documents
            let queryString = "kMDItemLastUsedDate != nil || kMDItemContentModificationDate > $time.now(-30d)"
            let attrs = ["kMDItemPath", "kMDItemDisplayName", "kMDItemContentType", "kMDItemContentModificationDate", "kMDItemLastUsedDate"]
            let scopes = [NSString(string: "~/Documents").expandingTildeInPath, NSString(string: "~/Downloads").expandingTildeInPath]

            let allocQuery = (queryCls as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue()
            let sel = NSSelectorFromString("initWithQueryString:attributes:scopes:")
            
            typealias InitFunc = @convention(c) (AnyObject, Selector, NSString, NSArray, NSArray) -> AnyObject?
            guard let m = class_getInstanceMethod(queryCls, sel) else {
                state.finish(continuation: continuation)
                return
            }
            let initF = unsafeBitCast(method_getImplementation(m), to: InitFunc.self)
            guard let queryInstance = initF(allocQuery, sel, queryString as NSString, attrs as NSArray, scopes as NSArray) as? NSObject else {
                state.finish(continuation: continuation)
                return
            }

            // Wire query context to query instance
            (queryInstance as AnyObject).setValue(ctx, forKey: "queryContext")

            let foundBlock: @convention(block) (NSArray) -> Void = { items in
                var batch: [OmniFileSuggestionCandidate] = []
                for it in items {
                    guard let item = it as? CSSearchableItem else { continue }
                    let attr = item.attributeSet
                    guard let path = attr.path ?? (attr.value(forKey: "kMDItemPath") as? String) ?? attr.url?.path ?? (FileManager.default.fileExists(atPath: item.uniqueIdentifier) ? item.uniqueIdentifier : nil) else { continue }
                    let u = URL(fileURLWithPath: path)
                    let mod = attr.contentModificationDate ?? Date()
                    let used = (attr.value(forKey: "kMDItemLastUsedDate") as? Date) ?? mod
                    let uti = attr.contentType ?? "public.item"
                    let name = attr.displayName ?? u.lastPathComponent

                    let frecency = Self.computeFrecencyScore(modificationDate: mod, lastUsedDate: used, launchCount: 1)

                    let candidate = OmniFileSuggestionCandidate(
                        url: u,
                        displayName: name,
                        utiType: uti,
                        lastUsedDate: used,
                        modificationDate: mod,
                        accessCount: 1,
                        frecencyScore: frecency,
                        sourceKind: .csFilesSearchQuery
                    )
                    batch.append(candidate)
                }
                if !batch.isEmpty {
                    state.append(batch)
                }
            }

            let compBlock: @convention(block) (NSError?) -> Void = { _ in
                state.finish(continuation: continuation)
            }

            queryInstance.setValue(foundBlock, forKey: "foundItemsHandler")
            queryInstance.setValue(compBlock, forKey: "completionHandler")
            queryInstance.perform(NSSelectorFromString("start"))

            // Timeout safeguard to prevent continuation leak if corespotlightd hangs
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                state.finish(continuation: continuation)
            }
        }
    }

    // MARK: - Ranking Mathematics (Sigmoidal Hill + Bayesian Frecency)

    nonisolated private static func computeFrecencyScore(
        modificationDate: Date,
        lastUsedDate: Date,
        launchCount: Int,
        engagementDecayRate: Double = engagementDecayRate,
        engagementConfidencePoints: Double = engagementConfidencePoints,
        engagementBaseline: Double = engagementBaseline,
        freshnessPivotPointDays: Double = freshnessPivotPointDays,
        freshnessPower: Double = freshnessPower,
        freshnessStrength: Double = freshnessStrength
    ) -> Float {
        let now = Date()

        // 1. Sigmoidal Hill Freshness Score: 0.5 + S * (H - 0.5)
        let deltaSec = max(0.0, now.timeIntervalSince(modificationDate))
        let days = min(1825.0, deltaSec / 86400.0) // 5-year cap (1825 days)
        let hill = 1.0 / (1.0 + pow(days / freshnessPivotPointDays, freshnessPower))
        let freshness = Float(0.5 + freshnessStrength * (hill - 0.5))

        // 2. Exponential Engagement Decay Score
        let deltaUsed = max(0.0, now.timeIntervalSince(lastUsedDate))
        let decayedEngagement = Float(max(0.0, min(1.0, exp(-engagementDecayRate * deltaUsed))))

        // 3. Bayesian Confidence Blend
        let confidenceWeight = Float(launchCount) / Float(launchCount + Int(engagementConfidencePoints))
        let engagementScore = (confidenceWeight * decayedEngagement) + ((1.0 - confidenceWeight) * Float(engagementBaseline))

        // Composite suggestion score: 0.60 Engagement + 0.40 Freshness
        return (0.60 * engagementScore) + (0.40 * freshness)
    }
}
