import Foundation

/// Local-first persistent memory store for BakerCalc's Agentic AI Baker Consultant.
/// Persists atomically as versioned pretty-printed JSON in `~/Library/Application Support/BakerCalc/agent-memory.json`.
public struct AgentMemoryStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("agent-memory.json", isDirectory: false)
    }

    public static let `default` = AgentMemoryStore(fileURL: defaultFileURL)

    private struct StorageEnvelope: Codable {
        var schemaVersion: Int
        var items: [AgentMemoryItem]
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: - Persistence CRUD

    public func loadMemories() throws -> [AgentMemoryItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { return [] }
        let decoder = Self.makeDecoder()
        if let envelope = try? decoder.decode(StorageEnvelope.self, from: data) {
            return envelope.items.map { $0.normalized() }
        }
        // Fallback if a raw array was written
        let rawArray = try decoder.decode([AgentMemoryItem].self, from: data)
        return rawArray.map { $0.normalized() }
    }

    public func saveMemories(_ items: [AgentMemoryItem]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let envelope = StorageEnvelope(
            schemaVersion: 1,
            items: items.map { $0.normalized() }
        )
        let data = try Self.makeEncoder().encode(envelope)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func upsert(_ item: AgentMemoryItem) throws -> [AgentMemoryItem] {
        var items = (try? loadMemories()) ?? []
        var clean = item.normalized()
        clean.updatedAt = Date()
        if let idx = items.firstIndex(where: { $0.id == clean.id }) {
            clean.createdAt = items[idx].createdAt
            items[idx] = clean
        } else {
            items.insert(clean, at: 0)
        }
        try saveMemories(items)
        return items
    }

    /// Marks `oldID` as superseded by `newID` so outdated beliefs stay auditable without polluting active recall.
    @discardableResult
    public func supersede(oldID: String, withNewID newID: String) throws -> [AgentMemoryItem] {
        var items = (try? loadMemories()) ?? []
        if let idx = items.firstIndex(where: { $0.id == oldID }) {
            items[idx].supersededByID = newID
            items[idx].isPinned = false
            items[idx].updatedAt = Date()
            try saveMemories(items)
        }
        return items
    }

    @discardableResult
    public func delete(id: String) throws -> [AgentMemoryItem] {
        var items = (try? loadMemories()) ?? []
        items.removeAll { $0.id == id }
        try saveMemories(items)
        return items
    }

    /// Updates `lastAccessedAt` and `accessCount` for retrieved memory IDs (best-effort).
    public func recordAccess(ids: [String]) {
        guard !ids.isEmpty, var items = try? loadMemories() else { return }
        let idSet = Set(ids)
        let now = Date()
        var changed = false
        for i in items.indices where idSet.contains(items[i].id) {
            items[i].lastAccessedAt = now
            items[i].accessCount += 1
            changed = true
        }
        if changed {
            try? saveMemories(items)
        }
    }

    // MARK: - Duplicate Detection & Overview

    /// Finds active memories that look semantically similar to a candidate title/content (Jaccard token overlap).
    public func findPotentialDuplicates(
        title: String,
        content: String,
        in memories: [AgentMemoryItem]? = nil,
        threshold: Double = 0.55
    ) -> [AgentMemoryItem] {
        let pool = (memories ?? ((try? loadMemories()) ?? [])).filter { !$0.isSuperseded }
        let candidateTokens = Self.tokenize("\(title) \(content)")
        guard candidateTokens.count >= 2 else { return [] }

        return pool.filter { existing in
            let existingTokens = Self.tokenize("\(existing.title) \(existing.content)")
            guard !existingTokens.isEmpty else { return false }
            let intersection = candidateTokens.intersection(existingTokens).count
            let union = candidateTokens.union(existingTokens).count
            guard union > 0 else { return false }
            let jaccard = Double(intersection) / Double(union)
            return jaccard >= threshold || existing.title.caseInsensitiveCompare(title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
        }
    }

    public func overview(from memories: [AgentMemoryItem]? = nil) -> AgentMemoryOverview {
        let all = memories ?? ((try? loadMemories()) ?? [])
        let active = all.filter { !$0.isSuperseded }
        var byCat: [AgentMemoryCategory: Int] = [:]
        for item in active {
            byCat[item.category, default: 0] += 1
        }
        let recent = active
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(12)
            .map { (id: $0.id, category: $0.category, title: $0.title, updatedAt: $0.updatedAt) }
        return AgentMemoryOverview(
            activeCount: active.count,
            supersededCount: all.count - active.count,
            pinnedCount: active.filter(\.isPinned).count,
            countsByCategory: byCat,
            recentTitles: recent
        )
    }

    // MARK: - Hybrid Ranked Search (Pure Swift BM25-style + Entity & Recency Boosts)

    public func search(
        query: String? = nil,
        category: AgentMemoryCategory? = nil,
        tags: [String] = [],
        linkedRecipeID: String? = nil,
        linkedFlourID: String? = nil,
        includeSuperseded: Bool = false,
        limit: Int = 10,
        in memories: [AgentMemoryItem]? = nil
    ) -> [AgentMemorySearchResult] {
        let pool = memories ?? ((try? loadMemories()) ?? [])
        let normalizedTags = Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        let queryTokens = Self.tokenize(query ?? "")
        let rawQueryLower = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let now = Date()

        // Precompute document frequencies for IDF weighting
        let activeDocs = pool.filter { includeSuperseded || !$0.isSuperseded }
        let docCount = max(1, activeDocs.count)
        var df: [String: Int] = [:]
        if !queryTokens.isEmpty {
            for item in activeDocs {
                let docTokens = Self.tokenize("\(item.title) \(item.content) \(item.tags.joined(separator: " "))")
                for tok in queryTokens where docTokens.contains(tok) {
                    df[tok, default: 0] += 1
                }
            }
        }

        var scored: [AgentMemorySearchResult] = []
        for item in activeDocs {
            if let category, item.category != category { continue }
            if !normalizedTags.isEmpty {
                let itemTagSet = Set(item.tags.map { $0.lowercased() })
                if itemTagSet.isDisjoint(with: normalizedTags) { continue }
            }
            if let rid = linkedRecipeID, !rid.isEmpty, !item.linkedRecipeIDs.contains(rid) {
                continue
            }
            if let fid = linkedFlourID, !fid.isEmpty, !item.linkedFlourIDs.contains(fid) {
                continue
            }

            var score: Double = 0.0

            if !queryTokens.isEmpty {
                let titleLower = item.title.lowercased()
                let contentLower = item.content.lowercased()
                let titleTokens = Self.tokenize(titleLower)
                let contentTokens = Self.tokenize(contentLower)
                let tagTokens = Set(item.tags.flatMap { Self.tokenize($0) })

                var lexical = 0.0
                for tok in queryTokens {
                    let idf = log(Double(docCount + 1) / Double((df[tok] ?? 0) + 1)) + 1.0
                    if titleTokens.contains(tok) { lexical += 3.0 * idf }
                    if tagTokens.contains(tok) { lexical += 2.2 * idf }
                    if contentTokens.contains(tok) { lexical += 1.2 * idf }
                    // Prefix match bonus for partial words (e.g. "hydrat" -> "hydration")
                    if titleLower.contains(tok) || contentLower.contains(tok) {
                        lexical += 0.4 * idf
                    }
                }
                if !rawQueryLower.isEmpty && (titleLower.contains(rawQueryLower) || contentLower.contains(rawQueryLower)) {
                    lexical += 2.5
                }
                // If user passed a text query and there is zero lexical hit, skip unless entity filter explicitly matched
                if lexical <= 0.0001 && linkedRecipeID == nil && linkedFlourID == nil {
                    continue
                }
                score += lexical
            } else {
                // No query string: rank by pin, importance, confidence, and recency
                score += 1.0
            }

            // Priority, pinning, confidence & recency boosts
            if item.isPinned { score += 2.0 }
            score += Double(item.importance) * 0.45
            score += item.confidence * 0.5
            let ageDays = max(0.0, now.timeIntervalSince(item.updatedAt) / 86_400.0)
            score += 1.2 / (1.0 + ageDays / 30.0)
            if item.source == .explicitFeedback || item.source == .bakeOutcome {
                score += 0.35
            }
            if item.isSuperseded {
                score *= 0.25
            }

            scored.append(AgentMemorySearchResult(item: item, score: score))
        }

        scored.sort {
            if abs($0.score - $1.score) > 0.0001 {
                return $0.score > $1.score
            }
            return $0.item.updatedAt > $1.item.updatedAt
        }
        return Array(scored.prefix(max(1, limit)))
    }

    // MARK: - Token-Budgeted Core Brief for System / Session Context

    /// Builds a compact, high-signal persistent memory brief (~400–800 tokens max) injected at the start
    /// of a Baker Chat session so the consultant immediately knows core baker preferences, kitchen quirks,
    /// active-recipe/flour observations, and recent bake feedback.
    public func buildPromptMemoryBrief(
        activeRecipeID: String? = nil,
        activeFlourIDs: [String] = [],
        activeBreadStyle: BreadStyleID? = nil,
        maxChars: Int = 2_600,
        in memories: [AgentMemoryItem]? = nil
    ) -> String? {
        let allActive = (memories ?? ((try? loadMemories()) ?? [])).filter { !$0.isSuperseded }
        guard !allActive.isEmpty else { return nil }

        let activeFlourSet = Set(activeFlourIDs)
        var includedIDs = Set<String>()
        var lines: [String] = ["### Persistent Baker Memory (\(allActive.count) active item\(allActive.count == 1 ? "" : "s"))"]

        func appendSection(_ heading: String, items: [AgentMemoryItem], maxItems: Int) {
            let fresh = items.filter { !includedIDs.contains($0.id) }.prefix(maxItems)
            guard !fresh.isEmpty else { return }
            var sectionLines: [String] = ["**\(heading):**"]
            for item in fresh {
                let pinMark = item.isPinned ? " [pinned]" : ""
                let bullet = "- [\(item.category.displayName)\(pinMark)] **\(item.title)**: \(item.content)"
                let projected = (lines + sectionLines + [bullet]).joined(separator: "\n").count
                if projected > maxChars { break }
                sectionLines.append(bullet)
                includedIDs.insert(item.id)
            }
            if sectionLines.count > 1 {
                lines.append(contentsOf: sectionLines)
            }
        }

        // 1. Pinned & high-importance core baker preferences / kitchen quirks
        let core = allActive
            .filter { $0.isPinned || ($0.importance >= 4 && ($0.category == .bakerPreference || $0.category == .equipmentAndEnvironment)) }
            .sorted {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                if $0.importance != $1.importance { return $0.importance > $1.importance }
                return $0.updatedAt > $1.updatedAt
            }
        appendSection("Core Preferences & Kitchen Profile", items: core, maxItems: 8)

        // 2. Memories explicitly linked to the active recipe, active flour blend, or active bread-style template
        let styleTag = activeBreadStyle.map { "style:\($0.rawValue)" }
        let styleNameLower = activeBreadStyle?.shortName.lowercased()
        let entityLinked = allActive
            .filter { item in
                let recipeHit = activeRecipeID.map { item.linkedRecipeIDs.contains($0) } ?? false
                let flourHit = !activeFlourSet.isEmpty && !Set(item.linkedFlourIDs).isDisjoint(with: activeFlourSet)
                let styleTagHit = styleTag.map { tag in item.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } } ?? false
                let styleTextHit = styleNameLower.map { s in
                    item.title.lowercased().contains(s) || item.tags.contains { $0.lowercased() == s }
                } ?? false
                return recipeHit || flourHit || styleTagHit || styleTextHit
            }
            .sorted { lhs, rhs in
                let lDirect = (activeRecipeID.map { lhs.linkedRecipeIDs.contains($0) } ?? false)
                    || (!activeFlourSet.isEmpty && !Set(lhs.linkedFlourIDs).isDisjoint(with: activeFlourSet))
                let rDirect = (activeRecipeID.map { rhs.linkedRecipeIDs.contains($0) } ?? false)
                    || (!activeFlourSet.isEmpty && !Set(rhs.linkedFlourIDs).isDisjoint(with: activeFlourSet))
                if lDirect != rDirect { return lDirect }
                return lhs.updatedAt > rhs.updatedAt
            }
        let sectionLabel = activeBreadStyle.map { "Relevant to Open Recipe, Flours & \($0.shortName)" } ?? "Relevant to Open Recipe & Flours"
        appendSection(sectionLabel, items: entityLinked, maxItems: 6)

        // 3. Recent bake feedback & agent notes
        let recentFeedback = allActive
            .filter { $0.category == .bakeFeedback || $0.category == .agentNote || $0.source == .explicitFeedback }
            .sorted { $0.updatedAt > $1.updatedAt }
        appendSection("Recent Bake Feedback & Notes", items: recentFeedback, maxItems: 5)

        // 4. Fill remaining budget with any other high-importance items
        if includedIDs.count < allActive.count {
            let others = allActive
                .filter { !includedIDs.contains($0.id) }
                .sorted {
                    if $0.importance != $1.importance { return $0.importance > $1.importance }
                    return $0.updatedAt > $1.updatedAt
                }
            appendSection("Other Notable Memories", items: others, maxItems: 4)
        }

        let remaining = allActive.count - includedIDs.count
        if remaining > 0 {
            lines.append("_(+\(remaining) more stored memor\(remaining == 1 ? "y" : "ies") searchable via `search_memories`)_")
        }

        return lines.count > 1 ? lines.joined(separator: "\n") : nil
    }

    // MARK: - Markdown Export

    public func exportMarkdown(from memories: [AgentMemoryItem]? = nil) -> String {
        let all = (memories ?? ((try? loadMemories()) ?? [])).sorted {
            if $0.isSuperseded != $1.isSuperseded { return !$0.isSuperseded }
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return $0.updatedAt > $1.updatedAt
        }
        guard !all.isEmpty else { return "# BakerCalc Agent Memory\n\n_No memories stored yet._\n" }

        let fmt = ISO8601DateFormatter()
        var out: [String] = ["# BakerCalc Agent Memory", ""]
        for cat in AgentMemoryCategory.allCases {
            let group = all.filter { $0.category == cat && !$0.isSuperseded }
            guard !group.isEmpty else { continue }
            out.append("## \(cat.displayName)")
            out.append("")
            for item in group {
                let pin = item.isPinned ? " 📌" : ""
                out.append("### \(item.title)\(pin)")
                out.append(item.content)
                var meta: [String] = ["Importance: \(item.importance)/5", "Source: \(item.source.displayLabel)", "Updated: \(fmt.string(from: item.updatedAt))"]
                if !item.tags.isEmpty { meta.append("Tags: \(item.tags.joined(separator: ", "))") }
                out.append("_\(meta.joined(separator: " · "))_")
                out.append("")
            }
        }
        return out.joined(separator: "\n")
    }

    // MARK: - Tokenization Helper

    static func tokenize(_ text: String) -> Set<String> {
        let stopWords: Set<String> = [
            "the", "and", "for", "with", "that", "this", "from", "are", "was", "were",
            "have", "has", "had", "not", "but", "you", "your", "our", "its", "can",
            "use", "used", "using", "into", "about", "when", "then", "than", "very"
        ]
        let lowered = text.lowercased()
        let parts = lowered.components(separatedBy: CharacterSet.alphanumerics.inverted)
        var tokens = Set<String>()
        for p in parts where p.count >= 2 && !stopWords.contains(p) {
            tokens.insert(p)
        }
        return tokens
    }
}
