import Foundation

// MARK: - Sendable JSON Value Helper

/// Thread-safe, Codable representation of arbitrary JSON values for Interactions API function arguments & results.
public enum JSONValue: Equatable, Hashable, Sendable, Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let b): try container.encode(b)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .string(let s): try container.encode(s)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        }
    }

    public static func from(any value: Any) -> JSONValue {
        if value is NSNull { return .null }
        if let num = value as? NSNumber {
            // Distinguish CFBoolean from numeric NSNumber
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return .bool(num.boolValue)
            }
            let dbl = num.doubleValue
            if dbl.isFinite, floor(dbl) == dbl, dbl >= Double(Int.min), dbl <= Double(Int.max) {
                return .int(num.intValue)
            }
            return .double(dbl)
        }
        if let s = value as? String { return .string(s) }
        if let arr = value as? [Any] { return .array(arr.map(Self.from(any:))) }
        if let dict = value as? [String: Any] {
            var out: [String: JSONValue] = [:]
            for (k, v) in dict {
                out[k] = Self.from(any: v)
            }
            return .object(out)
        }
        return .string(String(describing: value))
    }

    public func toAnyObject() -> Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        case .array(let arr): return arr.map { $0.toAnyObject() }
        case .object(let obj):
            var dict: [String: Any] = [:]
            for (k, v) in obj {
                dict[k] = v.toAnyObject()
            }
            return dict
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var trimmedStringValue: String? {
        guard let s = stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return nil
        }
        return s
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .string(let s):
            let l = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if l == "true" || l == "yes" || l == "1" { return true }
            if l == "false" || l == "no" || l == "0" { return false }
            return nil
        default: return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return d.isFinite ? Int(d.rounded()) : nil
        case .string(let s): return Int(s.trimmingCharacters(in: .whitespacesAndNewlines))
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        case .string(let s):
            let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: "g", with: "")
                .replacingOccurrences(of: ",", with: ".")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(cleaned)
        default: return nil
        }
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public func toCompactJSONString() -> String {
        let obj = toAnyObject()
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            if let s = stringValue { return s }
            return "{}"
        }
        return str
    }

    public static func parseObject(from jsonString: String) -> [String: JSONValue] {
        let trimmed = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var out: [String: JSONValue] = [:]
        for (k, v) in raw {
            out[k] = JSONValue.from(any: v)
        }
        return out
    }
}

// MARK: - Interactions API Function Calling Models

/// A function call requested by the Gemini model during an Interactions API turn (`status == "requires_action"`).
public struct AgentFunctionCall: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let argumentsJSON: String
    public let arguments: [String: JSONValue]

    public init(
        id: String,
        name: String,
        argumentsJSON: String = "{}",
        arguments: [String: JSONValue]? = nil
    ) {
        self.id = id
        self.name = name
        if let arguments {
            self.arguments = arguments
            self.argumentsJSON = argumentsJSON.isEmpty || argumentsJSON == "{}"
                ? JSONValue.object(arguments).toCompactJSONString()
                : argumentsJSON
        } else {
            self.argumentsJSON = argumentsJSON
            self.arguments = JSONValue.parseObject(from: argumentsJSON)
        }
    }
}

/// Result returned to Gemini Interactions API (`type: "function_result"`) matching `call_id`.
public struct AgentFunctionResult: Equatable, Sendable {
    public let callId: String
    public let name: String
    public let isError: Bool
    public let resultText: String
    public let summary: String
    public let undoToken: String?
    public let citations: [WebCitation]
    public let memoryEvent: AgentMemoryEvent?

    public init(
        callId: String,
        name: String,
        isError: Bool = false,
        resultText: String,
        summary: String,
        undoToken: String? = nil,
        citations: [WebCitation] = [],
        memoryEvent: AgentMemoryEvent? = nil
    ) {
        self.callId = callId
        self.name = name
        self.isError = isError
        self.resultText = resultText
        self.summary = summary
        self.undoToken = undoToken
        self.citations = citations
        self.memoryEvent = memoryEvent
    }

