import Foundation

/// Bounded, TTL-aware in-memory cache for `RecipeAuditResult`, keyed by the canonical
/// prompt snapshot + routing mode so repeated checks on an unchanged formula cost 0 tokens.
public struct RecipeAuditResultCache: Sendable {
    private struct Entry: Sendable {
        let result: RecipeAuditResult
        let storedAt: Date
        var lastAccessedAt: Date
    }

    public let maxEntries: Int
    public let ttlSeconds: TimeInterval
    private var entries: [String: Entry] = [:]

    public init(maxEntries: Int = 16, ttlSeconds: TimeInterval = 3_600) {
        self.maxEntries = max(1, maxEntries)
        self.ttlSeconds = max(1, ttlSeconds)
    }

    public var count: Int { entries.count }

    /// Canonical cache key capturing every formula, context, notes, loaf count, and routing mode input.
    public static func makeKey(
        auditPrompt: String,
        routingMode: AIModelRoutingMode
    ) -> String {
        "\(routingMode.rawValue)\u{1F}\(auditPrompt)"
    }

    /// Returns a cached hit (with zero-token usage & cache trace) if present and unexpired.
    public mutating func lookup(forKey key: String, now: Date = Date()) -> RecipeAuditResult? {
        guard var entry = entries[key] else { return nil }
        if now.timeIntervalSince(entry.storedAt) > ttlSeconds {
            entries.removeValue(forKey: key)
            return nil
        }
        entry.lastAccessedAt = now
        entries[key] = entry
        return Self.cachedHit(from: entry.result)
    }

    /// Stores a completed audit result and evicts the least-recently-used entry if over capacity.
    public mutating func store(_ result: RecipeAuditResult, forKey key: String, now: Date = Date()) {
        guard result.isCompleted else { return }
        entries[key] = Entry(result: result, storedAt: now, lastAccessedAt: now)
        evictIfNeeded(now: now)
    }

    public mutating func invalidate(forKey key: String) {
        entries.removeValue(forKey: key)
    }

    public mutating func clear() {
        entries.removeAll()
    }

    private mutating func evictIfNeeded(now: Date) {
        entries = entries.filter { now.timeIntervalSince($0.value.storedAt) <= ttlSeconds }
        while entries.count > maxEntries {
            if let oldestKey = entries.min(by: { $0.value.lastAccessedAt < $1.value.lastAccessedAt })?.key {
                entries.removeValue(forKey: oldestKey)
            } else {
                break
            }
        }
    }

    private static func cachedHit(from result: RecipeAuditResult) -> RecipeAuditResult {
        RecipeAuditResult(
            interactionId: result.interactionId,
            status: result.status,
            model: result.model,
            report: result.report,
            thoughtSummary: result.thoughtSummary,
            usage: AuditUsageStats(inputTokens: 0, outputTokens: 0, thoughtTokens: 0, totalTokens: 0),
            elapsedSeconds: 0.0,
            modelTrace: WorkflowModelTrace(stages: [
                WorkflowStageTrace(
                    stageLabel: "Cache Hit",
                    modelName: "Local Cache",
                    modelCode: "cache",
                    detail: "0 tokens · unchanged formula"
                )
            ]),
            wasRefinedForConsistency: result.wasRefinedForConsistency,
            convergenceOutcome: result.convergenceOutcome
        )
    }
}

/// Bounded, TTL-aware in-memory cache for `FlourWebSearchResult` (default 24h TTL), keyed by
/// normalized query, scope, brand/country hints, routing mode, and matching existing database flour IDs
/// (so importing new flours automatically invalidates mill-lineup pagination!).
public struct FlourWebSearchResultCache: Sendable {
    private struct Entry: Sendable {
        let result: FlourWebSearchResult
        let storedAt: Date
        var lastAccessedAt: Date
    }

    public let maxEntries: Int
    public let ttlSeconds: TimeInterval
    private var entries: [String: Entry] = [:]

    public init(maxEntries: Int = 32, ttlSeconds: TimeInterval = 86_400) {
        self.maxEntries = max(1, maxEntries)
        self.ttlSeconds = max(1, ttlSeconds)
    }

    public var count: Int { entries.count }

