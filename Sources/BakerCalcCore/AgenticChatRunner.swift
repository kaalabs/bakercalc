import Foundation

/// Live callbacks emitted during an agentic Baker Consultant turn.
public struct AgentTurnCallbacks: Sendable {
    public var onStageUpdate: (@Sendable (String) -> Void)?
    public var onModelSelected: (@Sendable (GeminiAuditModel) -> Void)?
    public var onSearchQueries: (@Sendable ([String]) -> Void)?
    public var onFetchedURLs: (@Sendable ([String]) -> Void)?
    public var onThoughtDelta: (@Sendable (String) -> Void)?
    public var onTextDelta: (@Sendable (String) -> Void)?
    public var onToolTraceUpserted: (@Sendable (AgentToolCallTrace) -> Void)?
    public var onMemoryEvent: (@Sendable (AgentMemoryEvent) -> Void)?
    public var onExtractingProposals: (@Sendable () -> Void)?
    /// Suspends once when the agent presents its complete end-to-end mutation plan for user approval.
    public var onRequestPlanApproval: (@Sendable (AgentActionPlan) async -> AgentPlanApprovalDecision)?

    public init(
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onModelSelected: (@Sendable (GeminiAuditModel) -> Void)? = nil,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onFetchedURLs: (@Sendable ([String]) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onTextDelta: (@Sendable (String) -> Void)? = nil,
        onToolTraceUpserted: (@Sendable (AgentToolCallTrace) -> Void)? = nil,
        onMemoryEvent: (@Sendable (AgentMemoryEvent) -> Void)? = nil,
        onExtractingProposals: (@Sendable () -> Void)? = nil,
        onRequestPlanApproval: (@Sendable (AgentActionPlan) async -> AgentPlanApprovalDecision)? = nil
    ) {
        self.onStageUpdate = onStageUpdate
        self.onModelSelected = onModelSelected
        self.onSearchQueries = onSearchQueries
        self.onFetchedURLs = onFetchedURLs
        self.onThoughtDelta = onThoughtDelta
        self.onTextDelta = onTextDelta
        self.onToolTraceUpserted = onToolTraceUpserted
        self.onMemoryEvent = onMemoryEvent
        self.onExtractingProposals = onExtractingProposals
        self.onRequestPlanApproval = onRequestPlanApproval
    }
}

/// Multi-step agentic chat orchestrator built on Gemini Interactions API (`v1`).
///
/// Execution lifecycle per user turn:
/// 1. **Discovery Phase (Autonomous):** The model can freely read the Flour DB, Recipes DB, Active Workspace,
///    Persistent Memory, run `calculate_baker_math`, search Google (`google_search`), read URLs (`url_context`),
///    and crawl websites (`fetch_webpage` / `crawl_website`) until it knows its complete end-to-end plan.
/// 2. **Single End-to-End Plan Confirmation Gate:** Before any Flour DB, Recipe DB, Workspace, Kitchen Profile,
///    or destructive Memory mutation runs, the user confirms ONE complete `AgentActionPlan` via `request_plan_approval`.
///    (Safety net: if the model invokes mutating tools directly without calling `request_plan_approval` first,
///    the runner synthesizes a single End-to-End Plan Card for the pending batch and asks ONCE.)
/// 3. **Uninterrupted Execution Phase:** Once approved for this turn, every dependent step executes back-to-back
///    with zero further confirmation prompts, while recording Undo snapshots automatically.
/// 4. **Synthesis & Optional Proposals:** Streams the final Markdown reply. If the turn was purely advisory
///    (no DB/workspace mutations), runs BakerCalc's lightweight Stage 2 proposal extraction so optional 1-click
///    formula/process cards still appear.
public final class AgenticChatRunner: Sendable {
    public let client: GeminiInteractionsClient
    public let dispatcher: AgentToolDispatcher
    public let maxAgentSteps: Int

    public init(
        client: GeminiInteractionsClient = GeminiInteractionsClient(),
        dispatcher: AgentToolDispatcher,
        maxAgentSteps: Int = 16
    ) {
        self.client = client
        self.dispatcher = dispatcher
        self.maxAgentSteps = max(2, maxAgentSteps)
    }

    public func runTurn(
        question: String,
        recipeContext: String,
        memoryBrief: String? = nil,
        previousInteractionId: String?,
        recipeChangedSinceLastTurn: Bool,
        recipeDiff: String? = nil,
        stickyModel: GeminiAuditModel? = nil,
        estimatedHistoryTokens: Int = 0,
        priorTurns: [BakerChatHistoryTurn] = [],
        routingMode: AIModelRoutingMode = .bestFit,
        activeBreadStyle: BreadStyleID? = nil,
        apiKey: String,
        callbacks: AgentTurnCallbacks = AgentTurnCallbacks()
    ) async throws -> AgentChatTurnResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let turnGroupID = UUID().uuidString
        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []
        var toolTraces: [AgentToolCallTrace] = []
        var approvedPlans: [AgentActionPlan] = []
        var memoryEvents: [AgentMemoryEvent] = []
        var allSearchQueries: [String] = []
        var allCitations: [WebCitation] = []
        var combinedThoughts: [String] = []
        var didMutateWorkspaceOrDB = false