    public func toInteractionsInputObject() -> [String: Any] {
        var obj: [String: Any] = [
            "type": "function_result",
            "name": name,
            "call_id": callId,
            "result": [
                ["type": "text", "text": resultText]
            ]
        ]
        if isError {
            obj["is_error"] = true
        }
        return obj
    }
}

// MARK: - End-to-End Plan Confirmation Models

/// Category of an action inside an end-to-end agent execution plan.
public enum AgentPlanStepCategory: String, Codable, Equatable, Hashable, Sendable {
    case flourDatabase = "flour_database"
    case recipeDatabase = "recipe_database"
    case workspace = "workspace"
    case kitchenProfile = "kitchen_profile"
    case memory = "memory"

    public var displayLabel: String {
        switch self {
        case .flourDatabase: return "Flour DB"
        case .recipeDatabase: return "Recipe DB"
        case .workspace: return "Workspace"
        case .kitchenProfile: return "Kitchen"
        case .memory: return "Memory"
        }
    }

    public var systemImage: String {
        switch self {
        case .flourDatabase: return "leaf.fill"
        case .recipeDatabase: return "book.pages.fill"
        case .workspace: return "slider.horizontal.3"
        case .kitchenProfile: return "oven.fill"
        case .memory: return "brain"
        }
    }

    public static func parse(_ raw: String?) -> AgentPlanStepCategory {
        let lower = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if lower.contains("flour") { return .flourDatabase }
        if lower.contains("workspace") || lower.contains("active") || lower.contains("calculator") { return .workspace }
        if lower.contains("kitchen") || lower.contains("profile") { return .kitchenProfile }
        if lower.contains("memor") { return .memory }
        return .recipeDatabase
    }
}

/// Operation kind for visual badges in the End-to-End Plan Confirmation Card.
public enum AgentPlanOperation: String, Codable, Equatable, Hashable, Sendable {
    case create
    case update
    case delete
    case load
    case merge
    case restore

    public var displayLabel: String {
        rawValue.capitalized
    }

    public static func parse(_ raw: String?) -> AgentPlanOperation {
        let lower = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if lower.contains("delet") || lower.contains("remov") { return .delete }
        if lower.contains("creat") || lower.contains("add") || lower.contains("save") || lower.contains("duplicat") { return .create }
        if lower.contains("load") || lower.contains("open") || lower.contains("switch") { return .load }
        if lower.contains("merg") || lower.contains("dedup") { return .merge }
        if lower.contains("restor") { return .restore }
        return .update
    }
}

/// One human-readable step in the agent's end-to-end mutation plan presented to the user before execution.
public struct AgentPlannedStep: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let category: AgentPlanStepCategory
    public let operation: AgentPlanOperation
    public let target: String
    public let detail: String

    public init(
        id: String = UUID().uuidString,
        category: AgentPlanStepCategory,
        operation: AgentPlanOperation,
        target: String,
        detail: String
    ) {
        self.id = id
        self.category = category
        self.operation = operation
        self.target = target.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Complete end-to-end mutation plan presented once per turn for user approval.
public struct AgentActionPlan: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let steps: [AgentPlannedStep]

    public var hasDestructiveSteps: Bool {
        steps.contains { $0.operation == .delete || $0.operation == .merge }
    }

    public init(
        id: String = UUID().uuidString,
        title: String,
        summary: String,
        steps: [AgentPlannedStep]
    ) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        self.steps = steps
    }
}

/// User decision returned from the single End-to-End Plan Confirmation Card.
public enum AgentPlanApprovalDecision: Equatable, Sendable {
    case approved
    case revised(feedback: String)
    case cancelled
}

// MARK: - Live Activity Trace & Memory Event Models

/// Visible record of a single agent tool call displayed inside the chat timeline.
public struct AgentToolCallTrace: Identifiable, Equatable, Sendable {
    public enum Status: String, Equatable, Sendable {
        case running
        case awaitingApproval
        case succeeded
        case failed
        case cancelled
        case undone
    }