    /// Builds a deterministic cache key that invalidates automatically if matching flours in the database change
    /// (or isolates targeted Phase C lookups by their exact `selectedFlourKeys`).
    public static func makeKey(
        query: String,
        mode: FlourSearchMode,
        routingMode: AIModelRoutingMode,
        brandHint: String? = nil,
        countryHint: String? = nil,
        existingFlours: [FlourProfile] = [],
        selectedFlourKeys: [String] = []
    ) -> String {
        let normQuery = FlourWebSearchPromptBuilder.normalizeIdentity(query)
        let normBrand = FlourWebSearchPromptBuilder.normalizeIdentity(brandHint ?? "")
        let normCountry = FlourWebSearchPromptBuilder.normalizeIdentity(countryHint ?? "")

        let relevantIDs: String
        if !selectedFlourKeys.isEmpty || mode == .singleFlour || existingFlours.isEmpty {
            relevantIDs = ""
        } else {
            let hints = normBrand.isEmpty ? [] : [brandHint ?? ""]
            let relevant = FlourWebSearchPromptBuilder.relevantExistingFlours(
                for: query,
                candidateBrands: hints,
                in: existingFlours
            )
            relevantIDs = relevant.map(\.id).sorted().joined(separator: ",")
        }

        let selectionSegment = selectedFlourKeys.sorted().joined(separator: ",")

        return [
            mode.rawValue,
            routingMode.rawValue,
            normQuery,
            normBrand,
            normCountry,
            relevantIDs,
            selectionSegment
        ].joined(separator: "\u{1F}")
    }

    /// Returns a cached search hit (with zero-token usage & cache trace) if present and unexpired.
    public mutating func lookup(forKey key: String, now: Date = Date()) -> FlourWebSearchResult? {
        guard var entry = entries[key] else { return nil }
        if now.timeIntervalSince(entry.storedAt) > ttlSeconds {
            entries.removeValue(forKey: key)
            return nil
        }
        entry.lastAccessedAt = now
        entries[key] = entry
        return Self.cachedHit(from: entry.result)
    }

    /// Stores a non-empty flour web search result and evicts expired/LRU entries if over capacity.
    public mutating func store(_ result: FlourWebSearchResult, forKey key: String, now: Date = Date()) {
        guard !result.flours.isEmpty else { return }
        entries[key] = Entry(result: result, storedAt: now, lastAccessedAt: now)
        evictIfNeeded(now: now)
    }

    public mutating func clear() {
        entries.removeAll()
    }

    private mutating func evictIfNeeded(now: Date) {
        entries = entries.filter { now.timeIntervalSince($0.value.storedAt) <= ttlSeconds }
        while entries.count > maxEntries {
            if let oldestKey = entries.min(by: { $0.value.lastAccessedAt < $1.value.lastAccessedAt })?.key {
                entries.removeValue(forKey: oldestKey)
            } else {
                break
            }
        }
    }

    private static func cachedHit(from result: FlourWebSearchResult) -> FlourWebSearchResult {
        FlourWebSearchResult(
            interactionId: result.interactionId,
            model: result.model,
            query: result.query,
            resolvedMode: result.resolvedMode,
            summary: result.summary,
            flours: result.flours,
            skippedExistingCount: result.skippedExistingCount,
            skippedNonBreadCount: result.skippedNonBreadCount,
            hasMoreNewFlours: result.hasMoreNewFlours,
            additionalNewFloursCount: result.additionalNewFloursCount,
            searchQueries: result.searchQueries,
            fetchedURLs: result.fetchedURLs,
            citations: result.citations,
            thoughtSummary: result.thoughtSummary,
            usage: AuditUsageStats(inputTokens: 0, outputTokens: 0, thoughtTokens: 0, totalTokens: 0),
            elapsedSeconds: 0.0,
            modelTrace: WorkflowModelTrace(stages: [
                WorkflowStageTrace(
                    stageLabel: "Cache Hit",
                    modelName: "Local Cache",
                    modelCode: "cache",
                    detail: "0 tokens · 24h TTL"
                )
            ]),
            strippedUngroundedSpecCount: result.strippedUngroundedSpecCount,
            wasUserSelectedSubset: result.wasUserSelectedSubset,
            unmatchedSelectedNames: result.unmatchedSelectedNames,
            potentialDuplicateCandidateIDs: result.potentialDuplicateCandidateIDs
        )
    }
}