        // Stage 0: Model Complexity Routing (Local fast-path -> Decision 2 -> Best Fit)
        let complexity = await resolveComplexity(
            question: question,
            recipeContext: recipeContext,
            routingMode: routingMode,
            apiKey: trimmedKey,
            stages: &stages,
            usageParts: &usageParts,
            onStageUpdate: callbacks.onStageUpdate
        )

        let stage1Config = ModelRoutingPlan.consultantChatAdvice(
            mode: routingMode,
            complexity: complexity,
            stickyModel: stickyModel,
            estimatedHistoryTokens: estimatedHistoryTokens
        )
        callbacks.onModelSelected?(stage1Config.model)
        callbacks.onStageUpdate?("Consulting \(stage1Config.model.displayName)…")

        let hasRecipeContext = !recipeContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let rawToolScope = Self.classifyToolScope(question)
        let toolScope: AgentToolScope = (rawToolScope == .activeRecipeDirect && !hasRecipeContext) ? .full : rawToolScope
        let systemInstruction = BakerChatPromptBuilder.buildAgenticSystemInstruction(
            enableWebAccess: dispatcher.enableWebAccess && toolScope == .full,
            enableMemory: dispatcher.enableMemory && toolScope != .activeRecipeDirect,
            includeActiveRecipeContext: hasRecipeContext,
            activeStyle: hasRecipeContext ? activeBreadStyle : nil
        )
        let tools = AgentToolCatalog.buildInteractionsTools(
            enableWebAccess: dispatcher.enableWebAccess,
            enableMemory: dispatcher.enableMemory,
            scope: toolScope
        )
        let wantThoughts = callbacks.onThoughtDelta != nil
        let maxOutput = complexity == .deepReengineering ? 12_288 : 8_192

        // Build initial user input (injecting Persistent Memory Brief on first turn or stateless fallback;
        // for direct active-recipe inspection queries, always include the fresh full active recipe snapshot!)
        let cleanedPrevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasValidPrevId = (cleanedPrevId?.isEmpty == false)

        let initialTurnText: String
        if toolScope == .activeRecipeDirect {
            initialTurnText = """
            ### Currently Active Recipe On Screen (Live Workspace — Up-To-Date)
            \(recipeContext)

            ---
            Baker's question:
            \(question.trimmingCharacters(in: .whitespacesAndNewlines))
            """
        } else if hasValidPrevId {
            initialTurnText = BakerChatPromptBuilder.buildTurnInput(
                question: question,
                recipeContext: recipeContext,
                isFirstTurn: false,
                recipeChangedSinceLastTurn: recipeChangedSinceLastTurn,
                recipeDiff: recipeDiff
            )
        } else if priorTurns.isEmpty {
            initialTurnText = BakerChatPromptBuilder.buildAgenticFirstTurnInput(
                question: question,
                recipeContext: recipeContext,
                memoryBrief: memoryBrief
            )
        } else {
            initialTurnText = BakerChatPromptBuilder.buildStatelessFallbackInput(
                recipeContext: memoryBrief.map { "\($0)\n\n\(recipeContext)" } ?? recipeContext,
                priorTurns: priorTurns,
                question: question
            )
        }

        // Turn-level approval state: once approved for this turn, NO further confirmation prompts are shown!
        var turnPlanApproved = false
        var turnPlanCancelled = false

        var currentInteractionId: String? = hasValidPrevId ? cleanedPrevId : nil
        var pendingFunctionResults: [AgentFunctionResult]? = nil
        var finalText = ""
        var lastNonEmptyText = ""
        var finalStatus = "completed"
        var stepNumber = 0

