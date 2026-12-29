import Foundation

// MARK: - Best-Fit Multi-Model & Decisions API Workflows

extension GeminiInteractionsClient {

    // MARK: - Decisions API (`POST /v1beta/decisions` with `gemini-decision-2`)

    public static func makeDecisionsRequestBody(
        input: String,
        questions: [String: GeminiDecisionQuestion],
        model: String = GeminiSpecializedModel.decision2
    ) -> [String: Any] {
        var encodedQuestions: [String: Any] = [:]
        for (key, question) in questions {
            encodedQuestions[key] = question.toJSONObject()
        }
        return [
            "model": model,
            "input": input,
            "questions": encodedQuestions
        ]
    }

    /// Evaluates 1–1,000 independent calibrated questions (`noul`, `choice`, `score`) over shared input
    /// in a single zero-output-token pass via `gemini-decision-2` (`POST /v1beta/decisions`).
    public func evaluateDecisions(
        input: String,
        questions: [String: GeminiDecisionQuestion],
        apiKey: String,
        model: String = GeminiSpecializedModel.decision2
    ) async throws -> GeminiDecisionsResponse {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }
        guard !questions.isEmpty else {
            return GeminiDecisionsResponse(answers: [:], usage: nil)
        }

        let body = Self.makeDecisionsRequestBody(input: input, questions: questions, model: model)
        let request = try buildRequest(body: body, apiKey: trimmedKey, streaming: false, url: decisionsBaseURL)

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
            throw GeminiAPIError.networkError("Unexpected non-HTTP response from Decisions API.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw Self.parseHTTPError(statusCode: http.statusCode, data: data)
        }

