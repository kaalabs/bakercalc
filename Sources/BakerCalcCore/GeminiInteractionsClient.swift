import Foundation

/// Typed errors surfaced by the Gemini Interactions API client.
public enum GeminiAPIError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case invalidAPIKey(String)
    case rateLimited(String)
    case httpError(statusCode: Int, message: String)
    case streamError(String)
    case emptyResponse
    case decodingFailed(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No Gemini API key configured. Open AI Settings to enter your key."
        case .invalidAPIKey(let detail):
            return "Invalid or unauthorized Gemini API key. \(detail)"
        case .rateLimited(let detail):
            return "Gemini API rate limit or quota exceeded. \(detail)"
        case .httpError(let code, let message):
            return "Gemini API error (HTTP \(code)): \(message)"
        case .streamError(let message):
            return "Gemini stream failed: \(message)"
        case .emptyResponse:
            return "Gemini returned an empty response. Please try running the check again."
        case .decodingFailed(let detail):
            return "Could not parse the structured AI audit report: \(detail)"
        case .networkError(let detail):
            return "Network error contacting Gemini API: \(detail)"
        }
    }
}

/// Parsed event emitted by the Gemini Interactions API Server-Sent Events (SSE) stream.
public enum InteractionStreamEvent: Equatable, Sendable {
    case created(interactionId: String)
    case statusUpdate(interactionId: String?, status: String)
    case thoughtSummaryDelta(String)
    case searchQueries([String])
    case urlContextURLs([String])
    case codeExecutionStarted
    case functionCallStarted(index: Int, callId: String, name: String)
    case functionCallArgumentsDelta(index: Int, chunk: String)
    case functionCallCompleted(AgentFunctionCall)
    case textDelta(String)
    case completed(interactionId: String?, status: String, fallbackText: String?, usage: AuditUsageStats?)
    case error(String)
    case done
}

/// Incremental parser for Interactions API SSE frames (`data: {...}\n\n`).
public struct InteractionSSEParser: Sendable {
    private struct PendingFunctionCall: Sendable {
        var id: String
        var name: String
        var argumentsBuffer: String
        var initialArguments: [String: JSONValue]?
    }

    private var dataLines: [String] = []
    private var pendingFunctionCalls: [Int: PendingFunctionCall] = [:]
    public private(set) var collectedFunctionCalls: [AgentFunctionCall] = []
    public private(set) var collectedSearchQueries: [String] = []
    public private(set) var collectedFetchedURLs: [String] = []
    public private(set) var collectedCitations: [WebCitation] = []

    public init() {}

    /// Feeds one line (without trailing `\r` / `\n`). Returns an event when a frame boundary is reached.
    public mutating func feedLine(_ rawLine: String) -> InteractionStreamEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