        while stepNumber < maxAgentSteps {
            try Task.checkCancellation()
            stepNumber += 1

            let isFinalSafetySynthesis = (stepNumber == maxAgentSteps)
            let toolsForStep = isFinalSafetySynthesis ? [] : tools
            let textForStep: String? = (stepNumber == 1) ? initialTurnText : nil

            let streamed = try await executeInteractionStep(
                model: stage1Config.model,
                previousInteractionId: currentInteractionId,
                systemInstruction: systemInstruction,
                textInput: textForStep,
                functionResults: pendingFunctionResults,
                statelessFallbackInput: (stepNumber == 1 && hasValidPrevId) ? BakerChatPromptBuilder.buildStatelessFallbackInput(
                    recipeContext: memoryBrief.map { "\($0)\n\n\(recipeContext)" } ?? recipeContext,
                    priorTurns: priorTurns,
                    question: question
                ) : nil,
                tools: toolsForStep,
                thinkingLevel: stage1Config.thinkingLevel,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: maxOutput,
                apiKey: trimmedKey,
                callbacks: callbacks
            )

            usageParts.append(streamed.usage)
            if !streamed.interactionId.isEmpty {
                currentInteractionId = streamed.interactionId
            }
            finalStatus = streamed.status

            let thoughtTrim = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !thoughtTrim.isEmpty {
                combinedThoughts.append(thoughtTrim)
            }
            for q in streamed.searchQueries where !allSearchQueries.contains(q) {
                allSearchQueries.append(q)
            }
            for c in streamed.citations where !allCitations.contains(where: { $0.url == c.url }) {
                allCitations.append(c)
            }

            let stepDetail: String = {
                var parts = ["thinking: \(stage1Config.thinkingLevel)"]
                if !streamed.searchQueries.isEmpty { parts.append("search") }
                if !streamed.functionCalls.isEmpty {
                    parts.append("\(streamed.functionCalls.count) tool\(streamed.functionCalls.count == 1 ? "" : "s")")
                }
                return parts.joined(separator: " · ")
            }()
            stages.append(WorkflowStageTrace(
                stageLabel: stepNumber == 1 ? "Consultation" : "Agent Step \(stepNumber)",
                modelName: stage1Config.model.displayName,
                modelCode: stage1Config.model.rawValue,
                detail: stepDetail,
                usage: streamed.usage
            ))

            let trimmedStepText = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedStepText.isEmpty {
                lastNonEmptyText = trimmedStepText
            }

            // If no client function calls requested, we have the final assistant answer!
            if streamed.functionCalls.isEmpty || streamed.status != "requires_action" {
                finalText = trimmedStepText.isEmpty ? lastNonEmptyText : trimmedStepText
                break
            }

            // Otherwise execute the requested tool calls (handling End-to-End Plan Approval Gate!)
            var resultsForNextTurn: [AgentFunctionResult] = []
            let calls = streamed.functionCalls

            // Safety-net check: did the model invoke plan-gated mutations WITHOUT calling request_plan_approval first?
            let unapprovedMutations = calls.filter { AgentToolCatalog.requiresPlanApproval(for: $0) }
            let hasExplicitApprovalCall = calls.contains { $0.name == AgentToolCatalog.Name.requestPlanApproval }

            if !turnPlanApproved && !turnPlanCancelled && !unapprovedMutations.isEmpty && !hasExplicitApprovalCall {
                // Synthesize ONE End-to-End Plan Card from the pending batch so the user confirms once (never per task)
                let synthesizedPlan = Self.synthesizePlan(from: unapprovedMutations)
                let planTraceID = UUID().uuidString
                var planTrace = AgentToolCallTrace(
                    id: planTraceID,
                    toolName: AgentToolCatalog.Name.requestPlanApproval,
                    group: .plan,
                    displayTitle: synthesizedPlan.title,
                    detail: "\(synthesizedPlan.steps.count) planned action\(synthesizedPlan.steps.count == 1 ? "" : "s")",
                    status: .awaitingApproval,
                    isMutating: false
                )
                toolTraces.append(planTrace)
                callbacks.onToolTraceUpserted?(planTrace)
                callbacks.onStageUpdate?("Waiting for your confirmation of the end-to-end plan…")

                let decision: AgentPlanApprovalDecision
                if let handler = callbacks.onRequestPlanApproval {
                    decision = await handler(synthesizedPlan)
                } else {
                    decision = .approved
                }

                switch decision {
                case .approved:
                    turnPlanApproved = true
                    approvedPlans.append(synthesizedPlan)
                    planTrace.status = .succeeded
                    planTrace.detail = "Approved (\(synthesizedPlan.steps.count) step\(synthesizedPlan.steps.count == 1 ? "" : "s"))"
                    upsertTrace(&toolTraces, planTrace, callback: callbacks.onToolTraceUpserted)

                case .revised(let feedback):
                    planTrace.status = .cancelled
                    planTrace.detail = "Revision requested"
                    upsertTrace(&toolTraces, planTrace, callback: callbacks.onToolTraceUpserted)
                    // Return feedback for every unapproved mutation so the model revises its full plan cleanly
                    for call in calls {
                        if AgentToolCatalog.requiresPlanApproval(for: call) {
                            resultsForNextTurn.append(AgentFunctionResult(
                                callId: call.id,
                                name: call.name,
                                isError: true,
                                resultText: JSONValue.object([
                                    "approved": .bool(false),
                                    "user_feedback": .string(feedback),
                                    "instruction": .string("Revise your end-to-end plan based on the baker's feedback and call request_plan_approval with the updated complete plan.")
                                ]).toCompactJSONString(),
                                summary: "Revision requested"
                            ))
                        } else {
                            let res = await runToolWithTrace(call, turnGroupID: turnGroupID, traces: &toolTraces, callbacks: callbacks)
                            resultsForNextTurn.append(res)
                            absorbToolSideEffects(res, call: call, didMutate: &didMutateWorkspaceOrDB, memoryEvents: &memoryEvents, citations: &allCitations, callbacks: callbacks)
                        }
                    }
                    pendingFunctionResults = resultsForNextTurn
                    continue

                case .cancelled:
                    turnPlanCancelled = true
                    planTrace.status = .cancelled
                    planTrace.detail = "Cancelled by baker"
                    upsertTrace(&toolTraces, planTrace, callback: callbacks.onToolTraceUpserted)
                }
            }

            // Now process calls: execute independent read-only calls, handle explicit request_plan_approval,
            // and execute approved mutating calls sequentially in order.
            for call in calls {
                try Task.checkCancellation()

                if call.name == AgentToolCatalog.Name.requestPlanApproval {
                    let plan = Self.decodeActionPlan(from: call.arguments)
                    let traceID = call.id
                    var trace = AgentToolCallTrace(
                        id: traceID,
                        toolName: call.name,
                        group: .plan,
                        displayTitle: plan.title.isEmpty ? "End-to-End Plan" : plan.title,
                        detail: "\(plan.steps.count) planned action\(plan.steps.count == 1 ? "" : "s")",
                        status: .awaitingApproval,
                        isMutating: false
                    )
                    upsertTrace(&toolTraces, trace, callback: callbacks.onToolTraceUpserted)

                    if turnPlanApproved {
                        // Already approved earlier in this turn — never re-prompt!
                        trace.status = .succeeded
                        trace.detail = "Already approved in this turn"
                        upsertTrace(&toolTraces, trace, callback: callbacks.onToolTraceUpserted)
                        resultsForNextTurn.append(AgentFunctionResult(
                            callId: call.id,
                            name: call.name,
                            isError: false,
                            resultText: "{\"approved\":true,\"note\":\"Plan already approved for this turn. Execute all steps now.\"}",
                            summary: "Approved"
                        ))
                        continue
                    }

                    callbacks.onStageUpdate?("Waiting for your confirmation of the end-to-end plan…")
                    let decision: AgentPlanApprovalDecision
                    if let handler = callbacks.onRequestPlanApproval {
                        decision = await handler(plan)
                    } else {
                        decision = .approved
                    }

                    switch decision {
                    case .approved:
                        turnPlanApproved = true
                        approvedPlans.append(plan)
                        trace.status = .succeeded
                        trace.detail = "Approved (\(plan.steps.count) step\(plan.steps.count == 1 ? "" : "s"))"
                        upsertTrace(&toolTraces, trace, callback: callbacks.onToolTraceUpserted)
                        callbacks.onStageUpdate?("Executing approved plan…")
                        resultsForNextTurn.append(AgentFunctionResult(
                            callId: call.id,
                            name: call.name,
                            isError: false,
                            resultText: "{\"approved\":true,\"instruction\":\"The baker approved the end-to-end plan. Execute every step now without asking for further confirmation, then report a clear summary of completed actions.\"}",
                            summary: "Plan approved"
                        ))

                    case .revised(let feedback):
                        trace.status = .cancelled
                        trace.detail = "Revision requested"
                        upsertTrace(&toolTraces, trace, callback: callbacks.onToolTraceUpserted)
                        callbacks.onStageUpdate?("Revising plan with your feedback…")
                        resultsForNextTurn.append(AgentFunctionResult(
                            callId: call.id,
                            name: call.name,
                            isError: false,
                            resultText: JSONValue.object([
                                "approved": .bool(false),
                                "user_feedback": .string(feedback),
                                "instruction": .string("Adjust your end-to-end plan according to the baker's feedback and call request_plan_approval again with the updated complete plan.")
                            ]).toCompactJSONString(),
                            summary: "Plan revision requested"
                        ))

                    case .cancelled:
                        turnPlanCancelled = true
                        trace.status = .cancelled
                        trace.detail = "Cancelled by baker"
                        upsertTrace(&toolTraces, trace, callback: callbacks.onToolTraceUpserted)
                        callbacks.onStageUpdate?("Plan cancelled…")
                        resultsForNextTurn.append(AgentFunctionResult(
                            callId: call.id,
                            name: call.name,
                            isError: false,
                            resultText: "{\"approved\":false,\"cancelled\":true,\"instruction\":\"The baker cancelled the plan. Do not execute any mutations; acknowledge concisely.\"}",
                            summary: "Plan cancelled"
                        ))
                    }
                    continue
                }

                // Block mutating tools if user cancelled the plan
                if turnPlanCancelled && AgentToolCatalog.requiresPlanApproval(for: call) {
                    resultsForNextTurn.append(AgentFunctionResult(
                        callId: call.id,
                        name: call.name,
                        isError: true,
                        resultText: "{\"cancelled\":true,\"error\":\"Skipped because the baker cancelled the plan.\"}",
                        summary: "Skipped (plan cancelled)"
                    ))
                    continue
                }

                // Execute the tool and record live trace
                let res = await runToolWithTrace(call, turnGroupID: turnGroupID, traces: &toolTraces, callbacks: callbacks)
                resultsForNextTurn.append(res)
                absorbToolSideEffects(res, call: call, didMutate: &didMutateWorkspaceOrDB, memoryEvents: &memoryEvents, citations: &allCitations, callbacks: callbacks)
            }

            pendingFunctionResults = resultsForNextTurn
            callbacks.onStageUpdate?("Continuing with \(stage1Config.model.displayName)…")
        }