        return try GeminiDecisionsResponse.parse(from: data)
    }

    // MARK: - Workflow 1: AI Recipe Check (Token-Optimized: Neon/Carbon medium + Decision 2 Gate + Targeted Patch)

    /// Builds a minimal stateless request body for Stage 3 targeted consistency refinement
    /// (regenerates only the flagged fields instead of the full `RecipeAuditReport`).
    public static func makeAuditRefinementPatchRequestBody(
        model: GeminiAuditModel,
        thinkingLevel: String,
        userPrompt: String,
        includeVerdictSummary: Bool,
        includeRevisedSteps: Bool
    ) -> [String: Any] {
        [
            "model": model.rawValue,
            "system_instruction": "You apply minimal consistency patches to a BakerCalc sourdough audit report. Preserve all existing metric weights and baker's math. Return valid JSON matching the schema.",
            "input": userPrompt,
            "stream": true,
            "store": false,
            "generation_config": [
                "thinking_level": thinkingLevel
            ],
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": RecipeAuditRefinementPatch.jsonSchema(
                    includeVerdictSummary: includeVerdictSummary,
                    includeRevisedSteps: includeRevisedSteps
                )
            ]
        ]
    }

    /// Runs a multi-stage AI recipe audit using the optimal model for each stage:
    /// - Stage 1: `gemini-4-neon` (`medium`) for standard recipes, `gemini-4-carbon` (`medium`) for complex multi-variable formulas; skips `code_execution` when `solved.status == .solved` to save Python output/re-ingestion tokens.
    /// - Stage 2: `gemini-decision-2` calibrated consistency check (verifying High-Priority recommendations align
    ///   with `revised_baking_steps` and any `specificQuestions` were directly answered).
    /// - Stage 3 (only if needed): Stateless targeted patch via `gemini-4-neon` (`low`) updating only the flagged field(s).
    public func auditRecipeWithBestFit(
        recipeName: String,
        bakerNotes: String,
        loafCount: Int?,
        input: RecipeInput,
        solved: SolvedRecipe,
        context: BakingContext,
        routingMode: AIModelRoutingMode = .bestFit,
        apiKey: String,
        auditTrajectory: AuditTrajectory? = nil,
        memoryBrief: String? = nil,
        latestBakeSummary: String? = nil,
        enableCodeExecution: Bool? = nil,
        enableConsistencyGate: Bool = true,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onGeneratingOutput: (@Sendable () -> Void)? = nil
    ) async throws -> RecipeAuditResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let startTime = Date()
        let isComplex = ModelRoutingPlan.isComplexRecipe(input: input, solved: solved, context: context)
        let stage1Config = ModelRoutingPlan.recipeAudit(
            mode: routingMode,
            isComplexFormula: isComplex,
            stickyTrajectoryModel: auditTrajectory?.stickyModel
        )
        let shouldUseCodeExecution = enableCodeExecution ?? (solved.status != .solved)
        let systemInstruction = RecipeAuditPromptBuilder.buildSystemInstruction(for: input.breadStyle)
        let userPrompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: recipeName,
            bakerNotes: bakerNotes,
            loafCount: loafCount,
            input: input,
            solved: solved,
            context: context,
            auditTrajectory: auditTrajectory,
            memoryBrief: memoryBrief,
            latestBakeSummary: latestBakeSummary
        )

        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []

        onStageUpdate?("Auditing formula with \(stage1Config.model.displayName)…")

        let primaryBody = Self.makeAuditRequestBody(
            model: stage1Config.model,
            systemInstruction: systemInstruction,
            userPrompt: userPrompt,
            thinkingLevel: stage1Config.thinkingLevel,
            includeCodeExecution: shouldUseCodeExecution
        )

        let streamed: StreamAccumulator
        var usedCodeExecution = shouldUseCodeExecution
        do {
            streamed = try await performStreamingInteraction(
                body: primaryBody,
                apiKey: trimmedKey,
                onCodeExecution: {
                    onStageUpdate?("Verifying baker's math with Python…")
                },
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: onGeneratingOutput,
                onTextDelta: nil
            )
        } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
            where shouldUseCodeExecution && Self.isSchemaWithToolsRejectedError(message) {
            usedCodeExecution = false
            let fallbackBody = Self.makeAuditRequestBody(
                model: stage1Config.model,
                systemInstruction: systemInstruction,
                userPrompt: userPrompt,
                thinkingLevel: stage1Config.thinkingLevel,
                includeCodeExecution: false
            )
            streamed = try await performStreamingInteraction(
                body: fallbackBody,
                apiKey: trimmedKey,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: onGeneratingOutput,
                onTextDelta: nil
            )
        }

        usageParts.append(streamed.usage)
        stages.append(WorkflowStageTrace(
            stageLabel: "Deep Audit",
            modelName: stage1Config.model.displayName,
            modelCode: stage1Config.model.rawValue,
            detail: usedCodeExecution ? "thinking: \(stage1Config.thinkingLevel) · code math" : "thinking: \(stage1Config.thinkingLevel)",
            usage: streamed.usage
        ))

        let rawJSON = Self.cleanJSONOutput(streamed.text)
        guard !rawJSON.isEmpty, let jsonData = rawJSON.data(using: .utf8) else {
            throw GeminiAPIError.emptyResponse
        }

        var report: RecipeAuditReport
        do {
            report = try JSONDecoder().decode(RecipeAuditReport.self, from: jsonData)
        } catch {
            throw GeminiAPIError.decodingFailed(error.localizedDescription)
        }

        let finalInteractionId = streamed.interactionId
        let finalStatus = streamed.status
        var wasRefined = false

        // Pre-Gate Deterministic Convergence Damper: strip numeric cycles, directional sign flips,
        // and sub-deadband micro-nudges immediately so Stage 2/3 never waste tokens aligning to ping-pong advice.
        var convergenceOutcome = AuditConvergenceFilter.apply(
            report: report,
            input: input,
            solved: solved,
            bakerNotes: bakerNotes,
            context: context,
            trajectory: auditTrajectory
        )
        report = convergenceOutcome.report

        let currentExogenous = AuditExogenousContext(input: input, context: context)
        let lineageSummaryForGate: String? = {
            guard let traj = auditTrajectory,
                  let lastCP = traj.checkpoints.last,
                  currentExogenous.shifts(from: lastCP.exogenousContext).isEmpty else {
                return nil
            }
            return RecipeAuditPromptBuilder.buildAuditLineageSection(
                trajectory: traj,
                input: input,
                solved: solved,
                bakerNotes: bakerNotes,
                context: context
            )
        }()

        // Stage 2: Calibrated Post-Audit Consistency & Anti-Ping-Pong Gate via `gemini-decision-2`
        if enableConsistencyGate && routingMode.usesDecisionsAPI && finalStatus == "completed" && !finalInteractionId.isEmpty {
            let highPriorityRecs = report.recommendations.filter { $0.priority == .high }
            let hasSteps = (report.effectiveBakingSteps?.isEmpty == false)
            let specificQ = context.specificQuestions.trimmingCharacters(in: .whitespacesAndNewlines)

            var consistencyQuestions: [String: GeminiDecisionQuestion] = [:]
            if !highPriorityRecs.isEmpty && hasSteps {
                consistencyQuestions["steps_reflect_high_priority"] = .noul(
                    instructions: "Do the revised baking steps incorporate every high-priority recommendation?",
                    trueDescription: "All high-priority recommendations appear in the revised steps.",
                    falseDescription: "One or more high-priority recommendations are missing or contradicted."
                )
            }
            if !specificQ.isEmpty {
                consistencyQuestions["answered_specific_questions"] = .noul(
                    instructions: "Does the report directly answer the baker's specific questions?",
                    trueDescription: "Specific questions are explicitly addressed.",
                    falseDescription: "Specific questions were ignored or answered vaguely."
                )
            }
            if lineageSummaryForGate != nil && !report.recommendations.isEmpty {
                consistencyQuestions["contains_cyclic_reversal"] = .noul(
                    instructions: "Given the Prior Audit Lineage and unchanged baker constraints, do any recommendations reverse, undo, or bounce back toward formula values or process techniques that a prior check just moved away from?",
                    trueDescription: "One or more recommendations reverse or contradict a previously applied audit adjustment.",
                    falseDescription: "Recommendations move forward without reversing prior adjustments."
                )
                consistencyQuestions["only_marginal_nitpicks"] = .noul(
                    instructions: "Are all remaining recommendations merely minor stylistic preferences or tiny micro-tweaks on an already balanced, viable recipe rather than substantive baking-science fixes?",
                    trueDescription: "All recommendations are subjective school-of-thought swaps or marginal micro-tweaks on an already healthy formula.",
                    falseDescription: "At least one recommendation fixes a genuine kinetic, structural, or goal problem."
                )
            }

            if !consistencyQuestions.isEmpty {
                onStageUpdate?("Checking report consistency with Decision 2…")
                let checkInput = Self.buildAuditConsistencyCheckInput(
                    specificQuestions: specificQ,
                    report: report,
                    auditLineageSummary: lineageSummaryForGate
                )

                if let decisionResp = try? await evaluateDecisions(
                    input: checkInput,
                    questions: consistencyQuestions,
                    apiKey: trimmedKey
                ) {
                    usageParts.append(decisionResp.usage)
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Consistency Check",
                        modelName: "Gemini Decision 2",
                        modelCode: GeminiSpecializedModel.decision2,
                        detail: "\(consistencyQuestions.count) rubric check\(consistencyQuestions.count == 1 ? "" : "s")",
                        usage: decisionResp.usage
                    ))

                    let solverClean = solved.warnings.isEmpty && solved.errors.isEmpty
                    let noOutliers = !report.benchmarks.contains { $0.status == .outlier }
                    let nitpickAns = decisionResp.noul("only_marginal_nitpicks")
                    let reversalAns = decisionResp.noul("contains_cyclic_reversal")
                    let isPureNitpickOrReversalOnConverged: Bool = {
                        guard lineageSummaryForGate != nil && report.verdict.mathChecksOut && solverClean && noOutliers else {
                            return false
                        }
                        if let n = nitpickAns, let p = n.noul, p >= 0.72, n.confidence >= 0.70 {
                            return true
                        }
                        if report.recommendations.count == 1,
                           let r = reversalAns, let p = r.noul, p >= 0.65, r.confidence >= 0.70 {
                            return true
                        }
                        return false
                    }()

                    if isPureNitpickOrReversalOnConverged {
                        let dropped = convergenceOutcome.suppressedRecommendationTitles + report.recommendations.map(\.title)
                        let keepStepsForSync = auditTrajectory?.hasFormulaPatchWithoutNotesSync == true
                        let hadStepsBefore = (report.revisedBakingSteps != nil || report.revisedBakersNotes != nil)
                        let convergedVerdict = AuditVerdict(
                            summary: "Baker's math, flour rheology, and fermentation kinetics are well balanced following your applied adjustments. Ready for the bench with no further pre-bake changes needed.",
                            viability: .optimal,
                            mathChecksOut: true,
                            mathVerificationNote: report.verdict.mathVerificationNote,
                            biggestRisk: report.verdict.biggestRisk
                        )
                        report = RecipeAuditReport(
                            verdict: convergedVerdict,
                            benchmarks: report.benchmarks,
                            recommendations: [],
                            missingVariables: report.missingVariables,
                            revisedBakingSteps: keepStepsForSync ? report.revisedBakingSteps : nil,
                            revisedBakersNotes: keepStepsForSync ? report.revisedBakersNotes : nil
                        )
                        convergenceOutcome = AuditConvergenceOutcome(
                            report: report,
                            suppressedRecommendationTitles: dropped,
                            dampedParameters: convergenceOutcome.dampedParameters,
                            suppressedCosmeticNotesRewrite: convergenceOutcome.suppressedCosmeticNotesRewrite || (!keepStepsForSync && hadStepsBefore),
                            promotedToOptimal: true
                        )
                        wasRefined = true
                    } else {
                        var needStepsPatch = false
                        var needVerdictPatch = false
                        var gaps: [String] = []
                        if let align = decisionResp.noul("steps_reflect_high_priority"),
                           let p = align.noul, p < 0.35, align.confidence >= 0.70 {
                            needStepsPatch = true
                            gaps.append("Update `revised_baking_steps` so it explicitly reflects every High-Priority recommendation.")
                        }
                        if let answered = decisionResp.noul("answered_specific_questions"),
                           let p = answered.noul, p < 0.35, answered.confidence >= 0.70 {
                            needVerdictPatch = true
                            gaps.append("Update `verdict_summary` (2-3 sentences) to directly answer: \"\(specificQ)\".")
                        }

                        // Stage 3: Stateless Targeted Patch Refinement (only regenerates flagged field(s))
                        if needStepsPatch || needVerdictPatch {
                            let refineConfig = ModelRoutingPlan.recipeAuditRefinement(mode: routingMode)
                            onStageUpdate?("Refining report alignment with \(refineConfig.model.displayName)…")
                            let refinePrompt = """
                            Fix the following gap(s) using the compact audit excerpt below:
                            \(gaps.map { "- \($0)" }.joined(separator: "\n"))

                            \(checkInput)

                            Return ONLY the patched JSON fields matching the schema.
                            """
                            let refineBody = Self.makeAuditRefinementPatchRequestBody(
                                model: refineConfig.model,
                                thinkingLevel: refineConfig.thinkingLevel,
                                userPrompt: refinePrompt,
                                includeVerdictSummary: needVerdictPatch,
                                includeRevisedSteps: needStepsPatch
                            )

                            if let refinedStream = try? await performStreamingInteraction(
                                body: refineBody,
                                apiKey: trimmedKey,
                                onThoughtDelta: nil,
                                onFirstTextDelta: nil,
                                onTextDelta: nil
                            ) {
                                usageParts.append(refinedStream.usage)
                                let refinedRaw = Self.cleanJSONOutput(refinedStream.text)
                                if let refinedData = refinedRaw.data(using: .utf8) {
                                    if let patch = try? JSONDecoder().decode(RecipeAuditRefinementPatch.self, from: refinedData),
                                       (patch.verdictSummary != nil || patch.revisedBakingSteps != nil) {
                                        report = patch.applying(to: report)
                                        wasRefined = true
                                        stages.append(WorkflowStageTrace(
                                            stageLabel: "Consistency Refinement",
                                            modelName: refineConfig.model.displayName,
                                            modelCode: refineConfig.model.rawValue,
                                            detail: "thinking: \(refineConfig.thinkingLevel) · patch",
                                            usage: refinedStream.usage
                                        ))
                                    } else if let fullReport = try? JSONDecoder().decode(RecipeAuditReport.self, from: refinedData) {
                                        let reFiltered = AuditConvergenceFilter.apply(
                                            report: fullReport,
                                            input: input,
                                            solved: solved,
                                            bakerNotes: bakerNotes,
                                            context: context,
                                            trajectory: auditTrajectory
                                        )
                                        report = reFiltered.report
                                        wasRefined = true
                                        stages.append(WorkflowStageTrace(
                                            stageLabel: "Consistency Refinement",
                                            modelName: refineConfig.model.displayName,
                                            modelCode: refineConfig.model.rawValue,
                                            detail: "thinking: \(refineConfig.thinkingLevel)",
                                            usage: refinedStream.usage
                                        ))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        if let guardDetail = convergenceOutcome.traceDetail {
            stages.append(WorkflowStageTrace(
                stageLabel: "Convergence Guard",
                modelName: "Local Damper",
                modelCode: "local",
                detail: guardDetail
            ))
        }

        let elapsed = Date().timeIntervalSince(startTime)
        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)

        return RecipeAuditResult(
            interactionId: finalInteractionId,
            status: finalStatus,
            model: stage1Config.model,
            report: report,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: AuditUsageStats.combining(usageParts),
            elapsedSeconds: elapsed,
            modelTrace: WorkflowModelTrace(stages: stages),
            wasRefinedForConsistency: wasRefined,
            convergenceOutcome: convergenceOutcome.didIntervene ? convergenceOutcome : nil
        )
    }

    // MARK: - Workflow 2: Audit Follow-Up Q&A (Same-Model Cache Reuse or Compact Cross-Model Seed)

    /// Sends a follow-up question chained onto a completed Recipe Audit.
    /// - Same model (`previousModel == nil || previousModel == config.model`): chains `previous_interaction_id` for 95%-off implicit prefix caching.
    /// - Cross-model (`previousModel != config.model`) with `compactSeedContext`: seeds a fresh lightweight thread on `config.model` instead of re-prefilling the heavy prior audit JSON schema at 0% cache hit.
    public func sendFollowUpWithBestFit(
        question: String,
        previousInteractionId: String?,
        previousModel: GeminiAuditModel? = nil,
        compactSeedContext: String? = nil,
        fallbackContext: String? = nil,
        fallbackContextProvider: (@Sendable () -> String)? = nil,
        routingMode: AIModelRoutingMode = .bestFit,
        apiKey: String,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onTextDelta: (@Sendable (String) -> Void)? = nil
    ) async throws -> FollowUpResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let config = ModelRoutingPlan.auditFollowUp(mode: routingMode)
        let streamed: StreamAccumulator

        let isCrossModelWithCompactSeed = (previousModel != nil && previousModel != config.model && compactSeedContext != nil)
        let effectivePrevId: String? = isCrossModelWithCompactSeed
            ? nil
            : previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines)

        let wantThoughts = onThoughtDelta != nil
        if let prevId = effectivePrevId, !prevId.isEmpty {
            let statefulBody = Self.makeFollowUpRequestBody(
                model: config.model,
                previousInteractionId: prevId,
                systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
                question: question,
                thinkingLevel: config.thinkingLevel,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: 8_192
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
                where (fallbackContext != nil || fallbackContextProvider != nil) && Self.isUncontinuableInteractionError(message) {
                let resolvedFallback = fallbackContext ?? fallbackContextProvider?() ?? ""
                let statelessInput = Self.makeStatelessFollowUpInput(context: resolvedFallback, question: question)
                let statelessBody = Self.makeFollowUpRequestBody(
                    model: config.model,
                    previousInteractionId: nil,
                    systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
                    question: statelessInput,
                    thinkingLevel: config.thinkingLevel,
                    includeThinkingSummaries: wantThoughts,
                    maxOutputTokens: 8_192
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
            let seed = compactSeedContext ?? fallbackContext ?? fallbackContextProvider?()
            let statelessInput = seed.map {
                Self.makeStatelessFollowUpInput(context: $0, question: question)
            } ?? question
            let statelessBody = Self.makeFollowUpRequestBody(
                model: config.model,
                previousInteractionId: nil,
                systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
                question: statelessInput,
                thinkingLevel: config.thinkingLevel,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: 8_192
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
            model: config.model
        )
    }

    // MARK: - Workflow 3: AI Baker Consultant Chat (Decision 2 Router -> Cache-Aware Advice -> Decision 2 Gate -> Flash-Lite Pruned Schema Extraction)

    public static func makeProposalExtractionRequestBody(
        modelCode: String,
        thinkingLevel: String,
        systemInstruction: String,
        userPrompt: String,
        schema: [String: Any] = BakerConsultantProposal.envelopeJsonSchema,
        maxOutputTokens: Int? = 4_096
    ) -> [String: Any] {
        var genConfig: [String: Any] = [
            "thinking_level": thinkingLevel
        ]
        if let maxOutputTokens {
            genConfig["max_output_tokens"] = maxOutputTokens
        }
        return [
            "model": modelCode,
            "system_instruction": systemInstruction,
            "input": userPrompt,
            "stream": true,
            "store": false,
            "generation_config": genConfig,
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": schema
            ]
        ]
    }

    public static func makeProposalExtractionRequestBody(
        model: GeminiAuditModel,
        thinkingLevel: String,
        systemInstruction: String,
        userPrompt: String,
        schema: [String: Any] = BakerConsultantProposal.envelopeJsonSchema
    ) -> [String: Any] {
        makeProposalExtractionRequestBody(
            modelCode: model.rawValue,
            thinkingLevel: thinkingLevel,
            systemInstruction: systemInstruction,
            userPrompt: userPrompt,
            schema: schema
        )
    }

    /// Multi-stage AI Baker Consultant Chat (token-optimized):
    /// - Stage 0 (`gemini-decision-2`): Classifies turn complexity (`simple` -> Helium minimal, `standard` -> Helium medium,
    ///   `deep_reengineering` -> Carbon medium) + live web search need, with cache-aware session model stickiness.
    /// - Stage 1 (Chosen Gemini 4 model): Streams concise Markdown baking advice (compact recipe diff on edits).
    /// - Stage 2a (`gemini-decision-2`): Checks whether Stage 1 recommended concrete changes and narrows scope.
    /// - Stage 2b (`gemini-3.5-flash-lite` @ `minimal` + pruned JSON Schema): Extracts schema-guaranteed proposals only when Stage 2a passes.
    public func sendConsultantChatWithBestFit(
        question: String,
        recipeContext: String,
        previousInteractionId: String?,
        recipeChangedSinceLastTurn: Bool,
        recipeDiff: String? = nil,
        stickyModel: GeminiAuditModel? = nil,
        estimatedHistoryTokens: Int = 0,
        priorTurns: [BakerChatHistoryTurn] = [],
        routingMode: AIModelRoutingMode = .bestFit,
        activeBreadStyle: BreadStyleID? = nil,
        apiKey: String,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onModelSelected: (@Sendable (GeminiAuditModel) -> Void)? = nil,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onTextDelta: (@Sendable (String) -> Void)? = nil,
        onExtractingProposals: (@Sendable () -> Void)? = nil
    ) async throws -> BakerChatResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []

        // Stage 0: Local fast-path for obvious simple conceptual/conversion questions -> fallback to `gemini-decision-2`
        var routing = BakerChatRoutingDecision(complexity: .standard, needsWebSearch: false)
        if routingMode.usesDecisionsAPI {
            if let localRouting = BakerChatPromptBuilder.classifyTurnLocally(question) {
                routing = localRouting
                stages.append(WorkflowStageTrace(
                    stageLabel: "Router",
                    modelName: "Local",
                    modelCode: "local",
                    detail: "simple (0 tok)"
                ))
            } else {
                onStageUpdate?("Routing question…")
                let routerInput = """
                Question: \(question)
                Recipe: \(String(recipeContext.prefix(900)))
                """
                let routerQuestions: [String: GeminiDecisionQuestion] = [
                    "complexity": .choice(
                        instructions: "Classify baking-science complexity required.",
                        criteria: [
                            "simple": "Quick fact, unit/yeast conversion, term definition, or brief yes/no.",
                            "standard": "Normal recipe coaching, hydration/fermentation timing, or single-variable tweak.",
                            "deep_reengineering": "Multi-variable formula redesign, multi-flour rheology overhaul, or complex troubleshooting."
                        ]
                    ),
                    "needs_web_search": .noul(
                        instructions: "Requires external lookup of a commercial flour/mill/product not detailed in the recipe?",
                        trueDescription: "Asks about an external commercial flour/mill/product missing specs.",
                        falseDescription: "Answerable from general baking science and the provided recipe."
                    )
                ]

                if let resp = try? await evaluateDecisions(input: routerInput, questions: routerQuestions, apiKey: trimmedKey) {
                    usageParts.append(resp.usage)
                    let chosenComplexity: ChatTurnComplexity = {
                        guard let ans = resp.choice("complexity"),
                              let raw = ans.choice,
                              let parsed = ChatTurnComplexity(rawValue: raw),
                              ans.confidence >= 0.55 else {
                            return .standard
                        }
                        return parsed
                    }()
                    let webProb = resp.noul("needs_web_search")?.noul ?? 0.0
                    let webConf = resp.noul("needs_web_search")?.confidence ?? 0.0
                    let needsWeb = webProb >= 0.65 && webConf >= 0.60

                    routing = BakerChatRoutingDecision(
                        complexity: chosenComplexity,
                        needsWebSearch: needsWeb,
                        complexityConfidence: resp.choice("complexity")?.confidence ?? 0.0,
                        webSearchProbability: webProb
                    )
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Router",
                        modelName: "Gemini Decision 2",
                        modelCode: GeminiSpecializedModel.decision2,
                        detail: needsWeb ? "\(chosenComplexity.rawValue) + web" : chosenComplexity.rawValue,
                        usage: resp.usage
                    ))
                }
            }
        }

        // Stage 1: Clean Markdown Consultation (with cache-aware session model stickiness)
        let stage1Config = ModelRoutingPlan.consultantChatAdvice(
            mode: routingMode,
            complexity: routing.complexity,
            stickyModel: stickyModel,
            estimatedHistoryTokens: estimatedHistoryTokens
        )
        onModelSelected?(stage1Config.model)
        onStageUpdate?(routing.needsWebSearch
            ? "Consulting \(stage1Config.model.displayName) with live web search…"
            : "Consulting \(stage1Config.model.displayName)…")

        let systemInstruction = BakerChatPromptBuilder.buildConsultationSystemInstruction(activeStyle: activeBreadStyle)
        let cleanedPrevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasValidPrevId = (cleanedPrevId?.isEmpty == false)
        let wantChatThoughts = onThoughtDelta != nil
        let chatMaxOutput = routing.complexity == .deepReengineering ? 12_288 : 8_192

        let streamed: StreamAccumulator
        if hasValidPrevId, let prevId = cleanedPrevId {
            let turnInput = BakerChatPromptBuilder.buildTurnInput(
                question: question,
                recipeContext: recipeContext,
                isFirstTurn: false,
                recipeChangedSinceLastTurn: recipeChangedSinceLastTurn,
                recipeDiff: recipeDiff
            )
            let statefulBody = Self.makeConsultantChatRequestBody(
                model: stage1Config.model,
                previousInteractionId: prevId,
                systemInstruction: systemInstruction,
                input: turnInput,
                thinkingLevel: stage1Config.thinkingLevel,
                enableWebGrounding: routing.needsWebSearch,
                includeThinkingSummaries: wantChatThoughts,
                maxOutputTokens: chatMaxOutput
            )
            do {
                streamed = try await performStreamingInteraction(
                    body: statefulBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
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
                    model: stage1Config.model,
                    previousInteractionId: nil,
                    systemInstruction: systemInstruction,
                    input: statelessInput,
                    thinkingLevel: stage1Config.thinkingLevel,
                    enableWebGrounding: routing.needsWebSearch,
                    includeThinkingSummaries: wantChatThoughts,
                    maxOutputTokens: chatMaxOutput
                )
                streamed = try await performStreamingInteraction(
                    body: statelessBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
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
                model: stage1Config.model,
                previousInteractionId: nil,
                systemInstruction: systemInstruction,
                input: initialInput,
                thinkingLevel: stage1Config.thinkingLevel,
                enableWebGrounding: routing.needsWebSearch,
                includeThinkingSummaries: wantChatThoughts,
                maxOutputTokens: chatMaxOutput
            )
            streamed = try await performStreamingInteraction(
                body: body,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: onTextDelta
            )
        }

        usageParts.append(streamed.usage)
        stages.append(WorkflowStageTrace(
            stageLabel: "Consultation",
            modelName: stage1Config.model.displayName,
            modelCode: stage1Config.model.rawValue,
            detail: routing.needsWebSearch ? "thinking: \(stage1Config.thinkingLevel) · web" : "thinking: \(stage1Config.thinkingLevel)",
            usage: streamed.usage
        ))

        let rawText = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let parsedLegacy = BakerChatResponseParser.parseFinalResponse(rawText)
        let cleanDisplayText = parsedLegacy.displayText.isEmpty ? rawText : parsedLegacy.displayText
        var finalProposals = parsedLegacy.proposals

        // Stage 2: Local Pre-Gate -> Decision 2 Proposal Gate -> Pruned Schema-Enforced Flash-Lite Proposal Extraction
        if finalProposals.isEmpty {
            var gateDecision = BakerChatProposalGateDecision(hasConcreteChanges: true)

            if BakerChatPromptBuilder.replyClearlyHasNoRecipeProposal(question: question, reply: cleanDisplayText) {
                gateDecision = BakerChatProposalGateDecision(
                    hasConcreteChanges: false,
                    changesFormula: false,
                    changesMetadata: false,
                    changesProcess: false
                )
            } else if routingMode.usesDecisionsAPI {
                let gateInput = """
                Question: \(question)
                Reply: \(cleanDisplayText)
                """
                let gateQuestions: [String: GeminiDecisionQuestion] = [
                    "has_concrete_changes": .noul(
                        instructions: "Does the reply recommend concrete actionable edits to formula numbers, metadata, or baking steps?",
                        trueDescription: "Gives specific adjustments applicable to the formula or Baker's Notes.",
                        falseDescription: "Purely explanatory, diagnostic, or confirms no changes needed."
                    ),
                    "changes_formula": .noul(
                        instructions: "Recommends changing numeric percentages, weights, yeast type, or loaf count?"
                    ),
                    "changes_metadata": .noul(
                        instructions: "Recommends changing water temp, flour blend, levain state, vessel, baking setup, or schedule?"
                    ),
                    "changes_process": .noul(
                        instructions: "Recommends modifying, replacing, or adding baking process steps or Baker's Notes?"
                    )
                ]

                if let gateResp = try? await evaluateDecisions(input: gateInput, questions: gateQuestions, apiKey: trimmedKey) {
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

            if gateDecision.hasConcreteChanges {
                onExtractingProposals?()
                let extractConfig = ModelRoutingPlan.consultantChatProposalExtraction(mode: routingMode)
                let extractPrompt = BakerChatPromptBuilder.buildProposalExtractionPrompt(
                    recipeContext: recipeContext,
                    bakerQuestion: question,
                    consultantReply: cleanDisplayText,
                    scopeHints: gateDecision
                )
                let prunedSchema = BakerConsultantProposal.prunedEnvelopeJsonSchema(
                    includeFormula: gateDecision.changesFormula,
                    includeMetadata: gateDecision.changesMetadata,
                    includeProcess: gateDecision.changesProcess
                )
                let extractBody = Self.makeProposalExtractionRequestBody(
                    modelCode: extractConfig.modelCode,
                    thinkingLevel: extractConfig.thinkingLevel,
                    systemInstruction: BakerChatPromptBuilder.proposalExtractionSystemInstruction,
                    userPrompt: extractPrompt,
                    schema: prunedSchema
                )

                if let extractedStream = try? await performStreamingInteraction(
                    body: extractBody,
                    apiKey: trimmedKey,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                ) {
                    usageParts.append(extractedStream.usage)
                    let cleanedJSON = Self.cleanJSONOutput(extractedStream.text)
                    finalProposals = BakerChatResponseParser.decodeProposals(from: cleanedJSON)
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Proposals",
                        modelName: extractConfig.displayName,
                        modelCode: extractConfig.modelCode,
                        detail: "\(finalProposals.count) extracted",
                        usage: extractedStream.usage
                    ))
                }
            }
        }

        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = streamed.interactionId.isEmpty ? (cleanedPrevId ?? "") : streamed.interactionId

        return BakerChatResult(
            interactionId: resolvedId,
            status: streamed.status,
            rawText: rawText,
            displayText: cleanDisplayText,
            proposals: finalProposals,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: AuditUsageStats.combining(usageParts),
            modelUsed: stage1Config.model,
            modelTrace: WorkflowModelTrace(stages: stages),
            searchQueries: streamed.searchQueries,
            citations: streamed.citations
        )
    }

    // MARK: - Workflow 4 & 5: AI Flour Web Search (Decision 2 Scope -> Helium Search+URL -> Helium Verify -> Decision 2 Grounding & Dedup)

    public static func makeFlourVerificationRequestBody(
        model: GeminiAuditModel,
        thinkingLevel: String,
        previousInteractionId: String?,
        systemInstruction: String,
        userPrompt: String,
        enableGoogleSearch: Bool = true,
        includeThinkingSummaries: Bool = false
    ) -> [String: Any] {
        var genConfig: [String: Any] = [
            "thinking_level": thinkingLevel
        ]
        if includeThinkingSummaries {
            genConfig["thinking_summaries"] = "auto"
        }
        var body: [String: Any] = [
            "model": model.rawValue,
            "system_instruction": systemInstruction,
            "input": userPrompt,
            "stream": true,
            "store": false,
            "generation_config": genConfig,
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": FlourWebSearchResponse.jsonSchema
            ]
        ]
        if enableGoogleSearch {
            body["tools"] = [
                ["type": "google_search"]
            ]
        }
        if let prevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines), !prevId.isEmpty {
            body["previous_interaction_id"] = prevId
        }
        return body
    }

    /// Token-optimized multi-stage Flour Web Search & Auto-Fill pipeline:
    /// - Stage 0 (`Local heuristic` -> fallback `gemini-decision-2` when `mode == .auto`): Classifies `.singleFlour` vs `.millLineup`.
    /// - Single-Flour Fast Path (`.singleFlour`): Direct 1-call `gemini-helium` (`medium`, `google_search` + `url_context` + JSON schema, `store: false`), with automatic 2-stage fallback if schema+tools is rejected or hits recitation.
    /// - Mill Lineup Stage 1 (`gemini-helium` @ `medium`, `google_search` + `url_context`, `store: false`): Parallel web research producing compact fact bullets.
    /// - Mill Lineup Stage 2 (`gemini-4-neon` @ `medium`, stateless — never replays raw `url_context` HTML!): Verifies Stage 1 dossier, runs follow-up `google_search` only if specs are missing, deduplicates, and emits schema-enforced JSON.
    /// - Stage 3 (`gemini-decision-2`): Targeted, concise grounding & multilingual duplicate audit skipping deterministic cases.
    public func searchFloursOnWebWithBestFit(
        query: String,
        mode: FlourSearchMode = .auto,
        existingBrandHint: String? = nil,
        existingCountryHint: String? = nil,
        existingFlours: [FlourProfile] = [],
        routingMode: AIModelRoutingMode = .bestFit,
        apiKey: String,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onStageEvent: (@Sendable (FlourWebSearchStageEvent) -> Void)? = nil,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onFetchedURLs: (@Sendable ([String]) -> Void)? = nil,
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
        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []

        // Stage 0: Fast zero-token local scope classifier, falling back to `gemini-decision-2` only when ambiguous
        var resolvedMode = mode
        if mode == .auto {
            if let localScope = FlourWebSearchPromptBuilder.classifyScopeLocally(trimmedQuery) {
                resolvedMode = localScope
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .scopeClassification,
                    status: .completed,
                    modelName: "Local",
                    detail: localScope.rawValue,
                    resolvedScope: resolvedMode
                ))
            } else if routingMode.usesDecisionsAPI {
                onStageUpdate?("Classifying search scope…")
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .scopeClassification,
                    status: .active,
                    modelName: "Decision 2",
                    detail: "Detecting single flour vs. mill lineup…"
                ))
                let scopeQuestions: [String: GeminiDecisionQuestion] = [
                    "search_scope": .choice(
                        instructions: "Is this query asking for ONE specific flour product or a mill/brand lineup?",
                        criteria: [
                            "single_flour": "One specific flour product or type code.",
                            "mill_lineup": "A mill/brand broadly or multiple flours."
                        ]
                    )
                ]
                if let scopeResp = try? await evaluateDecisions(input: trimmedQuery, questions: scopeQuestions, apiKey: trimmedKey) {
                    usageParts.append(scopeResp.usage)
                    if let ans = scopeResp.choice("search_scope"), ans.confidence >= 0.60 {
                        if ans.choice == "single_flour" {
                            resolvedMode = .singleFlour
                        } else if ans.choice == "mill_lineup" {
                            resolvedMode = .millLineup
                        }
                    }
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Scope",
                        modelName: "Gemini Decision 2",
                        modelCode: GeminiSpecializedModel.decision2,
                        detail: resolvedMode.rawValue,
                        usage: scopeResp.usage
                    ))
                    onStageEvent?(FlourWebSearchStageEvent(
                        stage: .scopeClassification,
                        status: .completed,
                        modelName: "Decision 2",
                        detail: resolvedMode.rawValue,
                        resolvedScope: resolvedMode
                    ))
                } else {
                    onStageEvent?(FlourWebSearchStageEvent(
                        stage: .scopeClassification,
                        status: .completed,
                        modelName: "Decision 2",
                        detail: resolvedMode.rawValue,
                        resolvedScope: resolvedMode
                    ))
                }
            } else {
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .scopeClassification,
                    status: .skipped,
                    modelName: "Auto",
                    detail: resolvedMode.rawValue,
                    resolvedScope: resolvedMode
                ))
            }
        } else {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .scopeClassification,
                status: .skipped,
                modelName: "Manual",
                detail: resolvedMode.rawValue,
                resolvedScope: resolvedMode
            ))
        }

        // Stage 1: Parallel Google Search + URL Context Spec-Sheet Reading (`store: false` — never replay raw webpages!)
        let stage1Config = ModelRoutingPlan.flourWebSearchResearch(mode: routingMode, resolvedScope: resolvedMode)
        onStageUpdate?("Researching mill spec sheets with \(stage1Config.model.displayName)…")
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .webResearch,
            status: .active,
            modelName: stage1Config.model.displayName,
            detail: resolvedMode == .singleFlour ? "Direct Search + URL JSON" : "Google Search + URL Context",
            resolvedScope: resolvedMode
        ))

        let stage1Stream: StreamAccumulator
        var stage1UsedURLContext = true
        var directStructuredStream: StreamAccumulator? = nil
        let wantStage1Thoughts = onThoughtDelta != nil

        if resolvedMode == .singleFlour {
            // Single-Flour Fast Path: 1-call Search + URL Context + strict JSON schema (cuts ~60% tokens & latency)
            let directPrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
                query: trimmedQuery,
                mode: .singleFlour,
                existingBrandHint: existingBrandHint,
                existingCountryHint: existingCountryHint,
                existingFlours: []
            )
            let directBody = Self.makeFlourWebSearchRequestBody(
                model: stage1Config.model,
                systemInstruction: FlourWebSearchPromptBuilder.singleFlourSystemInstruction,
                userPrompt: directPrompt,
                includeStructuredSchema: true,
                includeURLContext: true,
                thinkingLevel: stage1Config.thinkingLevel,
                store: false,
                includeThinkingSummaries: wantStage1Thoughts
            )
            do {
                let singleStream = try await performStreamingInteraction(
                    body: directBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: onGeneratingOutput,
                    onTextDelta: nil
                )
                stage1Stream = singleStream
                let candidateRaw = Self.cleanJSONOutput(singleStream.text)
                if let data = candidateRaw.data(using: .utf8),
                   (try? JSONDecoder().decode(FlourWebSearchResponse.self, from: data)) != nil {
                    directStructuredStream = singleStream
                }
            } catch let error where Self.isRecitationOrCopyrightError(error) {
                // Retry direct single-flour with google_search only + anti-recitation reminder
                stage1UsedURLContext = false
                onStageUpdate?("Retrying search with concise fact-only summary…")
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .webResearch,
                    status: .active,
                    modelName: stage1Config.model.displayName,
                    detail: "Google Search (fact-only retry)",
                    resolvedScope: resolvedMode
                ))
                let retryBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.singleFlourSystemInstruction,
                    userPrompt: directPrompt + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder,
                    includeStructuredSchema: true,
                    includeURLContext: false,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false,
                    includeThinkingSummaries: wantStage1Thoughts
                )
                let retryStream = try await performStreamingInteraction(
                    body: retryBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: onGeneratingOutput,
                    onTextDelta: nil
                )
                stage1Stream = retryStream
                let candidateRaw = Self.cleanJSONOutput(retryStream.text)
                if let data = candidateRaw.data(using: .utf8),
                   (try? JSONDecoder().decode(FlourWebSearchResponse.self, from: data)) != nil {
                    directStructuredStream = retryStream
                }
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where Self.isSchemaWithToolsRejectedError(message) || message.lowercased().contains("url_context") {
                // Fallback to 2-stage stateless research if endpoint rejects schema + url_context together
                let allowURL = !message.lowercased().contains("url_context")
                stage1UsedURLContext = allowURL
                let researchPrompt = FlourWebSearchPromptBuilder.buildResearchUserPrompt(
                    query: trimmedQuery,
                    resolvedMode: resolvedMode,
                    existingBrandHint: existingBrandHint,
                    existingCountryHint: existingCountryHint,
                    existingFlours: []
                )
                let fallbackBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.researchSystemInstruction,
                    userPrompt: researchPrompt,
                    includeStructuredSchema: false,
                    includeURLContext: allowURL,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false,
                    includeThinkingSummaries: wantStage1Thoughts,
                    maxOutputTokens: 12_288
                )
                stage1Stream = try await performStreamingInteraction(
                    body: fallbackBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            }
        } else {
            let researchPrompt = FlourWebSearchPromptBuilder.buildResearchUserPrompt(
                query: trimmedQuery,
                resolvedMode: resolvedMode,
                existingBrandHint: existingBrandHint,
                existingCountryHint: existingCountryHint,
                existingFlours: existingFlours
            )
            let researchBody = Self.makeFlourWebSearchRequestBody(
                model: stage1Config.model,
                systemInstruction: FlourWebSearchPromptBuilder.researchSystemInstruction,
                userPrompt: researchPrompt,
                includeStructuredSchema: false,
                includeURLContext: true,
                thinkingLevel: stage1Config.thinkingLevel,
                store: false,
                includeThinkingSummaries: wantStage1Thoughts,
                maxOutputTokens: 12_288
            )
            do {
                stage1Stream = try await performStreamingInteraction(
                    body: researchBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            } catch let error where Self.isRecitationOrCopyrightError(error) {
                stage1UsedURLContext = false
                onStageUpdate?("Retrying search with concise fact-only summary…")
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .webResearch,
                    status: .active,
                    modelName: stage1Config.model.displayName,
                    detail: "Google Search (fact-only retry)",
                    resolvedScope: resolvedMode
                ))
                let retryPrompt = researchPrompt + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder
                let retryBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.researchSystemInstruction,
                    userPrompt: retryPrompt,
                    includeStructuredSchema: false,
                    includeURLContext: false,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false
                )
                do {
                    stage1Stream = try await performStreamingInteraction(
                        body: retryBody,
                        apiKey: trimmedKey,
                        onSearchQueries: onSearchQueries,
                        onFetchedURLs: onFetchedURLs,
                        onThoughtDelta: onThoughtDelta,
                        onFirstTextDelta: nil,
                        onTextDelta: nil
                    )
                } catch let retryError where Self.isRecitationOrCopyrightError(retryError) {
                    let directPrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
                        query: trimmedQuery,
                        mode: resolvedMode,
                        existingBrandHint: existingBrandHint,
                        existingCountryHint: existingCountryHint,
                        existingFlours: existingFlours
                    ) + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder
                    let directBody = Self.makeFlourWebSearchRequestBody(
                        model: stage1Config.model,
                        systemInstruction: FlourWebSearchPromptBuilder.systemInstruction,
                        userPrompt: directPrompt,
                        includeStructuredSchema: true,
                        includeURLContext: false,
                        thinkingLevel: stage1Config.thinkingLevel,
                        store: false
                    )
                    let fallbackStream = try await performStreamingInteraction(
                        body: directBody,
                        apiKey: trimmedKey,
                        onSearchQueries: onSearchQueries,
                        onFetchedURLs: onFetchedURLs,
                        onThoughtDelta: onThoughtDelta,
                        onFirstTextDelta: onGeneratingOutput,
                        onTextDelta: nil
                    )
                    stage1Stream = fallbackStream
                    directStructuredStream = fallbackStream
                }
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where message.lowercased().contains("url_context") {
                stage1UsedURLContext = false
                let fallbackResearchBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.researchSystemInstruction,
                    userPrompt: researchPrompt,
                    includeStructuredSchema: false,
                    includeURLContext: false,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false
                )
                stage1Stream = try await performStreamingInteraction(
                    body: fallbackResearchBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            }
        }

        usageParts.append(stage1Stream.usage)
        let stage1SummaryDetail: String = {
            let qCount = stage1Stream.searchQueries.count
            let uCount = stage1Stream.fetchedURLs.count
            if qCount > 0 && uCount > 0 {
                return "\(qCount) search\(qCount == 1 ? "" : "es") · \(uCount) page\(uCount == 1 ? "" : "s")"
            } else if uCount > 0 {
                return "\(uCount) page\(uCount == 1 ? "" : "s") read"
            } else if qCount > 0 {
                return "\(qCount) search\(qCount == 1 ? "" : "es")"
            }
            return "Research complete"
        }()
        stages.append(WorkflowStageTrace(
            stageLabel: directStructuredStream != nil ? "Direct Research & JSON" : "Web Research",
            modelName: stage1Config.model.displayName,
            modelCode: stage1Config.model.rawValue,
            detail: stage1Stream.fetchedURLs.isEmpty ? "Google Search" : "Search + \(stage1Stream.fetchedURLs.count) URL\(stage1Stream.fetchedURLs.count == 1 ? "" : "s")",
            usage: stage1Stream.usage
        ))
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .webResearch,
            status: .completed,
            modelName: stage1Config.model.displayName,
            detail: stage1SummaryDetail,
            resolvedScope: resolvedMode
        ))

        // Build combined citation list (model annotations + fetched url_context pages)
        var combinedCitations = stage1Stream.citations
        for url in stage1Stream.fetchedURLs {
            if !combinedCitations.contains(where: { $0.url == url }) {
                let host = URL(string: url)?.host ?? url
                combinedCitations.append(WebCitation(title: host, url: url))
            }
        }

        // Stage 2: Stateless Verification, Deduplication & Strict JSON Structuring
        // Always passes compact Stage 1 dossier (never chains raw url_context HTML onto Stage 2 model!).
        let needsFollowUpSearch = (directStructuredStream == nil) && FlourWebSearchPromptBuilder.dossierNeedsFollowUpSearch(
            stage1Stream.text,
            resolvedMode: resolvedMode
        )
        let stage2Config = ModelRoutingPlan.flourWebSearchVerification(
            mode: routingMode,
            resolvedScope: resolvedMode,
            needsFollowUpSearch: needsFollowUpSearch
        )
        let stage2Stream: StreamAccumulator
        if let directStream = directStructuredStream {
            stage2Stream = directStream
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .verifyAndStructure,
                status: .skipped,
                modelName: stage1Config.model.displayName,
                detail: "Direct JSON",
                resolvedScope: resolvedMode
            ))
        } else {
            onGeneratingOutput?()
            onStageUpdate?("Verifying specs & structuring JSON with \(stage2Config.model.displayName)…")
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .verifyAndStructure,
                status: .active,
                modelName: stage2Config.model.displayName,
                detail: needsFollowUpSearch ? "Verifying & searching gaps…" : "Structuring specs (lean)…",
                resolvedScope: resolvedMode
            ))

            let stage2ExistingFlours: [FlourProfile] = (resolvedMode != .singleFlour && !existingFlours.isEmpty)
                ? FlourWebSearchPromptBuilder.relevantExistingFlours(
                    for: trimmedQuery,
                    candidateBrands: existingBrandHint.map { [$0] } ?? [],
                    in: existingFlours
                )
                : []

            let inlinePrompt = FlourWebSearchPromptBuilder.buildVerificationPrompt(
                query: trimmedQuery,
                resolvedMode: resolvedMode,
                inlineResearchDossier: stage1Stream.text,
                citations: combinedCitations,
                existingFlours: stage2ExistingFlours
            ) + (stage1UsedURLContext ? "" : "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder)

            let statelessBody = Self.makeFlourVerificationRequestBody(
                model: stage2Config.model,
                thinkingLevel: stage2Config.thinkingLevel,
                previousInteractionId: nil,
                systemInstruction: FlourWebSearchPromptBuilder.verificationSystemInstruction,
                userPrompt: inlinePrompt,
                enableGoogleSearch: needsFollowUpSearch
            )

            do {
                stage2Stream = try await performStreamingInteraction(
                    body: statelessBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where needsFollowUpSearch && Self.isSchemaWithToolsRejectedError(message) {
                let noToolsBody = Self.makeFlourVerificationRequestBody(
                    model: stage2Config.model,
                    thinkingLevel: stage2Config.thinkingLevel,
                    previousInteractionId: nil,
                    systemInstruction: FlourWebSearchPromptBuilder.verificationSystemInstruction,
                    userPrompt: inlinePrompt,
                    enableGoogleSearch: false
                )
                stage2Stream = try await performStreamingInteraction(
                    body: noToolsBody,
                    apiKey: trimmedKey,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            } catch let error where Self.isRecitationOrCopyrightError(error) {
                onStageUpdate?("Retrying verification with anti-recitation summary…")
                let directPrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
                    query: trimmedQuery,
                    mode: resolvedMode,
                    existingBrandHint: existingBrandHint,
                    existingCountryHint: existingCountryHint,
                    existingFlours: existingFlours
                ) + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder
                let directBody = Self.makeFlourWebSearchRequestBody(
                    model: stage2Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.systemInstruction,
                    userPrompt: directPrompt,
                    includeStructuredSchema: true,
                    includeURLContext: false,
                    thinkingLevel: stage2Config.thinkingLevel,
                    store: false
                )
                stage2Stream = try await performStreamingInteraction(
                    body: directBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            }
        }

        // Merge any additional queries & citations discovered by Stage 2's verification searches
        var allSearchQueries = stage1Stream.searchQueries
        for q in stage2Stream.searchQueries where !allSearchQueries.contains(q) {
            allSearchQueries.append(q)
        }
        for cite in stage2Stream.citations where !combinedCitations.contains(where: { $0.url == cite.url }) {
            combinedCitations.append(cite)
        }

        if directStructuredStream == nil {
            usageParts.append(stage2Stream.usage)
            stages.append(WorkflowStageTrace(
                stageLabel: "Verify & Structure",
                modelName: stage2Config.model.displayName,
                modelCode: stage2Config.model.rawValue,
                detail: "thinking: \(stage2Config.thinkingLevel)",
                usage: stage2Stream.usage
            ))
        }

        let rawJSON = Self.cleanJSONOutput(stage2Stream.text)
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

        if directStructuredStream == nil {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .verifyAndStructure,
                status: .completed,
                modelName: stage2Config.model.displayName,
                detail: "\(validFlours.count) flour\(validFlours.count == 1 ? "" : "s") parsed",
                resolvedScope: resolvedMode
            ))
        }

        // Deterministic local bread-suitability, unmeasurable-W stripping & deduplication pass
        var deduplicatedFlours: [DiscoveredFlourCandidate] = []
        var skippedExisting = 0
        var skippedNonBread = 0
        var strippedSpecCount = 0

        for rawCandidate in validFlours {
            var candidate = rawCandidate
            if candidate.wValue != nil && FlourWebSearchPromptBuilder.hasUnmeasurableWValue(candidate) {
                candidate = candidate.strippingUngroundedSpecs(stripWValue: true, stripPLRatio: true, stripClassification: false)
                strippedSpecCount += 1
            }

            if resolvedMode != .singleFlour && FlourWebSearchPromptBuilder.isClearlyNonBreadFlour(candidate) {
                skippedNonBread += 1
                continue
            }

            let duplicateInBatch = deduplicatedFlours.contains { prior in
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

            if resolvedMode != .singleFlour && !existingFlours.isEmpty &&
                FlourWebSearchPromptBuilder.matchesExistingFlour(candidate, in: existingFlours) {
                skippedExisting += 1
                continue
            }
            deduplicatedFlours.append(candidate)
        }

        // Stage 3: Targeted, compact Grounding, Bread-Suitability & Duplicate Audit via `gemini-decision-2`
        if routingMode.usesDecisionsAPI && !deduplicatedFlours.isEmpty {
            let candidateBrands = deduplicatedFlours.map(\.brand) + (existingBrandHint.map { [$0] } ?? [])
            let relevantExisting = (resolvedMode != .singleFlour)
                ? FlourWebSearchPromptBuilder.relevantExistingFlours(
                    for: trimmedQuery,
                    candidateBrands: candidateBrands,
                    in: existingFlours,
                    limit: 150
                )
                : []
            let candidatesToAudit = Array(deduplicatedFlours.prefix(FlourWebSearchPromptBuilder.maxNewFloursPerSearch + 4))
            var auditQuestions: [String: GeminiDecisionQuestion] = [:]
            var needsDossierInAudit = false

            for (idx, candidate) in candidatesToAudit.enumerated() {
                if resolvedMode != .singleFlour && !FlourWebSearchPromptBuilder.isClearlyBreadFlour(candidate) {
                    let usesNote = candidate.recommendedUses.isEmpty ? "" : " (\(candidate.recommendedUses))"
                    auditQuestions["bread_\(idx)"] = .noul(
                        instructions: "Is [\(idx)] '\(candidate.name)'\(usesNote) suited for yeast/sourdough bread baking?",
                        trueDescription: "Suited for bread, rolls, pizza, focaccia, or bread blending.",
                        falseDescription: "Primarily for cakes, pastry, cookies, pancakes, pasta-only, starch, or dessert."
                    )
                }
                if let w = candidate.wValue {
                    needsDossierInAudit = true
                    auditQuestions["w_contradicted_\(idx)"] = .noul(
                        instructions: "Does the research contradict W=\(w) for [\(idx)] '\(candidate.name)' (e.g. states W is unpublished/n/a)?",
                        trueDescription: "Research states W is unpublished/n/a or unmeasurable.",
                        falseDescription: "W=\(w) is consistent with or not contradicted by research."
                    )
                }
                if !candidate.classification.isEmpty {
                    needsDossierInAudit = true
                    auditQuestions["cls_\(idx)"] = .noul(
                        instructions: "Does the mill actually use classification '\(candidate.classification)' for [\(idx)] '\(candidate.name)'?",
                        trueDescription: "Mill/retailer uses this classification.",
                        falseDescription: "Fabricated foreign equivalent not used by the mill."
                    )
                }
                let hasSameBrandExisting = relevantExisting.contains {
                    FlourWebSearchPromptBuilder.brandsMatch($0.brand, candidate.brand)
                }
                if hasSameBrandExisting {
                    auditQuestions["dup_\(idx)"] = .noul(
                        instructions: "Is [\(idx)] '\(candidate.brand) — \(candidate.name)' the same product as any Existing DB flour?",
                        trueDescription: "Same brand & product despite rewording, T65/Type 65 notation, bio synonym, or subtitle.",
                        falseDescription: "Distinct flour (different grain, type code, sifted vs wholemeal, or organic vs conventional)."
                    )
                }
            }

            if !auditQuestions.isEmpty {
                onStageUpdate?("Auditing bread suitability, spec grounding & duplicates with Decision 2…")
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .groundingAudit,
                    status: .active,
                    modelName: "Decision 2",
                    detail: "\(auditQuestions.count) quality check\(auditQuestions.count == 1 ? "" : "s")…",
                    resolvedScope: resolvedMode
                ))
                let auditInput = Self.buildFlourGroundingAuditInput(
                    researchDossier: needsDossierInAudit ? stage1Stream.text : "",
                    existingFlours: relevantExisting,
                    candidates: candidatesToAudit
                )

                if let auditResp = try? await evaluateDecisions(
                    input: auditInput,
                    questions: auditQuestions,
                    apiKey: trimmedKey
                ) {
                    usageParts.append(auditResp.usage)
                    var verifiedFlours: [DiscoveredFlourCandidate] = []
                    for (idx, candidate) in candidatesToAudit.enumerated() {
                        if let breadAns = auditResp.noul("bread_\(idx)"),
                           let pBread = breadAns.noul, pBread < 0.45, breadAns.confidence >= 0.65 {
                            skippedNonBread += 1
                            continue
                        }

                        if let dupAns = auditResp.noul("dup_\(idx)"),
                           let pDup = dupAns.noul, pDup >= 0.65, dupAns.confidence >= 0.65 {
                            skippedExisting += 1
                            continue
                        }

                        var stripW = false
                        if let wAns = auditResp.noul("w_contradicted_\(idx)"),
                           let pContradicted = wAns.noul, pContradicted >= 0.75, wAns.confidence >= 0.75 {
                            stripW = true
                            strippedSpecCount += 1
                        }

                        var stripCls = false
                        if let clsAns = auditResp.noul("cls_\(idx)"),
                           let pCls = clsAns.noul, pCls < 0.30, clsAns.confidence >= 0.80 {
                            stripCls = true
                            strippedSpecCount += 1
                        }

                        if stripW || stripCls {
                            verifiedFlours.append(candidate.strippingUngroundedSpecs(
                                stripWValue: stripW,
                                stripPLRatio: false,
                                stripClassification: stripCls
                            ))
                        } else {
                            verifiedFlours.append(candidate)
                        }
                    }

                    if deduplicatedFlours.count > candidatesToAudit.count {
                        verifiedFlours.append(contentsOf: deduplicatedFlours.dropFirst(candidatesToAudit.count))
                    }
                    deduplicatedFlours = verifiedFlours

                    let auditDetail = strippedSpecCount > 0
                        ? "\(auditQuestions.count) checks · \(strippedSpecCount) filtered"
                        : "\(auditQuestions.count) checks passed"
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Grounding Audit",
                        modelName: "Gemini Decision 2",
                        modelCode: GeminiSpecializedModel.decision2,
                        detail: strippedSpecCount > 0
                            ? "\(auditQuestions.count) checks · \(strippedSpecCount) ungrounded stripped"
                            : "\(auditQuestions.count) checks passed",
                        usage: auditResp.usage
                    ))
                    onStageEvent?(FlourWebSearchStageEvent(
                        stage: .groundingAudit,
                        status: .completed,
                        modelName: "Decision 2",
                        detail: auditDetail,
                        resolvedScope: resolvedMode
                    ))
                } else {
                    onStageEvent?(FlourWebSearchStageEvent(
                        stage: .groundingAudit,
                        status: .completed,
                        modelName: "Decision 2",
                        detail: "Verified locally",
                        resolvedScope: resolvedMode
                    ))
                }
            } else {
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .groundingAudit,
                    status: .skipped,
                    modelName: "Decision 2",
                    detail: "Verified locally",
                    resolvedScope: resolvedMode
                ))
            }
        } else {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .groundingAudit,
                status: .skipped,
                modelName: "Decision 2",
                detail: deduplicatedFlours.isEmpty ? "No candidates" : "Skipped",
                resolvedScope: resolvedMode
            ))
        }

        let maxCount = FlourWebSearchPromptBuilder.maxNewFloursPerSearch
        let truncatedOverflow = max(0, deduplicatedFlours.count - maxCount)
        let cappedFlours = Array(deduplicatedFlours.prefix(maxCount)).map { candidate -> DiscoveredFlourCandidate in
            let groundedURL = FlourWebSearchPromptBuilder.resolveGroundedSourceURL(
                for: candidate,
                citations: combinedCitations
            )
            return candidate.withSourceURL(groundedURL)
        }
        let hasMore = (resolvedMode != .singleFlour) && (decoded.hasMoreNewFlours || truncatedOverflow > 0)
        let additionalCount: Int? = {
            guard hasMore else { return nil }
            let combined = (decoded.additionalNewFloursCount ?? 0) + truncatedOverflow
            return combined > 0 ? combined : nil
        }()

        let elapsed = Date().timeIntervalSince(startTime)
        let combinedThoughts = (directStructuredStream != nil
            ? [stage1Stream.thoughtSummary]
            : [stage1Stream.thoughtSummary, stage2Stream.thoughtSummary])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n---\n\n")

        let primaryModel = (directStructuredStream != nil) ? stage1Config.model : stage2Config.model

        return FlourWebSearchResult(
            interactionId: stage2Stream.interactionId.isEmpty ? stage1Stream.interactionId : stage2Stream.interactionId,
            model: primaryModel,
            query: trimmedQuery,
            resolvedMode: resolvedMode,
            summary: decoded.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            flours: cappedFlours,
            skippedExistingCount: skippedExisting,
            skippedNonBreadCount: skippedNonBread,
            hasMoreNewFlours: hasMore,
            additionalNewFloursCount: additionalCount,
            searchQueries: allSearchQueries,
            fetchedURLs: stage1Stream.fetchedURLs,
            citations: combinedCitations,
            thoughtSummary: combinedThoughts.isEmpty ? nil : combinedThoughts,
            usage: AuditUsageStats.combining(usageParts),
            elapsedSeconds: elapsed,
            modelTrace: WorkflowModelTrace(stages: stages),
            strippedUngroundedSpecCount: strippedSpecCount
        )
    }

    // MARK: - Two-Phase Interactive Mill / Brand Lineup Workflow (Scope -> Catalog -> User Selection -> Targeted Deep Research)

    /// Output of Stage 0 scope classification (`.singleFlour` vs `.millLineup`).
    public struct FlourSearchScopeClassification: Equatable, Sendable {
        public let resolvedMode: FlourSearchMode
        public let stageTrace: WorkflowStageTrace?
        public let usage: AuditUsageStats?

        public init(
            resolvedMode: FlourSearchMode,
            stageTrace: WorkflowStageTrace? = nil,
            usage: AuditUsageStats? = nil
        ) {
            self.resolvedMode = resolvedMode
            self.stageTrace = stageTrace
            self.usage = usage
        }
    }

    /// Stage 0: Resolves `.auto` queries into `.singleFlour` vs `.millLineup` using zero-token local heuristics
    /// first and falling back to `gemini-decision-2` only when genuinely ambiguous.
    public func classifyFlourSearchScope(
        query: String,
        mode: FlourSearchMode,
        routingMode: AIModelRoutingMode = .bestFit,
        apiKey: String,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onStageEvent: (@Sendable (FlourWebSearchStageEvent) -> Void)? = nil
    ) async throws -> FlourSearchScopeClassification {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }
        guard mode == .auto else {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .scopeClassification,
                status: .skipped,
                modelName: "Manual",
                detail: mode.rawValue,
                resolvedScope: mode
            ))
            return FlourSearchScopeClassification(resolvedMode: mode)
        }

        if let localScope = FlourWebSearchPromptBuilder.classifyScopeLocally(trimmedQuery) {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .scopeClassification,
                status: .completed,
                modelName: "Local",
                detail: localScope.rawValue,
                resolvedScope: localScope
            ))
            return FlourSearchScopeClassification(resolvedMode: localScope)
        }

        guard routingMode.usesDecisionsAPI else {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .scopeClassification,
                status: .skipped,
                modelName: "Auto",
                detail: FlourSearchMode.millLineup.rawValue,
                resolvedScope: .millLineup
            ))
            return FlourSearchScopeClassification(resolvedMode: .millLineup)
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        onStageUpdate?("Classifying search scope…")
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .scopeClassification,
            status: .active,
            modelName: "Decision 2",
            detail: "Detecting single flour vs. mill lineup…"
        ))

        let scopeQuestions: [String: GeminiDecisionQuestion] = [
            "search_scope": .choice(
                instructions: "Is this query asking for ONE specific flour product or a mill/brand lineup?",
                criteria: [
                    "single_flour": "One specific flour product or type code.",
                    "mill_lineup": "A mill/brand broadly or multiple flours."
                ]
            )
        ]

        var resolvedMode: FlourSearchMode = .millLineup
        var trace: WorkflowStageTrace? = nil
        var usage: AuditUsageStats? = nil

        if let scopeResp = try? await evaluateDecisions(input: trimmedQuery, questions: scopeQuestions, apiKey: trimmedKey) {
            usage = scopeResp.usage
            if let ans = scopeResp.choice("search_scope"), ans.confidence >= 0.60 {
                if ans.choice == "single_flour" {
                    resolvedMode = .singleFlour
                } else if ans.choice == "mill_lineup" {
                    resolvedMode = .millLineup
                }
            }
            trace = WorkflowStageTrace(
                stageLabel: "Scope",
                modelName: "Gemini Decision 2",
                modelCode: GeminiSpecializedModel.decision2,
                detail: resolvedMode.rawValue,
                usage: scopeResp.usage
            )
        }

        onStageEvent?(FlourWebSearchStageEvent(
            stage: .scopeClassification,
            status: .completed,
            modelName: "Decision 2",
            detail: resolvedMode.rawValue,
            resolvedScope: resolvedMode
        ))
        return FlourSearchScopeClassification(resolvedMode: resolvedMode, stageTrace: trace, usage: usage)
    }

    /// Phase A of the Two-Phase Mill / Brand Lineup workflow:
    /// Performs a single lightweight search + selective catalog URL Context scan to discover the COMPLETE
    /// list of bread-baking flour names offered by the mill/brand, before deep spec research runs.
    public func discoverMillLineupCatalog(
        query: String,
        existingBrandHint: String? = nil,
        existingCountryHint: String? = nil,
        excludingCatalogNames: [String] = [],
        routingMode: AIModelRoutingMode = .bestFit,
        apiKey: String,
        priorScopeStageTrace: WorkflowStageTrace? = nil,
        priorScopeUsage: AuditUsageStats? = nil,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onStageEvent: (@Sendable (FlourWebSearchStageEvent) -> Void)? = nil,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onFetchedURLs: (@Sendable ([String]) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil
    ) async throws -> MillLineupCatalogResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let startTime = Date()
        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []
        if let priorScopeStageTrace { stages.append(priorScopeStageTrace) }
        if let priorScopeUsage { usageParts.append(priorScopeUsage) }

        let catalogConfig = ModelRoutingPlan.flourLineupCatalogDiscovery(mode: routingMode)
        let wantThoughts = onThoughtDelta != nil

        onStageUpdate?(excludingCatalogNames.isEmpty
            ? "Scanning mill bread-flour lineup with \(catalogConfig.model.displayName)…"
            : "Scanning for additional flour names with \(catalogConfig.model.displayName)…")
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .catalogDiscovery,
            status: .active,
            modelName: catalogConfig.model.displayName,
            detail: "Discovering bread-flour lineup…",
            resolvedScope: .millLineup
        ))

        let userPrompt = FlourWebSearchPromptBuilder.buildCatalogDiscoveryUserPrompt(
            query: trimmedQuery,
            existingBrandHint: existingBrandHint,
            existingCountryHint: existingCountryHint,
            excludingCatalogNames: excludingCatalogNames
        )

        let primaryBody = Self.makeFlourWebSearchRequestBody(
            model: catalogConfig.model,
            systemInstruction: FlourWebSearchPromptBuilder.catalogDiscoverySystemInstruction,
            userPrompt: userPrompt,
            includeStructuredSchema: true,
            responseSchema: MillLineupCatalogResponse.jsonSchema,
            includeURLContext: true,
            thinkingLevel: catalogConfig.thinkingLevel,
            store: false,
            includeThinkingSummaries: wantThoughts,
            maxOutputTokens: 16_384
        )

        let streamed: StreamAccumulator
        do {
            streamed = try await performStreamingInteraction(
                body: primaryBody,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onFetchedURLs: onFetchedURLs,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: nil
            )
        } catch let error where Self.isRecitationOrCopyrightError(error) {
            onStageUpdate?("Retrying lineup scan with bare product names…")
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .catalogDiscovery,
                status: .active,
                modelName: catalogConfig.model.displayName,
                detail: "Google Search (names-only retry)",
                resolvedScope: .millLineup
            ))
            let retryPrompt = userPrompt + "\n\nIMPORTANT: List ONLY bare product names, official type codes, grain type, organic boolean, and source URL. Do NOT quote or copy any webpage descriptions."
            let retryBody = Self.makeFlourWebSearchRequestBody(
                model: catalogConfig.model,
                systemInstruction: FlourWebSearchPromptBuilder.catalogDiscoverySystemInstruction,
                userPrompt: retryPrompt,
                includeStructuredSchema: true,
                responseSchema: MillLineupCatalogResponse.jsonSchema,
                includeURLContext: false,
                thinkingLevel: catalogConfig.thinkingLevel,
                store: false,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: 16_384
            )
            streamed = try await performStreamingInteraction(
                body: retryBody,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onFetchedURLs: onFetchedURLs,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: nil
            )
        } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
            where Self.isSchemaWithToolsRejectedError(message) || message.lowercased().contains("url_context") {
            let allowURL = !message.lowercased().contains("url_context")
            let allowSchema = !Self.isSchemaWithToolsRejectedError(message)
            let fallbackPrompt = allowSchema
                ? userPrompt
                : userPrompt + "\n\n" + FlourWebSearchPromptBuilder.catalogJsonFallbackReminder
            let fallbackBody = Self.makeFlourWebSearchRequestBody(
                model: catalogConfig.model,
                systemInstruction: FlourWebSearchPromptBuilder.catalogDiscoverySystemInstruction,
                userPrompt: fallbackPrompt,
                includeStructuredSchema: allowSchema,
                responseSchema: MillLineupCatalogResponse.jsonSchema,
                includeURLContext: allowURL,
                thinkingLevel: catalogConfig.thinkingLevel,
                store: false,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: 16_384
            )
            streamed = try await performStreamingInteraction(
                body: fallbackBody,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onFetchedURLs: onFetchedURLs,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: nil
            )
        }

        usageParts.append(streamed.usage)

        let rawJSON = Self.cleanJSONOutput(streamed.text)
        guard !rawJSON.isEmpty, let jsonData = rawJSON.data(using: .utf8) else {
            throw GeminiAPIError.emptyResponse
        }

        let decoded: MillLineupCatalogResponse
        do {
            decoded = try JSONDecoder().decode(MillLineupCatalogResponse.self, from: jsonData)
        } catch {
            throw GeminiAPIError.decodingFailed(error.localizedDescription)
        }

        let resolvedMillName = decoded.millName.isEmpty
            ? (existingBrandHint?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? existingBrandHint! : trimmedQuery)
            : decoded.millName
        let resolvedCountry = decoded.country.isEmpty
            ? (existingCountryHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Europe")
            : decoded.country

        // Deterministic zero-token post-processing: filter invalid & non-bread items, deduplicate variants
        var breadEntries: [DiscoveredCatalogFlour] = []
        var skippedNonBread = 0
        for rawEntry in decoded.flours {
            let entry = rawEntry.withBrand(resolvedMillName)
            guard !entry.name.isEmpty else { continue }
            if FlourWebSearchPromptBuilder.isClearlyNonBreadCatalogFlour(entry) {
                skippedNonBread += 1
                continue
            }
            breadEntries.append(entry)
        }
        let deduplicated = FlourWebSearchPromptBuilder.deduplicateCatalogFlours(breadEntries)

        var combinedCitations = streamed.citations
        for url in streamed.fetchedURLs where !combinedCitations.contains(where: { $0.url == url }) {
            let host = URL(string: url)?.host ?? url
            combinedCitations.append(WebCitation(title: host, url: url))
        }

        let detailText = "\(deduplicated.count) flour\(deduplicated.count == 1 ? "" : "s") found"
        stages.append(WorkflowStageTrace(
            stageLabel: excludingCatalogNames.isEmpty ? "Lineup Catalog" : "Lineup Scan (+More)",
            modelName: catalogConfig.model.displayName,
            modelCode: catalogConfig.model.rawValue,
            detail: streamed.fetchedURLs.isEmpty
                ? "\(detailText) · Google Search"
                : "\(detailText) · Search + \(streamed.fetchedURLs.count) URL\(streamed.fetchedURLs.count == 1 ? "" : "s")",
            usage: streamed.usage
        ))
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .catalogDiscovery,
            status: .completed,
            modelName: catalogConfig.model.displayName,
            detail: detailText,
            resolvedScope: .millLineup
        ))

        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        return MillLineupCatalogResult(
            interactionId: streamed.interactionId,
            model: catalogConfig.model,
            query: trimmedQuery,
            millName: resolvedMillName,
            country: resolvedCountry,
            summary: decoded.summary,
            flours: deduplicated,
            skippedNonBreadCount: skippedNonBread,
            hasMoreInCatalog: decoded.hasMoreInCatalog,
            searchQueries: streamed.searchQueries,
            fetchedURLs: streamed.fetchedURLs,
            citations: combinedCitations,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: AuditUsageStats.combining(usageParts),
            elapsedSeconds: Date().timeIntervalSince(startTime),
            modelTrace: WorkflowModelTrace(stages: stages)
        )
    }

    /// Phase C of the Two-Phase Mill / Brand Lineup workflow:
    /// Performs targeted deep technical research, verification, and Decision 2 grounding audit
    /// EXCLUSIVELY on the user's selected catalog flours.
    /// Automatically chunks selections larger than 12 into sequential batches of at most 12 flours,
    /// using the 1-call Direct Fast Path whenever a batch contains a single flour.
    public func researchSelectedLineupFloursWithBestFit(
        originalQuery: String,
        millName: String,
        countryHint: String? = nil,
        selectedFlours: [DiscoveredCatalogFlour],
        existingFlours: [FlourProfile] = [],
        routingMode: AIModelRoutingMode = .bestFit,
        apiKey: String,
        onBatchProgress: (@Sendable (_ batchIndex: Int, _ batchCount: Int, _ batchSize: Int) -> Void)? = nil,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onStageEvent: (@Sendable (FlourWebSearchStageEvent) -> Void)? = nil,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onFetchedURLs: (@Sendable ([String]) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onGeneratingOutput: (@Sendable () -> Void)? = nil
    ) async throws -> FlourWebSearchResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }
        guard !selectedFlours.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let startTime = Date()
        let maxBatchSize = FlourWebSearchPromptBuilder.maxFloursPerDeepBatch
        let batches: [[DiscoveredCatalogFlour]] = stride(from: 0, to: selectedFlours.count, by: maxBatchSize).map { idx in
            Array(selectedFlours[idx..<min(idx + maxBatchSize, selectedFlours.count)])
        }

        if batches.count == 1 {
            onBatchProgress?(1, 1, batches[0].count)
            return try await researchSelectedLineupBatchWithBestFit(
                originalQuery: originalQuery,
                millName: millName,
                countryHint: countryHint,
                batch: batches[0],
                batchIndex: 1,
                batchCount: 1,
                existingFlours: existingFlours,
                routingMode: routingMode,
                apiKey: trimmedKey,
                onStageUpdate: onStageUpdate,
                onStageEvent: onStageEvent,
                onSearchQueries: onSearchQueries,
                onFetchedURLs: onFetchedURLs,
                onThoughtDelta: onThoughtDelta,
                onGeneratingOutput: onGeneratingOutput
            )
        }

        // Automatic sequential batching for >12 selected flours
        var aggregatedFlours: [DiscoveredFlourCandidate] = []
        var aggregatedQueries: [String] = []
        var aggregatedFetchedURLs: [String] = []
        var aggregatedCitations: [WebCitation] = []
        var aggregatedThoughts: [String] = []
        var aggregatedUsage: [AuditUsageStats?] = []
        var aggregatedStages: [WorkflowStageTrace] = []
        var aggregatedSummaries: [String] = []
        var aggregatedUnmatched: [String] = []
        var aggregatedPotentialDupIDs: Set<String> = []
        var totalStrippedSpecs = 0
        var lastInteractionId = ""
        var primaryModel: GeminiAuditModel = ModelRoutingPlan.flourWebSearchResearch(mode: routingMode, resolvedScope: .millLineup).model

        for (offset, batch) in batches.enumerated() {
            try Task.checkCancellation()
            let batchIndex = offset + 1
            onBatchProgress?(batchIndex, batches.count, batch.count)

            let batchResult = try await researchSelectedLineupBatchWithBestFit(
                originalQuery: originalQuery,
                millName: millName,
                countryHint: countryHint,
                batch: batch,
                batchIndex: batchIndex,
                batchCount: batches.count,
                existingFlours: existingFlours,
                routingMode: routingMode,
                apiKey: trimmedKey,
                onStageUpdate: onStageUpdate,
                onStageEvent: onStageEvent,
                onSearchQueries: onSearchQueries,
                onFetchedURLs: onFetchedURLs,
                onThoughtDelta: onThoughtDelta,
                onGeneratingOutput: onGeneratingOutput
            )

            if !batchResult.interactionId.isEmpty { lastInteractionId = batchResult.interactionId }
            primaryModel = batchResult.model
            aggregatedUsage.append(batchResult.usage)
            totalStrippedSpecs += batchResult.strippedUngroundedSpecCount
            if !batchResult.summary.isEmpty { aggregatedSummaries.append(batchResult.summary) }
            if let thought = batchResult.thoughtSummary, !thought.isEmpty {
                aggregatedThoughts.append("Batch \(batchIndex)/\(batches.count):\n\(thought)")
            }
            for q in batchResult.searchQueries where !aggregatedQueries.contains(q) {
                aggregatedQueries.append(q)
            }
            for u in batchResult.fetchedURLs where !aggregatedFetchedURLs.contains(u) {
                aggregatedFetchedURLs.append(u)
            }
            for c in batchResult.citations where !aggregatedCitations.contains(where: { $0.url == c.url }) {
                aggregatedCitations.append(c)
            }
            for name in batchResult.unmatchedSelectedNames where !aggregatedUnmatched.contains(name) {
                aggregatedUnmatched.append(name)
            }
            for stage in batchResult.modelTrace.stages {
                aggregatedStages.append(WorkflowStageTrace(
                    stageLabel: "Batch \(batchIndex)/\(batches.count) · \(stage.stageLabel)",
                    modelName: stage.modelName,
                    modelCode: stage.modelCode,
                    detail: stage.detail,
                    usage: stage.usage
                ))
            }
            for candidate in batchResult.flours {
                let duplicateAcrossBatches = aggregatedFlours.contains { prior in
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
                if !duplicateAcrossBatches {
                    aggregatedFlours.append(candidate)
                    if batchResult.potentialDuplicateCandidateIDs.contains(candidate.id) {
                        aggregatedPotentialDupIDs.insert(candidate.id)
                    }
                }
            }
        }

        let mergedSummary: String = {
            if aggregatedSummaries.count == 1 { return aggregatedSummaries[0] }
            let millLabel = millName.isEmpty ? originalQuery : millName
            return "Researched \(aggregatedFlours.count) of \(selectedFlours.count) selected flours from \(millLabel) across \(batches.count) sequential batches."
        }()
        let combinedThought = aggregatedThoughts.joined(separator: "\n\n---\n\n")

        return FlourWebSearchResult(
            interactionId: lastInteractionId,
            model: primaryModel,
            query: originalQuery.trimmingCharacters(in: .whitespacesAndNewlines),
            resolvedMode: .millLineup,
            summary: mergedSummary,
            flours: aggregatedFlours,
            skippedExistingCount: 0,
            skippedNonBreadCount: 0,
            hasMoreNewFlours: false,
            additionalNewFloursCount: nil,
            searchQueries: aggregatedQueries,
            fetchedURLs: aggregatedFetchedURLs,
            citations: aggregatedCitations,
            thoughtSummary: combinedThought.isEmpty ? nil : combinedThought,
            usage: AuditUsageStats.combining(aggregatedUsage),
            elapsedSeconds: Date().timeIntervalSince(startTime),
            modelTrace: WorkflowModelTrace(stages: aggregatedStages),
            strippedUngroundedSpecCount: totalStrippedSpecs,
            wasUserSelectedSubset: true,
            unmatchedSelectedNames: aggregatedUnmatched,
            potentialDuplicateCandidateIDs: aggregatedPotentialDupIDs
        )
    }

    /// Executes targeted deep research + verification + Decision 2 grounding audit for a single batch of 1..12 selected flours.
    private func researchSelectedLineupBatchWithBestFit(
        originalQuery: String,
        millName: String,
        countryHint: String?,
        batch: [DiscoveredCatalogFlour],
        batchIndex: Int,
        batchCount: Int,
        existingFlours: [FlourProfile],
        routingMode: AIModelRoutingMode,
        apiKey: String,
        onStageUpdate: (@Sendable (String) -> Void)?,
        onStageEvent: (@Sendable (FlourWebSearchStageEvent) -> Void)?,
        onSearchQueries: (@Sendable ([String]) -> Void)?,
        onFetchedURLs: (@Sendable ([String]) -> Void)?,
        onThoughtDelta: (@Sendable (String) -> Void)?,
        onGeneratingOutput: (@Sendable () -> Void)?
    ) async throws -> FlourWebSearchResult {
        let startTime = Date()
        let batchPrefix = batchCount > 1 ? "Batch \(batchIndex)/\(batchCount): " : ""
        let isSingleSelection = (batch.count == 1)
        let effectiveScope: FlourSearchMode = isSingleSelection ? .singleFlour : .millLineup

        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []

        // Stage 3: Targeted Deep Web Research
        let stage1Config = ModelRoutingPlan.flourWebSearchResearch(mode: routingMode, resolvedScope: effectiveScope)
        onStageUpdate?("\(batchPrefix)Researching \(batch.count) selected flour\(batch.count == 1 ? "" : "s") with \(stage1Config.model.displayName)…")
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .webResearch,
            status: .active,
            modelName: stage1Config.model.displayName,
            detail: isSingleSelection ? "\(batchPrefix)Direct Search + URL JSON" : "\(batchPrefix)\(batch.count) selected flours",
            resolvedScope: .millLineup
        ))

        let stage1Stream: StreamAccumulator
        var stage1UsedURLContext = true
        var directStructuredStream: StreamAccumulator? = nil
        let wantStage1Thoughts = onThoughtDelta != nil

        if isSingleSelection, let single = batch.first {
            // Fast path when 1 flour is selected: 1-call Direct Search + URL Context + JSON Schema
            let directPrompt = FlourWebSearchPromptBuilder.buildTargetedSingleFlourUserPrompt(
                selected: single,
                millName: millName,
                countryHint: countryHint
            )
            let directBody = Self.makeFlourWebSearchRequestBody(
                model: stage1Config.model,
                systemInstruction: FlourWebSearchPromptBuilder.singleFlourSystemInstruction,
                userPrompt: directPrompt,
                includeStructuredSchema: true,
                includeURLContext: true,
                thinkingLevel: stage1Config.thinkingLevel,
                store: false,
                includeThinkingSummaries: wantStage1Thoughts
            )
            do {
                let singleStream = try await performStreamingInteraction(
                    body: directBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: onGeneratingOutput,
                    onTextDelta: nil
                )
                stage1Stream = singleStream
                let candidateRaw = Self.cleanJSONOutput(singleStream.text)
                if let data = candidateRaw.data(using: .utf8),
                   (try? JSONDecoder().decode(FlourWebSearchResponse.self, from: data)) != nil {
                    directStructuredStream = singleStream
                }
            } catch let error where Self.isRecitationOrCopyrightError(error) {
                stage1UsedURLContext = false
                onStageUpdate?("\(batchPrefix)Retrying search with concise fact-only summary…")
                let retryBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.singleFlourSystemInstruction,
                    userPrompt: directPrompt + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder,
                    includeStructuredSchema: true,
                    includeURLContext: false,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false,
                    includeThinkingSummaries: wantStage1Thoughts
                )
                let retryStream = try await performStreamingInteraction(
                    body: retryBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: onGeneratingOutput,
                    onTextDelta: nil
                )
                stage1Stream = retryStream
                let candidateRaw = Self.cleanJSONOutput(retryStream.text)
                if let data = candidateRaw.data(using: .utf8),
                   (try? JSONDecoder().decode(FlourWebSearchResponse.self, from: data)) != nil {
                    directStructuredStream = retryStream
                }
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where Self.isSchemaWithToolsRejectedError(message) || message.lowercased().contains("url_context") {
                let allowURL = !message.lowercased().contains("url_context")
                stage1UsedURLContext = allowURL
                let fallbackResearchPrompt = FlourWebSearchPromptBuilder.buildTargetedResearchUserPrompt(
                    originalQuery: originalQuery,
                    millName: millName,
                    countryHint: countryHint,
                    selectedFlours: batch
                )
                let fallbackBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.targetedResearchSystemInstruction(urlBudget: 2),
                    userPrompt: fallbackResearchPrompt,
                    includeStructuredSchema: false,
                    includeURLContext: allowURL,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false,
                    includeThinkingSummaries: wantStage1Thoughts,
                    maxOutputTokens: 12_288
                )
                stage1Stream = try await performStreamingInteraction(
                    body: fallbackBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            }
        } else {
            let urlBudget = min(5, max(2, batch.count))
            let researchSystem = FlourWebSearchPromptBuilder.targetedResearchSystemInstruction(urlBudget: urlBudget)
            let researchPrompt = FlourWebSearchPromptBuilder.buildTargetedResearchUserPrompt(
                originalQuery: originalQuery,
                millName: millName,
                countryHint: countryHint,
                selectedFlours: batch
            )
            let researchBody = Self.makeFlourWebSearchRequestBody(
                model: stage1Config.model,
                systemInstruction: researchSystem,
                userPrompt: researchPrompt,
                includeStructuredSchema: false,
                includeURLContext: true,
                thinkingLevel: stage1Config.thinkingLevel,
                store: false,
                includeThinkingSummaries: wantStage1Thoughts,
                maxOutputTokens: 12_288
            )
            do {
                stage1Stream = try await performStreamingInteraction(
                    body: researchBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            } catch let error where Self.isRecitationOrCopyrightError(error) {
                stage1UsedURLContext = false
                onStageUpdate?("\(batchPrefix)Retrying search with concise fact-only summary…")
                let retryPrompt = researchPrompt + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder
                let retryBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: researchSystem,
                    userPrompt: retryPrompt,
                    includeStructuredSchema: false,
                    includeURLContext: false,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false
                )
                do {
                    stage1Stream = try await performStreamingInteraction(
                        body: retryBody,
                        apiKey: apiKey,
                        onSearchQueries: onSearchQueries,
                        onFetchedURLs: onFetchedURLs,
                        onThoughtDelta: onThoughtDelta,
                        onFirstTextDelta: nil,
                        onTextDelta: nil
                    )
                } catch let retryError where Self.isRecitationOrCopyrightError(retryError) {
                    let directPrompt = FlourWebSearchPromptBuilder.buildTargetedVerificationPrompt(
                        originalQuery: originalQuery,
                        millName: millName,
                        selectedFlours: batch,
                        inlineResearchDossier: nil
                    ) + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder
                    let directBody = Self.makeFlourWebSearchRequestBody(
                        model: stage1Config.model,
                        systemInstruction: FlourWebSearchPromptBuilder.targetedVerificationSystemInstruction,
                        userPrompt: directPrompt,
                        includeStructuredSchema: true,
                        includeURLContext: false,
                        thinkingLevel: stage1Config.thinkingLevel,
                        store: false
                    )
                    let fallbackStream = try await performStreamingInteraction(
                        body: directBody,
                        apiKey: apiKey,
                        onSearchQueries: onSearchQueries,
                        onFetchedURLs: onFetchedURLs,
                        onThoughtDelta: onThoughtDelta,
                        onFirstTextDelta: onGeneratingOutput,
                        onTextDelta: nil
                    )
                    stage1Stream = fallbackStream
                    directStructuredStream = fallbackStream
                }
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where message.lowercased().contains("url_context") {
                stage1UsedURLContext = false
                let fallbackBody = Self.makeFlourWebSearchRequestBody(
                    model: stage1Config.model,
                    systemInstruction: researchSystem,
                    userPrompt: researchPrompt,
                    includeStructuredSchema: false,
                    includeURLContext: false,
                    thinkingLevel: stage1Config.thinkingLevel,
                    store: false
                )
                stage1Stream = try await performStreamingInteraction(
                    body: fallbackBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onFetchedURLs: onFetchedURLs,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            }
        }

        usageParts.append(stage1Stream.usage)
        let stage1SummaryDetail: String = {
            let qCount = stage1Stream.searchQueries.count
            let uCount = stage1Stream.fetchedURLs.count
            if qCount > 0 && uCount > 0 {
                return "\(qCount) search\(qCount == 1 ? "" : "es") · \(uCount) page\(uCount == 1 ? "" : "s")"
            } else if uCount > 0 {
                return "\(uCount) page\(uCount == 1 ? "" : "s") read"
            } else if qCount > 0 {
                return "\(qCount) search\(qCount == 1 ? "" : "es")"
            }
            return "Research complete"
        }()
        stages.append(WorkflowStageTrace(
            stageLabel: directStructuredStream != nil ? "Direct Research & JSON" : "Deep Research",
            modelName: stage1Config.model.displayName,
            modelCode: stage1Config.model.rawValue,
            detail: stage1Stream.fetchedURLs.isEmpty
                ? "\(batch.count) selected · Google Search"
                : "\(batch.count) selected · Search + \(stage1Stream.fetchedURLs.count) URL\(stage1Stream.fetchedURLs.count == 1 ? "" : "s")",
            usage: stage1Stream.usage
        ))
        onStageEvent?(FlourWebSearchStageEvent(
            stage: .webResearch,
            status: .completed,
            modelName: stage1Config.model.displayName,
            detail: stage1SummaryDetail,
            resolvedScope: .millLineup
        ))

        var combinedCitations = stage1Stream.citations
        for url in stage1Stream.fetchedURLs where !combinedCitations.contains(where: { $0.url == url }) {
            let host = URL(string: url)?.host ?? url
            combinedCitations.append(WebCitation(title: host, url: url))
        }

        // Stage 4: Stateless Verification & Strict JSON Structuring
        let needsFollowUpSearch = (directStructuredStream == nil) && FlourWebSearchPromptBuilder.dossierNeedsFollowUpSearch(
            stage1Stream.text,
            resolvedMode: effectiveScope
        )
        let stage2Config = ModelRoutingPlan.flourWebSearchVerification(
            mode: routingMode,
            resolvedScope: effectiveScope,
            needsFollowUpSearch: needsFollowUpSearch
        )
        let stage2Stream: StreamAccumulator
        if let directStream = directStructuredStream {
            stage2Stream = directStream
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .verifyAndStructure,
                status: .skipped,
                modelName: stage1Config.model.displayName,
                detail: "Direct JSON",
                resolvedScope: .millLineup
            ))
        } else {
            onGeneratingOutput?()
            onStageUpdate?("\(batchPrefix)Verifying specs & structuring JSON with \(stage2Config.model.displayName)…")
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .verifyAndStructure,
                status: .active,
                modelName: stage2Config.model.displayName,
                detail: needsFollowUpSearch ? "Verifying & searching gaps…" : "Structuring specs (lean)…",
                resolvedScope: .millLineup
            ))

            let inlinePrompt = FlourWebSearchPromptBuilder.buildTargetedVerificationPrompt(
                originalQuery: originalQuery,
                millName: millName,
                selectedFlours: batch,
                inlineResearchDossier: stage1Stream.text,
                citations: combinedCitations
            ) + (stage1UsedURLContext ? "" : "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder)

            let statelessBody = Self.makeFlourVerificationRequestBody(
                model: stage2Config.model,
                thinkingLevel: stage2Config.thinkingLevel,
                previousInteractionId: nil,
                systemInstruction: FlourWebSearchPromptBuilder.targetedVerificationSystemInstruction,
                userPrompt: inlinePrompt,
                enableGoogleSearch: needsFollowUpSearch
            )

            do {
                stage2Stream = try await performStreamingInteraction(
                    body: statelessBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where needsFollowUpSearch && Self.isSchemaWithToolsRejectedError(message) {
                let noToolsBody = Self.makeFlourVerificationRequestBody(
                    model: stage2Config.model,
                    thinkingLevel: stage2Config.thinkingLevel,
                    previousInteractionId: nil,
                    systemInstruction: FlourWebSearchPromptBuilder.targetedVerificationSystemInstruction,
                    userPrompt: inlinePrompt,
                    enableGoogleSearch: false
                )
                stage2Stream = try await performStreamingInteraction(
                    body: noToolsBody,
                    apiKey: apiKey,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            } catch let error where Self.isRecitationOrCopyrightError(error) {
                onStageUpdate?("\(batchPrefix)Retrying verification with anti-recitation summary…")
                let directBody = Self.makeFlourWebSearchRequestBody(
                    model: stage2Config.model,
                    systemInstruction: FlourWebSearchPromptBuilder.targetedVerificationSystemInstruction,
                    userPrompt: inlinePrompt + "\n\n" + FlourWebSearchPromptBuilder.antiRecitationReminder,
                    includeStructuredSchema: true,
                    includeURLContext: false,
                    thinkingLevel: stage2Config.thinkingLevel,
                    store: false
                )
                stage2Stream = try await performStreamingInteraction(
                    body: directBody,
                    apiKey: apiKey,
                    onSearchQueries: onSearchQueries,
                    onThoughtDelta: nil,
                    onFirstTextDelta: nil,
                    onTextDelta: nil
                )
            }
        }

        var allSearchQueries = stage1Stream.searchQueries
        for q in stage2Stream.searchQueries where !allSearchQueries.contains(q) {
            allSearchQueries.append(q)
        }
        for cite in stage2Stream.citations where !combinedCitations.contains(where: { $0.url == cite.url }) {
            combinedCitations.append(cite)
        }

        if directStructuredStream == nil {
            usageParts.append(stage2Stream.usage)
            stages.append(WorkflowStageTrace(
                stageLabel: "Verify & Structure",
                modelName: stage2Config.model.displayName,
                modelCode: stage2Config.model.rawValue,
                detail: "thinking: \(stage2Config.thinkingLevel)",
                usage: stage2Stream.usage
            ))
        }

        let rawJSON = Self.cleanJSONOutput(stage2Stream.text)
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

        if directStructuredStream == nil {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .verifyAndStructure,
                status: .completed,
                modelName: stage2Config.model.displayName,
                detail: "\(validFlours.count) flour\(validFlours.count == 1 ? "" : "s") parsed",
                resolvedScope: .millLineup
            ))
        }

        // Deterministic local post-pass: strip unmeasurable W, dedup within batch, filter unsolicited extras
        var deduplicatedFlours: [DiscoveredFlourCandidate] = []
        var strippedSpecCount = 0

        for rawCandidate in validFlours {
            var candidate = rawCandidate
            if candidate.wValue != nil && FlourWebSearchPromptBuilder.hasUnmeasurableWValue(candidate) {
                candidate = candidate.strippingUngroundedSpecs(stripWValue: true, stripPLRatio: true, stripClassification: false)
                strippedSpecCount += 1
            }

            let duplicateInBatch = deduplicatedFlours.contains { prior in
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
            deduplicatedFlours.append(candidate)
        }

        // Filter out any unsolicited extra flours the model added outside the user's selection
        // (guard: only filter if at least one candidate matched the requested batch)
        let matchedOnly = deduplicatedFlours.filter { candidate in
            batch.contains { FlourWebSearchPromptBuilder.candidateMatchesCatalogSelection(candidate, selected: $0) }
        }
        if !matchedOnly.isEmpty {
            deduplicatedFlours = matchedOnly
        }

        // Track any user-selected flours that the model did not return
        let unmatchedSelectedNames: [String] = batch.compactMap { requested in
            let wasReturned = deduplicatedFlours.contains {
                FlourWebSearchPromptBuilder.candidateMatchesCatalogSelection($0, selected: requested)
            }
            return wasReturned ? nil : requested.name
        }

        // Stage 5: Targeted Grounding Audit via `gemini-decision-2`
        // Skips `bread_idx` (user explicitly selected these flours) and treats `dup_idx` non-destructively!
        var potentialDuplicateIDs: Set<String> = []
        if routingMode.usesDecisionsAPI && !deduplicatedFlours.isEmpty {
            let candidateBrands = deduplicatedFlours.map(\.brand) + (millName.isEmpty ? [] : [millName])
            let relevantExisting = FlourWebSearchPromptBuilder.relevantExistingFlours(
                for: originalQuery,
                candidateBrands: candidateBrands,
                in: existingFlours,
                limit: 150
            )

            var auditQuestions: [String: GeminiDecisionQuestion] = [:]
            var needsDossierInAudit = false

            for (idx, candidate) in deduplicatedFlours.enumerated() {
                if let w = candidate.wValue {
                    needsDossierInAudit = true
                    auditQuestions["w_contradicted_\(idx)"] = .noul(
                        instructions: "Does the research contradict W=\(w) for [\(idx)] '\(candidate.name)' (e.g. states W is unpublished/n/a)?",
                        trueDescription: "Research states W is unpublished/n/a or unmeasurable.",
                        falseDescription: "W=\(w) is consistent with or not contradicted by research."
                    )
                }
                if !candidate.classification.isEmpty {
                    needsDossierInAudit = true
                    auditQuestions["cls_\(idx)"] = .noul(
                        instructions: "Does the mill actually use classification '\(candidate.classification)' for [\(idx)] '\(candidate.name)'?",
                        trueDescription: "Mill/retailer uses this classification.",
                        falseDescription: "Fabricated foreign equivalent not used by the mill."
                    )
                }
                // Check subtle multilingual DB duplicates only for flours NOT already deterministically matched as In-DB
                let alreadyLocallyMatched = FlourWebSearchPromptBuilder.matchesExistingFlour(candidate, in: existingFlours)
                let hasSameBrandExisting = !alreadyLocallyMatched && relevantExisting.contains {
                    FlourWebSearchPromptBuilder.brandsMatch($0.brand, candidate.brand)
                }
                if hasSameBrandExisting {
                    auditQuestions["dup_\(idx)"] = .noul(
                        instructions: "Is [\(idx)] '\(candidate.brand) — \(candidate.name)' the same product as any Existing DB flour?",
                        trueDescription: "Same brand & product despite rewording, T65/Type 65 notation, bio synonym, or subtitle.",
                        falseDescription: "Distinct flour (different grain, type code, sifted vs wholemeal, or organic vs conventional)."
                    )
                }
            }

            if !auditQuestions.isEmpty {
                onStageUpdate?("\(batchPrefix)Auditing spec grounding with Decision 2…")
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .groundingAudit,
                    status: .active,
                    modelName: "Decision 2",
                    detail: "\(auditQuestions.count) quality check\(auditQuestions.count == 1 ? "" : "s")…",
                    resolvedScope: .millLineup
                ))
                let auditInput = Self.buildFlourGroundingAuditInput(
                    researchDossier: needsDossierInAudit ? stage1Stream.text : "",
                    existingFlours: relevantExisting,
                    candidates: deduplicatedFlours
                )

                if let auditResp = try? await evaluateDecisions(
                    input: auditInput,
                    questions: auditQuestions,
                    apiKey: apiKey
                ) {
                    usageParts.append(auditResp.usage)
                    var verifiedFlours: [DiscoveredFlourCandidate] = []
                    for (idx, candidate) in deduplicatedFlours.enumerated() {
                        if let dupAns = auditResp.noul("dup_\(idx)"),
                           let pDup = dupAns.noul, pDup >= 0.65, dupAns.confidence >= 0.65 {
                            potentialDuplicateIDs.insert(candidate.id)
                        }

                        var stripW = false
                        if let wAns = auditResp.noul("w_contradicted_\(idx)"),
                           let pContradicted = wAns.noul, pContradicted >= 0.75, wAns.confidence >= 0.75 {
                            stripW = true
                            strippedSpecCount += 1
                        }

                        var stripCls = false
                        if let clsAns = auditResp.noul("cls_\(idx)"),
                           let pCls = clsAns.noul, pCls < 0.30, clsAns.confidence >= 0.80 {
                            stripCls = true
                            strippedSpecCount += 1
                        }

                        if stripW || stripCls {
                            verifiedFlours.append(candidate.strippingUngroundedSpecs(
                                stripWValue: stripW,
                                stripPLRatio: false,
                                stripClassification: stripCls
                            ))
                        } else {
                            verifiedFlours.append(candidate)
                        }
                    }
                    deduplicatedFlours = verifiedFlours

                    let auditDetail = strippedSpecCount > 0
                        ? "\(auditQuestions.count) checks · \(strippedSpecCount) filtered"
                        : "\(auditQuestions.count) checks passed"
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Grounding Audit",
                        modelName: "Gemini Decision 2",
                        modelCode: GeminiSpecializedModel.decision2,
                        detail: strippedSpecCount > 0
                            ? "\(auditQuestions.count) checks · \(strippedSpecCount) ungrounded stripped"
                            : "\(auditQuestions.count) checks passed",
                        usage: auditResp.usage
                    ))
                    onStageEvent?(FlourWebSearchStageEvent(
                        stage: .groundingAudit,
                        status: .completed,
                        modelName: "Decision 2",
                        detail: auditDetail,
                        resolvedScope: .millLineup
                    ))
                } else {
                    onStageEvent?(FlourWebSearchStageEvent(
                        stage: .groundingAudit,
                        status: .completed,
                        modelName: "Decision 2",
                        detail: "Verified locally",
                        resolvedScope: .millLineup
                    ))
                }
            } else {
                onStageEvent?(FlourWebSearchStageEvent(
                    stage: .groundingAudit,
                    status: .skipped,
                    modelName: "Decision 2",
                    detail: "Verified locally",
                    resolvedScope: .millLineup
                ))
            }
        } else {
            onStageEvent?(FlourWebSearchStageEvent(
                stage: .groundingAudit,
                status: .skipped,
                modelName: "Decision 2",
                detail: deduplicatedFlours.isEmpty ? "No candidates" : "Skipped",
                resolvedScope: .millLineup
            ))
        }

        // Resolve grounded source URL (prefer candidate URL -> Phase A productURL hint -> best citation)
        let finalFlours = deduplicatedFlours.map { candidate -> DiscoveredFlourCandidate in
            let catalogHintURL = batch.first(where: {
                FlourWebSearchPromptBuilder.candidateMatchesCatalogSelection(candidate, selected: $0)
            })?.productURL
            let candidateWithHint = (candidate.sourceURL == nil && catalogHintURL != nil)
                ? candidate.withSourceURL(catalogHintURL)
                : candidate
            let groundedURL = FlourWebSearchPromptBuilder.resolveGroundedSourceURL(
                for: candidateWithHint,
                citations: combinedCitations
            )
            return candidateWithHint.withSourceURL(groundedURL)
        }

        let elapsed = Date().timeIntervalSince(startTime)
        let combinedThoughts = (directStructuredStream != nil
            ? [stage1Stream.thoughtSummary]
            : [stage1Stream.thoughtSummary, stage2Stream.thoughtSummary])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n---\n\n")
        let primaryModel = (directStructuredStream != nil) ? stage1Config.model : stage2Config.model

        return FlourWebSearchResult(
            interactionId: stage2Stream.interactionId.isEmpty ? stage1Stream.interactionId : stage2Stream.interactionId,
            model: primaryModel,
            query: originalQuery.trimmingCharacters(in: .whitespacesAndNewlines),
            resolvedMode: .millLineup,
            summary: decoded.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            flours: finalFlours,
            skippedExistingCount: 0,
            skippedNonBreadCount: 0,
            hasMoreNewFlours: false,
            additionalNewFloursCount: nil,
            searchQueries: allSearchQueries,
            fetchedURLs: stage1Stream.fetchedURLs,
            citations: combinedCitations,
            thoughtSummary: combinedThoughts.isEmpty ? nil : combinedThoughts,
            usage: AuditUsageStats.combining(usageParts),
            elapsedSeconds: elapsed,
            modelTrace: WorkflowModelTrace(stages: stages),
            strippedUngroundedSpecCount: strippedSpecCount,
            wasUserSelectedSubset: true,
            unmatchedSelectedNames: unmatchedSelectedNames,
            potentialDuplicateCandidateIDs: potentialDuplicateIDs
        )
    }

    // MARK: - Private Prompt Formatting for Decisions API

    private static func buildAuditConsistencyCheckInput(
        specificQuestions: String,
        report: RecipeAuditReport,
        auditLineageSummary: String? = nil
    ) -> String {
        var sections: [String] = []
        if let lineage = auditLineageSummary?.trimmingCharacters(in: .whitespacesAndNewlines), !lineage.isEmpty {
            sections.append(lineage)
        }
        if !specificQuestions.isEmpty {
            sections.append("### Baker's Specific Questions\n\(specificQuestions)")
        }
        sections.append("### Audit Verdict\n\(report.verdict.summary)")
        let allRecs = report.sortedRecommendations
        if !allRecs.isEmpty {
            let recLines = allRecs.map { "- [\($0.priority.rawValue)] \($0.title) (\($0.category)): \($0.actionableAlternative)" }.joined(separator: "\n")
            sections.append("### Proposed Recommendations\n\(recLines)")
        }
        if let steps = report.effectiveBakingSteps, !steps.isEmpty {
            sections.append("### Revised Baking Steps\n\(BakingProcessStep.formatAsPlainText(steps))")
        }
        return sections.joined(separator: "\n\n")
    }

    static func buildFlourGroundingAuditInput(
        researchDossier: String,
        existingFlours: [FlourProfile],
        candidates: [DiscoveredFlourCandidate]
    ) -> String {
        var sections: [String] = []
        if !existingFlours.isEmpty {
            let existingLines = existingFlours.map { flour -> String in
                var parts: [String] = [
                    "\(flour.brand) — \(flour.name)",
                    flour.classification.isEmpty ? "classification=none" : "classification='\(flour.classification)'",
                    flour.grainType.rawValue,
                    flour.millingMethod.rawValue,
                    flour.isOrganic ? "Organic/Bio" : "Conventional"
                ]
                if let p = flour.proteinPercent { parts.append(String(format: "protein=%.1f%%", p)) }
                if let a = flour.ashPercent { parts.append(String(format: "ash=%.2f%%", a)) }
                if let w = flour.wValue { parts.append("W=\(w)") }
                if let url = flour.sourceURL, !url.isEmpty { parts.append("url=\(url)") }
                return "- \(parts.joined(separator: " | "))"
            }.joined(separator: "\n")
            sections.append("### Existing BakerCalc Database Flours\n\(existingLines)")
        }
        let candidateLines = candidates.enumerated().map { idx, c -> String in
            var parts: [String] = [
                "[\(idx)] \(c.brand) — \(c.name)",
                c.classification.isEmpty ? "classification=none" : "classification='\(c.classification)'",
                c.grainType.rawValue,
                c.millingMethod.rawValue,
                c.isOrganic ? "Organic/Bio" : "Conventional",
                c.proteinPercent.map { String(format: "protein=%.1f%%", $0) } ?? "protein=null",
                c.ashPercent.map { String(format: "ash=%.2f%%", $0) } ?? "ash=null",
                c.wValue.map { "W=\($0)" } ?? "W=null",
                c.plRatio.map { String(format: "P/L=%.2f", $0) } ?? "P/L=null"
            ]
            if let url = c.sourceURL, !url.isEmpty { parts.append("url=\(url)") }
            if !c.notes.isEmpty { parts.append("notes='\(c.notes)'") }
            if let src = c.sourceNote { parts.append("source='\(src)'") }
            return parts.joined(separator: " | ")
        }.joined(separator: "\n")
        sections.append("### Extracted Candidates\n\(candidateLines)")
        let trimmedDossier = researchDossier.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDossier.isEmpty {
            sections.append("### Stage 1 Web Research Dossier\n\(String(trimmedDossier.prefix(6_000)))")
        }
        return sections.joined(separator: "\n\n")
    }

    // MARK: - Workflow 5: Interactive Multimodal AI Bake Coaching

    /// Runs one turn of interactive, multimodal AI Bake Coaching tied to a `BakeLogEntry`:
    /// - Turn 1 attaches inline base64 loaf/crumb photos (`store: true`) alongside Planned-vs-Actual log deltas
    ///   and routes to `gemini-4-neon` (or `gemini-4-carbon` for complex multimodal logs, `gemini-helium` in Fast/Free).
    /// - Subsequent turns chain `previous_interaction_id` with cache-aware model stickiness so photos are never re-uploaded.
    /// - Post-turn `gemini-decision-2` proposal gate + `gemini-3.5-flash-lite` (`minimal`) pruned JSON schema extracts
    ///   both actionable `BakerConsultantProposal` diff cards and 2–3 clickable baker `suggestedReplies`.
    public func sendBakeCoachingTurnWithBestFit(
        userMessage: String,
        bakeLogContext: String,
        liveRecipeContext: String,
        breadStyle: BreadStyleID = .sourdoughBread,
        inputImages: [InteractionInputImage] = [],
        hasPhotosInSession: Bool? = nil,
        isComplexFormula: Bool = false,
        previousInteractionId: String?,
        workspaceChangedSinceLastTurn: Bool = false,
        workspaceDiff: String? = nil,
        stickyModel: GeminiAuditModel? = nil,
        estimatedHistoryTokens: Int = 0,
        priorTurns: [BakerChatHistoryTurn] = [],
        routingMode: AIModelRoutingMode = .bestFit,
        enableWebGrounding: Bool = false,
        apiKey: String,
        onStageUpdate: (@Sendable (String) -> Void)? = nil,
        onModelSelected: (@Sendable (GeminiAuditModel) -> Void)? = nil,
        onSearchQueries: (@Sendable ([String]) -> Void)? = nil,
        onThoughtDelta: (@Sendable (String) -> Void)? = nil,
        onTextDelta: (@Sendable (String) -> Void)? = nil,
        onExtractingProposals: (@Sendable () -> Void)? = nil
    ) async throws -> BakerChatResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiAPIError.missingAPIKey
        }

        let cleanedPrevId = previousInteractionId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasValidPrevId = (cleanedPrevId?.isEmpty == false)
        let isKickoffTurn = !hasValidPrevId && priorTurns.isEmpty
        let sessionHasPhotos = hasPhotosInSession ?? !inputImages.isEmpty

        var stages: [WorkflowStageTrace] = []
        var usageParts: [AuditUsageStats?] = []
        var followUpComplexity: ChatTurnComplexity = .standard
        var useWebSearch = false

        // Stage 0: On follow-up turns without sticky photo/history lock, classify turn complexity via Decision 2
        let hasStickyCacheLock = (stickyModel != nil) && (sessionHasPhotos || estimatedHistoryTokens >= ModelRoutingPlan.implicitCacheStickinessThreshold)
        if !isKickoffTurn && !hasStickyCacheLock && routingMode.usesDecisionsAPI {
            if let local = BakerChatPromptBuilder.classifyTurnLocally(userMessage) {
                followUpComplexity = local.complexity
                stages.append(WorkflowStageTrace(
                    stageLabel: "Router",
                    modelName: "Local",
                    modelCode: "local",
                    detail: "simple (0 tok)"
                ))
            } else {
                onStageUpdate?("Routing coaching reply…")
                let routerInput = """
                Baker reply: \(userMessage)
                Bake Log Summary: \(String(bakeLogContext.prefix(800)))
                """
                var routerQuestions: [String: GeminiDecisionQuestion] = [
                    "complexity": .choice(
                        instructions: "Classify baking-science complexity required for this coaching turn.",
                        criteria: [
                            "simple": "Quick clarification, unit conversion, or short acknowledgment.",
                            "standard": "Normal coaching discussion, trade-off selection, or 1-2 variable recipe/process adjustment.",
                            "deep_reengineering": "Multi-variable formula redesign, multi-flour rheology overhaul, or complete schedule rewrite."
                        ]
                    )
                ]
                if enableWebGrounding {
                    routerQuestions["needs_web_search"] = .noul(
                        instructions: "Requires external web lookup of a commercial flour/mill/product not detailed in the recipe?",
                        trueDescription: "Asks about an external commercial flour/mill missing specs.",
                        falseDescription: "Answerable from baking science and the provided log."
                    )
                }

                if let resp = try? await evaluateDecisions(input: routerInput, questions: routerQuestions, apiKey: trimmedKey) {
                    usageParts.append(resp.usage)
                    if let ans = resp.choice("complexity"),
                       let raw = ans.choice,
                       let parsed = ChatTurnComplexity(rawValue: raw),
                       ans.confidence >= 0.55 {
                        followUpComplexity = parsed
                    }
                    if enableWebGrounding {
                        let webProb = resp.noul("needs_web_search")?.noul ?? 0.0
                        let webConf = resp.noul("needs_web_search")?.confidence ?? 0.0
                        useWebSearch = webProb >= 0.65 && webConf >= 0.60
                    }
                    stages.append(WorkflowStageTrace(
                        stageLabel: "Router",
                        modelName: "Gemini Decision 2",
                        modelCode: GeminiSpecializedModel.decision2,
                        detail: useWebSearch ? "\(followUpComplexity.rawValue) + web" : followUpComplexity.rawValue,
                        usage: resp.usage
                    ))
                }
            }
        }

        let stage1Config = ModelRoutingPlan.bakeCoachingTurn(
            mode: routingMode,
            isKickoffTurn: isKickoffTurn,
            hasPhotos: sessionHasPhotos,
            isComplexFormula: isComplexFormula,
            followUpComplexity: followUpComplexity,
            stickyModel: stickyModel,
            estimatedHistoryTokens: estimatedHistoryTokens
        )
        onModelSelected?(stage1Config.model)
        if isKickoffTurn {
            onStageUpdate?(sessionHasPhotos
                ? "Analyzing bake log & photos with \(stage1Config.model.displayName)…"
                : "Analyzing bake log with \(stage1Config.model.displayName)…")
        } else {
            onStageUpdate?("Coaching with \(stage1Config.model.displayName)…")
        }

        let systemInstruction = BakeCoachingPromptBuilder.buildCoachingSystemInstruction(for: breadStyle)
        let wantThoughts = onThoughtDelta != nil
        let maxTokens = followUpComplexity == .deepReengineering ? 12_288 : 8_192

        let streamed: StreamAccumulator
        if hasValidPrevId, let prevId = cleanedPrevId {
            let turnInput = BakeCoachingPromptBuilder.buildCoachingTurnInput(
                userMessage: userMessage,
                bakeLogContext: bakeLogContext,
                isFirstTurn: false,
                workspaceChangedSinceLastTurn: workspaceChangedSinceLastTurn,
                workspaceDiff: workspaceDiff
            )
            // Photos are already cached server-side inside `prevId` — send text-only continuation!
            let statefulBody = Self.makeConsultantChatRequestBody(
                model: stage1Config.model,
                previousInteractionId: prevId,
                systemInstruction: systemInstruction,
                input: turnInput,
                images: [],
                thinkingLevel: stage1Config.thinkingLevel,
                enableWebGrounding: useWebSearch,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: maxTokens
            )
            do {
                streamed = try await performStreamingInteraction(
                    body: statefulBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: onTextDelta
                )
            } catch let GeminiAPIError.httpError(statusCode: 400, message: message)
                where Self.isUncontinuableInteractionError(message) {
                let statelessInput = BakerChatPromptBuilder.buildStatelessFallbackInput(
                    recipeContext: bakeLogContext,
                    priorTurns: priorTurns,
                    question: userMessage
                )
                let statelessBody = Self.makeConsultantChatRequestBody(
                    model: stage1Config.model,
                    previousInteractionId: nil,
                    systemInstruction: systemInstruction,
                    input: statelessInput,
                    images: inputImages,
                    thinkingLevel: stage1Config.thinkingLevel,
                    enableWebGrounding: useWebSearch,
                    includeThinkingSummaries: wantThoughts,
                    maxOutputTokens: maxTokens
                )
                streamed = try await performStreamingInteraction(
                    body: statelessBody,
                    apiKey: trimmedKey,
                    onSearchQueries: onSearchQueries,
                    onThoughtDelta: onThoughtDelta,
                    onFirstTextDelta: nil,
                    onTextDelta: onTextDelta
                )
            }
        } else {
            let initialText: String
            if priorTurns.isEmpty {
                initialText = BakeCoachingPromptBuilder.buildCoachingTurnInput(
                    userMessage: userMessage,
                    bakeLogContext: bakeLogContext,
                    isFirstTurn: true,
                    workspaceChangedSinceLastTurn: false
                )
            } else {
                initialText = BakerChatPromptBuilder.buildStatelessFallbackInput(
                    recipeContext: bakeLogContext,
                    priorTurns: priorTurns,
                    question: userMessage
                )
            }
            let body = Self.makeConsultantChatRequestBody(
                model: stage1Config.model,
                previousInteractionId: nil,
                systemInstruction: systemInstruction,
                input: initialText,
                images: inputImages,
                thinkingLevel: stage1Config.thinkingLevel,
                enableWebGrounding: useWebSearch,
                includeThinkingSummaries: wantThoughts,
                maxOutputTokens: maxTokens
            )
            streamed = try await performStreamingInteraction(
                body: body,
                apiKey: trimmedKey,
                onSearchQueries: onSearchQueries,
                onThoughtDelta: onThoughtDelta,
                onFirstTextDelta: nil,
                onTextDelta: onTextDelta
            )
        }

        usageParts.append(streamed.usage)
        var stage1Detail = "thinking: \(stage1Config.thinkingLevel)"
        if !hasValidPrevId && !inputImages.isEmpty {
            stage1Detail += " · \(inputImages.count) photo\(inputImages.count == 1 ? "" : "s")"
        }
        if useWebSearch {
            stage1Detail += " · web"
        }
        stages.append(WorkflowStageTrace(
            stageLabel: isKickoffTurn ? "Bake Diagnosis" : "Bake Coaching",
            modelName: stage1Config.model.displayName,
            modelCode: stage1Config.model.rawValue,
            detail: stage1Detail,
            usage: streamed.usage
        ))

        let rawText = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else {
            throw GeminiAPIError.emptyResponse
        }

        let parsedLegacy = BakerChatResponseParser.parseFinalResponse(rawText)
        let cleanDisplayText = parsedLegacy.displayText.isEmpty ? rawText : parsedLegacy.displayText
        var finalProposals = parsedLegacy.proposals
        var finalSuggestedReplies: [String] = []

        // Stage 2a: Decision 2 Proposal Gate -> Stage 2b: Flash-Lite Pruned Schema Extraction (Proposals + Quick Replies)
        var gateDecision = BakerChatProposalGateDecision(hasConcreteChanges: finalProposals.isEmpty)
        if finalProposals.isEmpty {
            if BakerChatPromptBuilder.replyClearlyHasNoRecipeProposal(question: userMessage, reply: cleanDisplayText) {
                gateDecision = BakerChatProposalGateDecision(
                    hasConcreteChanges: false,
                    changesFormula: false,
                    changesMetadata: false,
                    changesProcess: false
                )
            } else if routingMode.usesDecisionsAPI {
                let gateInput = """
                Baker: \(userMessage)
                Coach Reply: \(cleanDisplayText)
                """
                let gateQuestions: [String: GeminiDecisionQuestion] = [
                    "has_concrete_changes": .noul(
                        instructions: "Does the coach's reply recommend concrete actionable edits to formula numbers, metadata, or baking steps?",
                        trueDescription: "Gives specific adjustments applicable to the formula or Baker's Notes.",
                        falseDescription: "Asks diagnostic questions only or confirms no changes needed yet."
                    ),
                    "changes_formula": .noul(
                        instructions: "Recommends changing numeric percentages, weights, yeast type, or loaf count?"
                    ),
                    "changes_metadata": .noul(
                        instructions: "Recommends changing water temp, flour blend, levain state, vessel, baking setup, or schedule?"
                    ),
                    "changes_process": .noul(
                        instructions: "Recommends modifying, replacing, or adding baking process steps or Baker's Notes?"
                    )
                ]

                if let gateResp = try? await evaluateDecisions(input: gateInput, questions: gateQuestions, apiKey: trimmedKey) {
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
                        detail: hasChanges ? "changes detected" : "dialogue only",
                        usage: gateResp.usage
                    ))
                }
            }
        }

        if gateDecision.hasConcreteChanges {
            onExtractingProposals?()
        }
        let extractConfig = ModelRoutingPlan.consultantChatProposalExtraction(mode: routingMode)
        let extractPrompt = BakeCoachingPromptBuilder.buildCoachingExtractionPrompt(
            liveRecipeContext: liveRecipeContext.isEmpty ? bakeLogContext : liveRecipeContext,
            bakerMessage: userMessage,
            coachReply: cleanDisplayText,
            scopeHints: gateDecision
        )
        let coachingSchema = BakerConsultantProposal.prunedCoachingEnvelopeJsonSchema(
            includeProposals: gateDecision.hasConcreteChanges && finalProposals.isEmpty,
            includeFormula: gateDecision.changesFormula,
            includeMetadata: gateDecision.changesMetadata,
            includeProcess: gateDecision.changesProcess
        )
        let extractBody = Self.makeProposalExtractionRequestBody(
            modelCode: extractConfig.modelCode,
            thinkingLevel: extractConfig.thinkingLevel,
            systemInstruction: BakeCoachingPromptBuilder.coachingExtractionSystemInstruction,
            userPrompt: extractPrompt,
            schema: coachingSchema,
            maxOutputTokens: gateDecision.hasConcreteChanges ? 4_096 : 512
        )

        if let extractedStream = try? await performStreamingInteraction(
            body: extractBody,
            apiKey: trimmedKey,
            onThoughtDelta: nil,
            onFirstTextDelta: nil,
            onTextDelta: nil
        ) {
            usageParts.append(extractedStream.usage)
            let cleanedJSON = Self.cleanJSONOutput(extractedStream.text)
            let extracted = BakerChatResponseParser.decodeCoachingExtraction(from: cleanedJSON)
            if finalProposals.isEmpty {
                finalProposals = extracted.proposals
            }
            finalSuggestedReplies = extracted.suggestedReplies
            stages.append(WorkflowStageTrace(
                stageLabel: "Coaching Cards",
                modelName: extractConfig.displayName,
                modelCode: extractConfig.modelCode,
                detail: "\(finalProposals.count) tweak\(finalProposals.count == 1 ? "" : "s") · \(finalSuggestedReplies.count) repl\(finalSuggestedReplies.count == 1 ? "y" : "ies")",
                usage: extractedStream.usage
            ))
        }

        let thoughtText = streamed.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedId = streamed.interactionId.isEmpty ? (cleanedPrevId ?? "") : streamed.interactionId

        return BakerChatResult(
            interactionId: resolvedId,
            status: streamed.status,
            rawText: rawText,
            displayText: cleanDisplayText,
            proposals: finalProposals,
            suggestedReplies: finalSuggestedReplies,
            thoughtSummary: thoughtText.isEmpty ? nil : thoughtText,
            usage: AuditUsageStats.combining(usageParts),
            modelUsed: stage1Config.model,
            modelTrace: WorkflowModelTrace(stages: stages),
            searchQueries: streamed.searchQueries,
            citations: streamed.citations
        )
    }
}
