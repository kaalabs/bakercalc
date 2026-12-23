import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Best-Fit Multi-Model Routing & Decisions API Tests")
struct BestFitRoutingTests {

    // MARK: - 1. Model Routing Plan & API Key Ping

    @Test("ModelRoutingPlan Assigns Token-Optimized Models & Thinking Levels Across Every Workflow Stage")
    func routingPlanBestFitAndFreeTier() {
        // Best Fit: standard recipe -> Neon (medium); complex recipe -> Carbon (medium); patch & follow-ups -> Helium
        #expect(ModelRoutingPlan.recipeAudit(mode: .bestFit) == WorkflowStageConfig(model: .neon, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.recipeAudit(mode: .bestFit, isComplexFormula: true) == WorkflowStageConfig(model: .carbon, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.recipeAuditRefinement(mode: .bestFit) == WorkflowStageConfig(model: .helium, thinkingLevel: "low"))
        #expect(ModelRoutingPlan.auditFollowUp(mode: .bestFit) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))

        #expect(ModelRoutingPlan.consultantChatAdvice(mode: .bestFit, complexity: .simple) == WorkflowStageConfig(model: .helium, thinkingLevel: "minimal"))
        #expect(ModelRoutingPlan.consultantChatAdvice(mode: .bestFit, complexity: .standard) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.consultantChatAdvice(mode: .bestFit, complexity: .deepReengineering) == WorkflowStageConfig(model: .carbon, thinkingLevel: "medium"))
        // Cache-aware session stickiness: above 3,500 tokens, simple turn stays on cached Neon (low) instead of busting cache to Helium
        #expect(
            ModelRoutingPlan.consultantChatAdvice(
                mode: .bestFit,
                complexity: .simple,
                stickyModel: .neon,
                estimatedHistoryTokens: 4_200
            ) == WorkflowStageConfig(model: .neon, thinkingLevel: "low")
        )
        #expect(
            ModelRoutingPlan.consultantChatProposalExtraction(mode: .bestFit) == ExtractionStageConfig(
                modelCode: "gemini-3.5-flash-lite",
                displayName: "Gemini 3.5 Flash-Lite",
                thinkingLevel: "minimal"
            )
        )

        #expect(ModelRoutingPlan.flourWebSearchResearch(mode: .bestFit) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.flourWebSearchVerification(mode: .bestFit, resolvedScope: .singleFlour) == WorkflowStageConfig(model: .helium, thinkingLevel: "minimal"))
        #expect(ModelRoutingPlan.flourWebSearchVerification(mode: .bestFit, resolvedScope: .millLineup) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))

        // Fast / Free Tier (Helium + Flash-Lite)
        #expect(ModelRoutingPlan.recipeAudit(mode: .fastFreeTier) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.recipeAudit(mode: .fastFreeTier, isComplexFormula: true) == WorkflowStageConfig(model: .helium, thinkingLevel: "high"))
        #expect(ModelRoutingPlan.auditFollowUp(mode: .fastFreeTier) == WorkflowStageConfig(model: .helium, thinkingLevel: "low"))
        #expect(ModelRoutingPlan.consultantChatAdvice(mode: .fastFreeTier, complexity: .simple) == WorkflowStageConfig(model: .helium, thinkingLevel: "minimal"))
        #expect(ModelRoutingPlan.consultantChatAdvice(mode: .fastFreeTier, complexity: .deepReengineering) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.consultantChatProposalExtraction(mode: .fastFreeTier).modelCode == "gemini-3.5-flash-lite")
        #expect(ModelRoutingPlan.flourWebSearchVerification(mode: .fastFreeTier, resolvedScope: .millLineup) == WorkflowStageConfig(model: .helium, thinkingLevel: "minimal"))

        // Legacy persisted "gemini-4-hydrogen" upgrades seamlessly to Helium while preserving legacy trace labels & pricing
        #expect(GeminiAuditModel.fromPersistedRawValue("gemini-4-hydrogen") == .helium)
        #expect(AIModelRoutingMode.fromPersistedRawValue("gemini-4-hydrogen") == .manualHelium)
        let decodedModel = try? JSONDecoder().decode(GeminiAuditModel.self, from: Data("\"gemini-4-hydrogen\"".utf8))
        let decodedMode = try? JSONDecoder().decode(AIModelRoutingMode.self, from: Data("\"gemini-4-hydrogen\"".utf8))
        #expect(decodedModel == .helium)
        #expect(decodedMode == .manualHelium)

        let sampleUsage = AuditUsageStats(inputTokens: 1_000_000, outputTokens: 100_000, thoughtTokens: 0, totalTokens: 1_100_000)
        let heliumTrace = WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Chat", modelName: "Gemini Helium", modelCode: GeminiAuditModel.helium.rawValue, usage: sampleUsage)
        ])
        let legacyHydrogenTrace = WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Chat", modelName: "Gemini 4 Hydrogen", modelCode: "gemini-4-hydrogen", usage: sampleUsage)
        ])
        #expect(heliumTrace.compactSummary == "Gemini Helium")
        #expect(legacyHydrogenTrace.compactSummary == "Gemini 4 Hydrogen")
        #expect(abs((heliumTrace.estimatedCostUSD ?? 0) - 2.25) < 1e-6)
        #expect(abs((legacyHydrogenTrace.estimatedCostUSD ?? 0) - 2.25) < 1e-6)
    }

    @Test("API Key Validation Uses Gemini 3.5 Flash-Lite With Minimal Thinking")
    func apiKeyValidationUsesFlashLite() throws {
        let body = GeminiInteractionsClient.makeAPIKeyValidationRequestBody()
        #expect(body["model"] as? String == "gemini-3.5-flash-lite")
        #expect(body["store"] as? Bool == false)
        let genConfig = try #require(body["generation_config"] as? [String: Any])
        #expect(genConfig["thinking_level"] as? String == "minimal")
        #expect(genConfig["max_output_tokens"] as? Int == 16)
    }

    // MARK: - 2. Decisions API Parsing & SSE Tool Step Parsing

    @Test("GeminiDecisionsResponse Parses noul (Full 0...1 Range), choice, score, Request Model, and Zero-Output Usage")
    func decisionsResponseParsing() throws {
        let reqBody = GeminiInteractionsClient.makeDecisionsRequestBody(
            input: "De Zwaluw",
            questions: [
                "search_scope": .choice(
                    instructions: "Single flour or mill lineup?",
                    criteria: ["single_flour": "One flour", "mill_lineup": "Whole mill"]
                )
            ]
        )
        #expect(reqBody["model"] as? String == "gemini-decision-2")

        let json = """
        {
          "answers": {
            "needs_web": { "type": "noul", "noul": 0.9968, "confidence": 0.9968 },
            "not_contradicted": { "type": "noul", "noul": 0.0032, "confidence": 0.9968 },
            "exact_zero": { "type": "noul", "noul": 0.0, "confidence": 1.0 },
            "exact_one": { "type": "noul", "noul": 1.0, "confidence": 1.0 },
            "complexity": {
              "type": "choice",
              "choice": "deep_reengineering",
              "probabilities": { "simple": 0.02, "standard": 0.11, "deep_reengineering": 0.87 },
              "confidence": 0.87
            },
            "severity": {
              "type": "score",
              "score": 1.45,
              "probabilities": { "0": 0.1, "1": 0.35, "2": 0.55 },
              "confidence": 0.72
            }
          },
          "usage": {
            "total_input_tokens": 210,
            "total_output_tokens": 0,
            "total_tokens": 210
          }
        }
        """

        let resp = try GeminiDecisionsResponse.parse(from: Data(json.utf8))
        #expect(resp.noul("needs_web")?.noul == 0.9968)
        #expect(resp.noul("not_contradicted")?.noul == 0.0032)
        #expect(resp.noul("exact_zero")?.noul == 0.0)
        #expect(resp.noul("exact_zero")?.confidence == 1.0)
        #expect(resp.noul("exact_one")?.noul == 1.0)
        #expect(resp.choice("complexity")?.choice == "deep_reengineering")
        #expect(resp.choice("complexity")?.confidence == 0.87)
        #expect(resp.answers["severity"]?.score == 1.45)
        #expect(resp.answers["severity"]?.confidence == 0.72)
        #expect(resp.usage?.inputTokens == 210)
        #expect(resp.usage?.outputTokens == 0)
        #expect(resp.usage?.totalTokens == 210)

        let d2Trace = WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Router", modelName: "Gemini Decision 2", modelCode: GeminiSpecializedModel.decision2, usage: resp.usage)
        ])
        #expect(d2Trace.compactSummary == "Decision 2")
        #expect(abs((d2Trace.estimatedCostUSD ?? 0) - 0.000021) < 1e-9)

        let legacyD1Trace = WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Router", modelName: "Gemini Decision 1", modelCode: GeminiSpecializedModel.decision1, usage: resp.usage)
        ])
        #expect(legacyD1Trace.compactSummary == "Decision 1")
        #expect(abs((legacyD1Trace.estimatedCostUSD ?? 0) - 0.000021) < 1e-9)
    }

    @Test("SSE Parser Extracts url_context URLs, Citations, and code_execution Events")
    func sseParserHandlesURLContextAndCodeExecution() {
        let lines = [
            "event: step.start",
            "data: {\"step\":{\"type\":\"code_execution_call\",\"arguments\":{\"code\":\"print(1000*0.75)\"}},\"event_type\":\"step.start\"}",
            "",
            "event: step.start",
            "data: {\"step\":{\"type\":\"url_context_call\",\"arguments\":{\"urls\":[\"https://www.molinopasini.com/verde\"]}},\"event_type\":\"step.start\"}",
            "",
            "event: step.start",
            "data: {\"step\":{\"type\":\"url_context_result\",\"result\":[{\"url\":\"https://www.molinopasini.com/verde\",\"status\":\"success\"}]},\"event_type\":\"step.start\"}",
            ""
        ]

        var parser = InteractionSSEParser()
        var events: [InteractionStreamEvent] = []
        for line in lines {
            if let ev = parser.feedLine(line) {
                events.append(ev)
            }
        }

        #expect(events.contains(.codeExecutionStarted))
        #expect(events.contains(.urlContextURLs(["https://www.molinopasini.com/verde"])))
        #expect(parser.collectedFetchedURLs == ["https://www.molinopasini.com/verde"])
        #expect(parser.collectedCitations.contains(where: { $0.url == "https://www.molinopasini.com/verde" }))
    }

    // MARK: - 3. End-to-End Best-Fit Recipe Audit (Carbon -> Decision 2 -> Neon Refinement) & Neon Follow-Up

    @Test("Best-Fit Recipe Audit Skips Code Execution When Solved, Applies Stateless Patch Refinement, and Seeds Cross-Model Follow-Up")
    func bestFitRecipeAuditAndCrossModelFollowUp() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/audit-flow")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/audit-flow")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let capturedModels = LockedList<String>()
        let capturedPrevIds = LockedList<String>()
        let stage1HadCodeExec = LockedFlag()
        let stage3WasStatelessPatch = LockedFlag()
        let callCounter = LockedCounter()

        let initialReportJSON = """
        {"verdict":{"summary":"Viable sourdough.","viability":"viable_with_tweaks","math_checks_out":true,"math_verification_note":"1000g flour, 750g water.","biggest_risk":"Long warm bulk"},"benchmarks":[],"recommendations":[{"priority":"high","category":"Fermentation","title":"Shorten bulk at 24C","why_it_matters":"Prevents overproofing.","actionable_alternative":"Target 45% rise (~3.5h).","formula_patch":null}],"missing_variables":[],"revised_baking_steps":[{"phase":"Bulk","instruction":"Ferment 6 hours."}],"revised_bakers_notes":null}
        """
        let refinementPatchJSON = """
        {"verdict_summary":"Viable sourdough; tightened bulk to 3.5h at 24C and yes, a 16h cold retard at 4C works cleanly.","revised_baking_steps":[{"phase":"Bulk Fermentation","instruction":"Ferment at 24C to 45% rise (~3.5h)."}]}
        """

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            let bodyObj = Self.parseRequestJSON(request)
            if let model = bodyObj["model"] as? String {
                capturedModels.append(model)
            }
            if let prev = bodyObj["previous_interaction_id"] as? String {
                capturedPrevIds.append(prev)
            }

            let step = callCounter.next()
            let sse: String
            if step == 1 {
                if let tools = bodyObj["tools"] as? [[String: Any]],
                   tools.contains(where: { ($0["type"] as? String) == "code_execution" }) {
                    stage1HadCodeExec.setTrue()
                }
                let escaped = Self.escapeForJSONString(initialReportJSON)
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_carbon_audit_1","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":1,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_carbon_audit_1","status":"completed","usage":{"total_input_tokens":500,"total_output_tokens":300,"total_thought_tokens":200,"total_tokens":1000}},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            } else if step == 2 {
                // Stage 3: Stateless Neon targeted patch (store: false, no previous_interaction_id)
                if bodyObj["previous_interaction_id"] == nil && (bodyObj["store"] as? Bool) == false {
                    stage3WasStatelessPatch.setTrue()
                }
                let escaped = Self.escapeForJSONString(refinementPatchJSON)
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_neon_patch_2","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_neon_patch_2","status":"completed","usage":{"total_input_tokens":150,"total_output_tokens":90,"total_thought_tokens":30,"total_tokens":270}},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            } else {
                // Follow-Up Turn: Neon seeded cleanly
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_neon_followup_3","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"Drop water to 720 g for 11% flour.","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_neon_followup_3","status":"completed","usage":{"total_input_tokens":80,"total_output_tokens":40,"total_thought_tokens":10,"total_tokens":130}},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            }

            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let decisionJSON = """
            {
              "answers": {
                "steps_reflect_high_priority": { "type": "noul", "noul": 0.12, "confidence": 0.88 },
                "answered_specific_questions": { "type": "noul", "noul": 0.20, "confidence": 0.80 }
              },
              "usage": { "total_input_tokens": 180, "total_output_tokens": 0, "total_tokens": 180 }
            }
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(decisionJSON.utf8))
        }

        let input = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        let solved = BakerMathSolver.solve(input)
        // specificQuestions marks this as complex -> routes to Carbon (medium), skips code_execution because solved!
        let context = BakingContext(ambientTempC: "24", specificQuestions: "Can I cold retard 16 hours?")

        let auditResult = try await client.auditRecipeWithBestFit(
            recipeName: "Country Sourdough",
            bakerNotes: "Bulk 6h at 24C",
            loafCount: 2,
            input: input,
            solved: solved,
            context: context,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(auditResult.model == .carbon)
        #expect(stage1HadCodeExec.value() == false) // Deterministic BakerMathSolver avoids Carbon code_execution tokens!
        #expect(stage3WasStatelessPatch.value() == true)
        #expect(auditResult.wasRefinedForConsistency == true)
        #expect(auditResult.interactionId == "v1_carbon_audit_1") // Stage 1 thread ID preserved
        #expect(auditResult.report.verdict.summary.contains("3.5h"))
        #expect(auditResult.report.revisedBakingSteps?.first?.phase == "Bulk Fermentation")
        #expect(auditResult.report.verdict.mathVerificationNote == "1000g flour, 750g water.") // Stage 1 math preserved!
        #expect(auditResult.usage?.totalTokens == 1450) // 1000 + 180 + 270
        #expect(auditResult.modelTrace.stages.count == 3)
        #expect(auditResult.modelTrace.estimatedCostUSD != nil)

        // Follow-up with compact cross-model seed avoids re-prefilling Carbon's raw JSON schema onto Neon!
        let followUp = try await client.sendFollowUpWithBestFit(
            question: "What if I use 11% flour?",
            previousInteractionId: auditResult.interactionId,
            previousModel: auditResult.model,
            compactSeedContext: auditResult.report.toCompactSummaryMarkdown(recipeName: "Country Sourdough"),
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(followUp.model == .helium)
        #expect(followUp.text.contains("720 g"))
        #expect(capturedModels.all() == ["gemini-4-carbon", "gemini-helium", "gemini-helium"])
        #expect(capturedPrevIds.all().isEmpty) // Neither Stage 3 patch nor cross-model compact seed replayed Carbon's raw history!
    }

    // MARK: - 4. End-to-End Best-Fit Baker Chat (Decision 2 Router + Dynamic Web Search + Proposal Gate + Flash-Lite Schema)

    @Test("Best-Fit Baker Chat Routes Conceptual Q to Helium and Skips Stage 2 Proposal Extraction")
    func bestFitBakerChatSkipsExtractionOnInfoReply() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/chat-info")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/chat-info")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let interactionCalls = LockedCounter()
        let decisionCalls = LockedCounter()
        let capturedModels = LockedList<String>()

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let idx = decisionCalls.next()
            let json: String
            if idx == 1 {
                // Pre-turn router: simple, no web search
                json = """
                {
                  "answers": {
                    "complexity": { "type": "choice", "choice": "simple", "probabilities": { "simple": 0.94, "standard": 0.05, "deep_reengineering": 0.01 }, "confidence": 0.94 },
                    "needs_web_search": { "type": "noul", "noul": 0.04, "confidence": 0.96 }
                  }
                }
                """
            } else {
                // Post-turn proposal gate: purely informational reply -> skip Stage 2!
                json = """
                {
                  "answers": {
                    "has_concrete_changes": { "type": "noul", "noul": 0.06, "confidence": 0.94 },
                    "changes_formula": { "type": "noul", "noul": 0.02, "confidence": 0.98 },
                    "changes_metadata": { "type": "noul", "noul": 0.02, "confidence": 0.98 },
                    "changes_process": { "type": "noul", "noul": 0.04, "confidence": 0.96 }
                  }
                }
                """
            }
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            _ = interactionCalls.next()
            let bodyObj = Self.parseRequestJSON(request)
            if let model = bodyObj["model"] as? String {
                capturedModels.append(model)
            }
            let sse = """
            event: interaction.created
            data: {"interaction":{"id":"v1_chat_simple_1","status":"in_progress"},"event_type":"interaction.created"}

            event: step.delta
            data: {"index":0,"delta":{"text":"Use a 1 : 1.25 : 3 ratio for Instant : Active Dry : Fresh yeast.","type":"text"},"event_type":"step.delta"}

            event: interaction.completed
            data: {"interaction":{"id":"v1_chat_simple_1","status":"completed"},"event_type":"interaction.completed"}

            event: done
            data: [DONE]

            """
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        let result = try await client.sendConsultantChatWithBestFit(
            question: "What is the fresh yeast conversion ratio?",
            recipeContext: "Country Sourdough, 1000g flour",
            previousInteractionId: nil,
            recipeChangedSinceLastTurn: false,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(result.modelUsed == .helium)
        #expect(result.proposals.isEmpty)
        #expect(interactionCalls.value() == 1) // Stage 2 was completely skipped!
        #expect(decisionCalls.value() == 0)    // Both Stage 0 & Stage 2a skipped via zero-token local gates!
        #expect(capturedModels.all() == ["gemini-helium"])
        #expect(result.modelTrace.compactSummary == "Gemini Helium")
    }

    @Test("Best-Fit Baker Chat Routes Deep Re-Engineering With Web Search to Carbon and Extracts Proposals With Pruned Flash-Lite Schema")
    func bestFitBakerChatDeepReengineeringAndProposalExtraction() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/chat-deep")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/chat-deep")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let interactionCalls = LockedCounter()
        let decisionCalls = LockedCounter()
        let capturedModels = LockedList<String>()
        let stage1HadWebTools = LockedFlag()
        let stage2PrunedMetadata = LockedFlag()

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let idx = decisionCalls.next()
            let json: String
            if idx == 1 {
                json = """
                {
                  "answers": {
                    "complexity": { "type": "choice", "choice": "deep_reengineering", "probabilities": { "simple": 0.01, "standard": 0.12, "deep_reengineering": 0.87 }, "confidence": 0.87 },
                    "needs_web_search": { "type": "noul", "noul": 0.92, "confidence": 0.92 }
                  }
                }
                """
            } else {
                json = """
                {
                  "answers": {
                    "has_concrete_changes": { "type": "noul", "noul": 0.96, "confidence": 0.96 },
                    "changes_formula": { "type": "noul", "noul": 0.95, "confidence": 0.95 },
                    "changes_metadata": { "type": "noul", "noul": 0.10, "confidence": 0.90 },
                    "changes_process": { "type": "noul", "noul": 0.85, "confidence": 0.85 }
                  }
                }
                """
            }
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        let extractedJSON = """
        {"proposals":[{"title":"Lower Hydration for Petra 9","rationale":"Matches stone-milled whole-wheat absorption and strengthens bulk.","formula":{"water_percent":71.0},"process":{"mode":"update_phases","steps":[{"phase":"Bulk Fermentation","instruction":"Ferment 4h at 22C to 50% rise with 3 coil folds."}]}}]}
        """

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            let step = interactionCalls.next()
            let bodyObj = Self.parseRequestJSON(request)
            if let model = bodyObj["model"] as? String {
                capturedModels.append(model)
            }
            if step == 1 {
                if let tools = bodyObj["tools"] as? [[String: Any]] {
                    let types = tools.compactMap { $0["type"] as? String }
                    if types.contains("google_search") && types.contains("url_context") {
                        stage1HadWebTools.setTrue()
                    }
                }
                let sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_carbon_chat_1","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"Drop hydration to **71%** and ferment 4h at 22C to 50% rise.","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_carbon_chat_1","status":"completed","steps":[{"type":"model_output","content":[{"type":"text","text":"Drop hydration to **71%** and ferment 4h at 22C to 50% rise.","annotations":[{"type":"url_citation","url":"https://www.farinepetra.it/petra-9","title":"Petra 9"}]}]}]},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
                let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
                return (resp, Data(sse.utf8))
            } else {
                // Verify Stage 2b schema pruned unused `metadata` branch!
                if let rf = bodyObj["response_format"] as? [String: Any],
                   let schema = rf["schema"] as? [String: Any],
                   let props = schema["properties"] as? [String: Any],
                   let proposals = props["proposals"] as? [String: Any],
                   let items = proposals["items"] as? [String: Any],
                   let itemProps = items["properties"] as? [String: Any],
                   itemProps["formula"] != nil && itemProps["process"] != nil && itemProps["metadata"] == nil {
                    stage2PrunedMetadata.setTrue()
                }
                let escaped = Self.escapeForJSONString(extractedJSON)
                let sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_fl_extract_2","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_fl_extract_2","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
                let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
                return (resp, Data(sse.utf8))
            }
        }

        let result = try await client.sendConsultantChatWithBestFit(
            question: "Redesign my formula to use 40% Molino Quaglia Petra 9 with 18h cold retard",
            recipeContext: "Country Sourdough, 1000g flour, 76% hydration",
            previousInteractionId: nil,
            recipeChangedSinceLastTurn: false,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(result.modelUsed == .carbon)
        #expect(stage1HadWebTools.value() == true)
        #expect(stage2PrunedMetadata.value() == true)
        #expect(result.interactionId == "v1_carbon_chat_1") // Clean Stage 1 thread ID preserved!
        #expect(result.citations.first?.url == "https://www.farinepetra.it/petra-9")
        #expect(result.proposals.count == 1)
        #expect(result.proposals[0].formula?.waterPercent == 71.0)
        #expect(result.proposals[0].process?.mode == .updatePhases)
        #expect(capturedModels.all() == ["gemini-4-carbon", "gemini-3.5-flash-lite"])
    }

    // MARK: - 5. End-to-End Best-Fit Flour Search (Decision 2 Scope -> Helium Search+URL -> Helium Verify -> Decision 2 Grounding & Dedup)

    @Test("Best-Fit Flour Web Search Runs Stateless Helium Research -> Helium Verification Without Raw HTML Replay, Plus Targeted Decision 2 Audit")
    func bestFitFlourSearchFullPipeline() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/flour-bestfit")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/flour-bestfit")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let interactionCalls = LockedCounter()
        let decisionCalls = LockedCounter()
        let capturedModels = LockedList<String>()
        let stage1UsedURLContext = LockedFlag()
        let stage1StoredFalse = LockedFlag()
        let stage2WasStatelessWithDossier = LockedFlag()

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let idx = decisionCalls.next()
            let json: String
            // Ambiguous query "De Zwaluw" invokes Stage 0 Decision 2; Stage 3 runs on call #2
            if idx == 1 {
                json = """
                {
                  "answers": {
                    "search_scope": { "type": "choice", "choice": "mill_lineup", "probabilities": { "single_flour": 0.05, "mill_lineup": 0.95 }, "confidence": 0.95 }
                  }
                }
                """
            } else {
                json = """
                {
                  "answers": {
                    "w_contradicted_0": { "type": "noul", "noul": 0.05, "confidence": 0.95 },
                    "cls_0": { "type": "noul", "noul": 0.92, "confidence": 0.92 },
                    "dup_0": { "type": "noul", "noul": 0.05, "confidence": 0.95 },
                    "w_contradicted_1": { "type": "noul", "noul": 0.92, "confidence": 0.92 },
                    "cls_1": { "type": "noul", "noul": 0.10, "confidence": 0.90 },
                    "dup_1": { "type": "noul", "noul": 0.08, "confidence": 0.92 },
                    "cls_2": { "type": "noul", "noul": 0.90, "confidence": 0.90 },
                    "dup_2": { "type": "noul", "noul": 0.91, "confidence": 0.91 }
                  }
                }
                """
            }
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        let stage2VerifiedJSON = """
        {
          "summary": "Verified 3 flours from Windkorenmolen De Zwaluw.",
          "has_more_new_flours": false,
          "additional_new_flours_count": null,
          "flours": [
            {
              "brand": "De Zwaluw",
              "name": "Patentbloem",
              "country": "Netherlands",
              "classification": "Patentbloem",
              "grain_type": "Wheat",
              "milling_method": "Roller-Milled",
              "protein_percent": 12.6,
              "ash_percent": 0.55,
              "w_value": 290,
              "pl_ratio": 0.55,
              "water_absorption_percent": 64,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Country loaves",
              "notes": "Verified from spec sheet.",
              "source_note": "Official mill page",
              "source_url": "https://dezwaluw.nl/patentbloem"
            },
            {
              "brand": "De Zwaluw",
              "name": "Speltmeel Steengemalen",
              "country": "Netherlands",
              "classification": "Type 630",
              "grain_type": "Spelt",
              "milling_method": "Stone-Milled",
              "protein_percent": 13.8,
              "ash_percent": null,
              "w_value": 240,
              "pl_ratio": 0.45,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Spelt bread",
              "notes": "Stone-milled spelt.",
              "source_note": "Mill page",
              "source_url": "https://dezwaluw.nl/spelt"
            },
            {
              "brand": "De Zwaluw",
              "name": "Artisan Wholemeal Wheat",
              "country": "Netherlands",
              "classification": "Volkoren",
              "grain_type": "Whole Wheat",
              "milling_method": "Stone-Milled",
              "protein_percent": 12.0,
              "ash_percent": null,
              "w_value": null,
              "pl_ratio": null,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": 100,
              "is_organic": false,
              "recommended_uses": "Whole wheat bread",
              "notes": "English translation duplicate of existing Dutch Volkoren Tarwemeel.",
              "source_note": "Mill page",
              "source_url": "https://dezwaluw.nl/volkoren"
            }
          ]
        }
        """

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            let step = interactionCalls.next()
            let bodyObj = Self.parseRequestJSON(request)
            if let model = bodyObj["model"] as? String {
                capturedModels.append(model)
            }
            if step == 1 {
                if (bodyObj["store"] as? Bool) == false {
                    stage1StoredFalse.setTrue()
                }
                if let tools = bodyObj["tools"] as? [[String: Any]] {
                    let types = tools.compactMap { $0["type"] as? String }
                    if types.contains("google_search") && types.contains("url_context") {
                        stage1UsedURLContext.setTrue()
                    }
                }
                let sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_h2_research_1","status":"in_progress"},"event_type":"interaction.created"}

                event: step.start
                data: {"step":{"type":"google_search_call","arguments":{"queries":["De Zwaluw meel specificaties"]}},"event_type":"step.start"}

                event: step.start
                data: {"step":{"type":"url_context_call","arguments":{"urls":["https://dezwaluw.nl/patentbloem","https://dezwaluw.nl/spelt"]}},"event_type":"step.start"}

                event: step.delta
                data: {"index":2,"delta":{"text":"Patentbloem: 12.6% protein, ash 0.55%, W 290, P/L 0.55, Roller-Milled. Speltmeel Steengemalen: 13.8% protein, Stone-Milled, W not published. Artisan Wholemeal Wheat: 12.0% protein, 100% extraction.","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_h2_research_1","status":"completed","steps":[{"type":"url_context_result","result":[{"url":"https://dezwaluw.nl/patentbloem","status":"success"},{"url":"https://dezwaluw.nl/spelt","status":"success"}]}]},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
                let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
                return (resp, Data(sse.utf8))
            } else {
                // Stage 2 MUST be stateless (no previous_interaction_id!) and carry Stage 1's compact dossier inline
                if bodyObj["previous_interaction_id"] == nil,
                   let inputStr = bodyObj["input"] as? String,
                   inputStr.contains("Stage 1 Extracted Flour Facts") {
                    stage2WasStatelessWithDossier.setTrue()
                }
                let escaped = Self.escapeForJSONString(stage2VerifiedJSON)
                let sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_neon_verify_2","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_neon_verify_2","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
                let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
                return (resp, Data(sse.utf8))
            }
        }

        let existingDB = [
            FlourProfile(
                brand: "De Zwaluw",
                name: "Volkoren Tarwemeel",
                country: "Netherlands",
                classification: "Volkoren",
                grainType: .wholeWheat
            )
        ]

        let capturedStageEvents = LockedList<FlourWebSearchStageEvent>()

        let result = try await client.searchFloursOnWebWithBestFit(
            query: "De Zwaluw",
            mode: .auto,
            existingFlours: existingDB,
            routingMode: .bestFit,
            apiKey: "test-key",
            onStageEvent: { capturedStageEvents.append($0) }
        )

        #expect(result.resolvedMode == .millLineup)
        #expect(stage1UsedURLContext.value() == true)
        #expect(stage1StoredFalse.value() == true)
        #expect(stage2WasStatelessWithDossier.value() == true)
        // Stage 1 dossier had complete specs -> Stage 2 uses Helium (minimal)!
        #expect(capturedModels.all() == ["gemini-helium", "gemini-helium"])
        #expect(result.fetchedURLs.count == 2)
        #expect(result.flours.count == 2) // Duplicate [2] filtered by Decision 2!
        #expect(result.skippedExistingCount == 1)
        #expect(result.strippedUngroundedSpecCount == 2) // W=240 and "Type 630" stripped from Spelt!
        #expect(result.flours[0].wValue == 290)
        #expect(result.flours[1].wValue == nil)
        #expect(result.flours[1].classification == "")
        #expect(result.modelTrace.stages.count == 4) // Scope + Web Research + Verify & Structure + Grounding Audit

        // Verify all 4 graphical workflow stages emitted active -> completed transitions in order
        let stageEvents = capturedStageEvents.all()
        #expect(stageEvents.count == 8)
        #expect(stageEvents[0].stage == .scopeClassification && stageEvents[0].status == .active)
        #expect(stageEvents[1].stage == .scopeClassification && stageEvents[1].status == .completed && stageEvents[1].resolvedScope == .millLineup)
        #expect(stageEvents[2].stage == .webResearch && stageEvents[2].status == .active)
        #expect(stageEvents[3].stage == .webResearch && stageEvents[3].status == .completed)
        #expect(stageEvents[4].stage == .verifyAndStructure && stageEvents[4].status == .active)
        #expect(stageEvents[5].stage == .verifyAndStructure && stageEvents[5].status == .completed)
        #expect(stageEvents[6].stage == .groundingAudit && stageEvents[6].status == .active)
        #expect(stageEvents[7].stage == .groundingAudit && stageEvents[7].status == .completed)

        // Verify monotonic stage progress bands and positive ETA estimates for automated stages
        var previousEnd = 0.0
        for stage in FlourWebSearchStage.allCases {
            let range = stage.progressRange
            #expect(range.start >= previousEnd)
            #expect(range.end > range.start)
            if stage == .userSelection {
                #expect(stage.expectedDurationSeconds(routingMode: .bestFit, resolvedScope: .millLineup) == 0)
            } else {
                #expect(stage.expectedDurationSeconds(routingMode: .bestFit, resolvedScope: .millLineup) > 0)
            }
            previousEnd = range.end
        }
    }

    @Test("Best-Fit Single-Flour Fast Path Uses 1-Call Direct JSON and Recovers From Recitation Blocks")
    func bestFitFlourSearchRecoversFromRecitationErrors() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/flour-recitation-recovery")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/flour-recitation-recovery")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let callCounter = LockedCounter()
        let retryDroppedURLContextWithSchema = LockedFlag()

        let recitationSSE = """
        event: error
        data: {"event_type":"error","error":{"message":"Request blocked due to copyright/recitation content. Please modify your input and retry."}}

        """

        let finalJSON = """
        {"summary":"Found Molino Grassi Tipo 00.","has_more_new_flours":false,"additional_new_flours_count":null,"flours":[{"brand":"Molino Grassi","name":"Tipo 00","country":"Italy","classification":"Tipo 00","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":12.5,"ash_percent":0.55,"w_value":280,"pl_ratio":0.55,"water_absorption_percent":62,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Pizza, focaccia","notes":"Balanced medium-strong flour.","source_note":"Mill page","source_url":"https://www.molinograssi.it/tipo-00"}]}
        """

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let json = """
            {
              "answers": {
                "w_contradicted_0": { "type": "noul", "noul": 0.05, "confidence": 0.95 },
                "cls_0": { "type": "noul", "noul": 0.96, "confidence": 0.96 }
              }
            }
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            let step = callCounter.next()
            let bodyObj = Self.parseRequestJSON(request)
            let sse: String
            switch step {
            case 1:
                // Single-flour direct call (with url_context + schema) hits recitation filter!
                sse = recitationSSE
            default:
                // Automatic retry drops url_context, keeps google_search + schema, and completes in 1 call (no Stage 2 needed!)
                let tools = (bodyObj["tools"] as? [[String: Any]] ?? []).compactMap { $0["type"] as? String }
                if tools == ["google_search"] && bodyObj["response_format"] != nil && (bodyObj["store"] as? Bool) == false {
                    retryDroppedURLContextWithSchema.setTrue()
                }
                let escaped = Self.escapeForJSONString(finalJSON)
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_single_direct_ok","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_single_direct_ok","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            }
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        let result = try await client.searchFloursOnWebWithBestFit(
            query: "Molino Grassi Tipo 00",
            mode: .singleFlour,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(retryDroppedURLContextWithSchema.value() == true)
        #expect(callCounter.value() == 2) // 1 blocked + 1 direct recovery; Stage 2 completely skipped!
        #expect(result.flours.count == 1)
        #expect(result.flours.first?.brand == "Molino Grassi")
        #expect(result.flours.first?.wValue == 280)
    }

    @Test("Bread-Baking Filter Discards Non-Bread Flours Early Locally and Via Decision 2 While Keeping Bread & Blending Flours")
    func breadSuitabilityFilterDiscardsNonBreadEarly() async throws {
        // 1. Prompt guidance and Stage 1/2 system instructions discard non-bread flours right from discovery
        #expect(FlourSearchMode.millLineup.promptGuidance.contains("BREAD-BAKING"))
        #expect(FlourWebSearchPromptBuilder.researchSystemInstruction.contains("Discard Non-Bread Flours Immediately"))
        #expect(FlourWebSearchPromptBuilder.verificationSystemInstruction.contains("Bread-Baking Suitability Filter"))

        // 2. Deterministic filter catches unmistakable non-bread products across EN/NL/DE/FR/IT
        let nonBreadSamples: [DiscoveredFlourCandidate] = [
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Banketbloem", country: "Netherlands", recommendedUses: "Cakes, cookies"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Zeeuwse Bloem", country: "Netherlands", recommendedUses: "Pastries, biscuits"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Zelfrijzend Bakmeel", country: "Netherlands"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Pannenkoekenmeel", country: "Netherlands"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Oliebollenmix", country: "Netherlands"),
            DiscoveredFlourCandidate(brand: "Molino Caputo", name: "Pasticceria Tipo 00", country: "Italy", classification: "Tipo 00", recommendedUses: "Cakes, tarts"),
            DiscoveredFlourCandidate(brand: "Moulins Bourgeois", name: "Farine T45 Pâtissière", country: "France", classification: "T45", recommendedUses: "Cakes, pastry"),
            DiscoveredFlourCandidate(brand: "Adler-Mühle", name: "Weizenmehl Type 405", country: "Germany", classification: "Type 405", recommendedUses: "Cakes, cookies, pancakes"),
            DiscoveredFlourCandidate(brand: "Mill", name: "Paneermeel", country: "Netherlands"),
            DiscoveredFlourCandidate(brand: "Mill", name: "Amandelmeel", country: "Netherlands", grainType: .other)
        ]
        for sample in nonBreadSamples {
            #expect(FlourWebSearchPromptBuilder.isClearlyNonBreadFlour(sample) == true, "Expected non-bread filter to discard \(sample.name)")
        }

        // 3. Deterministic filter NEVER discards genuine bread-baking or artisan bread-blending flours
        let breadSamples: [DiscoveredFlourCandidate] = [
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Patentbloem", country: "Netherlands", recommendedUses: "Artisan bread, sourdough"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Volkoren Roggemeel", country: "Netherlands", grainType: .rye, recommendedUses: "Rye sourdough, country loaves"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Biologische Speltbloem", country: "Netherlands", grainType: .spelt, recommendedUses: "Spelt bread, rolls"),
            DiscoveredFlourCandidate(brand: "De Zwaluw", name: "Donker Meergranen Broodmix", country: "Netherlands", grainType: .multigrain, recommendedUses: "Multigrain bread"),
            DiscoveredFlourCandidate(brand: "Molino Caputo", name: "Tipo 00 Pizzeria", country: "Italy", classification: "Tipo 00", recommendedUses: "Neapolitan pizza, focaccia"),
            DiscoveredFlourCandidate(brand: "Molino Caputo", name: "Semola Rimacinata", country: "Italy", grainType: .durum, recommendedUses: "Semolina bread, pane di Altamura"),
            DiscoveredFlourCandidate(brand: "Moulins Viron", name: "Rétrodor T65", country: "France", classification: "T65", recommendedUses: "Baguettes, country loaves")
        ]
        for sample in breadSamples {
            #expect(FlourWebSearchPromptBuilder.isClearlyNonBreadFlour(sample) == false, "Expected bread flour to be kept: \(sample.name)")
        }

        // 4. End-to-end pipeline: local filter discards "Pannenkoekenmeel" BEFORE Stage 3,
        //    and Decision 2 `bread_1` discards a subtler non-bread "Special Bloem" (pBread = 0.14)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/flour-bread-only")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/flour-bread-only")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let interactionCalls = LockedCounter()
        let stage3JSON = """
        {
          "summary": "Found flours from De Zwaluw.",
          "has_more_new_flours": false,
          "additional_new_flours_count": null,
          "flours": [
            {
              "brand": "De Zwaluw",
              "name": "Pannenkoekenmeel",
              "country": "Netherlands",
              "classification": "",
              "grain_type": "Multigrain",
              "milling_method": "Stone-Milled",
              "protein_percent": 10.0,
              "ash_percent": null,
              "w_value": null,
              "pl_ratio": null,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Pancakes",
              "notes": "Pancake mix.",
              "source_note": "Mill page",
              "source_url": "https://dezwaluw.nl/pannenkoeken"
            },
            {
              "brand": "De Zwaluw",
              "name": "Tarwebloem Patent",
              "country": "Netherlands",
              "classification": "Patentbloem",
              "grain_type": "Wheat",
              "milling_method": "Roller-Milled",
              "protein_percent": 12.5,
              "ash_percent": 0.55,
              "w_value": null,
              "pl_ratio": null,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Sourdough, artisan bread",
              "notes": "Good bread flour.",
              "source_note": "Mill page",
              "source_url": "https://dezwaluw.nl/patent"
            },
            {
              "brand": "De Zwaluw",
              "name": "Fijne Special Bloem",
              "country": "Netherlands",
              "classification": "",
              "grain_type": "Wheat",
              "milling_method": "Roller-Milled",
              "protein_percent": 8.5,
              "ash_percent": 0.42,
              "w_value": null,
              "pl_ratio": null,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Delicate sponges and shortcrust",
              "notes": "Very low protein soft wheat.",
              "source_note": "Mill page",
              "source_url": "https://dezwaluw.nl/fijne"
            }
          ]
        }
        """

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { _ in
            let step = interactionCalls.next()
            let sse: String
            if step == 1 {
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_bread_s1","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"Tarwebloem Patent 12.5% protein. Fijne Special Bloem 8.5% protein.","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_bread_s1","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            } else {
                let escaped = Self.escapeForJSONString(stage3JSON)
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_bread_s2","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_bread_s2","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            }
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            // After Pannenkoekenmeel is removed locally, index 0 = Tarwebloem Patent (bread=0.97), index 1 = Fijne Special Bloem (bread=0.14)
            let json = """
            {
              "answers": {
                "bread_0": { "type": "noul", "noul": 0.97, "confidence": 0.97 },
                "cls_0": { "type": "noul", "noul": 0.95, "confidence": 0.95 },
                "bread_1": { "type": "noul", "noul": 0.14, "confidence": 0.86 }
              }
            }
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        let result = try await client.searchFloursOnWebWithBestFit(
            query: "De Zwaluw flours",
            mode: .millLineup,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(result.flours.count == 1)
        #expect(result.flours.first?.name == "Tarwebloem Patent")
        #expect(result.skippedNonBreadCount == 2) // 1 local (Pannenkoekenmeel) + 1 Decision 2 (Fijne Special Bloem)
    }

    @Test("Statutory Spec Enricher Fills European Type Ash % and Whole-Grain Extraction % Without Overwriting Spec-Sheet Values")
    func statutorySpecEnrichmentAndStage2SearchTool() throws {
        // 1. Stage 2 verification request includes google_search for filling missing published specs
        let verifyBody = GeminiInteractionsClient.makeFlourVerificationRequestBody(
            model: .carbon,
            thinkingLevel: "medium",
            previousInteractionId: "v1_stage1",
            systemInstruction: FlourWebSearchPromptBuilder.verificationSystemInstruction,
            userPrompt: "Verify L'Émilie T65"
        )
        let tools = try #require(verifyBody["tools"] as? [[String: Any]])
        #expect(tools.contains(where: { ($0["type"] as? String) == "google_search" }))

        // 2. French T-codes -> statutory ash %
        let emilie = DiscoveredFlourCandidate(brand: "Minoterie Girardeau", name: "Farine l'Émilie T65", country: "France", classification: "T65 Label Rouge", grainType: .wheat, proteinPercent: 11.5)
            .enrichedWithStatutorySpecs()
        #expect(emilie.ashPercent == 0.65)
        #expect(emilie.extractionRatePercent == nil)

        let t150 = DiscoveredFlourCandidate(brand: "Mill", name: "Farine Intégrale T150", country: "France", classification: "T150", grainType: .wholeWheat, proteinPercent: 12.5)
            .enrichedWithStatutorySpecs()
        #expect(t150.ashPercent == 1.50)
        #expect(t150.extractionRatePercent == 100.0)

        // 3. German DIN Type codes -> statutory ash %
        let type550 = DiscoveredFlourCandidate(brand: "De Zuidmolen", name: "Duitse Tarwebloem Type 550", country: "Germany", classification: "Type 550", grainType: .wheat)
            .enrichedWithStatutorySpecs()
        #expect(type550.ashPercent == 0.55)

        let type1050 = DiscoveredFlourCandidate(brand: "De Zuidmolen", name: "Duits Tarwemeel Type 1050", country: "Germany", classification: "Type 1050", grainType: .wheat)
            .enrichedWithStatutorySpecs()
        #expect(type1050.ashPercent == 1.05)

        let type1370 = DiscoveredFlourCandidate(brand: "De Zuidmolen", name: "Duits Roggemeel Type 1370", country: "Germany", classification: "Type 1370", grainType: .rye)
            .enrichedWithStatutorySpecs()
        #expect(type1370.ashPercent == 1.37)

        // 4. Italian Tipo codes -> statutory ash %
        let tipo00 = DiscoveredFlourCandidate(brand: "Molino Caputo", name: "Pizzeria", country: "Italy", classification: "Tipo 00", grainType: .wheat)
            .enrichedWithStatutorySpecs()
        #expect(tipo00.ashPercent == 0.55)

        // 5. Wholemeal / Volkoren -> 100% extraction without inventing ash
        let volkoren = DiscoveredFlourCandidate(brand: "De Hoop", name: "Volkoren Roggemeel Biologisch", country: "Netherlands", classification: "Volkoren roggemeel", grainType: .rye)
            .enrichedWithStatutorySpecs()
        #expect(volkoren.extractionRatePercent == 100.0)
        #expect(volkoren.ashPercent == nil)

        // 6. Never overwrites an explicit mill spec-sheet value
        let customAsh = DiscoveredFlourCandidate(brand: "Minoterie Girardeau", name: "L'Émilie T65", country: "France", classification: "T65", grainType: .wheat, ashPercent: 0.62, extractionRatePercent: 78)
            .enrichedWithStatutorySpecs()
        #expect(customAsh.ashPercent == 0.62)
        #expect(customAsh.extractionRatePercent == 78)
    }

    @Test("Multi-Stage Flour Search Injects Existing Flours Into Stage 2, Shows Specs in Stage 3, and Blocks Zuidmolen T65 Duplicates")
    func multiStageFlourSearchBlocksZuidmolenT65DuplicateEndToEnd() async throws {
        let existingFrans65 = FlourProfile(
            id: "zuidmolen-frans-65",
            brand: "De Zuidmolen",
            name: "Frans type 65",
            country: "Netherlands",
            classification: "Type 65",
            grainType: .wheat,
            millingMethod: .rollerMilled,
            proteinPercent: 11.0,
            ashPercent: 0.65,
            isOrganic: false,
            sourceURL: "https://www.de-zuidmolen.nl/franse-tarwebloem-type-65"
        )

        // 1. Stage 2 verification prompt ALWAYS carries the compact DB exclusion list (even statelessly!)
        let statelessStage2Prompt = FlourWebSearchPromptBuilder.buildVerificationPrompt(
            query: "De Zuidmolen",
            resolvedMode: .millLineup,
            inlineResearchDossier: "Franse tarwebloem type 65: 11.0% protein, 0.65% ash.",
            citations: [],
            existingFlours: [existingFrans65]
        )
        #expect(statelessStage2Prompt.contains("Already in BakerCalc Flour Database"))
        #expect(statelessStage2Prompt.contains("Frans type 65"))
        #expect(statelessStage2Prompt.contains("11.0% prot"))
        #expect(statelessStage2Prompt.contains("0.65% ash"))

        // 2. Stage 3 audit input places Existing DB Flours & Candidates with full technical properties & URLs side-by-side
        let candidateT65 = DiscoveredFlourCandidate(
            brand: "De Zuidmolen",
            name: "Franse tarwebloem type 65",
            country: "Netherlands",
            classification: "Type 65",
            grainType: .wheat,
            millingMethod: .rollerMilled,
            proteinPercent: 11.0,
            ashPercent: 0.65,
            isOrganic: false,
            sourceURL: "https://www.de-zuidmolen.nl/franse-tarwebloem-type-65"
        )
        let auditInput = GeminiInteractionsClient.buildFlourGroundingAuditInput(
            researchDossier: "Stage 1 notes...",
            existingFlours: [existingFrans65],
            candidates: [candidateT65]
        )
        #expect(auditInput.contains("protein=11.0%"))
        #expect(auditInput.contains("ash=0.65%"))
        #expect(auditInput.contains("Roller-Milled"))
        #expect(auditInput.contains("url=https://www.de-zuidmolen.nl/franse-tarwebloem-type-65"))
        let existingRange = try #require(auditInput.range(of: "### Existing BakerCalc Database Flours"))
        let dossierRange = try #require(auditInput.range(of: "### Stage 1 Web Research Dossier"))
        #expect(existingRange.lowerBound < dossierRange.lowerBound)

        // 3. relevantExistingFlours with candidateBrands finds Zuidmolen DB entries even if query omits the mill name
        let matchedByCandidateBrand = FlourWebSearchPromptBuilder.relevantExistingFlours(
            for: "French baguette flour",
            candidateBrands: ["Zuidmolen"],
            in: [existingFrans65] + EuropeanFlourCatalog.allFlours
        )
        #expect(matchedByCandidateBrand.contains(where: { $0.id == "zuidmolen-frans-65" }))

        // 4. End-to-end Best-Fit pipeline: Stage 2 receives existing DB list AND drops "Franse tarwebloem type 65"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/zuidmolen-dedup")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/zuidmolen-dedup")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let interactionCalls = LockedCounter()
        let stage2SawExistingList = LockedFlag()

        let stage2JSON = """
        {
          "summary": "Found Zuidmolen flours.",
          "has_more_new_flours": false,
          "additional_new_flours_count": null,
          "flours": [
            {
              "brand": "De Zuidmolen",
              "name": "Franse tarwebloem type 65",
              "country": "Netherlands",
              "classification": "Type 65",
              "grain_type": "Wheat",
              "milling_method": "Roller-Milled",
              "protein_percent": 11.0,
              "ash_percent": 0.65,
              "w_value": null,
              "pl_ratio": null,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Baguettes, country loaves",
              "notes": "French T65 bread flour.",
              "source_note": "Official mill page",
              "source_url": "https://www.de-zuidmolen.nl/franse-tarwebloem-type-65"
            },
            {
              "brand": "De Zuidmolen",
              "name": "Duitse tarwebloem type 550",
              "country": "Netherlands",
              "classification": "Type 550",
              "grain_type": "Wheat",
              "milling_method": "Roller-Milled",
              "protein_percent": 11.5,
              "ash_percent": 0.55,
              "w_value": null,
              "pl_ratio": null,
              "water_absorption_percent": null,
              "falling_number_seconds": null,
              "extraction_rate_percent": null,
              "is_organic": false,
              "recommended_uses": "Rolls, white bread",
              "notes": "German Type 550 bread flour.",
              "source_note": "Official mill page",
              "source_url": "https://www.de-zuidmolen.nl/duitse-tarwebloem-type-550"
            }
          ]
        }
        """

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            let step = interactionCalls.next()
            let bodyObj = Self.parseRequestJSON(request)
            let sse: String
            if step == 1 {
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_zm_s1","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"Franse tarwebloem type 65: 11.0% protein, 0.65% ash. Duitse tarwebloem type 550: 11.5% protein, 0.55% ash.","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_zm_s1","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            } else {
                if let inputText = bodyObj["input"] as? String,
                   inputText.contains("Already in BakerCalc Flour Database"),
                   inputText.contains("Frans type 65") {
                    stage2SawExistingList.setTrue()
                }
                let escaped = Self.escapeForJSONString(stage2JSON)
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_zm_s2","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_zm_s2","status":"completed"},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            }
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            // Only Duitse tarwebloem type 550 reaches Stage 3 because Franse tarwebloem type 65 is already filtered!
            let json = """
            {
              "answers": {
                "bread_0": { "type": "noul", "noul": 0.96, "confidence": 0.96 },
                "cls_0": { "type": "noul", "noul": 0.95, "confidence": 0.95 },
                "dup_0": { "type": "noul", "noul": 0.04, "confidence": 0.96 }
              }
            }
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        let result = try await client.searchFloursOnWebWithBestFit(
            query: "Zuidmolen",
            mode: .millLineup,
            existingFlours: [existingFrans65],
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(stage2SawExistingList.value() == true)
        #expect(result.skippedExistingCount == 1)
        #expect(result.flours.count == 1)
        #expect(result.flours.first?.name == "Duitse tarwebloem type 550")
    }

    // MARK: - 6. Token-Efficiency Optimizations & Telemetry Tests

    @Test("SSE Usage Parser Captures Cached & Tool-Use Tokens and Estimates Stage USD Costs")
    func tokenTelemetryAndCostEstimation() {
        let sse = "data: {\"interaction\":{\"id\":\"v1_tel\",\"status\":\"completed\",\"usage\":{\"total_input_tokens\":6000,\"total_cached_tokens\":4000,\"total_tool_use_tokens\":12000,\"total_output_tokens\":800,\"total_thought_tokens\":400,\"total_tokens\":19200}},\"event_type\":\"interaction.completed\"}"
        var parser = InteractionSSEParser()
        _ = parser.feedLine(sse)
        let event = parser.flushFrame()

        guard case .completed(_, _, _, let usage?) = event else {
            Issue.record("Expected completed event with usage")
            return
        }
        #expect(usage.inputTokens == 6000)
        #expect(usage.cachedTokens == 4000)
        #expect(usage.uncachedInputTokens == 2000)
        #expect(usage.toolUseTokens == 12000)
        #expect(usage.thoughtTokens == 400)
        #expect(usage.outputTokens == 800)
        #expect(usage.compactSummary.contains("4,000 cached"))
        #expect(usage.compactSummary.contains("12,000 tools"))
        #expect(usage.detailedBreakdown.contains("Cached: 4,000 (67%)"))

        // Cost check on Neon ($3 in, $15 out/thought, $0.15 cached):
        // ((2000 + 12000) * 3 + 4000 * 0.15 + 1200 * 15) / 1e6 = (42000 + 600 + 18000) / 1e6 = $0.0606
        let neonCost = usage.estimatedCostUSD(forModelCode: GeminiAuditModel.neon.rawValue)
        #expect(abs(neonCost - 0.0606) < 0.0001)

        // Combining sums cachedTokens & toolUseTokens across stages
        let stage2Usage = AuditUsageStats(inputTokens: 1000, outputTokens: 200, thoughtTokens: 0, totalTokens: 1200, cachedTokens: 500, toolUseTokens: 0)
        let combined = AuditUsageStats.combining([usage, stage2Usage])
        #expect(combined?.cachedTokens == 4500)
        #expect(combined?.toolUseTokens == 12000)

        let trace = WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Consult", modelName: "Gemini 4 Neon", modelCode: GeminiAuditModel.neon.rawValue, usage: usage),
            WorkflowStageTrace(stageLabel: "Proposals", modelName: "Gemini 3.5 Flash-Lite", modelCode: GeminiSpecializedModel.flashLite, usage: stage2Usage)
        ])
        #expect(trace.estimatedCostUSD != nil)
        #expect(trace.detailedBreakdown.contains("19,200 tok"))
    }

    @Test("Flour Optimizations: Zero DB Dump on Unknown Mill, Local Scope Classifier, Clear Bread & Unmeasurable W Helpers")
    func flourTokenEfficiencyHelpers() {
        let catalog = EuropeanFlourCatalog.allFlours

        // 1. Unknown new mill must return [] instead of dumping all 81 built-in flours!
        let unknownExcluded = FlourWebSearchPromptBuilder.relevantExistingFlours(
            for: "Bäckerei Mühle Sonnenhof flours",
            in: catalog
        )
        #expect(unknownExcluded.isEmpty)

        // 2. Local scope classifier resolves unambiguous queries without a Decision 2 call
        #expect(FlourWebSearchPromptBuilder.classifyScopeLocally("Windkorenmolen De Zwaluw flours") == .millLineup)
        #expect(FlourWebSearchPromptBuilder.classifyScopeLocally("Drax Mühle Weizen & Dinkel") == .millLineup)
        #expect(FlourWebSearchPromptBuilder.classifyScopeLocally("Molino Pasini Tipo 00 Verde") == .singleFlour)
        #expect(FlourWebSearchPromptBuilder.classifyScopeLocally("Foricher T65") == .singleFlour)
        #expect(FlourWebSearchPromptBuilder.classifyScopeLocally("De Zwaluw") == nil) // ambiguous -> Decision 2

        // 3. Deterministic clear-bread & unmeasurable-W detection
        let t65 = DiscoveredFlourCandidate(brand: "Foricher", name: "Bagatelle T65", country: "France", classification: "T65", grainType: .wheat, proteinPercent: 11.5)
        let mysteryLowProtein = DiscoveredFlourCandidate(brand: "Mill", name: "Fijne Special Bloem", country: "Netherlands", grainType: .wheat, proteinPercent: 8.5, recommendedUses: "Delicate sponges")
        let rye = DiscoveredFlourCandidate(brand: "Mill", name: "Volkoren Roggemeel", country: "Netherlands", grainType: .rye, wValue: 180)
        #expect(FlourWebSearchPromptBuilder.isClearlyBreadFlour(t65) == true)
        #expect(FlourWebSearchPromptBuilder.isClearlyBreadFlour(mysteryLowProtein) == false)
        #expect(FlourWebSearchPromptBuilder.hasUnmeasurableWValue(rye) == true)
        #expect(FlourWebSearchPromptBuilder.hasUnmeasurableWValue(t65) == false)
    }

    @Test("Baker Chat Optimizations: Compact Recipe Diff, Context Slicing, Pruned Schema, and Windowed Fallback")
    func bakerChatTokenEfficiencyHelpers() throws {
        let baseInput = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        let baseSolved = BakerMathSolver.solve(baseInput)
        let baseSnap = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: "Country Loaf",
            bakerNotes: "1. Bulk: 4h at 22C.",
            loafCount: 2,
            input: baseInput,
            solved: baseSolved,
            context: BakingContext(ambientTempC: "22°C")
        )

        let editedInput = RecipeInput(flourGrams: 1000, waterPercent: 72, levainPercent: 20, saltPercent: 2)
        let editedSolved = BakerMathSolver.solve(editedInput)
        let editedSnap = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: "Country Loaf",
            bakerNotes: "1. Bulk: 4h at 22C.",
            loafCount: 2,
            input: editedInput,
            solved: editedSolved,
            context: BakingContext(ambientTempC: "19°C")
        )

        let diff = try #require(BakerChatPromptBuilder.buildRecipeDiff(from: baseSnap, to: editedSnap))
        #expect(diff.contains("True Hydration: 75% → 72%"))
        #expect(diff.contains("Ambient Temp: 22°C → 19°C"))
        #expect(!diff.contains("Salt:")) // Unchanged fields omitted!

        let turnInput = BakerChatPromptBuilder.buildTurnInput(
            question: "How long for bulk now?",
            recipeContext: "VERY LONG FULL SNAPSHOT THAT SHOULD NOT BE REPEATED",
            isFirstTurn: false,
            recipeChangedSinceLastTurn: true,
            recipeDiff: diff
        )
        #expect(turnInput.contains("True Hydration: 75% → 72%"))
        #expect(!turnInput.contains("VERY LONG FULL SNAPSHOT"))

        // Context slicing strips Flour Database Specs & Audit Summary for formula-only extraction
        let verboseCtx = """
        ### 1. Formula & Process
        - **Recipe Name:** Country Loaf
        - **Water:** Total Water: 750.0 g | True Hydration: 75.0%
        - **Current Method / Baker's Notes:** Very long notes...

        ### Selected Flour Specifications (From BakerCalc Flour Database)
        - **100%:** Huge flour technical datasheet...

        ### Latest AI Recipe Check Summary (Already Completed Earlier)
        - **Verdict:** Long verdict...
        """
        let sliced = BakerChatPromptBuilder.sliceContextForProposalExtraction(
            verboseCtx,
            scopeHints: BakerChatProposalGateDecision(hasConcreteChanges: true, changesFormula: true, changesMetadata: false, changesProcess: false)
        )
        #expect(sliced.contains("True Hydration: 75.0%"))
        #expect(!sliced.contains("Huge flour technical datasheet"))
        #expect(!sliced.contains("Very long notes"))
        #expect(!sliced.contains("Long verdict"))

        // Stateless fallback windows prior turns to last 8
        let manyTurns = (1...14).map { BakerChatHistoryTurn(isUser: $0 % 2 == 1, text: "Turn \($0)") }
        let fallback = BakerChatPromptBuilder.buildStatelessFallbackInput(
            recipeContext: "Recipe",
            priorTurns: manyTurns,
            question: "Latest?"
        )
        #expect(!fallback.contains("Turn 1\n"))
        #expect(!fallback.contains("Turn 6"))
        #expect(fallback.contains("Turn 7"))
        #expect(fallback.contains("Turn 14"))
    }

    @Test("Recipe Audit Prompt Deduplication Omits Markdown Output Structure & Empty Fields")
    func auditPromptTokenDeduplication() {
        let sys = RecipeAuditPromptBuilder.buildSystemInstruction()
        #expect(!sys.contains("### Output Structure")) // Superseded by JSON Schema!
        #expect(sys.contains("### Analytical Framework"))
        #expect(sys.contains("formula_patch"))

        let input = RecipeInput(flourGrams: 1000, waterPercent: 72, levainPercent: 20, saltPercent: 2)
        let solved = BakerMathSolver.solve(input)
        let prompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: "Simple Sourdough",
            bakerNotes: "",
            loafCount: 2,
            input: input,
            solved: solved,
            context: BakingContext(ambientTempC: "21°C")
        )
        #expect(!prompt.contains("Not specified"))
        #expect(!prompt.contains("Commercial Yeast"))
        #expect(prompt.contains("**Unspecified:**"))
        #expect(ModelRoutingPlan.isComplexRecipe(input: input, solved: solved, context: BakingContext(ambientTempC: "21°C")) == false)
        #expect(ModelRoutingPlan.isComplexRecipe(input: input, solved: solved, context: BakingContext(specificQuestions: "Why dense crumb?")) == true)
    }

    @Test("Tier 3 Optimizations: Adaptive Flour Stage 2 Downgrade, Hidden Thinking Summaries Off, and Output Ceilings")
    func adaptiveFlourStage2AndHiddenThinkingSummaries() {
        // Adaptive Mill-Lineup Stage 2 routing: Helium (minimal) when Stage 1 dossier is complete, Helium (medium) when search gaps exist
        let leanStage2 = ModelRoutingPlan.flourWebSearchVerification(mode: .bestFit, resolvedScope: .millLineup, needsFollowUpSearch: false)
        #expect(leanStage2 == WorkflowStageConfig(model: .helium, thinkingLevel: "minimal"))

        let deepStage2 = ModelRoutingPlan.flourWebSearchVerification(mode: .bestFit, resolvedScope: .millLineup, needsFollowUpSearch: true)
        #expect(deepStage2 == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))

        // Hidden Stage 2 verification omits thinking_summaries by default
        let verifyBody = GeminiInteractionsClient.makeFlourVerificationRequestBody(
            model: .helium,
            thinkingLevel: "low",
            previousInteractionId: nil,
            systemInstruction: FlourWebSearchPromptBuilder.verificationSystemInstruction,
            userPrompt: "Test dossier",
            enableGoogleSearch: false
        )
        let verifyGen = verifyBody["generation_config"] as? [String: Any]
        #expect(verifyGen?["thinking_summaries"] == nil)

        // Stage 1 Auto-Fill with includeThinkingSummaries: false omits thinking_summaries and honors maxOutputTokens
        let stage1Body = GeminiInteractionsClient.makeFlourWebSearchRequestBody(
            model: .helium,
            systemInstruction: FlourWebSearchPromptBuilder.singleFlourSystemInstruction,
            userPrompt: "Caputo Manitoba",
            includeStructuredSchema: true,
            includeURLContext: true,
            thinkingLevel: "medium",
            store: false,
            includeThinkingSummaries: false,
            maxOutputTokens: 12_288
        )
        let stage1Gen = stage1Body["generation_config"] as? [String: Any]
        #expect(stage1Gen?["thinking_summaries"] == nil)
        #expect((stage1Gen?["max_output_tokens"] as? Int) == 12_288)

        // Flash-Lite proposal extraction sets 4096 output ceiling
        let extractBody = GeminiInteractionsClient.makeProposalExtractionRequestBody(
            modelCode: GeminiSpecializedModel.flashLite,
            thinkingLevel: "minimal",
            systemInstruction: BakerChatPromptBuilder.proposalExtractionSystemInstruction,
            userPrompt: "Extract proposals"
        )
        let extractGen = extractBody["generation_config"] as? [String: Any]
        #expect((extractGen?["max_output_tokens"] as? Int) == 4_096)

        // URL Context selectivity guardrails present in Flour prompts
        #expect(FlourWebSearchPromptBuilder.singleFlourSystemInstruction.contains("AT MOST 1"))
        #expect(FlourWebSearchPromptBuilder.researchSystemInstruction.contains("AT MOST 2–3"))
    }

    @Test("Tier 3 Optimizations: Baker Chat Zero-Token Local Pre-Router and Proposal Pre-Gate")
    func bakerChatLocalPreRoutingAndProposalPreGate() {
        // Unmistakable simple glossary & conversion queries bypass Stage 0 Decision 2
        #expect(BakerChatPromptBuilder.classifyTurnLocally("What is autolyse?")?.complexity == .simple)
        #expect(BakerChatPromptBuilder.classifyTurnLocally("What is autolyse?")?.needsWebSearch == false)
        #expect(BakerChatPromptBuilder.classifyTurnLocally("Convert 5g fresh yeast to instant yeast")?.complexity == .simple)

        // Recipe edits, troubleshooting, and commercial flour lookups defer to Decision 2
        #expect(BakerChatPromptBuilder.classifyTurnLocally("Adjust my recipe hydration for 18C kitchen") == nil)
        #expect(BakerChatPromptBuilder.classifyTurnLocally("What is the W value of Caputo Cuoco?") == nil)
        #expect(BakerChatPromptBuilder.classifyTurnLocally("Why did my dough collapse during bulk?") == nil)

        // Stage 2a local pre-gate skips purely explanatory replies while preserving actionable proposals
        #expect(BakerChatPromptBuilder.replyClearlyHasNoRecipeProposal(
            question: "What is autolyse?",
            reply: "Autolyse is a rest of flour and water before salt or starter so enzymes begin gluten development."
        ) == true)
        #expect(BakerChatPromptBuilder.replyClearlyHasNoRecipeProposal(
            question: "Should I tweak hydration?",
            reply: "Drop hydration to 72% and shorten bulk fermentation to 3.5 hours."
        ) == false)
    }

    @Test("Tier 3 Optimizations: Recipe Audit and Flour Search Caches Return Zero-Token Hits and Auto-Invalidate")
    func recipeAuditAndFlourSearchCaches() throws {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. RecipeAuditResultCache
        var auditCache = RecipeAuditResultCache(maxEntries: 2, ttlSeconds: 300)
        let report = RecipeAuditReport(
            verdict: AuditVerdict(
                summary: "Good formula.",
                viability: .optimal,
                mathChecksOut: true,
                mathVerificationNote: "Verified",
                biggestRisk: "None"
            ),
            benchmarks: [],
            recommendations: [],
            missingVariables: [],
            revisedBakingSteps: nil,
            revisedBakersNotes: nil
        )
        let liveAudit = RecipeAuditResult(
            interactionId: "v1_live_1",
            status: "completed",
            model: .neon,
            report: report,
            thoughtSummary: nil,
            usage: AuditUsageStats(inputTokens: 2500, outputTokens: 800, thoughtTokens: 400, totalTokens: 3700),
            elapsedSeconds: 4.2
        )

        let key1 = RecipeAuditResultCache.makeKey(auditPrompt: "Formula A", routingMode: .bestFit)
        let key1Manual = RecipeAuditResultCache.makeKey(auditPrompt: "Formula A", routingMode: .manualCarbon)
        #expect(key1 != key1Manual)

        auditCache.store(liveAudit, forKey: key1, now: baseDate)
        let hit = auditCache.lookup(forKey: key1, now: baseDate.addingTimeInterval(60))
        #expect(hit != nil)
        #expect(hit?.usage?.totalTokens == 0)
        #expect(hit?.elapsedSeconds == 0.0)
        #expect(hit?.modelTrace.compactSummary == "Local Cache")
        #expect(hit?.report.verdict.summary == "Good formula.")

        // TTL expiry
        #expect(auditCache.lookup(forKey: key1, now: baseDate.addingTimeInterval(301)) == nil)

        // LRU eviction (maxEntries = 2)
        let keyA = RecipeAuditResultCache.makeKey(auditPrompt: "A", routingMode: .bestFit)
        let keyB = RecipeAuditResultCache.makeKey(auditPrompt: "B", routingMode: .bestFit)
        let keyC = RecipeAuditResultCache.makeKey(auditPrompt: "C", routingMode: .bestFit)
        auditCache.store(liveAudit, forKey: keyA, now: baseDate)
        auditCache.store(liveAudit, forKey: keyB, now: baseDate.addingTimeInterval(1))
        _ = auditCache.lookup(forKey: keyA, now: baseDate.addingTimeInterval(2)) // touch A so B is LRU
        auditCache.store(liveAudit, forKey: keyC, now: baseDate.addingTimeInterval(3))
        #expect(auditCache.count == 2)
        #expect(auditCache.lookup(forKey: keyA, now: baseDate.addingTimeInterval(4)) != nil)
        #expect(auditCache.lookup(forKey: keyB, now: baseDate.addingTimeInterval(4)) == nil)
        #expect(auditCache.lookup(forKey: keyC, now: baseDate.addingTimeInterval(4)) != nil)

        // 2. FlourWebSearchResultCache
        var flourCache = FlourWebSearchResultCache(maxEntries: 4, ttlSeconds: 86_400)
        let candidate = DiscoveredFlourCandidate(
            brand: "De Zwaluw",
            name: "Patentbloem",
            country: "Netherlands",
            classification: "Patentbloem",
            grainType: .wheat,
            millingMethod: .rollerMilled,
            proteinPercent: 12.6
        )
        let liveSearch = FlourWebSearchResult(
            interactionId: "v1_flour_1",
            model: .helium,
            query: "De Zwaluw",
            resolvedMode: .millLineup,
            summary: "Found 1 flour.",
            flours: [candidate],
            searchQueries: [],
            citations: [],
            thoughtSummary: nil,
            usage: AuditUsageStats(inputTokens: 4000, outputTokens: 600, thoughtTokens: 300, totalTokens: 4900),
            elapsedSeconds: 5.5
        )

        let dbBefore = [FlourProfile(id: "f1", brand: "De Zwaluw", name: "Volkoren", country: "Netherlands")]
        let dbAfterImport = dbBefore + [FlourProfile(id: "f2", brand: "De Zwaluw", name: "Patentbloem", country: "Netherlands")]

        let fKey1 = FlourWebSearchResultCache.makeKey(query: "  De Zwaluw ", mode: .millLineup, routingMode: .bestFit, existingFlours: dbBefore)
        let fKey1Same = FlourWebSearchResultCache.makeKey(query: "de zwaluw", mode: .millLineup, routingMode: .bestFit, existingFlours: dbBefore)
        let fKeyAfterImport = FlourWebSearchResultCache.makeKey(query: "De Zwaluw", mode: .millLineup, routingMode: .bestFit, existingFlours: dbAfterImport)
        #expect(fKey1 == fKey1Same)
        #expect(fKey1 != fKeyAfterImport) // Auto-invalidates when user imports a matching mill flour!

        flourCache.store(liveSearch, forKey: fKey1, now: baseDate)
        let flourHit = flourCache.lookup(forKey: fKey1Same, now: baseDate.addingTimeInterval(3_600))
        #expect(flourHit != nil)
        #expect(flourHit?.usage?.totalTokens == 0)
        #expect(flourHit?.flours.count == 1)
        #expect(flourHit?.modelTrace.compactSummary == "Local Cache")
        #expect(flourCache.lookup(forKey: fKey1Same, now: baseDate.addingTimeInterval(86_401)) == nil)
    }

    // MARK: - 10. Two-Phase Interactive Mill Lineup Workflow (Catalog -> Selection -> Targeted & Auto-Batched Deep Research)

    @Test("Two-Phase Mill Lineup Routing, Stage Lists, and DB-Independent Catalog Cache")
    func twoPhaseMillLineupRoutingStagesAndCaches() throws {
        // Routing across all 5 modes
        #expect(ModelRoutingPlan.flourLineupCatalogDiscovery(mode: .bestFit) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.flourLineupCatalogDiscovery(mode: .fastFreeTier) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.flourLineupCatalogDiscovery(mode: .manualHelium) == WorkflowStageConfig(model: .helium, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.flourLineupCatalogDiscovery(mode: .manualNeon) == WorkflowStageConfig(model: .neon, thinkingLevel: "medium"))
        #expect(ModelRoutingPlan.flourLineupCatalogDiscovery(mode: .manualCarbon) == WorkflowStageConfig(model: .carbon, thinkingLevel: "medium"))

        // Stage counts: 4 for Single Flour, 6 for Mill Lineup / Auto
        #expect(FlourWebSearchStage.stages(for: .singleFlour) == [.scopeClassification, .webResearch, .verifyAndStructure, .groundingAudit])
        #expect(FlourWebSearchStage.stages(for: .millLineup) == [.scopeClassification, .catalogDiscovery, .userSelection, .webResearch, .verifyAndStructure, .groundingAudit])
        #expect(FlourWebSearchStage.stages(for: .auto).count == 6)

        // MillLineupCatalogCache is DB-independent and returns 0-token hits across DB imports
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        var catalogCache = MillLineupCatalogCache(maxEntries: 2, ttlSeconds: 86_400)
        let entry1 = DiscoveredCatalogFlour(brand: "Shipton Mill", name: "Organic White No. 4", grainType: .wheat, isOrganic: true)
        let entry2 = DiscoveredCatalogFlour(brand: "Shipton Mill", name: "Organic Light Rye", grainType: .rye, isOrganic: true)
        let catalog = MillLineupCatalogResult(
            interactionId: "v1_cat_1",
            model: .helium,
            query: "Shipton Mill",
            millName: "Shipton Mill",
            country: "United Kingdom",
            summary: "UK organic artisan mill.",
            flours: [entry1, entry2],
            searchQueries: ["Shipton Mill flour range"],
            citations: [],
            usage: AuditUsageStats(inputTokens: 1200, outputTokens: 350, thoughtTokens: 100, totalTokens: 1650),
            elapsedSeconds: 4.1
        )
        let catKey = MillLineupCatalogCache.makeKey(query: "  Shipton Mill ", routingMode: .bestFit)
        let catKeySame = MillLineupCatalogCache.makeKey(query: "shipton mill", routingMode: .bestFit)
        #expect(catKey == catKeySame)
        catalogCache.store(catalog, forKey: catKey, now: baseDate)
        let lookedUpCat = catalogCache.lookup(forKey: catKeySame, now: baseDate.addingTimeInterval(600))
        let catHit = try #require(lookedUpCat)
        #expect(catHit.flours.count == 2)
        #expect(catHit.usage?.totalTokens == 0)
        #expect(catHit.elapsedSeconds == 0.0)
        #expect(catHit.modelTrace.compactSummary == "Local Cache")
        let expiredCat = catalogCache.lookup(forKey: catKeySame, now: baseDate.addingTimeInterval(86_401))
        #expect(expiredCat == nil)

        // FlourWebSearchResultCache isolates different Phase B user selections cleanly
        let selKeyA = FlourWebSearchResultCache.makeKey(
            query: "Shipton Mill",
            mode: .millLineup,
            routingMode: .bestFit,
            brandHint: "Shipton Mill",
            selectedFlourKeys: [entry1.canonicalSelectionKey]
        )
        let selKeyB = FlourWebSearchResultCache.makeKey(
            query: "Shipton Mill",
            mode: .millLineup,
            routingMode: .bestFit,
            brandHint: "Shipton Mill",
            selectedFlourKeys: [entry2.canonicalSelectionKey]
        )
        #expect(selKeyA != selKeyB)
    }

    @Test("Phase A discoverMillLineupCatalog Returns >12 Flours Without Cap, Filters Non-Bread, and Supports 400 Schema Fallback")
    func phaseACatalogDiscoveryUncappedAndFallback() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/catalog-phase-a")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/catalog-phase-a")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let callCounter = LockedCounter()
        let capturedModels = LockedList<String>()

        // Build 15 bread flours + 1 cake flour to verify no 12-item cap AND deterministic non-bread filtering
        let breadItemsJSON = (1...15).map { i in
            """
            {"name":"Artisan Bread Flour #\(i)","classification":"T65","grain_type":"Wheat","is_organic":\(i % 2 == 0 ? "true" : "false"),"product_url":"https://www.testmill.example/flour-\(i)"}
            """
        } + [
            """
            {"name":"Cakebloem Banket","classification":"","grain_type":"Wheat","is_organic":false,"product_url":null}
            """
        ]
        let catalogPayload = """
        {"mill_name":"Test Artisan Mill","country":"Netherlands","summary":"Full bread flour range.","has_more_in_catalog":false,"flours":[\(breadItemsJSON.joined(separator: ","))]}
        """

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { request in
            let step = callCounter.next()
            let bodyObj = Self.parseRequestJSON(request)
            if let model = bodyObj["model"] as? String {
                capturedModels.append(model)
            }
            if step == 1 {
                // Simulate HTTP 400 rejecting response_format with tools to verify automatic fallback
                let errJSON = #"{"error":{"message":"response_format schema is not supported with google_search tools"}}"#
                let resp = HTTPURLResponse(url: interactionsURL, statusCode: 400, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (resp, Data(errJSON.utf8))
            }
            let escaped = Self.escapeForJSONString(catalogPayload)
            let sse = """
            event: interaction.created
            data: {"interaction":{"id":"v1_cat_fallback_2","status":"in_progress"},"event_type":"interaction.created"}

            event: step.delta
            data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

            event: interaction.completed
            data: {"interaction":{"id":"v1_cat_fallback_2","status":"completed","usage":{"total_input_tokens":800,"total_output_tokens":420,"total_thought_tokens":80,"total_tokens":1300}},"event_type":"interaction.completed"}

            event: done
            data: [DONE]

            """
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        let catalog = try await client.discoverMillLineupCatalog(
            query: "Test Artisan Mill",
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(callCounter.value() == 2) // 400 -> automatic fallback succeeded!
        #expect(capturedModels.all() == ["gemini-helium", "gemini-helium"])
        #expect(catalog.millName == "Test Artisan Mill")
        #expect(catalog.flours.count == 15) // >12 flours returned without any artificial cap!
        #expect(catalog.skippedNonBreadCount == 1) // Cakebloem Banket filtered deterministically
        #expect(catalog.flours.first?.productURL == "https://www.testmill.example/flour-1")
    }

    @Test("Phase C Targeted Research Uses 1-Call Fast Path for N=1 and Enforces Scope, Unmatched Tracking & Non-Destructive Duplicates for N=3")
    func phaseCTargetedSingleFastPathAndMultiSelection() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/targeted-phase-c")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/targeted-phase-c")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        // 1. N == 1 Fast Path (verifies 1-call Direct JSON skipping Verify stage)
        let singleCalls = LockedCounter()
        let singleSkippedVerify = LockedFlag()
        let singleJSON = """
        {"summary":"Verified Uniqua Blu specs.","has_more_new_flours":false,"additional_new_flours_count":null,"flours":[{"brand":"Molino Dallagiovanna","name":"Uniqua Blu","country":"Italy","classification":"Tipo 1","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":13.0,"ash_percent":null,"w_value":270,"pl_ratio":0.60,"water_absorption_percent":60.0,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Country sourdough, ciabatta","notes":"Medium-strong Tipo 1.","source_note":"Official sheet","source_url":null}]}
        """
        MockBestFitURLProtocol.setHandler(for: interactionsURL) { _ in
            _ = singleCalls.next()
            let escaped = Self.escapeForJSONString(singleJSON)
            let sse = """
            event: interaction.created
            data: {"interaction":{"id":"v1_single_sel_1","status":"in_progress"},"event_type":"interaction.created"}

            event: step.delta
            data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

            event: interaction.completed
            data: {"interaction":{"id":"v1_single_sel_1","status":"completed","usage":{"total_input_tokens":600,"total_output_tokens":200,"total_thought_tokens":50,"total_tokens":850}},"event_type":"interaction.completed"}

            event: done
            data: [DONE]

            """
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }
        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let decisionJSON = """
            {"answers":{"w_contradicted_0":{"type":"noul","noul":0.05,"confidence":0.95},"cls_0":{"type":"noul","noul":0.96,"confidence":0.96}}}
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(decisionJSON.utf8))
        }

        let singleSelection = [
            DiscoveredCatalogFlour(
                brand: "Molino Dallagiovanna",
                name: "Uniqua Blu",
                classification: "Tipo 1",
                grainType: .wheat,
                isOrganic: false,
                productURL: "https://www.dallagiovanna.it/uniqua-blu"
            )
        ]
        let singleResult = try await client.researchSelectedLineupFloursWithBestFit(
            originalQuery: "Molino Dallagiovanna",
            millName: "Molino Dallagiovanna",
            countryHint: "Italy",
            selectedFlours: singleSelection,
            existingFlours: [],
            routingMode: .bestFit,
            apiKey: "test-key",
            onStageEvent: { event in
                if event.stage == .verifyAndStructure && event.status == .skipped {
                    singleSkippedVerify.setTrue()
                }
            }
        )
        #expect(singleCalls.value() == 1) // 1-call Direct Fast Path!
        #expect(singleSkippedVerify.value() == true)
        #expect(singleResult.wasUserSelectedSubset == true)
        #expect(singleResult.flours.count == 1)
        #expect(singleResult.flours.first?.sourceURL == "https://www.dallagiovanna.it/uniqua-blu") // Preserved Phase A productURL hint!
        #expect(singleResult.flours.first?.ashPercent == 0.80) // Statutory Tipo 1 ash auto-enriched!

        // 2. N == 3 Targeted Pipeline: filters unsolicited extra flour, tracks unmatched, skips bread_idx, flags dup_idx non-destructively
        let multiCalls = LockedCounter()
        let sawBreadQuestionInDecision = LockedFlag()
        let multiJSON = """
        {"summary":"Researched 2 of 3 selected flours.","has_more_new_flours":false,"additional_new_flours_count":null,"flours":[
          {"brand":"Molino Dallagiovanna","name":"Uniqua Blu","country":"Italy","classification":"Tipo 1","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":13.0,"ash_percent":0.80,"w_value":270,"pl_ratio":0.60,"water_absorption_percent":60.0,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Bread","notes":"Strong Tipo 1.","source_note":null,"source_url":"https://www.dallagiovanna.it/uniqua-blu"},
          {"brand":"Molino Dallagiovanna","name":"La Napoletana 2.0","country":"Italy","classification":"Tipo 00","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":13.5,"ash_percent":0.55,"w_value":310,"pl_ratio":0.60,"water_absorption_percent":62.0,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Pizza","notes":"Neapolitan pizza flour.","source_note":null,"source_url":"https://www.dallagiovanna.it/napoletana"},
          {"brand":"Molino Dallagiovanna","name":"Unsolicited Extra Flour","country":"Italy","classification":"Tipo 0","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":12.0,"ash_percent":0.65,"w_value":250,"pl_ratio":0.55,"water_absorption_percent":58.0,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Bread","notes":"Should be filtered.","source_note":null,"source_url":null}
        ]}
        """
        MockBestFitURLProtocol.setHandler(for: interactionsURL) { _ in
            let step = multiCalls.next()
            let sse: String
            if step == 1 {
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_multi_stage1","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"- Uniqua Blu: protein 13.0%, ash 0.80%, W 270, P/L 0.60, absorption 60%, URL https://www.dallagiovanna.it/uniqua-blu\\n- La Napoletana 2.0: protein 13.5%, ash 0.55%, W 310, P/L 0.60, absorption 62%, URL https://www.dallagiovanna.it/napoletana","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_multi_stage1","status":"completed","usage":{"total_input_tokens":700,"total_output_tokens":180,"total_thought_tokens":40,"total_tokens":920}},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            } else {
                let escaped = Self.escapeForJSONString(multiJSON)
                sse = """
                event: interaction.created
                data: {"interaction":{"id":"v1_multi_stage2","status":"in_progress"},"event_type":"interaction.created"}

                event: step.delta
                data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

                event: interaction.completed
                data: {"interaction":{"id":"v1_multi_stage2","status":"completed","usage":{"total_input_tokens":500,"total_output_tokens":320,"total_thought_tokens":30,"total_tokens":850}},"event_type":"interaction.completed"}

                event: done
                data: [DONE]

                """
            }
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }
        MockBestFitURLProtocol.setHandler(for: decisionsURL) { request in
            let bodyObj = Self.parseRequestJSON(request)
            if let qMap = bodyObj["questions"] as? [String: Any],
               qMap.keys.contains(where: { $0.hasPrefix("bread_") }) {
                sawBreadQuestionInDecision.setTrue()
            }
            // Flag candidate [1] (La Napoletana 2.0) as potential DB duplicate -> MUST be kept & flagged, NOT deleted!
            let decisionJSON = """
            {"answers":{
              "w_contradicted_0":{"type":"noul","noul":0.05,"confidence":0.95},
              "cls_0":{"type":"noul","noul":0.95,"confidence":0.95},
              "dup_0":{"type":"noul","noul":0.08,"confidence":0.92},
              "w_contradicted_1":{"type":"noul","noul":0.04,"confidence":0.96},
              "cls_1":{"type":"noul","noul":0.96,"confidence":0.96},
              "dup_1":{"type":"noul","noul":0.88,"confidence":0.88}
            }}
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(decisionJSON.utf8))
        }

        let threeSelected = [
            DiscoveredCatalogFlour(brand: "Molino Dallagiovanna", name: "Uniqua Blu", classification: "Tipo 1", grainType: .wheat, isOrganic: false),
            DiscoveredCatalogFlour(brand: "Molino Dallagiovanna", name: "La Napoletana 2.0", classification: "Tipo 00", grainType: .wheat, isOrganic: false),
            DiscoveredCatalogFlour(brand: "Molino Dallagiovanna", name: "Rare Missing Flour", classification: "", grainType: .wheat, isOrganic: false)
        ]
        let existingDB = [
            FlourProfile(id: "dg-nap", brand: "Molino Dallagiovanna", name: "Napoletana Pizza 00", country: "Italy", classification: "Tipo 00", grainType: .wheat)
        ]

        let multiResult = try await client.researchSelectedLineupFloursWithBestFit(
            originalQuery: "Molino Dallagiovanna",
            millName: "Molino Dallagiovanna",
            countryHint: "Italy",
            selectedFlours: threeSelected,
            existingFlours: existingDB,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(sawBreadQuestionInDecision.value() == false) // Never drops user-chosen flours via bread_idx!
        #expect(multiResult.flours.count == 2) // Unsolicited Extra Flour filtered out; both selected matches kept!
        #expect(!multiResult.flours.contains(where: { $0.name == "Unsolicited Extra Flour" }))
        #expect(multiResult.unmatchedSelectedNames == ["Rare Missing Flour"])
        let napCandidate = try #require(multiResult.flours.first(where: { $0.name == "La Napoletana 2.0" }))
        #expect(multiResult.potentialDuplicateCandidateIDs.contains(napCandidate.id)) // Non-destructively flagged!
    }

    @Test("Phase C Automatically Splits >12 Selected Flours Into Sequential Batches of <=12 and Aggregates Results")
    func phaseCAutomaticSequentialBatchingOverTwelve() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBestFitURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1/interactions/batched-phase-c")!
        let decisionsURL = URL(string: "https://mock.bestfit.googleapis.com/v1beta/decisions/batched-phase-c")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let selected14 = (1...14).map { idx in
            DiscoveredCatalogFlour(
                brand: "Big Mill",
                name: "Bread Flour \(idx)",
                classification: "T65",
                grainType: .wheat,
                isOrganic: false
            )
        }

        let batchEvents = LockedList<String>()
        let callCounter = LockedCounter()

        let makeBatchJSON: @Sendable (ClosedRange<Int>) -> String = { range in
            let items = range.map { i in
                """
                {"brand":"Big Mill","name":"Bread Flour \(i)","country":"France","classification":"T65","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":11.5,"ash_percent":0.65,"w_value":null,"pl_ratio":null,"water_absorption_percent":null,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Bread","notes":"Batch flour \(i).","source_note":null,"source_url":"https://bigmill.example/\(i)"}
                """
            }.joined(separator: ",")
            return """
            {"summary":"Batch complete.","has_more_new_flours":false,"additional_new_flours_count":null,"flours":[\(items)]}
            """
        }

        MockBestFitURLProtocol.setHandler(for: interactionsURL) { _ in
            let step = callCounter.next()
            // Batch 1 (12 flours): step 1 = research dossier, step 2 = JSON
            // Batch 2 (2 flours):  step 3 = research dossier, step 4 = JSON
            let payload: String
            switch step {
            case 1:
                payload = (1...12).map { "- Bread Flour \($0): protein 11.5%, ash 0.65%, https://bigmill.example/\($0)" }.joined(separator: "\n")
            case 2:
                payload = makeBatchJSON(1...12)
            case 3:
                payload = (13...14).map { "- Bread Flour \($0): protein 11.5%, ash 0.65%, https://bigmill.example/\($0)" }.joined(separator: "\n")
            default:
                payload = makeBatchJSON(13...14)
            }
            let escaped = Self.escapeForJSONString(payload)
            let sse = """
            event: interaction.created
            data: {"interaction":{"id":"v1_batch_step_\(step)","status":"in_progress"},"event_type":"interaction.created"}

            event: step.delta
            data: {"index":0,"delta":{"text":"\(escaped)","type":"text"},"event_type":"step.delta"}

            event: interaction.completed
            data: {"interaction":{"id":"v1_batch_step_\(step)","status":"completed","usage":{"total_input_tokens":400,"total_output_tokens":150,"total_thought_tokens":20,"total_tokens":570}},"event_type":"interaction.completed"}

            event: done
            data: [DONE]

            """
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        MockBestFitURLProtocol.setHandler(for: decisionsURL) { _ in
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(#"{"answers":{}}"#.utf8))
        }

        let result = try await client.researchSelectedLineupFloursWithBestFit(
            originalQuery: "Big Mill",
            millName: "Big Mill",
            countryHint: "France",
            selectedFlours: selected14,
            existingFlours: [],
            routingMode: .bestFit,
            apiKey: "test-key",
            onBatchProgress: { idx, count, size in
                batchEvents.append("\(idx)/\(count):\(size)")
            }
        )

        #expect(batchEvents.all() == ["1/2:12", "2/2:2"])
        #expect(callCounter.value() == 4) // 2 batches x (Stage 1 research + Stage 2 verify)
        #expect(result.wasUserSelectedSubset == true)
        #expect(result.flours.count == 14)
        #expect(result.unmatchedSelectedNames.isEmpty)
        #expect(result.usage?.totalTokens == 2280) // 4 x 570
        #expect(result.modelTrace.stages.contains(where: { $0.stageLabel.hasPrefix("Batch 1/2") }))
        #expect(result.modelTrace.stages.contains(where: { $0.stageLabel.hasPrefix("Batch 2/2") }))
    }

    // MARK: - Helpers

    private static func parseRequestJSON(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = Data()
            let chunk = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            defer { chunk.deallocate() }
            while stream.hasBytesAvailable {
                let count = stream.read(chunk, maxLength: 4096)
                if count > 0 {
                    buffer.append(chunk, count: count)
                } else {
                    break
                }
            }
            data = buffer
        }
        guard let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    private static func escapeForJSONString(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

// MARK: - Thread-Safe Test Primitives

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
    func value() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func setTrue() {
        lock.lock()
        flag = true
        lock.unlock()
    }
    func value() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

private final class LockedList<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []
    func append(_ item: T) {
        lock.lock()
        items.append(item)
        lock.unlock()
    }
    func all() -> [T] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

private final class MockBestFitURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)] = [:]

    static func setHandler(
        for url: URL,
        _ block: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) {
        lock.lock()
        handlers[url.absoluteString] = block
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let handler = Self.handlers[url.absoluteString]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