        guard !finalText.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        // Parse any legacy suggestion fence & optionally run Stage 2 proposal extraction ONLY if no direct DB/workspace edits occurred
        let parsedLegacy = BakerChatResponseParser.parseFinalResponse(finalText)
        let cleanDisplayText = parsedLegacy.displayText.isEmpty ? finalText : parsedLegacy.displayText
        var finalProposals = parsedLegacy.proposals

        if finalProposals.isEmpty && !didMutateWorkspaceOrDB && !turnPlanCancelled && !Self.isPureInventoryListingQuery(question) {
            finalProposals = await maybeExtractProposals(
                question: question,
                recipeContext: recipeContext,
                reply: cleanDisplayText,
                routingMode: routingMode,
                apiKey: trimmedKey,
                stages: &stages,
                usageParts: &usageParts,
                onExtractingProposals: callbacks.onExtractingProposals
            )
        }

        let thoughtCombined = combinedThoughts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = currentInteractionId ?? (cleanedPrevId ?? "")

        return AgentChatTurnResult(
            interactionId: resolvedId,
            status: finalStatus,
            rawText: finalText,
            displayText: cleanDisplayText,
            proposals: finalProposals,
            thoughtSummary: thoughtCombined.isEmpty ? nil : thoughtCombined,
            usage: AuditUsageStats.combining(usageParts),
            modelUsed: stage1Config.model,
            modelTrace: WorkflowModelTrace(stages: stages),
            searchQueries: allSearchQueries,
            citations: allCitations,
            toolTraces: toolTraces,
            approvedPlans: approvedPlans,
            memoryEvents: memoryEvents,
            didMutateWorkspaceOrDatabases: didMutateWorkspaceOrDB,
            turnUndoGroupID: didMutateWorkspaceOrDB || !memoryEvents.isEmpty ? turnGroupID : nil
        )
    }

