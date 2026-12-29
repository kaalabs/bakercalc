import Foundation
import Testing
@testable import BakerCalcCore

@Suite("AI Recipe Audit Tests")
struct RecipeAuditTests {

    // MARK: - 1. Prompt Builder

    @Test("Prompt Builder Injects Solved Baker's Math, Levain Split, and Kitchen Context")
    func promptBuilderIncludesAllFormulaAndContextDetails() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterPercent: 75,
            yeastPercent: 0.2,
            yeastType: .instantDry,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )
        let solved = BakerMathSolver.solve(input)
        #expect(solved.status == .solved)

        let context = BakingContext(
            flourDescription: "85% bread flour (12.5% protein), 15% whole wheat",
            waterTemperatureC: "32°C",
            levainState: "Used at peak (tripled)",
            ambientTempC: "21°C",
            coldRetardTempC: "4°C fridge",
            proofingVessel: "Cane banneton",
            bakingSetup: "Preheated Dutch oven at 250°C",
            targetCrumb: "Open and airy",
            targetCrust: "Thin and crispy",
            flavorProfile: "Mild and lactic",
            scheduleConstraints: "Bulk within 3–4 hours",
            specificQuestions: "Is 0.2% instant yeast too much with 20% levain?"
        )

        let prompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: "Hybrid Country Loaf",
            bakerNotes: "45 min autolyse, 3h bulk with 3 coil folds, 14h cold retard.",
            loafCount: 2,
            input: input,
            solved: solved,
            context: context
        )

        #expect(prompt.contains("Hybrid Country Loaf"))
        #expect(prompt.contains("Hybrid sourdough + commercial yeast dough"))
        #expect(prompt.contains("2 × 886.0 g"))
        #expect(prompt.contains("Total Flour: 1000.0 g (100%)"))
        #expect(prompt.contains("Net Bowl Flour: 900.0 g"))
        #expect(prompt.contains("Total Water: 750.0 g"))
        #expect(prompt.contains("True Hydration: 75.0%"))
        #expect(prompt.contains("Net Bowl Water: 650.0 g"))
        #expect(prompt.contains("PFF: 10.0%"))
        #expect(prompt.contains("Instant Dry (IDY)"))
        #expect(prompt.contains("85% bread flour (12.5% protein), 15% whole wheat"))
        #expect(prompt.contains("21°C"))
        #expect(prompt.contains("4°C fridge"))
        #expect(prompt.contains("Is 0.2% instant yeast too much with 20% levain?"))
    }

    @Test("System Instruction Enforces Five Dimensions, Authoritative Tone, and Radical Density Rules")
    func systemInstructionContainsCoreFramework() {
        let instruction = RecipeAuditPromptBuilder.buildSystemInstruction()
        #expect(instruction.contains("Baker’s Math Verification"))
        #expect(instruction.contains("Fermentation Kinetics"))
        #expect(instruction.contains("Batch Scale & Thermal Mass"))
        #expect(instruction.contains("Flour Strength, Hydration & Gluten Development"))
        #expect(instruction.contains("Shaping, Cold Retard & Baking Mechanics"))
        #expect(instruction.contains("formula_patch"))
        #expect(instruction.contains("revised_baking_steps"))
        #expect(instruction.contains("formal baking phases"))
        #expect(instruction.contains("<=30 words"))
        #expect(instruction.contains("Silent Bench Defaults"))
        #expect(instruction.contains("NEVER hedge"))
        #expect(RecipeAuditPromptBuilder.followUpSystemInstruction.contains("formal baking phases"))
        #expect(RecipeAuditPromptBuilder.followUpSystemInstruction.contains("<=75 words"))
        #expect(RecipeAuditPromptBuilder.followUpSystemInstruction.contains("Never hedge"))
    }

    // MARK: - 2. Interactions API Request Payload & Schema

    @Test("Audit Request Body Targets Gemini 4 Model With Structured Output & Thinking Summaries")
    func auditRequestPayloadShape() throws {
        let body = GeminiInteractionsClient.makeAuditRequestBody(
            model: .neon,
            systemInstruction: "System prompt",
            userPrompt: "User prompt"
        )

        #expect(body["model"] as? String == "gemini-4-neon")
        #expect(body["stream"] as? Bool == true)
        #expect(body["store"] as? Bool == true)
        #expect(body["system_instruction"] as? String == "System prompt")
        #expect(body["input"] as? String == "User prompt")

        let genConfig = try #require(body["generation_config"] as? [String: Any])
        #expect(genConfig["thinking_level"] as? String == "medium")
        #expect(genConfig["thinking_summaries"] as? String == "auto")

        let responseFormat = try #require(body["response_format"] as? [String: Any])
        #expect(responseFormat["type"] as? String == "text")
        #expect(responseFormat["mime_type"] as? String == "application/json")
        #expect(responseFormat["schema"] as? [String: Any] != nil)

        // Ensure JSON serialization succeeds cleanly
        let data = try JSONSerialization.data(withJSONObject: body)
        #expect(data.count > 200)
    }

    @Test("Follow-Up Request Body Chains previous_interaction_id Without JSON Schema")
    func followUpRequestPayloadShape() throws {
        let body = GeminiInteractionsClient.makeFollowUpRequestBody(
            model: .helium,
            previousInteractionId: "v1_abc123",
            systemInstruction: RecipeAuditPromptBuilder.followUpSystemInstruction,
            question: "What if I swap to 11% protein flour?"
        )

        #expect(body["model"] as? String == "gemini-helium")
        #expect(body["previous_interaction_id"] as? String == "v1_abc123")
        #expect(body["response_format"] == nil)
        #expect(body["stream"] as? Bool == true)
        let genConfig = try #require(body["generation_config"] as? [String: Any])
        #expect(genConfig["thinking_level"] as? String == "medium")
    }

    // MARK: - 3. SSE Stream Parsing

    @Test("SSE Parser Handles Created, Thought Summary, Text Deltas, and Usage on Completion")
    func sseParserDecodesInteractionsStream() {
        let lines = [
            "event: interaction.created",
            "data: {\"interaction\":{\"id\":\"v1_test_99\",\"status\":\"in_progress\"},\"event_type\":\"interaction.created\"}",
            "",
            "event: step.delta",
            "data: {\"index\":0,\"delta\":{\"content\":{\"text\":\"Checking baker's math...\",\"type\":\"text\"},\"type\":\"thought_summary\"},\"event_type\":\"step.delta\"}",
            "",
            "event: step.delta",
            "data: {\"index\":1,\"delta\":{\"text\":\"{\\\"verdict\\\":\",\"type\":\"text\"},\"event_type\":\"step.delta\"}",
            "",
            "event: step.delta",
            "data: {\"index\":1,\"delta\":{\"text\":\"{}}\",\"type\":\"text\"},\"event_type\":\"step.delta\"}",
            "",
            "event: interaction.completed",
            "data: {\"interaction\":{\"id\":\"v1_test_99\",\"status\":\"completed\",\"usage\":{\"total_input_tokens\":420,\"total_output_tokens\":310,\"total_thought_tokens\":180,\"total_tokens\":910}},\"event_type\":\"interaction.completed\"}",
            "",
            "event: done",
            "data: [DONE]",
            ""
        ]

        var parser = InteractionSSEParser()
        var events: [InteractionStreamEvent] = []
        for line in lines {
            if let event = parser.feedLine(line) {
                events.append(event)
            }
        }

        #expect(events.count == 6)
        #expect(events[0] == .created(interactionId: "v1_test_99"))
        #expect(events[1] == .thoughtSummaryDelta("Checking baker's math..."))
        #expect(events[2] == .textDelta("{\"verdict\":"))
        #expect(events[3] == .textDelta("{}}"))
        #expect(events[4] == .completed(
            interactionId: "v1_test_99",
            status: "completed",
            fallbackText: nil,
            usage: AuditUsageStats(inputTokens: 420, outputTokens: 310, thoughtTokens: 180, totalTokens: 910)
        ))
        #expect(events[5] == .done)
    }

    // MARK: - 4. Report Decoding & Markdown Export

    @Test("Structured RecipeAuditReport Decodes Cleanly, Sorts Priorities, and Exports Markdown")
    func decodeReportAndExportMarkdown() throws {
        let sampleJSON = """
        {
          "verdict": {
            "summary": "Math checks out cleanly. Formula is viable with minor tweaks, with small-batch thermal loss during bulk being the main risk.",
            "viability": "viable_with_tweaks",
            "math_checks_out": true,
            "math_verification_note": "Total Flour 1000.0 g, Total Water 750.0 g (75.0% True Hydration), Levain 200.0 g (10.0% PFF), Salt 20.0 g (2.0%).",
            "biggest_risk": "At 21°C ambient, a 4h bulk with 20% levain may under-ferment unless FDT starts near 25°C."
          },
          "benchmarks": [
            {
              "metric": "True Hydration",
              "submitted_value": "75.0%",
              "benchmark_range": "72% – 78%",
              "reference_source": "Tartine / Hamelman",
              "status": "on_target",
              "note": "Well suited for 12.5% protein bread flour."
            }
          ],
          "recommendations": [
            {
              "priority": "low",
              "category": "Baking Mechanics",
              "title": "Drop lid-off temperature to 220°C",
              "why_it_matters": "Prevents thick dark crust when targeting thin and crisp.",
              "actionable_alternative": "Bake 20 min covered at 250°C, then 18–20 min uncovered at 220°C.",
              "formula_patch": null
            },
            {
              "priority": "high",
              "category": "Fermentation Kinetics",
              "title": "Lower hydration slightly for cleaner oven spring",
              "why_it_matters": "Slightly firmer dough holds tension better in cooler kitchens.",
              "actionable_alternative": "Reduce Total Water from 750.0 g to 720.0 g (72.0% true hydration).",
              "formula_patch": {
                "summary_label": "Hydration 72%",
                "water_percent": 72.0,
                "levain_percent": null,
                "levain_hydration": null,
                "salt_percent": null,
                "yeast_percent": null
              }
            }
          ],
          "missing_variables": [
            {
              "variable": "Water Temperature",
              "assumed_value": "30°C",
              "impact_if_different": "Cooler water slows early enzymatic and yeast activity."
            }
          ],
          "revised_bakers_notes": "Autolyse net flour and 32°C net water 45 min. Mix levain + salt to 25°C FDT. Bulk to 50% rise (~4.5h at 21°C) with 3 coil folds. Cold retard 14h at 4°C."
        }
        """

        let report = try JSONDecoder().decode(RecipeAuditReport.self, from: Data(sampleJSON.utf8))
        #expect(report.verdict.viability == .viableWithTweaks)
        #expect(report.verdict.mathChecksOut == true)
        #expect(report.benchmarks.count == 1)

        // Priority sorting places high before low
        let sorted = report.sortedRecommendations
        #expect(sorted.first?.priority == .high)
        #expect(sorted.last?.priority == .low)
        #expect(sorted.first?.formulaPatch?.hasChanges == true)
        #expect(sorted.first?.formulaPatch?.waterPercent == 72.0)
        #expect(sorted.first?.formulaPatch?.autoSummary == "Hydration 72%")

        let markdown = report.toMarkdown(recipeName: "Country Sourdough")
        #expect(markdown.contains("# AI Recipe Check: Country Sourdough"))
        #expect(markdown.contains("## Verdict — Viable with Tweaks"))
        #expect(markdown.contains("## Benchmarks"))
        #expect(markdown.contains("## Conclusions"))
        #expect(markdown.contains("## Revised Baker's Notes"))
        #expect(!markdown.contains("Missing Variables"))
    }

    @Test("Structured revised_baking_steps Formats Clean Formal Baking Phases and Round-Trips")
    func structuredRevisedBakingStepsFormattingAndParsing() throws {
        let sampleJSON = """
        {
          "verdict": {
            "summary": "Balanced formula with updated fermentation schedule.",
            "viability": "viable_with_tweaks",
            "math_checks_out": true,
            "math_verification_note": "Total Flour 1000.0 g, Total Water 750.0 g (75.0% True Hydration).",
            "biggest_risk": "Cool ambient temperature extends bulk fermentation."
          },
          "benchmarks": [],
          "recommendations": [],
          "missing_variables": [],
          "revised_baking_steps": [
            {
              "phase": "1. Autolyse:",
              "instruction": "Combine 900.0 g net flour and 650.0 g water (32°C) for 45 min."
            },
            {
              "phase": "**Mix**",
              "instruction": "Incorporate 200.0 g ripe levain and 20.0 g salt; target FDT 25°C."
            },
            {
              "phase": "Bulk Fermentation",
              "instruction": "Ferment at 21°C to 55% volume rise (~4.5h) with 3 coil folds at 30-min intervals."
            },
            {
              "phase": "Shape & Cold Retard",
              "instruction": "Divide into 2 × 885 g, preshape 25 min, shape into bannetons, and retard 14h at 4°C."
            },
            {
              "phase": "Bake",
              "instruction": "Bake at 250°C covered 20 min, then 220°C uncovered 20 min."
            }
          ]
        }
        """

        let report = try JSONDecoder().decode(RecipeAuditReport.self, from: Data(sampleJSON.utf8))
        let steps = try #require(report.effectiveBakingSteps)
        #expect(steps.count == 5)

        let formatted = try #require(report.formattedRevisedBakersNotes)
        let lines = formatted.components(separatedBy: .newlines)
        #expect(lines.count == 5)
        #expect(lines[0] == "1. Autolyse: Combine 900.0 g net flour and 650.0 g water (32°C) for 45 min.")
        #expect(lines[1] == "2. Mix: Incorporate 200.0 g ripe levain and 20.0 g salt; target FDT 25°C.")
        #expect(lines[2] == "3. Bulk Fermentation: Ferment at 21°C to 55% volume rise (~4.5h) with 3 coil folds at 30-min intervals.")
        #expect(lines[3] == "4. Shape & Cold Retard: Divide into 2 × 885 g, preshape 25 min, shape into bannetons, and retard 14h at 4°C.")
        #expect(lines[4] == "5. Bake: Bake at 250°C covered 20 min, then 220°C uncovered 20 min.")

        // Round-trip parsing back from plain-text Baker's Notes
        let reparsed = try #require(BakingProcessStep.parse(from: formatted))
        #expect(reparsed.count == 5)
        #expect(reparsed[0].phase == "Autolyse")
        #expect(reparsed[4].phase == "Bake")

        // Markdown export uses bold phase titles
        let markdown = report.toMarkdown(recipeName: "Country Sourdough")
        #expect(markdown.contains("1. **Autolyse:** Combine 900.0 g net flour"))
        #expect(markdown.contains("5. **Bake:** Bake at 250°C"))

        // Plain prose paragraphs are NOT falsely treated as structured step lists
        let prose = "Autolyse net flour and water 45 min. Mix levain and salt. Bulk 4h at 25°C."
        #expect(BakingProcessStep.parse(from: prose) == nil)
    }

    @Test("JSON Schema Omits Pruned Verbose Fields and Requires Structured revised_baking_steps")
    func jsonSchemaRequiresStructuredBakingSteps() throws {
        let schema = RecipeAuditReport.jsonSchema
        let props = try #require(schema["properties"] as? [String: Any])
        let required = try #require(schema["required"] as? [String])
        #expect(required.contains("revised_baking_steps"))
        #expect(!required.contains("missing_variables"))
        #expect(props["missing_variables"] == nil)

        let verdictSchema = try #require(props["verdict"] as? [String: Any])
        let verdictProps = try #require(verdictSchema["properties"] as? [String: Any])
        let verdictRequired = try #require(verdictSchema["required"] as? [String])
        #expect(verdictProps["math_verification_note"] == nil)
        #expect(!verdictRequired.contains("math_verification_note"))

        let stepsSchema = try #require(props["revised_baking_steps"] as? [String: Any])
        let items = try #require(stepsSchema["items"] as? [String: Any])
        let itemProps = try #require(items["properties"] as? [String: Any])
        let itemRequired = try #require(items["required"] as? [String])
        #expect(itemProps["phase"] != nil)
        #expect(itemProps["instruction"] != nil)
        #expect(itemRequired.contains("phase"))
        #expect(itemRequired.contains("instruction"))
    }

    @Test("Minimal Ultra-Dense JSON Decodes Without math_verification_note or missing_variables and Computes FormulaPatch Gram Diffs")
    func minimalDenseReportDecodingAndFormulaPatchDiffs() throws {
        let minimalJSON = """
        {
          "verdict": {
            "summary": "75% hydration exceeds this 11.5% protein blend's ceiling across a 14h retard; drop to 71%.",
            "viability": "viable_with_tweaks",
            "math_checks_out": true,
            "biggest_risk": "Over-extensible slack dough after 14h cold retard."
          },
          "benchmarks": [
            {
              "metric": "True Hydration",
              "submitted_value": "75.0%",
              "benchmark_range": "68% – 73%",
              "reference_source": "Hamelman / T65",
              "status": "caution",
              "note": "High for 11.5% protein."
            },
            {
              "metric": "Salt",
              "submitted_value": "2.0%",
              "benchmark_range": "1.8% – 2.2%",
              "reference_source": "SFBI",
              "status": "on_target",
              "note": ""
            }
          ],
          "recommendations": [
            {
              "priority": "high",
              "category": "Hydration",
              "title": "Drop hydration to 71% (710 g)",
              "why_it_matters": "11.5% protein slacks out above 72% across a 14h retard.",
              "actionable_alternative": "Reduce total water to 710.0 g (610.0 g net water).",
              "formula_patch": {
                "water_percent": 71.0,
                "levain_percent": 16.0
              }
            }
          ],
          "revised_baking_steps": null
        }
        """

        let report = try JSONDecoder().decode(RecipeAuditReport.self, from: Data(minimalJSON.utf8))
        #expect(report.verdict.mathVerificationNote.isEmpty)
        #expect(report.missingVariables.isEmpty)
        #expect(report.benchmarks.count == 2)
        #expect(report.benchmarks[1].note.isEmpty)

        let baseInput = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2.0)
        let baseSolved = BakerMathSolver.solve(baseInput)
        let patch = try #require(report.recommendations.first?.formulaPatch)
        let diffs = patch.diffItems(currentInput: baseInput, currentSolved: baseSolved)
        #expect(diffs.count == 2)
        #expect(diffs[0].label == "Hydration")
        #expect(diffs[0].before == "75% (750 g)")
        #expect(diffs[0].after == "71% (710 g)")
        #expect(diffs[1].label == "Levain")
        #expect(diffs[1].before == "20% (200 g)")
        #expect(diffs[1].after == "16% (160 g)")

        // No-op patch matching baseline yields 0 diff items
        let noOpDiffs = FormulaPatch(waterPercent: 75.0).diffItems(currentInput: baseInput, currentSolved: baseSolved)
        #expect(noOpDiffs.isEmpty)
    }

    // MARK: - 5. End-to-End Mocked Networking (Interactions API v1)

    @Test("GeminiInteractionsClient Streams Audit Over v1/interactions and Handles HTTP Errors")
    func clientEndToEndMockedStreamAndErrors() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockGeminiURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/audit")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        let reportJSON = """
        {"verdict":{"summary":"Formula checks out.","viability":"optimal","math_checks_out":true,"math_verification_note":"1000g flour, 750g water.","biggest_risk":"None"},"benchmarks":[],"recommendations":[],"missing_variables":[],"revised_bakers_notes":"Standard bulk to 50% rise."}
        """
        let escapedReport = reportJSON.replacingOccurrences(of: "\"", with: "\\\"")

        let sseBody = """
        event: interaction.created
        data: {"interaction":{"id":"v1_mock_01","status":"in_progress"},"event_type":"interaction.created"}

        event: step.delta
        data: {"index":0,"delta":{"content":{"text":"Verifying totals...","type":"text"},"type":"thought_summary"},"event_type":"step.delta"}

        event: step.delta
        data: {"index":1,"delta":{"text":"\(escapedReport)","type":"text"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_mock_01","status":"completed","usage":{"total_input_tokens":100,"total_output_tokens":80,"total_thought_tokens":50,"total_tokens":230}},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockGeminiURLProtocol.setHandler(for: testURL) { request in
            #expect(request.url?.absoluteString == testURL.absoluteString)
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-key-123")
            let response = HTTPURLResponse(
                url: testURL,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (response, Data(sseBody.utf8))
        }

        let input = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        let solved = BakerMathSolver.solve(input)

        let auditResult = try await client.auditRecipe(
            recipeName: "Test Loaf",
            bakerNotes: "Autolyse 45 min",
            loafCount: 2,
            input: input,
            solved: solved,
            context: BakingContext(ambientTempC: "21°C"),
            model: .neon,
            apiKey: "test-key-123"
        )

        #expect(auditResult.interactionId == "v1_mock_01")
        #expect(auditResult.model == .neon)
        #expect(auditResult.report.verdict.viability == .optimal)
        #expect(auditResult.thoughtSummary == "Verifying totals...")
        #expect(auditResult.usage?.totalTokens == 230)

        // Verify 401 unauthorized maps to invalidAPIKey
        MockGeminiURLProtocol.setHandler(for: testURL) { _ in
            let response = HTTPURLResponse(url: testURL, statusCode: 401, httpVersion: nil, headerFields: nil)!
            let body = Data("{\"error\":{\"message\":\"API key not valid.\"}}".utf8)
            return (response, body)
        }

        do {
            try await client.validateAPIKey("bad-key")
            Issue.record("Expected invalidAPIKey error")
        } catch let error as GeminiAPIError {
            #expect(error == .invalidAPIKey("API key not valid."))
        }
    }

    @Test("Follow-Up Automatically Falls Back to Stateless Context When Prior Interaction Is Incomplete")
    func followUpFallsBackOnIncompletePreviousInteraction() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockGeminiURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/followup")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        final class AttemptCounter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            func next() -> Int {
                lock.lock()
                defer { lock.unlock() }
                count += 1
                return count
            }
        }
        let attempts = AttemptCounter()

        let fallbackSSE = """
        event: interaction.created
        data: {"interaction":{"id":"v1_recovered_02","status":"in_progress"},"event_type":"interaction.created"}

        event: step.delta
        data: {"index":0,"delta":{"text":"Use 70% hydration for 11% protein flour.","type":"text"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_recovered_02","status":"completed","usage":{"total_input_tokens":200,"total_output_tokens":20,"total_thought_tokens":10,"total_tokens":230}},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockGeminiURLProtocol.setHandler(for: testURL) { request in
            let attempt = attempts.next()
            if attempt == 1 {
                let response = HTTPURLResponse(url: testURL, statusCode: 400, httpVersion: nil, headerFields: nil)!
                let body = Data("{\"error\":{\"message\":\"Cannot continue from an incomplete or in-progress interaction. previous_interaction_id must point to a completed interaction.\"}}".utf8)
                return (response, body)
            } else {
                let response = HTTPURLResponse(
                    url: testURL,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/event-stream"]
                )!
                return (response, Data(fallbackSSE.utf8))
            }
        }

        let followUp = try await client.sendFollowUp(
            question: "What if I use 11% protein flour?",
            previousInteractionId: "v1_incomplete_01",
            fallbackContext: "Original recipe: 1000g flour, 75% hydration.",
            model: .neon,
            apiKey: "test-key-123"
        )

        #expect(followUp.interactionId == "v1_recovered_02")
        #expect(followUp.isCompleted == true)
        #expect(followUp.text == "Use 70% hydration for 11% protein flour.")
    }

    @Test("BakingContext Tracks Section 2/3 Readiness, Formats Temperatures, and Preserves Kitchen Profile")
    func bakingContextReadinessAndKitchenProfile() {
        var ctx = BakingContext()
        #expect(ctx.hasCoreTemperatures == false)
        #expect(ctx.envAndGoalsFilledCount == 0)
        #expect(ctx.missingCriticalFields.contains("Ambient Room Temp"))
        #expect(ctx.missingCriticalFields.contains("Cold Retard Temp"))

        // Normalize bare numeric temperatures cleanly
        #expect(BakingContext.formatTemperatureDisplay("21") == "21°C")
        #expect(BakingContext.formatTemperatureDisplay("4°C fridge") == "4°C fridge")
        #expect(BakingContext.formatTemperatureDisplay("") == "")

        // Save kitchen profile (Section 2) and apply preset defaults without overwriting kitchen temps
        ctx.ambientTempC = "22"
        ctx.coldRetardTempC = "4"
        ctx.proofingVessel = "Cane banneton"
        ctx.bakingSetup = "Dutch oven 250°C"

        let savedProfile = KitchenEnvironmentProfile(from: ctx)
        let recipeDefaults = BakingContext(
            flourDescription: "90% Organic White + 10% Wholemeal",
            levainState: "Used at peak (doubled–tripled)",
            targetCrumb: "Open and airy",
            targetCrust: "Crisp and blistered",
            flavorProfile: "Balanced lactic tang",
            scheduleConstraints: "4h bulk, overnight cold retard (14–16h)"
        )
        ctx.applyRecipeMetadataDefaults(from: recipeDefaults)

        #expect(ctx.ambientTempC == "22")
        #expect(ctx.coldRetardTempC == "4")
        #expect(ctx.hasCoreTemperatures == true)
        #expect(ctx.environmentFilledCount == 4)
        #expect(ctx.goalsFilledCount == 4)
        #expect(ctx.missingCriticalFields.isEmpty)

        var fresh = BakingContext()
        savedProfile.apply(to: &fresh)
        #expect(fresh.ambientTempC == "22")
        #expect(fresh.bakingSetup == "Dutch oven 250°C")
    }
}

// MARK: - Thread-Safe Mock URLProtocol

final class MockGeminiURLProtocol: URLProtocol, @unchecked Sendable {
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
        let key = request.url?.absoluteString ?? ""
        Self.lock.lock()
        let currentHandler = Self.handlers[key]
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
