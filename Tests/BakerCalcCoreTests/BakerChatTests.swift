import Foundation
import Testing
@testable import BakerCalcCore

@Suite("AI Baker Consultant Chat Tests")
struct BakerChatTests {

    // MARK: - 1. Streaming & Final Proposal Parsing

    @Test("Streaming Parser Hides Partial and Complete bakercalc-suggestions Fences Without Flicker")
    func streamingParserHidesProposalFence() {
        let normal = "Drop hydration to 72% for 11% protein flour."
        let normalState = BakerChatResponseParser.streamingDisplayState(for: normal)
        #expect(normalState.visibleText == normal)
        #expect(normalState.isReceivingProposals == false)

        // Partial opening fence at the tail should be trimmed cleanly
        let partial = "Drop hydration to 72%.\n\n```bakercalc-sug"
        let partialState = BakerChatResponseParser.streamingDisplayState(for: partial)
        #expect(partialState.visibleText == "Drop hydration to 72%.")
        #expect(partialState.isReceivingProposals == false)

        // Full opening fence switches into proposal-receiving indicator
        let streamingJSON = """
        Drop hydration to 72% for better oven spring.

        ```bakercalc-suggestions
        {"proposals": [{"title": "Lower Hydration"
        """
        let receivingState = BakerChatResponseParser.streamingDisplayState(for: streamingJSON)
        #expect(receivingState.visibleText == "Drop hydration to 72% for better oven spring.")
        #expect(receivingState.isReceivingProposals == true)
    }

    @Test("Final Response Parser Extracts Multiple Proposals (Formula, Metadata, Process) Cleanly")
    func finalResponseParserExtractsProposals() throws {
        let raw = """
        At **19°C ambient**, 20% levain will bulk slowly (~6h). Here are two strong options:

        - **Option A:** Boost levain to 25% and use warmer 35°C water to keep bulk near 4h.
        - **Option B:** Keep the formula unchanged and extend bulk to a 60% rise.

        ```bakercalc-suggestions
        {
          "proposals": [
            {
              "title": "Boost Inoculation & Water Temp for 19°C Kitchen",
              "rationale": "Raises FDT to 25°C and keeps bulk within 4 hours at 19°C ambient.",
              "formula": {
                "water_percent": 73.0,
                "levain_percent": 25.0,
                "yeast_type": "fresh"
              },
              "metadata": {
                "water_temperature_c": "35",
                "schedule_constraints": "4h bulk at 19°C, 14h cold retard"
              },
              "process": {
                "mode": "update_phases",
                "steps": [
                  {
                    "phase": "Bulk Fermentation",
                    "instruction": "Ferment at 19°C to 55% rise (~4h) with 3 gentle coil folds spaced 30 min apart."
                  }
                ]
              }
            },
            {
              "title": "Extended Cool Bulk (Keep Formula)",
              "rationale": "Preserves mild lactic profile with a longer, calmer bulk.",
              "process": {
                "mode": "append_note",
                "note_text": "At 19°C ambient, allow bulk to reach 60% rise (~5.5–6h) before dividing."
              }
            }
          ]
        }
        ```
        """

        let parsed = BakerChatResponseParser.parseFinalResponse(raw)
        #expect(parsed.displayText.contains("At **19°C ambient**"))
        #expect(!parsed.displayText.contains("bakercalc-suggestions"))
        #expect(!parsed.displayText.contains("\"proposals\""))
        #expect(parsed.proposals.count == 2)

        let first = parsed.proposals[0]
        #expect(first.title == "Boost Inoculation & Water Temp for 19°C Kitchen")
        #expect(first.hasRecipeChanges == true)
        #expect(first.hasProcessChanges == true)
        #expect(first.kindLabel == "Recipe & Process")
        #expect(first.formula?.waterPercent == 73.0)
        #expect(first.formula?.levainPercent == 25.0)
        #expect(first.formula?.yeastType == .fresh)
        #expect(first.metadata?.waterTemperatureC == "35")
        #expect(first.process?.mode == .updatePhases)
        #expect(first.process?.steps?.count == 1)

        let second = parsed.proposals[1]
        #expect(second.hasRecipeChanges == false)
        #expect(second.hasProcessChanges == true)
        #expect(second.kindLabel == "Baker's Process")
        #expect(second.process?.mode == .appendNote)
    }