    // MARK: - Helpers

    private func executeInteractionStep(
        model: GeminiAuditModel,
        previousInteractionId: String?,
        systemInstruction: String,
        textInput: String?,
        functionResults: [AgentFunctionResult]?,
        statelessFallbackInput: String?,
        tools: [[String: Any]],
        thinkingLevel: String,
        includeThinkingSummaries: Bool,
        maxOutputTokens: Int,
        apiKey: String,
        callbacks: AgentTurnCallbacks
    ) async throws -> GeminiInteractionsClient.StreamAccumulator {
        let body = GeminiInteractionsClient.makeAgenticTurnRequestBody(
            model: model,
            previousInteractionId: previousInteractionId,
            systemInstruction: systemInstruction,
            textInput: textInput,
            functionResults: functionResults,
            tools: tools,
            thinkingLevel: thinkingLevel,
            includeThinkingSummaries: includeThinkingSummaries,
            maxOutputTokens: maxOutputTokens
        )

        do {
            return try await client.performStreamingInteraction(
                body: body,
                apiKey: apiKey,
                onSearchQueries: callbacks.onSearchQueries,
                onFetchedURLs: callbacks.onFetchedURLs,
                onThoughtDelta: callbacks.onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: callbacks.onTextDelta
            )
        } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
            where statelessFallbackInput != nil && GeminiInteractionsClient.isUncontinuableInteractionError(message) {
            let fallbackBody = GeminiInteractionsClient.makeAgenticTurnRequestBody(
                model: model,
                previousInteractionId: nil,
                systemInstruction: systemInstruction,
                textInput: statelessFallbackInput,
                functionResults: nil,
                tools: tools,
                thinkingLevel: thinkingLevel,
                includeThinkingSummaries: includeThinkingSummaries,
                maxOutputTokens: maxOutputTokens
            )
            return try await client.performStreamingInteraction(
                body: fallbackBody,
                apiKey: apiKey,
                onSearchQueries: callbacks.onSearchQueries,
                onFetchedURLs: callbacks.onFetchedURLs,
                onThoughtDelta: callbacks.onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: callbacks.onTextDelta
            )
        }
    }

    private func runToolWithTrace(
        _ call: AgentFunctionCall,
        turnGroupID: String,
        traces: inout [AgentToolCallTrace],
        callbacks: AgentTurnCallbacks
    ) async -> AgentFunctionResult {
        let title = AgentToolCatalog.liveStatusTitle(for: call)
        callbacks.onStageUpdate?("\(title)…")

        var trace = AgentToolCallTrace(
            id: call.id,
            toolName: call.name,
            group: AgentToolCatalog.group(for: call.name),
            displayTitle: title,
            detail: "",
            status: .running,
            isMutating: AgentToolCatalog.isMutating(for: call)
        )
        upsertTrace(&traces, trace, callback: callbacks.onToolTraceUpserted)

        let started = Date()
        let result = await dispatcher.execute(call: call, turnGroupID: turnGroupID)
        let elapsedMs = Int((Date().timeIntervalSince(started) * 1000.0).rounded())

        trace.status = result.isError ? .failed : .succeeded
        trace.detail = result.summary
        trace.durationMs = elapsedMs
        trace.undoToken = result.undoToken
        upsertTrace(&traces, trace, callback: callbacks.onToolTraceUpserted)
        return result
    }

