import Foundation

/// Flexible taxonomy for persistent agent memories stored locally by BakerCalc.
public enum AgentMemoryCategory: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case bakerPreference = "baker_preference"
    case equipmentAndEnvironment = "equipment_environment"
    case bakeFeedback = "bake_feedback"
    case flourObservation = "flour_observation"
    case recipeLearning = "recipe_learning"
    case agentNote = "agent_note"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bakerPreference: return "Baker Preference"
        case .equipmentAndEnvironment: return "Kitchen & Equipment"
        case .bakeFeedback: return "Bake Feedback"
        case .flourObservation: return "Flour Observation"
        case .recipeLearning: return "Recipe Learning"
        case .agentNote: return "Agent Note"
        }
    }

    public var systemImage: String {
        switch self {
        case .bakerPreference: return "person.crop.circle.badge.checkmark"
        case .equipmentAndEnvironment: return "oven.fill"
        case .bakeFeedback: return "text.bubble.fill"
        case .flourObservation: return "leaf.fill"
        case .recipeLearning: return "book.pages.fill"
        case .agentNote: return "note.text"
        }
    }

    public static func parse(_ raw: String?) -> AgentMemoryCategory {
        let lower = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if let exact = AgentMemoryCategory(rawValue: lower) {
            return exact
        }
        if lower.contains("pref") || lower.contains("style") || lower.contains("taste") {
            return .bakerPreference
        }
        if lower.contains("equip") || lower.contains("oven") || lower.contains("kitchen") || lower.contains("env") || lower.contains("starter") {
            return .equipmentAndEnvironment
        }
        if lower.contains("feedback") || lower.contains("bake") || lower.contains("outcome") || lower.contains("result") {
            return .bakeFeedback
        }
        if lower.contains("flour") || lower.contains("mill") || lower.contains("grain") {
            return .flourObservation
        }
        if lower.contains("recipe") || lower.contains("formula") {
            return .recipeLearning
        }
        return .agentNote
    }
}

/// How a memory was acquired, used to prioritize explicit user feedback and track provenance.
public enum AgentMemorySource: String, CaseIterable, Codable, Hashable, Sendable {
    case explicitFeedback = "explicit_feedback"
    case bakeOutcome = "bake_outcome"
    case conversationLearning = "conversation_learning"
    case agentInitiative = "agent_initiative"
    case userCreated = "user_created"

    public var displayLabel: String {
        switch self {
        case .explicitFeedback: return "Feedback"
        case .bakeOutcome: return "Bake Result"
        case .conversationLearning: return "Learned in Chat"
        case .agentInitiative: return "Agent Note"
        case .userCreated: return "Manual"
        }
    }

    public static func parse(_ raw: String?) -> AgentMemorySource {
        let lower = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if let exact = AgentMemorySource(rawValue: lower) {
            return exact
        }
        if lower.contains("feedback") || lower.contains("correct") { return .explicitFeedback }
        if lower.contains("bake") || lower.contains("outcome") { return .bakeOutcome }
        if lower.contains("user") || lower.contains("manual") { return .userCreated }
        if lower.contains("initiative") || lower.contains("note") || lower.contains("self") { return .agentInitiative }
        return .conversationLearning
    }
}

/// One durable piece of knowledge remembered by the AI Baker Consultant across sessions.
public struct AgentMemoryItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var category: AgentMemoryCategory
    public var title: String
    public var content: String
    public var tags: [String]
    public var linkedRecipeIDs: [String]
    public var linkedFlourIDs: [String]
    /// 1 (low) ... 5 (critical core preference/fact)
    public var importance: Int
    /// 0.0 ... 1.0 certainty
    public var confidence: Double
    public var isPinned: Bool
    public var source: AgentMemorySource
    public var createdAt: Date
    public var updatedAt: Date
    public var lastAccessedAt: Date?
    public var accessCount: Int
    /// Non-nil when a newer memory supersedes this belief.
    public var supersededByID: String?

    public init(
        id: String = UUID().uuidString,
        category: AgentMemoryCategory = .agentNote,
        title: String,
        content: String,
        tags: [String] = [],
        linkedRecipeIDs: [String] = [],
        linkedFlourIDs: [String] = [],
        importance: Int = 3,
        confidence: Double = 0.85,
        isPinned: Bool = false,
        source: AgentMemorySource = .conversationLearning,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastAccessedAt: Date? = nil,
        accessCount: Int = 0,
        supersededByID: String? = nil
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.content = content
        self.tags = tags
        self.linkedRecipeIDs = linkedRecipeIDs
        self.linkedFlourIDs = linkedFlourIDs
        self.importance = max(1, min(5, importance))
        self.confidence = max(0.0, min(1.0, confidence))
        self.isPinned = isPinned
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastAccessedAt = lastAccessedAt
        self.accessCount = max(0, accessCount)
        self.supersededByID = supersededByID
    }

    public var isSuperseded: Bool {
        if let sid = supersededByID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
            return true
        }
        return false
    }

    public func normalized() -> AgentMemoryItem {
        var copy = self
        copy.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.importance = max(1, min(5, importance))
        copy.confidence = max(0.0, min(1.0, confidence))

        var seenTags = Set<String>()
        copy.tags = tags.compactMap { raw in
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !cleaned.isEmpty, seenTags.insert(cleaned).inserted else { return nil }
            return cleaned
        }

        copy.linkedRecipeIDs = Array(NSOrderedSet(array: linkedRecipeIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })) as? [String] ?? []
        copy.linkedFlourIDs = Array(NSOrderedSet(array: linkedFlourIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })) as? [String] ?? []
        if let sid = supersededByID?.trimmingCharacters(in: .whitespacesAndNewlines) {
            copy.supersededByID = sid.isEmpty ? nil : sid
        }
        return copy
    }
}

/// Ranked memory search result returned by `AgentMemoryStore.search(...)`.
public struct AgentMemorySearchResult: Equatable, Sendable {
    public let item: AgentMemoryItem
    public let score: Double

    public init(item: AgentMemoryItem, score: Double) {
        self.item = item
        self.score = score
    }
}

/// High-level overview of the memory store for self-organization and UI headers.
public struct AgentMemoryOverview: Equatable, Sendable {
    public let activeCount: Int
    public let supersededCount: Int
    public let pinnedCount: Int
    public let countsByCategory: [AgentMemoryCategory: Int]
    public let recentTitles: [(id: String, category: AgentMemoryCategory, title: String, updatedAt: Date)]

    public static func == (lhs: AgentMemoryOverview, rhs: AgentMemoryOverview) -> Bool {
        lhs.activeCount == rhs.activeCount &&
        lhs.supersededCount == rhs.supersededCount &&
        lhs.pinnedCount == rhs.pinnedCount &&
        lhs.countsByCategory == rhs.countsByCategory &&
        lhs.recentTitles.count == rhs.recentTitles.count &&
        zip(lhs.recentTitles, rhs.recentTitles).allSatisfy {
            $0.id == $1.id && $0.category == $1.category && $0.title == $1.title && $0.updatedAt == $1.updatedAt
        }
    }

    public init(
        activeCount: Int,
        supersededCount: Int,
        pinnedCount: Int,
        countsByCategory: [AgentMemoryCategory: Int],
        recentTitles: [(id: String, category: AgentMemoryCategory, title: String, updatedAt: Date)]
    ) {
        self.activeCount = activeCount
        self.supersededCount = supersededCount
        self.pinnedCount = pinnedCount
        self.countsByCategory = countsByCategory
        self.recentTitles = recentTitles
    }
}