    @Test("Final Response Parser Handles Conceptual Replies Without Suggestions and Malformed JSON Safely")
    func finalResponseParserEdgeCases() {
        let pureAnswer = "Cold retarding slows yeast while allowing lactic acid bacteria to keep producing organic acids and simple sugars, which caramelize into blisters at 250°C."
        let parsedPure = BakerChatResponseParser.parseFinalResponse(pureAnswer)
        #expect(parsedPure.displayText == pureAnswer)
        #expect(parsedPure.proposals.isEmpty)

        let brokenJSON = """
        Lower hydration by 3% for weaker flour.

        ```bakercalc-suggestions
        { not valid json
        ```
        """
        let parsedBroken = BakerChatResponseParser.parseFinalResponse(brokenJSON)
        #expect(parsedBroken.displayText == "Lower hydration by 3% for weaker flour.")
        #expect(parsedBroken.proposals.isEmpty)
    }

    // MARK: - 2. Process Patching Engine

    @Test("Process update_phases Replaces Matching Phase In Place and Inserts New Phases in Bakery Order")
    func processUpdatePhasesPreservesAndOrdersSteps() throws {
        let existing = BakingProcessStep.formatAsPlainText([
            BakingProcessStep(phase: "Mix", instruction: "Mix flour, water, levain, and salt."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk 4h at 24°C."),
            BakingProcessStep(phase: "Score & Bake", instruction: "Bake 250°C 20m covered, 20m uncovered.")
        ])

        let patch = RecipeProcessChange(
            mode: .updatePhases,
            steps: [
                BakingProcessStep(phase: "Autolyse", instruction: "Hydrate net flour and 32°C net water for 45 min."),
                BakingProcessStep(phase: "Bake", instruction: "Bake 245°C 20m covered with steam, then 215°C 15m uncovered for a thinner crust.")
            ]
        )

        let updated = patch.apply(to: existing)
        let steps = try #require(BakingProcessStep.parse(from: updated))
        #expect(steps.count == 4)
        #expect(steps[0].phase == "Autolyse")
        #expect(steps[1].phase == "Mix")
        #expect(steps[2].phase == "Bulk Fermentation")
        #expect(steps[3].phase == "Bake")
        #expect(steps[3].instruction.contains("215°C 15m uncovered"))
    }

    @Test("Process replace_steps and append_note Handle Phased Notes and Free-Form Prose Cleanly")
    func processReplaceAndAppendModes() {
        let replace = RecipeProcessChange(
            mode: .replaceSteps,
            steps: [
                BakingProcessStep(phase: "Autolyse", instruction: "45 min."),
                BakingProcessStep(phase: "Bake", instruction: "250°C covered 20 min.")
            ]
        )
        #expect(replace.apply(to: "Old prose notes") == "1. Autolyse: 45 min.\n2. Bake: 250°C covered 20 min.")

        let append = RecipeProcessChange(
            mode: .appendNote,
            noteText: "Use 34°C water to reach 25°C FDT."
        )
        let appendedOnce = append.apply(to: "Bulk 4h with 3 coil folds.")
        #expect(appendedOnce == "Bulk 4h with 3 coil folds.\n\nUse 34°C water to reach 25°C FDT.")
        // Avoid duplicating if applied twice
        #expect(append.apply(to: appendedOnce) == appendedOnce)
    }

    // MARK: - 3. Formula & Metadata Diff Generation

    @Test("Formula and Metadata Changes Produce Clear Before-to-After Diffs")
    func formulaAndMetadataDiffs() {
        let currentInput = RecipeInput(
            flourGrams: 1000,
            waterPercent: 75,
            yeastType: .instantDry,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )
        let solved = BakerMathSolver.solve(currentInput)
        let currentContext = BakingContext(waterTemperatureC: "28°C", ambientTempC: "20°C")

        let formulaChange = RecipeFormulaChange(
            waterPercent: 72,
            levainPercent: 25,
            loafCount: 1
        )
        let formulaDiffs = formulaChange.diffItems(
            currentInput: currentInput,
            currentSolved: solved,
            currentLoafCount: 2
        )
        #expect(formulaDiffs.count == 3)
        #expect(formulaDiffs[0].label == "Hydration")
        #expect(formulaDiffs[0].before == "75%")
        #expect(formulaDiffs[0].after == "72%")
        #expect(formulaDiffs[1].label == "Levain")
        #expect(formulaDiffs[1].before == "20%")
        #expect(formulaDiffs[1].after == "25%")
        #expect(formulaDiffs[2].label == "Loaves")
        #expect(formulaDiffs[2].before == "2")
        #expect(formulaDiffs[2].after == "1")

        let metaChange = RecipeMetadataChange(waterTemperatureC: "34")
        let metaDiffs = metaChange.diffItems(currentContext: currentContext)
        #expect(metaDiffs.count == 1)
        #expect(metaDiffs[0].before == "28°C")
        #expect(metaDiffs[0].after == "34°C")
    }

    // MARK: - 4. Prompt Builder & Live Recipe Sync

    @Test("Consultant Prompt Builder Injects Live Recipe Context and Detects Updates Between Turns")
    func promptBuilderTurnInputs() {
        let system = BakerChatPromptBuilder.buildSystemInstruction()
        #expect(system.contains("bakercalc-suggestions"))
        #expect(system.contains("update_phases"))
        #expect(system.contains("replace_steps"))

        let input = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        let solved = BakerMathSolver.solve(input)
        let snapshot = BakerChatPromptBuilder.buildRecipeStateContext(
            recipeName: "Country Sourdough",
            bakerNotes: "1. Autolyse: 45 min.\n2. Bulk Fermentation: 4h at 24°C.",
            loafCount: 2,
            input: input,
            solved: solved,
            context: BakingContext(ambientTempC: "19°C")
        )
        #expect(snapshot.contains("Country Sourdough"))
        #expect(snapshot.contains("True Hydration: 75.0%"))
        #expect(snapshot.contains("19°C"))

        let firstTurn = BakerChatPromptBuilder.buildTurnInput(
            question: "Should I raise levain?",
            recipeContext: snapshot,
            isFirstTurn: true,
            recipeChangedSinceLastTurn: false
        )
        #expect(firstTurn.contains("Country Sourdough"))
        #expect(firstTurn.contains("Should I raise levain?"))

        let unchangedTurn = BakerChatPromptBuilder.buildTurnInput(
            question: "What about salt?",
            recipeContext: snapshot,
            isFirstTurn: false,
            recipeChangedSinceLastTurn: false
        )
        #expect(unchangedTurn == "What about salt?")

        let updatedTurn = BakerChatPromptBuilder.buildTurnInput(
            question: "Now how long for bulk?",
            recipeContext: snapshot,
            isFirstTurn: false,
            recipeChangedSinceLastTurn: true
        )
        #expect(updatedTurn.contains("Live Recipe & Process Update"))
        #expect(updatedTurn.contains("Now how long for bulk?"))
    }

    // MARK: - 5. End-to-End Mocked Streaming Chat & Stateless Fallback

    @Test("GeminiInteractionsClient Streams Consultant Chat and Extracts Actionable Proposals")
    func clientStreamsConsultantChatWithProposals() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockChatURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/chat")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        let rawReply = "Drop hydration to **72%** for 11% protein flour.\\n\\n```bakercalc-suggestions\\n{\\\"proposals\\\":[{\\\"title\\\":\\\"Adjust for 11% Flour\\\",\\\"rationale\\\":\\\"Prevents slack dough.\\\",\\\"formula\\\":{\\\"water_percent\\\":72.0}}]}\\n```"
        let sseBody = """
        event: interaction.created
        data: {"interaction":{"id":"v1_chat_01","status":"in_progress"},"event_type":"interaction.created"}

        event: step.delta
        data: {"index":0,"delta":{"content":{"text":"Evaluating flour protein...","type":"text"},"type":"thought_summary"},"event_type":"step.delta"}

        event: step.delta
        data: {"index":1,"delta":{"text":"\(rawReply)","type":"text"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_chat_01","status":"completed","usage":{"total_input_tokens":180,"total_output_tokens":95,"total_thought_tokens":40,"total_tokens":315}},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockChatURLProtocol.setHandler(for: testURL) { _ in
            let response = HTTPURLResponse(
                url: testURL,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (response, Data(sseBody.utf8))
        }

        let result = try await client.sendConsultantChat(
            question: "I only have 11% AP flour. What should I change?",
            recipeContext: "Country Sourdough, 1000g flour, 75% hydration",
            previousInteractionId: nil,
            recipeChangedSinceLastTurn: false,
            model: .neon,
            apiKey: "test-key"
        )

        #expect(result.interactionId == "v1_chat_01")
        #expect(result.isCompleted == true)
        #expect(result.displayText == "Drop hydration to **72%** for 11% protein flour.")
        #expect(result.proposals.count == 1)
        #expect(result.proposals[0].title == "Adjust for 11% Flour")
        #expect(result.proposals[0].formula?.waterPercent == 72.0)
        #expect(result.thoughtSummary == "Evaluating flour protein...")
        #expect(result.usage?.totalTokens == 315)
    }

    @Test("Consultant Chat Falls Back to Stateless Transcript When previous_interaction_id Is Uncontinuable")
    func clientConsultantChatStatelessFallback() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockChatURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/chat-fallback")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            func next() -> Int {
                lock.lock()
                defer { lock.unlock() }
                count += 1
                return count
            }
        }
        let counter = Counter()

        let recoverySSE = """
        event: interaction.created
        data: {"interaction":{"id":"v1_chat_recovered","status":"in_progress"},"event_type":"interaction.created"}

        event: step.delta
        data: {"index":0,"delta":{"text":"Use 2% salt (20.0 g).","type":"text"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_chat_recovered","status":"completed"},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockChatURLProtocol.setHandler(for: testURL) { _ in
            if counter.next() == 1 {
                let response = HTTPURLResponse(url: testURL, statusCode: 400, httpVersion: nil, headerFields: nil)!
                let body = Data("{\"error\":{\"message\":\"previous_interaction_id must reference a completed interaction\"}}".utf8)
                return (response, body)
            } else {
                let response = HTTPURLResponse(
                    url: testURL,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/event-stream"]
                )!
                return (response, Data(recoverySSE.utf8))
            }
        }

        let result = try await client.sendConsultantChat(
            question: "Should I keep salt at 2%?",
            recipeContext: "Country Sourdough, 1000g flour",
            previousInteractionId: "v1_stale_id",
            recipeChangedSinceLastTurn: false,
            priorTurns: [BakerChatHistoryTurn(isUser: true, text: "Earlier question")],
            model: .hydrogen,
            apiKey: "test-key"
        )

        #expect(result.interactionId == "v1_chat_recovered")
        #expect(result.displayText == "Use 2% salt (20.0 g).")
        #expect(result.proposals.isEmpty)
    }
}

// MARK: - Thread-Safe Mock URLProtocol

private final class MockChatURLProtocol: URLProtocol, @unchecked Sendable {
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
        let handler = Self.handlers[key]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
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