    private func absorbToolSideEffects(
        _ result: AgentFunctionResult,
        call: AgentFunctionCall,
        didMutate: inout Bool,
        memoryEvents: inout [AgentMemoryEvent],
        citations: inout [WebCitation],
        callbacks: AgentTurnCallbacks
    ) {
        if !result.isError && AgentToolCatalog.isWorkspaceOrDatabaseMutation(for: call) {
            didMutate = true
        }
        if let event = result.memoryEvent {
            memoryEvents.append(event)
            callbacks.onMemoryEvent?(event)
        }
        for cite in result.citations where !citations.contains(where: { $0.url == cite.url }) {
            citations.append(cite)
        }
    }

    private func upsertTrace(
        _ traces: inout [AgentToolCallTrace],
        _ trace: AgentToolCallTrace,
        callback: (@Sendable (AgentToolCallTrace) -> Void)?
    ) {
        if let idx = traces.firstIndex(where: { $0.id == trace.id }) {
            traces[idx] = trace
        } else {
            traces.append(trace)
        }
        callback?(trace)
    }

    private func resolveComplexity(
        question: String,
        recipeContext: String,
        routingMode: AIModelRoutingMode,
        apiKey: String,
        stages: inout [WorkflowStageTrace],
        usageParts: inout [AuditUsageStats?],
        onStageUpdate: (@Sendable (String) -> Void)?
    ) async -> ChatTurnComplexity {
        guard routingMode.usesDecisionsAPI else { return .standard }

        if let local = BakerChatPromptBuilder.classifyTurnLocally(question) {
            stages.append(WorkflowStageTrace(
                stageLabel: "Router",
                modelName: "Local",
                modelCode: "local",
                detail: "simple (0 tok)"
            ))
            return local.complexity
        }

        // Fast-path simple read-only DB listing/inventory queries directly to Helium (minimal thinking)
        if Self.isPureInventoryListingQuery(question) {
            stages.append(WorkflowStageTrace(
                stageLabel: "Router",
                modelName: "Local",
                modelCode: "local",
                detail: "inventory lookup (0 tok)"
            ))
            return .simple
        }

        // If user explicitly asks for multi-step DB/crawl/plan operations, route directly to standard (Neon) without an extra Decision 2 latency hop
        let lower = question.lowercased()
        let multiStepSignals = ["crawl", "scrape", "add to my", "save to my", "delete ", "flour db", "flour database", "recipes database", "saved recipes", "remember that", "log my bake"]
        if multiStepSignals.contains(where: { lower.contains($0) }) {
            stages.append(WorkflowStageTrace(
                stageLabel: "Router",
                modelName: "Local",
                modelCode: "local",
                detail: "agentic (0 tok)"
            ))
            return .standard
        }

        onStageUpdate?("Routing question…")
        let routerInput = """
        Question: \(question)
        Recipe: \(String(recipeContext.prefix(800)))
        """
        let routerQuestions: [String: GeminiDecisionQuestion] = [
            "complexity": .choice(
                instructions: "Classify baking-science or multi-step agent complexity required.",
                criteria: [
                    "simple": "Quick fact, unit/yeast conversion, term definition, or brief yes/no.",
                    "standard": "Normal recipe coaching, hydration/fermentation timing, database queries/updates, or web lookup.",
                    "deep_reengineering": "Multi-variable formula redesign, multi-flour rheology overhaul, or complex multi-recipe troubleshooting."
                ]
            )
        ]

        if let resp = try? await client.evaluateDecisions(input: routerInput, questions: routerQuestions, apiKey: apiKey) {
            usageParts.append(resp.usage)
            let chosen: ChatTurnComplexity = {
                guard let ans = resp.choice("complexity"),
                      let raw = ans.choice,
                      let parsed = ChatTurnComplexity(rawValue: raw),
                      ans.confidence >= 0.55 else {
                    return .standard
                }
                return parsed
            }()
            stages.append(WorkflowStageTrace(
                stageLabel: "Router",
                modelName: "Gemini Decision 2",
                modelCode: GeminiSpecializedModel.decision2,
                detail: chosen.rawValue,
                usage: resp.usage
            ))
            return chosen
        }
        return .standard
    }