/// Bounded, TTL-aware in-memory cache for Phase A `MillLineupCatalogResult` (default 24h TTL).
/// Intentionally NOT keyed on `existingFlours` so importing selected flours into the database
/// never invalidates the mill's full bread-flour catalog — returning to pick more costs 0 tokens!
public struct MillLineupCatalogCache: Sendable {
    private struct Entry: Sendable {
        let result: MillLineupCatalogResult
        let storedAt: Date
        var lastAccessedAt: Date
    }

    public let maxEntries: Int
    public let ttlSeconds: TimeInterval
    private var entries: [String: Entry] = [:]

    public init(maxEntries: Int = 32, ttlSeconds: TimeInterval = 86_400) {
        self.maxEntries = max(1, maxEntries)
        self.ttlSeconds = max(1, ttlSeconds)
    }

    public var count: Int { entries.count }

    public static func makeKey(
        query: String,
        routingMode: AIModelRoutingMode,
        brandHint: String? = nil,
        countryHint: String? = nil
    ) -> String {
        let normQuery = FlourWebSearchPromptBuilder.normalizeIdentity(query)
        let normBrand = FlourWebSearchPromptBuilder.normalizeIdentity(brandHint ?? "")
        let normCountry = FlourWebSearchPromptBuilder.normalizeIdentity(countryHint ?? "")
        return [
            routingMode.rawValue,
            normQuery,
            normBrand,
            normCountry
        ].joined(separator: "\u{1F}")
    }

    /// Returns a cached catalog hit (0 tokens, cache trace) if present and unexpired.
    public mutating func lookup(forKey key: String, now: Date = Date()) -> MillLineupCatalogResult? {
        guard var entry = entries[key] else { return nil }
        if now.timeIntervalSince(entry.storedAt) > ttlSeconds {
            entries.removeValue(forKey: key)
            return nil
        }
        entry.lastAccessedAt = now
        entries[key] = entry
        return Self.cachedHit(from: entry.result)
    }

    /// Stores a non-empty mill lineup catalog and evicts expired/LRU entries if over capacity.
    public mutating func store(_ result: MillLineupCatalogResult, forKey key: String, now: Date = Date()) {
        guard !result.flours.isEmpty else { return }
        entries[key] = Entry(result: result, storedAt: now, lastAccessedAt: now)
        evictIfNeeded(now: now)
    }

    public mutating func invalidate(forKey key: String) {
        entries.removeValue(forKey: key)
    }

    public mutating func clear() {
        entries.removeAll()
    }

    private mutating func evictIfNeeded(now: Date) {
        entries = entries.filter { now.timeIntervalSince($0.value.storedAt) <= ttlSeconds }
        while entries.count > maxEntries {
            if let oldestKey = entries.min(by: { $0.value.lastAccessedAt < $1.value.lastAccessedAt })?.key {
                entries.removeValue(forKey: oldestKey)
            } else {
                break
            }
        }
    }

    private static func cachedHit(from result: MillLineupCatalogResult) -> MillLineupCatalogResult {
        MillLineupCatalogResult(
            interactionId: result.interactionId,
            model: result.model,
            query: result.query,
            millName: result.millName,
            country: result.country,
            summary: result.summary,
            flours: result.flours,
            skippedNonBreadCount: result.skippedNonBreadCount,
            hasMoreInCatalog: result.hasMoreInCatalog,
            searchQueries: result.searchQueries,
            fetchedURLs: result.fetchedURLs,
            citations: result.citations,
            thoughtSummary: result.thoughtSummary,
            usage: AuditUsageStats(inputTokens: 0, outputTokens: 0, thoughtTokens: 0, totalTokens: 0),
            elapsedSeconds: 0.0,
            modelTrace: WorkflowModelTrace(stages: [
                WorkflowStageTrace(
                    stageLabel: "Catalog Cache Hit",
                    modelName: "Local Cache",
                    modelCode: "cache",
                    detail: "0 tokens · 24h TTL"
                )
            ])
        )
    }
}
