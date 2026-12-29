import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Interactive Multimodal AI Bake Coaching Tests")
struct BakeCoachingTests {

    private func makeSampleLog() -> (prior: BakeLogEntry, current: BakeLogEntry) {
        let recipeV1 = RecipePreset.makeSaved(
            id: "country-1",
            name: "Country Sourdough",
            notes: BakingProcessStep.formatAsPlainText([
                BakingProcessStep(phase: "Autolyse", instruction: "Combine net flour and 34°C net water for 45 min."),
                BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C to 55% rise (~4.5h) with 3 coil folds."),
                BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Shape batards and cold retard 14h at 4°C."),
                BakingProcessStep(phase: "Bake", instruction: "Bake in Dutch oven at 250°C 20m covered, 20m uncovered at 220°C.")
            ]),
            input: RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2.0),
            loafCount: 2,
            metadataDefaults: BakingContext(waterTemperatureC: "34°C", targetCrumb: "Open and custardy")
        )
        let kitchen = BakingContext(ambientTempC: "21°C", coldRetardTempC: "4°C", bakingSetup: "Dutch oven 250°C")
        let snap = BakedRecipeSnapshot(preset: recipeV1, kitchenContext: kitchen)

        var prior = BakeLogEntry(
            id: "bake-1",
            recipeID: recipeV1.id,
            bakeNumber: 1,
            bakedAt: Date(timeIntervalSince1970: 1_700_000_000),
            recipeSnapshot: snap,
            evaluation: BakeEvaluation(overallRating: 3, crumb: .tight, whatToImprove: "Underfermented in cool kitchen")
        )
        prior.coaching = BakeCoachingRecord(
            commitOutcome: CoachingCommitOutcome(
                kind: .updatedRecipeInPlace,
                targetRecipeID: recipeV1.id,
                targetRecipeName: recipeV1.name,
                summaryLines: ["Water Temp: 28°C → 34°C"]
            )
        )

        var current = BakeLogEntry(
            id: "bake-2",
            recipeID: recipeV1.id,
            parentLogID: prior.id,
            bakeNumber: 2,
            bakedAt: Date(timeIntervalSince1970: 1_700_086_400),
            title: "Heatwave Weekend",
            recipeSnapshot: snap,
            temperatures: BakeTemperaturesLog(
                ambientTempC: "25°C",
                flourTempC: "23°C",
                waterTempC: "34°C",
                finalDoughTempC: "27.8°C",
                coldRetardTempC: "6°C"
            ),
            evaluation: BakeEvaluation(
                overallRating: 3,
                crumb: .overproofedCollapse,
                crust: .blistered,
                acidity: .tangy,
                ovenSpring: .flat,
                doughHandling: .slackSticky,
                whatWorkedWell: "Great blistered crust and flavor depth",
                whatToImprove: "Spread out flat on scoring, overly slack after bulk"
            ),
            photos: [
                BakePhotoAttachment(kind: .crumbCrossSection, relativeFilePath: "bake-2/p1.jpg", caption: "Center cut")
            ]
        )
        current.stages[1].actualTimeOrDuration = "5h 15m"
        current.stages[1].tempOrRise = "27.5°C / +85% rise"
        current.stages[1].notes = "Domed and started receding before preshape"