    private func maybeExtractProposals(
        question: String,
        recipeContext: String,
        reply: String,
        routingMode: AIModelRoutingMode,
        apiKey: String,
        stages: inout [WorkflowStageTrace],
        usageParts: inout [AuditUsageStats?],
        onExtractingProposals: (@Sendable () -> Void)?
    ) async -> [BakerConsultantProposal] {
        guard !BakerChatPromptBuilder.replyClearlyHasNoRecipeProposal(question: question, reply: reply) else {
            return []
        }

        var gateDecision = BakerChatProposalGateDecision(hasConcreteChanges: true)
        if routingMode.usesDecisionsAPI {
            let gateInput = "Question: \(question)\nReply: \(reply)"
            let gateQuestions: [String: GeminiDecisionQuestion] = [
                "has_concrete_changes": .noul(
                    instructions: "Does the reply recommend concrete actionable edits to formula numbers, metadata, or baking steps?",
                    trueDescription: "Gives specific adjustments applicable to the formula or Baker's Notes.",
                    falseDescription: "Purely explanatory, diagnostic, or confirms no changes needed."
                ),
                "changes_formula": .noul(instructions: "Recommends changing numeric percentages, weights, yeast type, or loaf count?"),
                "changes_metadata": .noul(instructions: "Recommends changing water temp, flour blend, levain state, vessel, baking setup, or schedule?"),
                "changes_process": .noul(instructions: "Recommends modifying, replacing, or adding baking process steps or Baker's Notes?")
            ]

            if let gateResp = try? await client.evaluateDecisions(input: gateInput, questions: gateQuestions, apiKey: apiKey) {
                usageParts.append(gateResp.usage)
                let pChanges = gateResp.noul("has_concrete_changes")?.noul ?? 0.5
                let hasChanges = pChanges >= 0.50
                gateDecision = BakerChatProposalGateDecision(
                    hasConcreteChanges: hasChanges,
                    changesFormula: (gateResp.noul("changes_formula")?.noul ?? 0.5) >= 0.45,
                    changesMetadata: (gateResp.noul("changes_metadata")?.noul ?? 0.5) >= 0.45,
                    changesProcess: (gateResp.noul("changes_process")?.noul ?? 0.5) >= 0.45,
                    probability: pChanges
                )
                stages.append(WorkflowStageTrace(
                    stageLabel: "Proposal Gate",
                    modelName: "Gemini Decision 2",
                    modelCode: GeminiSpecializedModel.decision2,
                    detail: hasChanges ? "changes detected" : "info only",
                    usage: gateResp.usage
                ))
            }
        }

        guard gateDecision.hasConcreteChanges else { return [] }

        onExtractingProposals?()
        let extractConfig = ModelRoutingPlan.consultantChatProposalExtraction(mode: routingMode)
        let extractPrompt = BakerChatPromptBuilder.buildProposalExtractionPrompt(
            recipeContext: recipeContext,
            bakerQuestion: question,
            consultantReply: reply,
            scopeHints: gateDecision
        )
        let prunedSchema = BakerConsultantProposal.prunedEnvelopeJsonSchema(
            includeFormula: gateDecision.changesFormula,
            includeMetadata: gateDecision.changesMetadata,
            includeProcess: gateDecision.changesProcess
        )
        let extractBody = GeminiInteractionsClient.makeProposalExtractionRequestBody(
            modelCode: extractConfig.modelCode,
            thinkingLevel: extractConfig.thinkingLevel,
            systemInstruction: BakerChatPromptBuilder.proposalExtractionSystemInstruction,
            userPrompt: extractPrompt,
            schema: prunedSchema
        )

        guard let extractedStream = try? await client.performStreamingInteraction(
            body: extractBody,
            apiKey: apiKey,
            onThoughtDelta: nil,
            onFirstTextDelta: nil,
            onTextDelta: nil
        ) else {
            return []
        }

        usageParts.append(extractedStream.usage)
        let cleanedJSON = GeminiInteractionsClient.cleanJSONOutput(extractedStream.text)
        let decoded = BakerChatResponseParser.decodeProposals(from: cleanedJSON)
        stages.append(WorkflowStageTrace(
            stageLabel: "Proposals",
            modelName: extractConfig.displayName,
            modelCode: extractConfig.modelCode,
            detail: "\(decoded.count) card\(decoded.count == 1 ? "" : "s")",
            usage: extractedStream.usage
        ))
        return decoded
    }

    // MARK: - Turn Tool Scoping & Action Plan Decoding