        if line.isEmpty {
            return flushFrame()
        }
        if line.hasPrefix(":") || line.hasPrefix("event:") || line.hasPrefix("id:") || line.hasPrefix("retry:") {
            return nil
        }
        if line.hasPrefix("data:") {
            var payload = String(line.dropFirst(5))
            if payload.hasPrefix(" ") {
                payload.removeFirst()
            }
            dataLines.append(payload)
        }
        return nil
    }

    /// Flushes any remaining buffered `data:` lines at EOF.
    public mutating func flushFrame() -> InteractionStreamEvent? {
        guard !dataLines.isEmpty else { return nil }
        let payload = dataLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        dataLines.removeAll(keepingCapacity: true)

        guard !payload.isEmpty else { return nil }
        if payload == "[DONE]" {
            return .done
        }
        if let data = payload.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            collectGroundingMetadata(from: root)
            if let fnEvent = processFunctionCallEvent(from: root) {
                return fnEvent
            }
        }
        return Self.parseJSONPayload(payload)
    }

    private mutating func processFunctionCallEvent(from root: [String: Any]) -> InteractionStreamEvent? {
        let eventType = root["event_type"] as? String ?? ""
        let stepIndex = (root["index"] as? NSNumber)?.intValue ?? -1

        switch eventType {
        case "step.start":
            guard let step = root["step"] as? [String: Any],
                  (step["type"] as? String) == "function_call",
                  let name = step["name"] as? String, !name.isEmpty else {
                return nil
            }
            let callId = (step["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? UUID().uuidString
            var initialArgs: [String: JSONValue]? = nil
            var initialBuffer = ""
            if let rawArgs = step["arguments"] as? [String: Any], !rawArgs.isEmpty {
                var parsed: [String: JSONValue] = [:]
                for (k, v) in rawArgs {
                    parsed[k] = JSONValue.from(any: v)
                }
                initialArgs = parsed
            } else if let strArgs = step["arguments"] as? String, !strArgs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                initialBuffer = strArgs
            }
            let key = stepIndex >= 0 ? stepIndex : (pendingFunctionCalls.count + collectedFunctionCalls.count)
            pendingFunctionCalls[key] = PendingFunctionCall(
                id: callId,
                name: name,
                argumentsBuffer: initialBuffer,
                initialArguments: initialArgs
            )
            return .functionCallStarted(index: key, callId: callId, name: name)

        case "step.delta":
            guard let delta = root["delta"] as? [String: Any],
                  let deltaType = delta["type"] as? String,
                  (deltaType == "arguments_delta" || deltaType == "arguments") else {
                return nil
            }
            guard let chunk = (delta["arguments"] as? String) ?? (delta["partial_arguments"] as? String) else {
                return nil
            }
            let key: Int
            if stepIndex >= 0, pendingFunctionCalls[stepIndex] != nil {
                key = stepIndex
            } else if let lastKey = pendingFunctionCalls.keys.max() {
                key = lastKey
            } else {
                return nil
            }
            pendingFunctionCalls[key]?.argumentsBuffer.append(chunk)
            return .functionCallArgumentsDelta(index: key, chunk: chunk)

        case "step.stop":
            guard stepIndex >= 0, let pending = pendingFunctionCalls.removeValue(forKey: stepIndex) else {
                return nil
            }
            let finished = finalizeFunctionCall(pending)
            appendCollectedFunctionCall(finished)
            return .functionCallCompleted(finished)

        case "interaction.completed":
            // Flush any pending unstopped calls first
            for key in pendingFunctionCalls.keys.sorted() {
                if let pending = pendingFunctionCalls.removeValue(forKey: key) {
                    appendCollectedFunctionCall(finalizeFunctionCall(pending))
                }
            }
            // Also extract any function_call steps reported in interaction.steps (e.g. non-delta arguments)
            if let interaction = root["interaction"] as? [String: Any],
               let steps = interaction["steps"] as? [[String: Any]] {
                for step in steps where (step["type"] as? String) == "function_call" {
                    guard let name = step["name"] as? String, !name.isEmpty else { continue }
                    let callId = (step["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? UUID().uuidString
                    var parsedArgs: [String: JSONValue]? = nil
                    var rawJSON = "{}"
                    if let argsDict = step["arguments"] as? [String: Any] {
                        var obj: [String: JSONValue] = [:]
                        for (k, v) in argsDict {
                            obj[k] = JSONValue.from(any: v)
                        }
                        parsedArgs = obj
                    } else if let argsString = step["arguments"] as? String {
                        rawJSON = argsString
                    }
                    let call = AgentFunctionCall(id: callId, name: name, argumentsJSON: rawJSON, arguments: parsedArgs)
                    appendCollectedFunctionCall(call)
                }
            }
            return nil

        default:
            return nil
        }
    }

    private func finalizeFunctionCall(_ pending: PendingFunctionCall) -> AgentFunctionCall {
        let trimmed = pending.argumentsBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return AgentFunctionCall(id: pending.id, name: pending.name, argumentsJSON: trimmed)
        }
        if let initial = pending.initialArguments, !initial.isEmpty {
            return AgentFunctionCall(id: pending.id, name: pending.name, arguments: initial)
        }
        return AgentFunctionCall(id: pending.id, name: pending.name, argumentsJSON: "{}", arguments: [:])
    }

    private mutating func appendCollectedFunctionCall(_ call: AgentFunctionCall) {
        if let existingIdx = collectedFunctionCalls.firstIndex(where: { $0.id == call.id }) {
            // Prefer the richer version if arguments were populated in interaction.completed
            if collectedFunctionCalls[existingIdx].arguments.isEmpty && !call.arguments.isEmpty {
                collectedFunctionCalls[existingIdx] = call
            }
        } else {
            collectedFunctionCalls.append(call)
        }
    }

    private mutating func collectGroundingMetadata(from root: [String: Any]) {
        let eventType = root["event_type"] as? String ?? ""
        if eventType == "step.start", let step = root["step"] as? [String: Any] {
            appendSearchQueries(Self.extractSearchQueries(fromStep: step))
            appendFetchedURLs(Self.extractFetchedURLs(fromStep: step))
            appendCitations(Self.extractCitations(fromStep: step))
        } else if eventType == "step.delta", let delta = root["delta"] as? [String: Any] {
            appendSearchQueries(Self.extractSearchQueries(fromStep: delta))
            appendFetchedURLs(Self.extractFetchedURLs(fromStep: delta))
            appendCitations(Self.extractCitations(fromStep: delta))
        } else if eventType == "interaction.completed",
                  let interaction = root["interaction"] as? [String: Any],
                  let steps = interaction["steps"] as? [[String: Any]] {
            for step in steps {
                appendSearchQueries(Self.extractSearchQueries(fromStep: step))
                appendFetchedURLs(Self.extractFetchedURLs(fromStep: step))
                appendCitations(Self.extractCitations(fromStep: step))
            }
        }
    }

    private mutating func appendSearchQueries(_ queries: [String]) {
        for q in queries {
            let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !collectedSearchQueries.contains(trimmed) {
                collectedSearchQueries.append(trimmed)
            }
        }
    }

    private mutating func appendFetchedURLs(_ urls: [String]) {
        for raw in urls {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !collectedFetchedURLs.contains(trimmed) {
                collectedFetchedURLs.append(trimmed)
            }
        }
    }

    private mutating func appendCitations(_ citations: [WebCitation]) {
        for cite in citations {
            if !collectedCitations.contains(where: { $0.url == cite.url }) {
                collectedCitations.append(cite)
            }
        }
    }

    public static func parseJSONPayload(_ jsonString: String) -> InteractionStreamEvent? {
        guard let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let eventType = root["event_type"] as? String ?? ""

        switch eventType {
        case "interaction.created":
            if let interaction = root["interaction"] as? [String: Any],
               let id = interaction["id"] as? String {
                return .created(interactionId: id)
            }
            return nil

        case "interaction.status_update":
            let id = root["interaction_id"] as? String
            let status = root["status"] as? String ?? "in_progress"
            return .statusUpdate(interactionId: id, status: status)

        case "step.start":
            guard let step = root["step"] as? [String: Any],
                  let stepType = step["type"] as? String else {
                return nil
            }
            if stepType == "google_search_call" {
                let queries = Self.extractSearchQueries(fromStep: step)
                return queries.isEmpty ? nil : .searchQueries(queries)
            }
            if stepType == "url_context_call" || stepType == "url_context_result" {
                let urls = Self.extractFetchedURLs(fromStep: step)
                return urls.isEmpty ? nil : .urlContextURLs(urls)
            }
            if stepType == "code_execution_call" {
                return .codeExecutionStarted
            }
            if stepType == "model_output", let content = step["content"] as? [[String: Any]] {
                let texts = content.compactMap { item -> String? in
                    guard (item["type"] as? String) == "text" else { return nil }
                    return item["text"] as? String
                }
                let combined = texts.joined()
                return combined.isEmpty ? nil : .textDelta(combined)
            }
            return nil

        case "step.delta":
            guard let delta = root["delta"] as? [String: Any],
                  let deltaType = delta["type"] as? String else {
                return nil
            }
            if deltaType == "google_search_call" {
                let queries = Self.extractSearchQueries(fromStep: delta)
                return queries.isEmpty ? nil : .searchQueries(queries)
            }
            if deltaType == "url_context_call" || deltaType == "url_context_result" {
                let urls = Self.extractFetchedURLs(fromStep: delta)
                return urls.isEmpty ? nil : .urlContextURLs(urls)
            }
            if deltaType == "text", let text = delta["text"] as? String, !text.isEmpty {
                return .textDelta(text)
            }
            if deltaType == "thought_summary" {
                if let content = delta["content"] as? [String: Any],
                   let text = content["text"] as? String, !text.isEmpty {
                    return .thoughtSummaryDelta(text)
                }
                if let text = delta["text"] as? String, !text.isEmpty {
                    return .thoughtSummaryDelta(text)
                }
            }
            return nil

        case "interaction.completed":
            let interaction = root["interaction"] as? [String: Any]
            let id = interaction?["id"] as? String
            let status = interaction?["status"] as? String ?? "completed"
            let usage = Self.parseUsage(interaction?["usage"] as? [String: Any])
            let fallbackText = Self.extractModelOutputText(from: interaction)
            return .completed(interactionId: id, status: status, fallbackText: fallbackText, usage: usage)

        case "error":
            if let errorObj = root["error"] as? [String: Any] {
                let message = errorObj["message"] as? String ?? "Unknown stream error"
                return .error(message)
            }
            return .error("Unknown stream error")

        default:
            return nil
        }
    }

    static func parseUsage(_ dict: [String: Any]?) -> AuditUsageStats? {
        guard let dict else { return nil }
        let input = (dict["total_input_tokens"] as? NSNumber)?.intValue
            ?? (dict["input_tokens"] as? NSNumber)?.intValue ?? 0
        let output = (dict["total_output_tokens"] as? NSNumber)?.intValue
            ?? (dict["output_tokens"] as? NSNumber)?.intValue ?? 0
        let thought = (dict["total_thought_tokens"] as? NSNumber)?.intValue
            ?? (dict["thoughts_tokens"] as? NSNumber)?.intValue ?? 0
        let cached = (dict["total_cached_tokens"] as? NSNumber)?.intValue
            ?? (dict["cached_tokens"] as? NSNumber)?.intValue ?? 0
        let toolUse = (dict["total_tool_use_tokens"] as? NSNumber)?.intValue
            ?? (dict["tool_use_input_tokens"] as? NSNumber)?.intValue ?? 0
        let total = (dict["total_tokens"] as? NSNumber)?.intValue ?? (input + output + thought + toolUse)
        guard total > 0 || input > 0 || output > 0 || toolUse > 0 else { return nil }
        return AuditUsageStats(
            inputTokens: input,
            outputTokens: output,
            thoughtTokens: thought,
            totalTokens: total,
            cachedTokens: cached,
            toolUseTokens: toolUse
        )
    }

    static func extractModelOutputText(from interaction: [String: Any]?) -> String? {
        guard let steps = interaction?["steps"] as? [[String: Any]] else { return nil }
        var texts: [String] = []
        for step in steps {
            guard (step["type"] as? String) == "model_output",
                  let content = step["content"] as? [[String: Any]] else { continue }
            for item in content {
                if (item["type"] as? String) == "text", let text = item["text"] as? String {
                    texts.append(text)
                }
            }
        }
        let combined = texts.joined()
        return combined.isEmpty ? nil : combined
    }

    static func extractSearchQueries(fromStep step: [String: Any]) -> [String] {
        guard (step["type"] as? String) == "google_search_call",
              let args = step["arguments"] as? [String: Any],
              let queries = args["queries"] as? [String] else {
            return []
        }
        return queries.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    static func extractFetchedURLs(fromStep step: [String: Any]) -> [String] {
        let stepType = step["type"] as? String ?? ""
        if stepType == "url_context_call",
           let args = step["arguments"] as? [String: Any],
           let urls = args["urls"] as? [String] {
            return urls.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if stepType == "url_context_result",
           let results = step["result"] as? [[String: Any]] {
            return results.compactMap { item -> String? in
                let status = (item["status"] as? String)?.lowercased() ?? ""
                if status == "unsafe" { return nil }
                guard let url = item["url"] as? String else { return nil }
                let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
        }
        return []
    }

    static func extractCitations(fromStep step: [String: Any]) -> [WebCitation] {
        let stepType = step["type"] as? String ?? ""
        if stepType == "url_context_result" {
            return extractFetchedURLs(fromStep: step).map { url in
                let host = URL(string: url)?.host ?? url
                return WebCitation(title: host, url: url)
            }
        }
        guard stepType == "model_output",
              let content = step["content"] as? [[String: Any]] else {
            return []
        }
        var results: [WebCitation] = []
        for item in content {
            guard let annotations = item["annotations"] as? [[String: Any]] else { continue }
            for annotation in annotations {
                guard (annotation["type"] as? String) == "url_citation",
                      let url = annotation["url"] as? String, !url.isEmpty else {
                    continue
                }
                let rawTitle = (annotation["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = rawTitle.isEmpty ? (URL(string: url)?.host ?? url) : rawTitle
                results.append(WebCitation(title: title, url: url))
            }
        }
        return results
    }
}

/// Native Swift client for the stable Gemini Interactions API (`POST /v1/interactions`)
/// and Gemini Decisions API (`POST /v1beta/decisions`).
public final class GeminiInteractionsClient: Sendable {

    public static let defaultBaseURL = URL(string: "https://generativelanguage.googleapis.com/v1/interactions")!
    public static let defaultDecisionsBaseURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/decisions")!

    let baseURL: URL
    let decisionsBaseURL: URL
    let session: URLSession

    public init(
        baseURL: URL = GeminiInteractionsClient.defaultBaseURL,
        decisionsBaseURL: URL = GeminiInteractionsClient.defaultDecisionsBaseURL,
        session: URLSession? = nil
    ) {
        self.baseURL = baseURL
        self.decisionsBaseURL = decisionsBaseURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 300
            self.session = URLSession(configuration: config)
        }
    }

    /// Runs a full structured AI audit of a BakerCalc recipe using the Gemini Interactions API (`v1`).
    /// Streams live thought summaries while Gemini 4 reasons, then decodes the schema-enforced `RecipeAuditReport`.
    public func auditRecipe(
        recipeName: String,
        bakerNotes: String,
        loafCount: Int?,
        input: RecipeInput,
        solved: SolvedRecipe,
        context: BakingContext,
        model: GeminiAuditModel,
        apiKey: String,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onGeneratingOutput: (@Sendable () -> Void)? = nil
    ) async throws -> RecipeAuditResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let startTime = Date()
        let systemInstruction = RecipeAuditPromptBuilder.buildSystemInstruction()
        let userPrompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: recipeName,
            bakerNotes: bakerNotes,
            loafCount: loafCount,
            input: input,
            solved: solved,
            context: context
        )

        let body = Self.makeAuditRequestBody(
            model: model,
            systemInstruction: systemInstruction,
            userPrompt: userPrompt
        )

        let streamed = try await performStreamingInteraction(
            body: body,
            apiKey: trimmedKey,
            onThoughtDelta: onThoughtDelta,
            onFirstTextDelta: onGeneratingOutput,
            onTextDelta: nil
        )

        let rawJSON = Self.cleanJSONOutput(streamed.text)
        guard !rawJSON.isEmpty, let jsonData = rawJSON.data(using: .utf8) else {
            throw GeminiAPIError.emptyResponse
        }

        let report: RecipeAuditReport
        do {
            report = try JSONDecoder().decode(RecipeAuditReport.self, from: jsonData)
        } catch {
            throw GeminiAPIError.decodingFailed(error.localizedDescription)
        }

        let elapsed = Date().timeIntervalSince(startTime)
        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)

        return RecipeAuditResult(
            interactionId: streamed.interactionId,
            status: streamed.status,
            model: model,
            report: report,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: streamed.usage,
            elapsedSeconds: elapsed
        )
    }

    /// Sends a follow-up question chained to a completed prior interaction via `previous_interaction_id`,
    /// automatically falling back to stateless context if the server reports the prior interaction
    /// is incomplete or still in progress.
    public func sendFollowUp(
        question: String,
        previousInteractionId: String?,
        fallbackContext: String? = nil,
        model: GeminiAuditModel,
        apiKey: String,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onTextDelta: (@Sendable (String) -> Void)? = nil
    ) async throws -> FollowUpResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let streamed: StreamAccumulator
        if let prevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines), !prevId.isEmpty {
            let statefulBody = Self.makeFollowUpRequestBody(
                model: model,
                previousInteractionId: prevId,
                systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
                question: question
            )
            do {
                streamed = try await performStreamingInteraction(
                    body: statefulBody,
                    apiKey: trimmedKey,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: onTextDelta
                )
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where fallbackContext != nil && Self.isUncontinuableInteractionError(message) {
                // Gracefully fall back to stateless context when the prior interaction wasn't completed/persisted yet.
                let statelessInput = Self.makeStatelessFollowUpInput(context: fallbackContext!, question: question)
                let statelessBody = Self.makeFollowUpRequestBody(
                    model: model,
                    previousInteractionId: nil,
                    systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
                    question: statelessInput
                )
                streamed = try await performStreamingInteraction(
                    body: statelessBody,
                    apiKey: trimmedKey,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: onTextDelta
                )
            }
        } else {
            let statelessInput = fallbackContext.map {
                Self.makeStatelessFollowUpInput(context: $0, question: question)
            } ?? question
            let statelessBody = Self.makeFollowUpRequestBody(
                model: model,
                previousInteractionId: nil,
                systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
                question: statelessInput
            )
            streamed = try await performStreamingInteraction(
                body: statelessBody,
                apiKey: trimmedKey,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: onTextDelta
            )
        }

        let cleanedText = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedText.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = streamed.interactionId.isEmpty ? (previousInteractionId ?? "") : streamed.interactionId
        return FollowUpResult(
            interactionId: resolvedId,
            status: streamed.status,
            text: cleanedText,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: streamed.usage,
            model: model
        )
    }

    /// Sends a conversational turn to the AI Baker Consultant via the Gemini Interactions API (`v1`).
    /// Streams live thought summaries and Markdown text, automatically handles `previous_interaction_id`
    /// fallback if needed, and extracts any structured recipe/process alteration proposals.
    public func sendConsultantChat(
        question: String,
        recipeContext: String,
        previousInteractionId: String?,
        recipeChangedSinceLastTurn: Bool,
        priorTurns: [BakerChatHistoryTurn] = [],
        model: GeminiAuditModel,
        apiKey: String,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onTextDelta: (@Sendable (String) -> Void)? = nil
    ) async throws -> BakerChatResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let systemInstruction = BakerChatPromptBuilder.buildSystemInstruction()
        let cleanedPrevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasValidPrevId = (cleanedPrevId?.isEmpty == false)

        let streamed: StreamAccumulator
        if hasValidPrevId, let prevId = cleanedPrevId {
            let turnInput = BakerChatPromptBuilder.buildTurnInput(
                question: question,
                recipeContext: recipeContext,
                isFirstTurn: false,
                recipeChangedSinceLastTurn: recipeChangedSinceLastTurn
            )
            let statefulBody = Self.makeConsultantChatRequestBody(
                model: model,
                previousInteractionId: prevId,
                systemInstruction: systemInstruction,
                input: turnInput
            )
            do {
                streamed = try await performStreamingInteraction(
                    body: statefulBody,
                    apiKey: trimmedKey,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: onTextDelta
                )
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where Self.isUncontinuableInteractionError(message) {
                let statelessInput = BakerChatPromptBuilder.buildStatelessFallbackInput(
                    recipeContext: recipeContext,
                    priorTurns: priorTurns,
                    question: question
                )
                let statelessBody = Self.makeConsultantChatRequestBody(
                    model: model,
                    previousInteractionId: nil,
                    systemInstruction: systemInstruction,
                    input: statelessInput
                )
                streamed = try await performStreamingInteraction(
                    body: statelessBody,
                    apiKey: trimmedKey,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: onTextDelta
                )
            }
        } else {
            let initialInput: String
            if priorTurns.isEmpty {
                initialInput = BakerChatPromptBuilder.buildTurnInput(
                    question: question,
                    recipeContext: recipeContext,
                    isFirstTurn: true,
                    recipeChangedSinceLastTurn: false
                )
            } else {
                initialInput = BakerChatPromptBuilder.buildStatelessFallbackInput(
                    recipeContext: recipeContext,
                    priorTurns: priorTurns,
                    question: question
                )
            }
            let body = Self.makeConsultantChatRequestBody(
                model: model,
                previousInteractionId: nil,
                systemInstruction: systemInstruction,
                input: initialInput
            )
            streamed = try await performStreamingInteraction(
                body: body,
                apiKey: trimmedKey,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: onTextDelta
            )
        }

        let rawText = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let parsed = BakerChatResponseParser.parseFinalResponse(rawText)
        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = streamed.interactionId.isEmpty ? (cleanedPrevId ?? "") : streamed.interactionId

        return BakerChatResult(
            interactionId: resolvedId,
            status: streamed.status,
            rawText: rawText,
            displayText: parsed.displayText.isEmpty ? rawText : parsed.displayText,
            proposals: parsed.proposals,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: streamed.usage,
            modelUsed: model,
            modelTrace: WorkflowModelTrace(stages: [
                WorkflowStageTrace(stageLabel: "Consultation", modelName: model.displayName, modelCode: model.rawValue)
            ]),
            searchQueries: streamed.searchQueries,
            citations: streamed.citations
        )
    }

    /// Uses Gemini 4 with live Google Search grounding (`tools: [{"type": "google_search"}]`)
    /// to research flour brand technical specifications and return up to 12 new `DiscoveredFlourCandidate`
    /// items not yet present in `existingFlours` (in `.auto` / `.millLineup` modes).
    public func searchFloursOnWeb(
        query: String,
        mode: FlourSearchMode = .auto,
        existingBrandHint: String? = nil,
        existingCountryHint: String? = nil,
        existingFlours: [FlourProfile] = [],
        model: GeminiAuditModel,
        apiKey: String,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onGeneratingOutput: (@Sendable () -> Void)? = nil
    ) async throws -> FlourWebSearchResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let startTime = Date()
        let userPrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
            query: trimmedQuery,
            mode: mode,
            existingBrandHint: existingBrandHint,
            existingCountryHint: existingCountryHint,
            existingFlours: existingFlours
        )

        let body = Self.makeFlourWebSearchRequestBody(
            model: model,
            systemInstruction: FlourWebSearchPromptBuilder.systemInstruction,
            userPrompt: userPrompt,
            includeStructuredSchema: true
        )

        let streamed: StreamAccumulator
        do {
            streamed = try await performStreamingInteraction(
                body: body,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: onGeneratingOutput,
                onTextDelta: nil
            )
        } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
            where Self.isSchemaWithToolsRejectedError(message) {
            // Automatic fallback if a specific model/endpoint rejects schema + google_search together:
            // keep Google Search grounding and request strict JSON in the prompt.
            let fallbackPrompt = userPrompt + "\n\n" + FlourWebSearchPromptBuilder.jsonOnlyFallbackReminder
            let fallbackBody = Self.makeFlourWebSearchRequestBody(
                model: model,
                systemInstruction: FlourWebSearchPromptBuilder.systemInstruction,
                userPrompt: fallbackPrompt,
                includeStructuredSchema: false
            )
            streamed = try await performStreamingInteraction(
                body: fallbackBody,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: onGeneratingOutput,
                onTextDelta: nil
            )
        }

        let rawJSON = Self.cleanJSONOutput(streamed.text)
        guard !rawJSON.isEmpty, let jsonData = rawJSON.data(using: .utf8) else {
            throw GeminiAPIError.emptyResponse
        }

        let decoded: FlourWebSearchResponse
        do {
            decoded = try JSONDecoder().decode(FlourWebSearchResponse.self, from: jsonData)
        } catch {
            throw GeminiAPIError.decodingFailed(error.localizedDescription)
        }

        let validFlours = decoded.flours
            .filter { !$0.brand.isEmpty && !$0.name.isEmpty }
            .map { $0.enrichedWithStatutorySpecs() }

        // Deduplicate semantically within the returned batch and, outside single-flour lookup,
        // discard non-bread flours, exclude flours already in the database, and cap to at most 12 new flours.
        var allNewFlours: [DiscoveredFlourCandidate] = []
        var skippedExisting = 0
        var skippedNonBread = 0

        for candidate in validFlours {
            if mode != .singleFlour && FlourWebSearchPromptBuilder.isClearlyNonBreadFlour(candidate) {
                skippedNonBread += 1
                continue
            }

            let duplicateInBatch = allNewFlours.contains { prior in
                FlourWebSearchPromptBuilder.areLikelySameFlour(
                    brandA: candidate.brand,
                    nameA: candidate.name,
                    grainA: candidate.grainType,
                    organicA: candidate.isOrganic,
                    brandB: prior.brand,
                    nameB: prior.name,
                    grainB: prior.grainType,
                    organicB: prior.isOrganic,
                    classificationA: candidate.classification,
                    classificationB: prior.classification,
                    sourceURLA: candidate.sourceURL,
                    sourceURLB: prior.sourceURL,
                    proteinA: candidate.proteinPercent,
                    proteinB: prior.proteinPercent,
                    ashA: candidate.ashPercent,
                    ashB: prior.ashPercent,
                    wValueA: candidate.wValue,
                    wValueB: prior.wValue,
                    millingA: candidate.millingMethod,
                    millingB: prior.millingMethod
                )
            }
            guard !duplicateInBatch else { continue }

            if mode != .singleFlour && !existingFlours.isEmpty &&
                FlourWebSearchPromptBuilder.matchesExistingFlour(candidate, in: existingFlours) {
                skippedExisting += 1
                continue
            }
            allNewFlours.append(candidate)
        }

        let maxCount = FlourWebSearchPromptBuilder.maxNewFloursPerSearch
        let truncatedOverflow = max(0, allNewFlours.count - maxCount)
        let cappedFlours = Array(allNewFlours.prefix(maxCount)).map { candidate -> DiscoveredFlourCandidate in
            let groundedURL = FlourWebSearchPromptBuilder.resolveGroundedSourceURL(
                for: candidate,
                citations: streamed.citations
            )
            return candidate.withSourceURL(groundedURL)
        }
        let hasMore = (mode != .singleFlour) && (decoded.hasMoreNewFlours || truncatedOverflow > 0)
        let additionalCount: Int? = {
            guard hasMore else { return nil }
            let combined = (decoded.additionalNewFloursCount ?? 0) + truncatedOverflow
            return combined > 0 ? combined : nil
        }()

        let elapsed = Date().timeIntervalSince(startTime)
        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)

        return FlourWebSearchResult(
            interactionId: streamed.interactionId,
            model: model,
            query: trimmedQuery,
            summary: decoded.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            flours: cappedFlours,
            skippedExistingCount: skippedExisting,
            skippedNonBreadCount: skippedNonBread,
            hasMoreNewFlours: hasMore,
            additionalNewFloursCount: additionalCount,
            searchQueries: streamed.searchQueries,
            citations: streamed.citations,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: streamed.usage,
            elapsedSeconds: elapsed
        )
    }

    /// Verifies that an API key is valid using a lightweight, non-stored `gemini-3.5-flash-lite` call
    /// (sub-second latency, `thinking_level: "minimal"`, available on both Free and Paid API tiers).
    public func validateAPIKey(_ apiKey: String) async throws {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let body = Self.makeAPIKeyValidationRequestBody()

        let request = try buildRequest(body: body, apiKey: trimmedKey, streaming: false)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if (error as? URLError)?.code == .cancelled || error is CancellationError {
                throw CancellationError()
            }
            throw GeminiAPIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GeminiAPIError.networkError("Unexpected non-HTTP response.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.parseHTTPError(statusCode: http.statusCode, data: data)
        }
    }

    // MARK: - Request Builders (Internal/Testable)

    public static func makeAPIKeyValidationRequestBody() -> [String: Any] {
        [
            "model": GeminiSpecializedModel.flashLite,
            "input": "Reply with OK.",
            "store": false,
            "generation_config": [
                "thinking_level": "minimal",
                "max_output_tokens": 16
            ]
        ]
    }

    public static func makeAuditRequestBody(
        model: GeminiAuditModel,
        systemInstruction: String,
        userPrompt: String,
        thinkingLevel: String? = nil,
        includeCodeExecution: Bool = false,
        previousInteractionId: String? = nil
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model.rawValue,
            "system_instruction": systemInstruction,
            "input": userPrompt,
            "stream": true,
            "store": true,
            "generation_config": [
                "thinking_level": thinkingLevel ?? model.auditThinkingLevel,
                "thinking_summaries": "auto"
            ],
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": RecipeAuditReport.jsonSchema
            ]
        ]
        if includeCodeExecution {
            body["tools"] = [
                ["type": "code_execution"]
            ]
        }
        if let prevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines), !prevId.isEmpty {
            body["previous_interaction_id"] = prevId
        }
        return body
    }

    /// Serializes a text prompt plus optional inline base64 images into an Interactions API `v1` `input` value.
    /// Returns a plain `String` when `images` is empty so text-only requests preserve compact string serialization.
    public static func makeMultimodalInputPayload(
        text: String,
        images: [InteractionInputImage] = []
    ) -> Any {
        guard !images.isEmpty else {
            return text
        }
        var blocks: [[String: Any]] = []
        if !text.isEmpty {
            blocks.append(["type": "text", "text": text])
        }
        for image in images where !image.base64Data.isEmpty {
            if !image.label.isEmpty {
                blocks.append(["type": "text", "text": image.label])
            }
            blocks.append([
                "type": "image",
                "data": image.base64Data,
                "mime_type": image.mimeType
            ])
        }
        return blocks.isEmpty ? text : blocks
    }

    public static func makeFollowUpRequestBody(
        model: GeminiAuditModel,
        previousInteractionId: String?,
        systemInstruction: String,
        question: String,
        images: [InteractionInputImage] = [],
        thinkingLevel: String? = nil,
        enableWebGrounding: Bool = false,
        includeThinkingSummaries: Bool = true,
        maxOutputTokens: Int? = nil
    ) -> [String: Any] {
        var genConfig: [String: Any] = [
            "thinking_level": thinkingLevel ?? model.followUpThinkingLevel
        ]
        if includeThinkingSummaries {
            genConfig["thinking_summaries"] = "auto"
        }
        if let maxOutputTokens {
            genConfig["max_output_tokens"] = maxOutputTokens
        }
        var body: [String: Any] = [
            "model": model.rawValue,
            "system_instruction": systemInstruction,
            "input": makeMultimodalInputPayload(text: question, images: images),
            "stream": true,
            "store": true,
            "generation_config": genConfig
        ]
        if enableWebGrounding {
            body["tools"] = [
                ["type": "google_search"],
                ["type": "url_context"]
            ]
        }
        if let prevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines), !prevId.isEmpty {
            body["previous_interaction_id"] = prevId
        }
        return body
    }

    /// Builds an Interactions API `v1` request body for an agentic turn supporting combined built-in tools
    /// (`google_search`, `url_context`) + custom `function` declarations, optional inline base64 images, and either
    /// a text prompt or `function_result` continuation array chained via `previous_interaction_id`.
    public static func makeAgenticTurnRequestBody(
        model: GeminiAuditModel,
        previousInteractionId: String?,
        systemInstruction: String,
        textInput: String? = nil,
        images: [InteractionInputImage] = [],
        functionResults: [AgentFunctionResult]? = nil,
        tools: [[String: Any]] = [],
        thinkingLevel: String? = nil,
        includeThinkingSummaries: Bool = true,
        maxOutputTokens: Int? = nil,
        store: Bool = true
    ) -> [String: Any] {
        var genConfig: [String: Any] = [
            "thinking_level": thinkingLevel ?? model.followUpThinkingLevel
        ]
        if includeThinkingSummaries {
            genConfig["thinking_summaries"] = "auto"
        }
        if let maxOutputTokens {
            genConfig["max_output_tokens"] = maxOutputTokens
        }

        let inputValue: Any
        if let functionResults, !functionResults.isEmpty {
            inputValue = functionResults.map { $0.toInteractionsInputObject() }
        } else {
            inputValue = makeMultimodalInputPayload(text: textInput ?? "", images: images)
        }

        var body: [String: Any] = [
            "model": model.rawValue,
            "system_instruction": systemInstruction,
            "input": inputValue,
            "stream": true,
            "store": store,
            "generation_config": genConfig
        ]
        if !tools.isEmpty {
            body["tools"] = tools
        }
        if let prevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines), !prevId.isEmpty {
            body["previous_interaction_id"] = prevId
        }
        return body
    }

    public static func makeConsultantChatRequestBody(
        model: GeminiAuditModel,
        previousInteractionId: String?,
        systemInstruction: String,
        input: String,
        images: [InteractionInputImage] = [],
        thinkingLevel: String? = nil,
        enableWebGrounding: Bool = false,
        includeThinkingSummaries: Bool = true,
        maxOutputTokens: Int? = nil
    ) -> [String: Any] {
        makeFollowUpRequestBody(
            model: model,
            previousInteractionId: previousInteractionId,
            systemInstruction: systemInstruction,
            question: input,
            images: images,
            thinkingLevel: thinkingLevel,
            enableWebGrounding: enableWebGrounding,
            includeThinkingSummaries: includeThinkingSummaries,
            maxOutputTokens: maxOutputTokens
        )
    }

    public static func makeFlourWebSearchRequestBody(
        model: GeminiAuditModel,
        systemInstruction: String,
        userPrompt: String,
        includeStructuredSchema: Bool = true,
        responseSchema: [String: Any] = FlourWebSearchResponse.jsonSchema,
        includeURLContext: Bool = false,
        thinkingLevel: String? = nil,
        store: Bool = false,
        includeThinkingSummaries: Bool = true,
        maxOutputTokens: Int? = nil
    ) -> [String: Any] {
        var tools: [[String: Any]] = [
            ["type": "google_search"]
        ]
        if includeURLContext {
            tools.append(["type": "url_context"])
        }
        var genConfig: [String: Any] = [
            "thinking_level": thinkingLevel ?? (model == .helium ? "low" : "medium")
        ]
        if includeThinkingSummaries {
            genConfig["thinking_summaries"] = "auto"
        }
        if let maxOutputTokens {
            genConfig["max_output_tokens"] = maxOutputTokens
        }
        var body: [String: Any] = [
            "model": model.rawValue,
            "system_instruction": systemInstruction,
            "input": userPrompt,
            "tools": tools,
            "stream": true,
            "store": store,
            "generation_config": genConfig
        ]
        if includeStructuredSchema {
            body["response_format"] = [
                "type": "text",
                "mime_type": "application/json",
                "schema": responseSchema
            ]
        }
        return body
    }

    static func isSchemaWithToolsRejectedError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("response_format") ||
            lower.contains("schema") ||
            lower.contains("structured") ||
            lower.contains("json")
    }

    static func isUncontinuableInteractionError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("previous_interaction_id") ||
            lower.contains("incomplete") ||
            lower.contains("in-progress") ||
            lower.contains("in_progress")
    }

    static func isRecitationOrCopyrightError(_ error: Error) -> Bool {
        let message: String
        switch error {
        case GeminiAPIError.streamError(let msg):
            message = msg
        case GeminiAPIError.httpError(_, let msg):
            message = msg
        default:
            message = error.localizedDescription
        }
        let lower = message.lowercased()
        return lower.contains("recitation") || lower.contains("copyright")
    }

    static func makeStatelessFollowUpInput(context: String, question: String) -> String {
        """
        Here is the recipe audit context from earlier in this session:

        \(context)

        ---
        Baker's follow-up question:
        \(question)
        """
    }

    // MARK: - Internal Networking & SSE Streaming

    struct StreamAccumulator {
        var interactionId: String = ""
        var status: String = "in_progress"
        var text: String = ""
        var thoughtSummary: String = ""
        var searchQueries: [String] = []
        var fetchedURLs: [String] = []
        var citations: [WebCitation] = []
        var functionCalls: [AgentFunctionCall] = []
        var usage: AuditUsageStats?
    }

    func buildRequest(body: [String: Any], apiKey: String, streaming: Bool, url: URL? = nil) throws -> URLRequest {
        var request = URLRequest(url: url ?? baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(streaming ? "text/event-stream" : "application/json", forHTTPHeaderField: "Accept")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return request
    }

    func performStreamingInteraction(
        body: [String: Any],
        apiKey: String,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onFetchedURLs: (@Sendable ([String]) -> Void)? = nil,
        onCodeExecution: (@Sendable () -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)?,
        onFirstTextDelta: (@Sendable () -> Void)?,
        onTextDelta: (@Sendable (String) -> Void)?
    ) async throws -> StreamAccumulator {
        let request = try buildRequest(body: body, apiKey: apiKey, streaming: true)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            if (error as? URLError)?.code == .cancelled || error is CancellationError {
                throw CancellationError()
            }
            throw GeminiAPIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GeminiAPIError.networkError("Unexpected non-HTTP response.")
        }

        if !(200...299).contains(http.statusCode) {
            var errorBytes = Data()
            do {
                for try await byte in bytes {
                    errorBytes.append(byte)
                    if errorBytes.count > 65_536 { break }
                }
            } catch {
                // Fall back to status code message if reading error body fails
            }
            throw Self.parseHTTPError(statusCode: http.statusCode, data: errorBytes)
        }

        var parser = InteractionSSEParser()
        var acc = StreamAccumulator()
        var lineBuffer = Data()

        func handleEvent(_ event: InteractionStreamEvent) throws {
            switch event {
            case .created(let id):
                acc.interactionId = id
            case .statusUpdate(let id, let status):
                if acc.interactionId.isEmpty, let id {
                    acc.interactionId = id
                }
                acc.status = status
            case .thoughtSummaryDelta(let chunk):
                acc.thoughtSummary.append(chunk)
                onThoughtDelta?(chunk)
            case .searchQueries(let queries):
                for q in queries where !acc.searchQueries.contains(q) {
                    acc.searchQueries.append(q)
                }
                onSearchQueries?(queries)
            case .urlContextURLs(let urls):
                for u in urls where !acc.fetchedURLs.contains(u) {
                    acc.fetchedURLs.append(u)
                }
                onFetchedURLs?(urls)
            case .codeExecutionStarted:
                onCodeExecution?()
            case .functionCallStarted, .functionCallArgumentsDelta, .functionCallCompleted:
                break
            case .textDelta(let chunk):
                let wasEmpty = acc.text.isEmpty
                acc.text.append(chunk)
                if wasEmpty {
                    onFirstTextDelta?()
                }
                onTextDelta?(chunk)
            case .completed(let id, let status, let fallbackText, let usage):
                if let id, !id.isEmpty {
                    acc.interactionId = id
                }
                acc.status = status
                if acc.text.isEmpty, let fallbackText {
                    acc.text = fallbackText
                }
                if let usage {
                    acc.usage = usage
                }
                if status == "failed" {
                    throw GeminiAPIError.streamError("Interaction ended with status 'failed'.")
                }
            case .error(let message):
                throw GeminiAPIError.streamError(message)
            case .done:
                break
            }
        }

        do {
            for try await byte in bytes {
                try Task.checkCancellation()
                if byte == 0x0A { // '\n'
                    let line = String(data: lineBuffer, encoding: .utf8) ?? ""
                    lineBuffer.removeAll(keepingCapacity: true)
                    if let event = parser.feedLine(line) {
                        try handleEvent(event)
                    }
                } else {
                    lineBuffer.append(byte)
                }
            }
            if !lineBuffer.isEmpty {
                let line = String(data: lineBuffer, encoding: .utf8) ?? ""
                if let event = parser.feedLine(line) {
                    try handleEvent(event)
                }
            }
            if let trailing = parser.flushFrame() {
                try handleEvent(trailing)
            }
        } catch let apiError as GeminiAPIError {
            throw apiError
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            throw GeminiAPIError.networkError(error.localizedDescription)
        }

        acc.searchQueries = parser.collectedSearchQueries.isEmpty ? acc.searchQueries : parser.collectedSearchQueries
        acc.fetchedURLs = parser.collectedFetchedURLs.isEmpty ? acc.fetchedURLs : parser.collectedFetchedURLs
        acc.citations = parser.collectedCitations
        acc.functionCalls = parser.collectedFunctionCalls
        return acc
    }

    static func parseHTTPError(statusCode: Int, data: Data) -> GeminiAPIError {
        var message = HTTPURLResponse.localizedString(forStatusCode: statusCode)
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorObj = root["error"] as? [String: Any],
               let msg = errorObj["message"] as? String, !msg.isEmpty {
                message = msg
            } else if let msg = root["message"] as? String, !msg.isEmpty {
                message = msg
            }
        } else if let rawText = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawText.isEmpty {
            message = String(rawText.prefix(280))
        }

        switch statusCode {
        case 401, 403:
            return .invalidAPIKey(message)
        case 429:
            return .rateLimited(message)
        default:
            return .httpError(statusCode: statusCode, message: message)
        }
    }

    static func cleanJSONOutput(_ text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let firstNewline = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: firstNewline)...])
            }
            if cleaned.hasSuffix("```") {
                cleaned = String(cleaned.dropLast(3))
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !cleaned.hasPrefix("{"), let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
            cleaned = String(cleaned[start...end])
        }
        return cleaned
    }
}