        return (prior, current)
    }

    @Test("Planned-vs-Actual context builder computes temperature deltas, duration overshoots, and prior coaching lineage")
    func plannedVsActualDeltaFormatting() {
        let (prior, current) = makeSampleLog()
        let context = BakeCoachingPromptBuilder.buildBakeLogContext(
            log: current,
            previousLog: prior,
            memoryBrief: "### Persistent Baker Memory\n- Oven runs slightly hot on bottom rack."
        )

        // Memory + Prior bake coaching continuity
        #expect(context.contains("Persistent Baker Memory"))
        #expect(context.contains("Adjustments Introduced After Bake #1"))
        #expect(context.contains("Water Temp: 28°C → 34°C"))

        // Temperature Planned vs Actual deltas
        #expect(context.contains("Planned 21°C → Actual **25°C** (+4°C vs. planned)"))
        #expect(context.contains("Final Dough Temp (FDT):** Actual **27.8°C**"))
        #expect(context.contains("Planned 4°C → Actual **6°C** (+2°C vs. planned)"))

        // Phase duration Planned vs Actual delta (4.5h = 270m vs 5h 15m = 315m -> +45m)
        #expect(context.contains("Actual time/duration: **5h 15m** (+45m vs. plan midpoint)"))
        #expect(context.contains("Temp/Rise: **27.5°C / +85% rise**"))
        #expect(context.contains("Domed and started receding before preshape"))

        // Sensory & Photo manifest
        #expect(context.contains("Overproofed / Flat"))
        #expect(context.contains("Photo 1: Crumb Cross-Section — Center cut"))
    }

    @Test("ModelRoutingPlan assigns optimal coaching models and preserves sticky cache when photos are present")
    func coachingModelRoutingRules() {
        // Turn 1 Kickoff: Neon for standard logs (even with photos); Carbon for photos + complex formula
        #expect(
            ModelRoutingPlan.bakeCoachingTurn(mode: .bestFit, isKickoffTurn: true, hasPhotos: false, isComplexFormula: false)
                == WorkflowStageConfig(model: .neon, thinkingLevel: "medium")
        )
        #expect(
            ModelRoutingPlan.bakeCoachingTurn(mode: .bestFit, isKickoffTurn: true, hasPhotos: true, isComplexFormula: false)
                == WorkflowStageConfig(model: .neon, thinkingLevel: "medium")
        )
        #expect(
            ModelRoutingPlan.bakeCoachingTurn(mode: .bestFit, isKickoffTurn: true, hasPhotos: true, isComplexFormula: true)
                == WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
        )

        // Follow-up Turn with photos in session: keeps sticky Carbon/Neon even on a simple reply to avoid re-ingesting photos!
        #expect(
            ModelRoutingPlan.bakeCoachingTurn(
                mode: .bestFit,
                isKickoffTurn: false,
                hasPhotos: true,
                isComplexFormula: true,
                followUpComplexity: .simple,
                stickyModel: .carbon,
                estimatedHistoryTokens: 1_800
            ) == WorkflowStageConfig(model: .carbon, thinkingLevel: "low")
        )

        // Fast / Free Tier uses Helium
        #expect(
            ModelRoutingPlan.bakeCoachingTurn(mode: .fastFreeTier, isKickoffTurn: true, hasPhotos: true, isComplexFormula: true)
                == WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
        )
    }

    @Test("Multimodal request builder serializes text + base64 image blocks on Turn 1 and plain String on Turn 2+")
    func multimodalInputSerialization() throws {
        let img = InteractionInputImage(mimeType: "image/jpeg", base64Data: "YWJjMTIz", label: "Photo 1 (Crumb)")
        let turn1Body = GeminiInteractionsClient.makeConsultantChatRequestBody(
            model: .neon,
            previousInteractionId: nil,
            systemInstruction: "Coach",
            input: "Review my bake",
            images: [img]
        )
        let blocks = try #require(turn1Body["input"] as? [[String: Any]])
        #expect(blocks.count == 3)
        #expect(blocks[0]["type"] as? String == "text")
        #expect(blocks[0]["text"] as? String == "Review my bake")
        #expect(blocks[1]["text"] as? String == "Photo 1 (Crumb)")
        #expect(blocks[2]["type"] as? String == "image")
        #expect(blocks[2]["mime_type"] as? String == "image/jpeg")
        #expect(blocks[2]["data"] as? String == "YWJjMTIz")

        let turn2Body = GeminiInteractionsClient.makeConsultantChatRequestBody(
            model: .neon,
            previousInteractionId: "v1_coach_1",
            systemInstruction: "Coach",
            input: "Let's keep hydration at 75% and adjust bulk.",
            images: []
        )
        #expect(turn2Body["input"] as? String == "Let's keep hydration at 75% and adjust bulk.")
        #expect(turn2Body["previous_interaction_id"] as? String == "v1_coach_1")
    }

    @Test("End-to-end multimodal coaching workflow sends photos once on Turn 1, chains Turn 2 via previous_interaction_id, and extracts proposals + quick replies")
    func endToEndMultimodalCoachingPipeline() async throws {
        let (_, currentLog) = makeSampleLog()
        let bakeContext = BakeCoachingPromptBuilder.buildBakeLogContext(log: currentLog)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockCoachURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.coach.googleapis.com/v1/interactions")!
        let decisionsURL = URL(string: "https://mock.coach.googleapis.com/v1beta/decisions")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        let recorder = CoachRequestRecorder()

        MockCoachURLProtocol.setHandler(for: decisionsURL) { _ in
            let json = """
            {
              "answers": {
                "has_concrete_changes": { "type": "noul", "noul": 0.94, "confidence": 0.94 },
                "changes_formula": { "type": "noul", "noul": 0.12, "confidence": 0.88 },
                "changes_metadata": { "type": "noul", "noul": 0.91, "confidence": 0.91 },
                "changes_process": { "type": "noul", "noul": 0.93, "confidence": 0.93 }
              }
            }
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(json.utf8))
        }

        MockCoachURLProtocol.setHandler(for: interactionsURL) { req in
            let step = recorder.record(req)
            let sse: String
            switch step {
            case 1:
                // Turn 1 Stage 1: Multimodal diagnosis
                sse = Self.makeTextSSE(
                    id: "v1_coach_t1",
                    text: "Your crust blisters look fantastic! However, **27.8°C FDT** + **5h 15m bulk to 85% rise** pushed the dough past peak. Would you prefer lowering mix water to **24°C** and cutting bulk at **50% rise**, or also dropping hydration to **72%**?"
                )
            case 2:
                // Turn 1 Stage 2b: Flash-Lite extracts proposals + suggested_replies
                let extraction = """
                {"suggested_replies":["Keep 75% hydration; just cool water & cut bulk","Also lower hydration to 72% for easier shaping"],"proposals":[{"title":"Cooler Mix Water & Earlier 50% Bulk Cutoff","rationale":"Targets 24.5C FDT and preserves gluten elasticity into a 6C fridge.","metadata":{"water_temperature_c":"24°C"},"process":{"mode":"update_phases","steps":[{"phase":"Bulk Fermentation","instruction":"Ferment at 25°C ambient to 50% rise (~3.5h) with 3 coil folds."}]}}]}
                """
                sse = Self.makeTextSSE(id: "v1_extract_t1", text: extraction)
            case 3:
                // Turn 2 Stage 1: Chained stateful follow-up (NO re-sent base64 image!)
                sse = Self.makeTextSSE(
                    id: "v1_coach_t2",
                    text: "Great choice—keeping **75% hydration** isolates fermentation kinetics so you see the exact impact of cooler **24°C** water and a **50% rise** cutoff."
                )
            default:
                let extraction2 = """
                {"suggested_replies":["Should I chill the banneton too?","Looks great, ready to save for next bake"],"proposals":[]}
                """
                sse = Self.makeTextSSE(id: "v1_extract_t2", text: extraction2)
            }
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        let photo = InteractionInputImage(mimeType: "image/jpeg", base64Data: "Y3J1bWJfcGhvdG8=", label: "Photo 1 (Crumb)")

        // Turn 1: Kickoff with photo + complex flag -> routes to Carbon!
        let turn1 = try await client.sendBakeCoachingTurnWithBestFit(
            userMessage: BakeCoachingPromptBuilder.buildKickoffUserPrompt(log: currentLog),
            bakeLogContext: bakeContext,
            liveRecipeContext: bakeContext,
            inputImages: [photo],
            isComplexFormula: true,
            previousInteractionId: nil,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(turn1.modelUsed == .carbon)
        #expect(turn1.interactionId == "v1_coach_t1")
        #expect(turn1.proposals.count == 1)
        #expect(turn1.proposals[0].metadata?.waterTemperatureC == "24°C")
        #expect(turn1.proposals[0].process?.mode == .updatePhases)
        #expect(turn1.suggestedReplies.count == 2)

        // Turn 2: Baker clicks one of the suggested replies -> keeps sticky Carbon & sends text-only input!
        let turn2 = try await client.sendBakeCoachingTurnWithBestFit(
            userMessage: turn1.suggestedReplies[0],
            bakeLogContext: bakeContext,
            liveRecipeContext: bakeContext,
            inputImages: [photo],
            hasPhotosInSession: true,
            isComplexFormula: true,
            previousInteractionId: turn1.interactionId,
            stickyModel: turn1.modelUsed,
            estimatedHistoryTokens: 2_000,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(turn2.modelUsed == .carbon)
        #expect(turn2.interactionId == "v1_coach_t2")
        #expect(turn2.suggestedReplies.count == 2)

        let bodies = recorder.allBodies()
        #expect(bodies.count == 4)
        // Body 0 (Turn 1 Stage 1) sent multimodal array containing the image
        #expect((bodies[0]["input"] as? [[String: Any]])?.contains(where: { ($0["type"] as? String) == "image" }) == true)
        // Body 2 (Turn 2 Stage 1) chained previous_interaction_id and sent plain text without re-uploading the image!
        #expect(bodies[2]["previous_interaction_id"] as? String == "v1_coach_t1")
        #expect(bodies[2]["input"] is String)
    }

    private static func makeTextSSE(id: String, text: String) -> String {
        let deltaObj: [String: Any] = ["event_type": "step.delta", "delta": ["type": "text", "text": text]]
        let compObj: [String: Any] = [
            "event_type": "interaction.completed",
            "interaction": ["id": id, "status": "completed", "usage": ["total_input_tokens": 400, "total_output_tokens": 120, "total_tokens": 520]]
        ]
        let dStr = String(data: try! JSONSerialization.data(withJSONObject: deltaObj), encoding: .utf8)!
        let cStr = String(data: try! JSONSerialization.data(withJSONObject: compObj), encoding: .utf8)!
        return "event: step.delta\ndata: \(dStr)\n\nevent: interaction.completed\ndata: \(cStr)\n\nevent: done\ndata: [DONE]\n\n"
    }
}

private final class CoachRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var step = 0
    private var bodies: [[String: Any]] = []

    func record(_ request: URLRequest) -> Int {
        lock.lock()
        defer { lock.unlock() }
        step += 1
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buf = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&chunk, maxLength: chunk.count)
                if n > 0 { buf.append(chunk, count: n) } else { break }
            }
            stream.close()
            data = buf
        }
        if let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            bodies.append(obj)
        }
        return step
    }

    func allBodies() -> [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return bodies
    }
}

private final class MockCoachURLProtocol: URLProtocol, @unchecked Sendable {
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
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