    /// Determines the minimal tool scope needed for a user turn:
    /// - `.activeRecipeDirect`: Pure read-only queries about the active/open recipe on screen (0 tools, fresh snapshot inline).
    /// - `.localDatabaseReadOnly`: Pure inventory queries over Flour DB, Saved Recipes, or Memories (5 tiny read tools, no web tools).
    /// - `.full`: Full agentic capabilities (databases, workspace, memory, solver, web search & crawling).
    static func classifyToolScope(_ question: String) -> AgentToolScope {
        let lower = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty, lower.count <= 180 else { return .full }

        let mutationOrComplexSignals = [
            "add ", "create ", "update ", "edit ", "change ", "modify ", "delete ", "remove ",
            "merge ", "crawl ", "scrape ", "adjust ", "adapt ", "compare ", "recommend ", "suggest ",
            "build ", "convert ", "fix ", "optimize ", "scale ", "replace ", "swap ", "save ",
            "load ", "open ", "switch ", "remember ", "forget ", "search the web", "online", "http", "www."
        ]
        if mutationOrComplexSignals.contains(where: { lower.contains($0) }) {
            return .full
        }

        // Pure inspection of the currently active/open recipe on screen -> answer directly from inline live snapshot!
        let asksAboutActiveRecipe = (lower.contains("active recipe") || lower.contains("current recipe")
            || lower.contains("current active recipe") || lower.contains("open recipe")
            || lower.contains("current formula") || lower.contains("active formula")
            || lower.contains("recipe on screen") || lower.contains("currently open"))
            && !lower.contains("saved recipes") && !lower.contains("all recipes") && !lower.contains("database")
        if asksAboutActiveRecipe {
            return .activeRecipeDirect
        }

        if isPureInventoryListingQuery(question) {
            return .localDatabaseReadOnly
        }
        return .full
    }

    /// True for straightforward read-only inventory queries (e.g. "list all flour names in the flour database",
    /// "show all my saved recipes", "list the current active recipe", "what memories do you have")
    /// that should run fast on Helium and skip proposal extraction.
    static func isPureInventoryListingQuery(_ question: String) -> Bool {
        let lower = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty, lower.count <= 160 else { return false }

        let mutationOrDesignSignals = [
            "add ", "create ", "update ", "edit ", "change ", "modify ", "delete ", "remove ",
            "merge ", "crawl ", "scrape ", "adjust ", "adapt ", "compare ", "recommend ", "suggest ",
            "build ", "convert ", "fix ", "optimize ", "scale ", "replace ", "swap ", "save ",
            "load ", "switch "
        ]
        if mutationOrDesignSignals.contains(where: { lower.contains($0) }) {
            return false
        }

        let listIntent = lower.hasPrefix("list ") || lower.hasPrefix("show ") || lower.hasPrefix("what ")
            || lower.hasPrefix("which ") || lower.hasPrefix("how many ") || lower.hasPrefix("summarize ")
            || lower.hasPrefix("describe ") || lower.contains("list all") || lower.contains("show all")
        let targetEntity = lower.contains("flour") || lower.contains("recipe") || lower.contains("formula") || lower.contains("memor") || lower.contains("bake log") || lower.contains("baker's log") || lower.contains("bakers log")
        return listIntent && targetEntity
    }

    static func decodeActionPlan(from args: [String: JSONValue]) -> AgentActionPlan {
        let title = args["title"]?.trimmedStringValue ?? "Proposed Changes"
        let summary = args["summary"]?.trimmedStringValue ?? "Review and approve the actions below to run them end-to-end."
        let rawSteps = args["steps"]?.arrayValue ?? []
        let steps: [AgentPlannedStep] = rawSteps.compactMap { item in
            guard let obj = item.objectValue else { return nil }
            let category = AgentPlanStepCategory.parse(obj["category"]?.trimmedStringValue)
            let op = AgentPlanOperation.parse(obj["operation"]?.trimmedStringValue)
            let target = obj["target"]?.trimmedStringValue ?? "Item"
            let detail = obj["detail"]?.trimmedStringValue ?? ""
            return AgentPlannedStep(category: category, operation: op, target: target, detail: detail)
        }
        return AgentActionPlan(title: title, summary: summary, steps: steps)
    }

    static func synthesizePlan(from calls: [AgentFunctionCall]) -> AgentActionPlan {
        let steps: [AgentPlannedStep] = calls.map { call in
            let cat: AgentPlanStepCategory = {
                switch AgentToolCatalog.group(for: call.name) {
                case .flourDB: return .flourDatabase
                case .recipeDB: return .recipeDatabase
                case .memory: return .memory
                case .workspace:
                    return call.name == AgentToolCatalog.Name.updateKitchenProfile ? .kitchenProfile : .workspace
                default: return .workspace
                }
            }()
            let op: AgentPlanOperation = {
                if call.name.hasPrefix("create") || call.name.hasPrefix("duplicate") { return .create }
                if call.name.hasPrefix("delete") { return .delete }
                if call.name.hasPrefix("load") { return .load }
                if call.name.hasPrefix("merge") { return .merge }
                if call.name.hasPrefix("restore") { return .restore }
                return .update
            }()
            let target = call.arguments["name"]?.trimmedStringValue
                ?? call.arguments["title"]?.trimmedStringValue
                ?? call.arguments["id"]?.trimmedStringValue
                ?? AgentToolCatalog.liveStatusTitle(for: call)
            let detail = call.argumentsJSON.count <= 180 ? call.argumentsJSON : String(call.argumentsJSON.prefix(180)) + "…"
            return AgentPlannedStep(category: cat, operation: op, target: target, detail: detail)
        }
        return AgentActionPlan(
            title: "Confirm Planned Changes",
            summary: "The Baker Consultant wants to run the following \(steps.count) action\(steps.count == 1 ? "" : "s") end-to-end.",
            steps: steps
        )
    }
}