    public enum Group: String, Equatable, Sendable {
        case research
        case flourDB
        case recipeDB
        case workspace
        case memory
        case web
        case plan
    }

    public let id: String
    public let toolName: String
    public let group: Group
    public let displayTitle: String
    public var detail: String
    public var status: Status
    public var isMutating: Bool
    public var durationMs: Int?
    public var undoToken: String?

    public init(
        id: String = UUID().uuidString,
        toolName: String,
        group: Group,
        displayTitle: String,
        detail: String = "",
        status: Status = .running,
        isMutating: Bool = false,
        durationMs: Int? = nil,
        undoToken: String? = nil
    ) {
        self.id = id
        self.toolName = toolName
        self.group = group
        self.displayTitle = displayTitle
        self.detail = detail
        self.status = status
        self.isMutating = isMutating
        self.durationMs = durationMs
        self.undoToken = undoToken
    }
}

/// Highlights a persistent memory created, updated, or deleted during a chat turn.
public struct AgentMemoryEvent: Identifiable, Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case saved
        case updated
        case deleted
    }

    public let id: String
    public let memoryID: String
    public let kind: Kind
    public let title: String
    public let categoryLabel: String
    public let undoToken: String?

    public init(
        id: String = UUID().uuidString,
        memoryID: String,
        kind: Kind,
        title: String,
        categoryLabel: String,
        undoToken: String? = nil
    ) {
        self.id = id
        self.memoryID = memoryID
        self.kind = kind
        self.title = title
        self.categoryLabel = categoryLabel
        self.undoToken = undoToken
    }
}

/// Completed outcome of an agentic Baker Consultant turn.
public struct AgentChatTurnResult: Equatable, Sendable {
    public let interactionId: String
    public let status: String
    public let rawText: String
    public let displayText: String
    public let proposals: [BakerConsultantProposal]
    public let thoughtSummary: String?
    public let usage: AuditUsageStats?
    public let modelUsed: GeminiAuditModel?
    public let modelTrace: WorkflowModelTrace
    public let searchQueries: [String]
    public let citations: [WebCitation]
    public let toolTraces: [AgentToolCallTrace]
    public let approvedPlans: [AgentActionPlan]
    public let memoryEvents: [AgentMemoryEvent]
    public let didMutateWorkspaceOrDatabases: Bool
    public let turnUndoGroupID: String?

    public var isCompleted: Bool {
        status == "completed" && !interactionId.isEmpty
    }

    public init(
        interactionId: String,
        status: String = "completed",
        rawText: String,
        displayText: String,
        proposals: [BakerConsultantProposal] = [],
        thoughtSummary: String? = nil,
        usage: AuditUsageStats? = nil,
        modelUsed: GeminiAuditModel? = nil,
        modelTrace: WorkflowModelTrace = WorkflowModelTrace(),
        searchQueries: [String] = [],
        citations: [WebCitation] = [],
        toolTraces: [AgentToolCallTrace] = [],
        approvedPlans: [AgentActionPlan] = [],
        memoryEvents: [AgentMemoryEvent] = [],
        didMutateWorkspaceOrDatabases: Bool = false,
        turnUndoGroupID: String? = nil
    ) {
        self.interactionId = interactionId
        self.status = status
        self.rawText = rawText
        self.displayText = displayText
        self.proposals = proposals
        self.thoughtSummary = thoughtSummary
        self.usage = usage
        self.modelUsed = modelUsed
        self.modelTrace = modelTrace
        self.searchQueries = searchQueries
        self.citations = citations
        self.toolTraces = toolTraces
        self.approvedPlans = approvedPlans
        self.memoryEvents = memoryEvents
        self.didMutateWorkspaceOrDatabases = didMutateWorkspaceOrDatabases
        self.turnUndoGroupID = turnUndoGroupID
    }
}
