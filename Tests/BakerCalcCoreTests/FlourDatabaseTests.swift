import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Flour Brand Properties Database & AI Integration Tests")
struct FlourDatabaseTests {

    private func makeTempFlourStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-flour-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("flour-database.json", isDirectory: false)
    }

    @Test("European Flour Catalog contains diverse, well-formed European quality mills with unique IDs")
    func europeanCatalogIntegrity() {
        let flours = EuropeanFlourCatalog.allFlours
        #expect(flours.count >= 30)

        let ids = Set(flours.map(\.id))
        #expect(ids.count == flours.count)

        let countries = Set(flours.map(\.country))
        #expect(countries.contains("Italy"))
        #expect(countries.contains("France"))
        #expect(countries.contains("Germany"))
        #expect(countries.contains("United Kingdom"))
        #expect(countries.contains("Netherlands"))
        #expect(countries.contains("Switzerland"))

        for flour in flours {
            #expect(!flour.brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!flour.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!flour.country.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(flour.isBuiltIn == true)
            if let p = flour.proteinPercent {
                #expect(p >= 6.0 && p <= 20.0)
            }
            if let ash = flour.ashPercent {
                #expect(ash >= 0.30 && ash <= 2.50)
            }
            if let w = flour.wValue {
                #expect(w >= 100 && w <= 500)
            }
        }
    }

    @Test("FlourDatabaseStore auto-seeds on first load and supports add, modify, delete, and restore")
    func storeCRUDAndRestoreLifecycle() throws {
        let url = makeTempFlourStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = FlourDatabaseStore(fileURL: url)

        // 1. First load auto-seeds built-in European catalog and writes JSON file
        let initial = try store.loadFlours()
        #expect(initial.count == EuropeanFlourCatalog.allFlours.count)
        #expect(FileManager.default.fileExists(atPath: url.path))

        // 2. Add a custom flour
        let custom = FlourProfile(
            id: "custom-local-t75",
            brand: "Molen De Windhond",
            name: "Ambachtelijke Tarwebloem T75",
            country: "Netherlands",
            classification: "T75",
            grainType: .wheat,
            millingMethod: .stoneMilled,
            proteinPercent: 12.2,
            ashPercent: 0.75,
            wValue: 265,
            plRatio: 0.60,
            waterAbsorptionPercent: 68,
            fallingNumberSeconds: 260,
            isOrganic: true,
            recommendedUses: "Country sourdough",
            notes: "Freshly stone-milled local Dutch wheat.",
            isBuiltIn: false
        )
        let afterAdd = try store.upsert(custom)
        #expect(afterAdd.count == initial.count + 1)
        #expect(afterAdd.first?.id == "custom-local-t75")

        // 3. Modify an existing built-in flour in-place
        var editedCaputo = try #require(afterAdd.first(where: { $0.id == "caputo-pizzeria-00" }))
        editedCaputo.proteinPercent = 13.1
        editedCaputo.wValue = 295
        let afterEdit = try store.upsert(editedCaputo)
        let reloadedCaputo = try #require(afterEdit.first(where: { $0.id == "caputo-pizzeria-00" }))
        #expect(reloadedCaputo.proteinPercent == 13.1)
        #expect(reloadedCaputo.wValue == 295)

        // 4. Delete a built-in flour
        let afterDelete = try store.delete(id: "petra-5")
        #expect(!afterDelete.contains(where: { $0.id == "petra-5" }))
        #expect(afterDelete.count == initial.count)

        // 5. Restore missing built-ins only -> brings back petra-5, keeps edited Caputo & custom flour
        let afterRestoreMissing = try store.restoreBuiltInFlours(overwriteModifiedBuiltIns: false)
        #expect(afterRestoreMissing.contains(where: { $0.id == "petra-5" }))
        #expect(afterRestoreMissing.contains(where: { $0.id == "custom-local-t75" }))
        #expect(afterRestoreMissing.first(where: { $0.id == "caputo-pizzeria-00" })?.wValue == 295)

        // 6. Reset all built-ins -> restores default Caputo W=280 while still keeping custom flour
        let afterReset = try store.restoreBuiltInFlours(overwriteModifiedBuiltIns: true)
        #expect(afterReset.contains(where: { $0.id == "custom-local-t75" }))
        #expect(afterReset.first(where: { $0.id == "caputo-pizzeria-00" })?.wValue == 280)

        // 7. Delete custom flour
        let afterDeleteCustom = try store.delete(id: "custom-local-t75")
        #expect(!afterDeleteCustom.contains(where: { $0.id == "custom-local-t75" }))
        #expect(afterDeleteCustom.count == EuropeanFlourCatalog.allFlours.count)
    }

    @Test("FlourBlendMetrics computes weighted protein, W, ash, absorption, and per-flour gram weights")
    func blendMetricsWeightedCalculations() throws {
        let t65 = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "foricher-bagatelle-t65" }))
        let rye = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "shipton-organic-dark-rye" }))

        let components = [
            RecipeFlourComponent(flour: t65, percentage: 80),
            RecipeFlourComponent(flour: rye, percentage: 20)
        ]

        let metrics = FlourBlendMetrics.compute(for: components)
        #expect(metrics.isComplete)
        #expect(abs(metrics.totalPercentage - 100.0) < 0.001)

        // Weighted protein: 0.8 * 11.5 + 0.2 * 9.0 = 9.2 + 1.8 = 11.0%
        let protein = try #require(metrics.weightedProteinPercent)
        #expect(abs(protein - 11.0) < 0.01)

        // Only T65 has W=250 -> weighted W is 250 with 80% coverage
        let w = try #require(metrics.weightedWValue)
        #expect(abs(w - 250.0) < 0.01)
        #expect(abs(metrics.wCoveragePercent - 80.0) < 0.01)

        // High-extraction & non-standard-wheat share = 20% (dark rye)
        #expect(abs(metrics.highExtractionOrWholeGrainPercent - 20.0) < 0.01)
        #expect(abs(metrics.nonStandardWheatPercent - 20.0) < 0.01)

        // Gram weights for 1000g flour -> 800g T65 + 200g Rye
        let weights = metrics.flourWeights(forFlourGrams: 1000)
        #expect(weights.count == 2)
        #expect(abs(weights[0].grams - 800.0) < 0.01)
        #expect(abs(weights[1].grams - 200.0) < 0.01)
    }

    @Test("BakingContext stays backwards compatible with legacy JSON and persists flourBlend in SavedRecipeStore")
    func bakingContextBackwardsCompatibilityAndRecipePersistence() throws {
        // Legacy JSON without `flourBlend` key
        let legacyJSON = """
        {
          "flourDescription": "100% bread flour",
          "waterTemperatureC": "30°C",
          "levainState": "At peak",
          "ambientTempC": "21°C",
          "coldRetardTempC": "4°C",
          "proofingVessel": "Cane banneton",
          "bakingSetup": "Dutch oven",
          "targetCrumb": "Open",
          "targetCrust": "Crisp",
          "flavorProfile": "Lactic",
          "scheduleConstraints": "Overnight",
          "specificQuestions": ""
        }
        """
        let decodedLegacy = try JSONDecoder().decode(BakingContext.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.flourBlend.isEmpty)
        #expect(decodedLegacy.flourDescription == "100% bread flour")
        #expect(decodedLegacy.hasFlourInfo == true)

        // Round-trip a recipe with database flours through SavedRecipeStore
        let caputo = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "caputo-cuoco-rosso-00" }))
        let petra9 = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "petra-9" }))

        let ctx = BakingContext(
            flourBlend: [
                RecipeFlourComponent(flour: caputo, percentage: 85),
                RecipeFlourComponent(flour: petra9, percentage: 15)
            ],
            ambientTempC: "22°C"
        )
        #expect(ctx.hasFlourInfo == true)
        #expect(!ctx.missingCriticalFields.contains("Flour Blend / Protein %"))

        let recipeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-recipe-flour-test-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("saved-recipes.json")
        defer { try? FileManager.default.removeItem(at: recipeURL.deletingLastPathComponent()) }

        let recipeStore = SavedRecipeStore(fileURL: recipeURL)
        let saved = RecipePreset.makeSaved(
            name: "Italian Tipo 00 + Petra 9 Country",
            notes: "Cold retard 24h",
            input: RecipeInput(flourGrams: 1000, waterPercent: 76, levainPercent: 20, saltPercent: 2),
            loafCount: 2,
            metadataDefaults: ctx
        )
        try recipeStore.upsert(saved)
        let reloaded = try #require(try recipeStore.loadRecipes().first)
        #expect(reloaded.metadataDefaults.flourBlend.count == 2)
        #expect(reloaded.metadataDefaults.flourBlend[0].flourID == "caputo-cuoco-rosso-00")
        #expect(reloaded.metadataDefaults.flourBlend[0].percentage == 85)
        #expect(reloaded.metadataDefaults.flourBlend[1].flourID == "petra-9")
        #expect(reloaded.metadataDefaults.flourBlend[1].percentage == 15)
    }

    @Test("AI Recipe Audit and Baker Consultant Chat prompts inject exact Flour Database technical specs")
    func aiPromptsInjectFlourDatabaseProperties() throws {
        let t65 = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "foricher-bagatelle-t65" }))
        let wholemeal = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "shipton-organic-wholemeal" }))

        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterPercent: 74,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )
        let solved = BakerMathSolver.solve(input)
        let context = BakingContext(
            flourBlend: [
                RecipeFlourComponent(flour: t65, percentage: 80),
                RecipeFlourComponent(flour: wholemeal, percentage: 20)
            ],
            flourDescription: "Sifted 5% coarse bran out of wholemeal",
            ambientTempC: "21°C",
            coldRetardTempC: "4°C"
        )

        let auditPrompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: "French-British Country Loaf",
            bakerNotes: "Autolyse 45 min, bulk 4h.",
            loafCount: 2,
            input: input,
            solved: solved,
            context: context
        )

        #expect(auditPrompt.contains("### Selected Flour Specifications (From BakerCalc Flour Database)"))
        #expect(auditPrompt.contains("Weighted Blend Profile"))
        #expect(auditPrompt.contains("Weighted Protein: 12.0%"))
        #expect(auditPrompt.contains("Weighted Strength W: 250"))
        #expect(auditPrompt.contains("Foricher – Les Moulins Bagatelle T65 Label Rouge"))
        #expect(auditPrompt.contains("800.0 g total / 720.0 g net"))
        #expect(auditPrompt.contains("Shipton Mill Organic Wholemeal (No. 205)"))
        #expect(auditPrompt.contains("200.0 g total / 180.0 g net"))
        #expect(auditPrompt.contains("P/L: 0.75"))
        #expect(auditPrompt.contains("Falling No.: 240s"))
        #expect(auditPrompt.contains("Sifted 5% coarse bran out of wholemeal"))

        // Baker Consultant Chat state context also receives the complete flour database specs
        let chatContext = BakerChatPromptBuilder.buildRecipeStateContext(
            recipeName: "French-British Country Loaf",
            bakerNotes: "Autolyse 45 min, bulk 4h.",
            loafCount: 2,
            input: input,
            solved: solved,
            context: context
        )
        #expect(chatContext.contains("### Selected Flour Specifications (From BakerCalc Flour Database)"))
        #expect(chatContext.contains("Foricher – Les Moulins Bagatelle T65 Label Rouge"))
        #expect(chatContext.contains("Shipton Mill Organic Wholemeal (No. 205)"))

        // System prompts instruct AI to analyze W-value, P/L, ash, and falling number
        let auditSystem = RecipeAuditPromptBuilder.buildSystemInstruction()
        #expect(auditSystem.contains("W-value"))
        #expect(auditSystem.contains("Hagberg Falling Number"))

        let chatSystem = BakerChatPromptBuilder.buildSystemInstruction()
        #expect(chatSystem.contains("BakerCalc Flour Database"))
        #expect(chatSystem.contains("W-value"))
    }

    @Test("Minoterie Girardeau L'Émilie Type 65 and full moulin range are included and auto-merge into existing stores")
    func minoterieGirardeauCatalogAndAutoMerge() throws {
        let girardeau = EuropeanFlourCatalog.allFlours.filter { $0.brand == "Minoterie Girardeau" }
        #expect(girardeau.count == 15)

        let emilie = try #require(girardeau.first(where: { $0.id == "girardeau-emilie-t65" }))
        #expect(emilie.name.contains("Émilie"))
        #expect(emilie.name.contains("Type 65"))
        #expect(emilie.country == "France")
        #expect(emilie.ashPercent == 0.65)
        #expect(emilie.proteinPercent == 11.5)
        #expect(emilie.wValue == 245)

        // Verify key sibling flours from the same moulin exist
        let ids = Set(girardeau.map(\.id))
        #expect(ids.contains("girardeau-tradibio-t65"))
        #expect(ids.contains("girardeau-eugene-t65"))
        #expect(ids.contains("girardeau-flute-meuniere-t65"))
        #expect(ids.contains("girardeau-fine-exception-t45"))
        #expect(ids.contains("girardeau-altus-400-t45"))
        #expect(ids.contains("girardeau-ble-t55"))
        #expect(ids.contains("girardeau-la-silex-t80"))
        #expect(ids.contains("girardeau-campagne-arthur"))
        #expect(ids.contains("girardeau-complet-arthur"))
        #expect(ids.contains("girardeau-integrale-t150-bio"))
        #expect(ids.contains("girardeau-seigle-t170-bio"))
        #expect(ids.contains("girardeau-epeautre-arthur"))
        #expect(ids.contains("girardeau-sarrasin-arthur"))
        #expect(ids.contains("girardeau-pave-arthur"))

        // Simulate an older on-disk flour-database.json created before Girardeau flours were added
        let url = makeTempFlourStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FlourDatabaseStore(fileURL: url)

        let legacyFlours = EuropeanFlourCatalog.allFlours.filter { $0.brand != "Minoterie Girardeau" }
        try store.saveFlours(legacyFlours)

        // Loading upgrades the store with the 15 new Minoterie Girardeau flours automatically
        let upgraded = try store.loadFlours()
        #expect(upgraded.contains(where: { $0.id == "girardeau-emilie-t65" }))
        #expect(upgraded.count == EuropeanFlourCatalog.allFlours.count)

        // Deleting a flour after upgrade stays deleted on subsequent loads
        try store.delete(id: "girardeau-ble-t55")
        let afterReload = try store.loadFlours()
        #expect(!afterReload.contains(where: { $0.id == "girardeau-ble-t55" }))
    }

    @Test("Grutterij-Molen De Hoop (Oud-Zevenaar) complete Dutch windmill catalog is included")
    func grutterijMolenDeHoopOudZevenaarCatalog() throws {
        let deHoop = EuropeanFlourCatalog.allFlours.filter {
            $0.brand == "Grutterij-Molen De Hoop (Oud-Zevenaar)"
        }
        #expect(deHoop.count == 27)
        #expect(deHoop.allSatisfy { $0.country == "Netherlands" })

        let ids = Set(deHoop.map(\.id))
        #expect(ids.contains("dehoop-oz-amerikaans-patentbloem"))
        #expect(ids.contains("dehoop-oz-kristal-patentbloem"))
        #expect(ids.contains("dehoop-oz-bio-tarwebloem"))
        #expect(ids.contains("dehoop-oz-bio-volkoren-tarwemeel"))
        #expect(ids.contains("dehoop-oz-bio-lemairemeel"))
        #expect(ids.contains("dehoop-oz-zeeuwse-bloem"))
        #expect(ids.contains("dehoop-oz-franse-t65"))
        #expect(ids.contains("dehoop-oz-italiaanse-tipo-00"))
        #expect(ids.contains("dehoop-oz-pastabloem-semolina"))
        #expect(ids.contains("dehoop-oz-bio-speltbloem"))
        #expect(ids.contains("dehoop-oz-bio-speltmeel"))
        #expect(ids.contains("dehoop-oz-bio-roggemeel"))
        #expect(ids.contains("dehoop-oz-roggebloem"))
        #expect(ids.contains("dehoop-oz-bio-emmermeel"))
        #expect(ids.contains("dehoop-oz-bio-eenkoornmeel"))
        #expect(ids.contains("dehoop-oz-boekweitmeel"))
        #expect(ids.contains("dehoop-oz-bio-havermeel"))
        #expect(ids.contains("dehoop-oz-gerstemeel"))
        #expect(ids.contains("dehoop-oz-maismeel"))
        #expect(ids.contains("dehoop-oz-viergranenmeel"))

        let bioVolkoren = try #require(deHoop.first(where: { $0.id == "dehoop-oz-bio-volkoren-tarwemeel" }))
        #expect(bioVolkoren.proteinPercent == 13.9)
        #expect(bioVolkoren.isOrganic == true)
        #expect(bioVolkoren.millingMethod == .stoneMilled)
    }

    @Test("Flour Web Search request body enables Google Search grounding and structured JSON schema")
    func flourWebSearchRequestPayloadShape() throws {
        let userPrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
            query: "Molino Pasini Tipo 00 Verde",
            mode: .singleFlour,
            existingBrandHint: "Molino Pasini",
            existingCountryHint: "Italy"
        )
        #expect(userPrompt.contains("Molino Pasini Tipo 00 Verde"))
        #expect(userPrompt.contains("Brand / Mill Hint"))
        #expect(userPrompt.contains("single best-matching flour"))

        let body = GeminiInteractionsClient.makeFlourWebSearchRequestBody(
            model: .neon,
            systemInstruction: FlourWebSearchPromptBuilder.systemInstruction,
            userPrompt: userPrompt,
            includeStructuredSchema: true
        )

        #expect(body["model"] as? String == "gemini-4-neon")
        #expect(body["stream"] as? Bool == true)
        #expect(body["store"] as? Bool == false)

        let tools = try #require(body["tools"] as? [[String: Any]])
        #expect(tools.count == 1)
        #expect(tools.first?["type"] as? String == "google_search")

        let responseFormat = try #require(body["response_format"] as? [String: Any])
        #expect(responseFormat["type"] as? String == "text")
        #expect(responseFormat["mime_type"] as? String == "application/json")
        let schema = try #require(responseFormat["schema"] as? [String: Any])
        let props = try #require(schema["properties"] as? [String: Any])
        #expect(props["flours"] != nil)
        #expect(props["summary"] != nil)
        #expect(props["has_more_new_flours"] != nil)
        #expect(props["additional_new_flours_count"] != nil)
    }

    @Test("GeminiInteractionsClient streams Google Search queries, citations, and structured flours cleanly")
    func flourWebSearchStreamingAndCitations() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockGeminiURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/flour-search")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        let jsonPayload = """
        {"summary":"Found Molino Pasini Verde Tipo 00 official technical specifications.","flours":[{"brand":"Molino Pasini","name":"Verde","country":"Italy","classification":"Tipo 00","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":"12.8%","ash_percent":0.55,"w_value":290,"pl_ratio":0.55,"water_absorption_percent":62,"falling_number_seconds":300,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Neapolitan pizza, focaccia","notes":"Published W 280-300, P/L 0.50-0.60.","source_note":"Official Molino Pasini spec sheet"}]}
        """
        let escapedPayload = jsonPayload
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let sse = """
        event: interaction.created
        data: {"interaction":{"id":"v1_flour_search_01","status":"in_progress"},"event_type":"interaction.created"}

        event: step.start
        data: {"step":{"type":"google_search_call","arguments":{"queries":["Molino Pasini Verde Tipo 00 technical sheet W P/L"]}},"event_type":"step.start"}

        event: step.delta
        data: {"index":0,"delta":{"type":"thought_summary","text":"Checking Molino Pasini official spec sheet."},"event_type":"step.delta"}

        event: step.delta
        data: {"index":1,"delta":{"type":"text","text":"\(escapedPayload)"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_flour_search_01","status":"completed","steps":[{"type":"google_search_call","arguments":{"queries":["Molino Pasini Verde Tipo 00 technical sheet W P/L"]}},{"type":"model_output","content":[{"type":"text","text":"\(escapedPayload)","annotations":[{"type":"url_citation","url":"https://www.molinopasini.com/verde","title":"molinopasini.com","start_index":0,"end_index":40}]}]}],"usage":{"total_input_tokens":450,"total_output_tokens":180,"total_thought_tokens":60,"total_tokens":690}},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockGeminiURLProtocol.setHandler(for: testURL) { _ in
            let response = HTTPURLResponse(
                url: testURL,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (response, Data(sse.utf8))
        }

        final class QueryCollector: @unchecked Sendable {
            private let lock = NSLock()
            var items: [String] = []
            func add(_ list: [String]) {
                lock.lock()
                items.append(contentsOf: list)
                lock.unlock()
            }
        }
        let streamedQueries = QueryCollector()

        let result = try await client.searchFloursOnWeb(
            query: "Molino Pasini Verde Tipo 00",
            mode: .singleFlour,
            model: .neon,
            apiKey: "test-key",
            onSearchQueries: { streamedQueries.add($0) }
        )

        #expect(result.interactionId == "v1_flour_search_01")
        #expect(result.flours.count == 1)
        let pasini = try #require(result.flours.first)
        #expect(pasini.brand == "Molino Pasini")
        #expect(pasini.name == "Verde")
        #expect(pasini.proteinPercent == 12.8)
        #expect(pasini.wValue == 290)
        #expect(pasini.plRatio == 0.55)
        #expect(pasini.ashPercent == 0.55)
        #expect(result.searchQueries == ["Molino Pasini Verde Tipo 00 technical sheet W P/L"])
        #expect(streamedQueries.items == ["Molino Pasini Verde Tipo 00 technical sheet W P/L"])
        #expect(result.citations.count == 1)
        #expect(result.citations.first?.url == "https://www.molinopasini.com/verde")

        let converted = pasini.toFlourProfile()
        #expect(converted.isBuiltIn == false)
        #expect(converted.displayName == "Molino Pasini Verde")
    }

    @Test("Flour Web Search automatically retries without response_format schema if API rejects schema with Google Search")
    func flourWebSearchFallsBackWithoutSchemaOn400() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockGeminiURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/flour-search-fallback")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var n = 0
            func next() -> Int {
                lock.lock()
                defer { lock.unlock() }
                n += 1
                return n
            }
        }
        let counter = Counter()

        let fencedJSON = "```json\\n{\\\"summary\\\":\\\"Fallback worked.\\\",\\\"flours\\\":[{\\\"brand\\\":\\\"Drax Mühle\\\",\\\"name\\\":\\\"Dinkelmehl Type 630\\\",\\\"country\\\":\\\"Germany\\\",\\\"classification\\\":\\\"Type 630\\\",\\\"grain_type\\\":\\\"Spelt\\\",\\\"milling_method\\\":\\\"Roller-Milled\\\",\\\"protein_percent\\\":14.2,\\\"ash_percent\\\":0.63,\\\"w_value\\\":null,\\\"pl_ratio\\\":null,\\\"water_absorption_percent\\\":60,\\\"falling_number_seconds\\\":null,\\\"extraction_rate_percent\\\":null,\\\"is_organic\\\":false,\\\"recommended_uses\\\":\\\"Spelt bread\\\",\\\"notes\\\":\\\"Fragile spelt gluten.\\\",\\\"source_note\\\":\\\"Mill website\\\"}]}\\n```"

        let fallbackSSE = """
        event: interaction.created
        data: {"interaction":{"id":"v1_fallback_flour_01","status":"in_progress"},"event_type":"interaction.created"}

        event: step.delta
        data: {"index":0,"delta":{"type":"text","text":"\(fencedJSON)"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_fallback_flour_01","status":"completed"},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockGeminiURLProtocol.setHandler(for: testURL) { _ in
            if counter.next() == 1 {
                let response = HTTPURLResponse(url: testURL, statusCode: 400, httpVersion: nil, headerFields: nil)!
                let err = Data("{\"error\":{\"message\":\"Structured output response_format schema is not supported with google_search tool.\"}}".utf8)
                return (response, err)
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

        let result = try await client.searchFloursOnWeb(
            query: "Drax Mühle Dinkel 630",
            mode: .singleFlour,
            model: .hydrogen,
            apiKey: "test-key"
        )

        #expect(result.flours.count == 1)
        #expect(result.flours.first?.brand == "Drax Mühle")
        #expect(result.flours.first?.grainType == .spelt)
        #expect(result.flours.first?.proteinPercent == 14.2)
    }

    @Test("Flour Web Search excludes already-stored flours in prompt and returns up to 12 new flours not yet in database")
    func flourWebSearchExcludesExistingAndCapsToTwelveNew() async throws {
        let existingCatalog = EuropeanFlourCatalog.allFlours

        // 1. Prompt builder injects existing Molino Caputo flours as an exclusion list in millLineup/auto modes
        let lineupPrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
            query: "Molino Caputo flours",
            mode: .millLineup,
            existingFlours: existingCatalog
        )
        #expect(lineupPrompt.contains("Already in BakerCalc Flour Database"))
        #expect(lineupPrompt.contains("Pizzeria (Blue)"))
        #expect(lineupPrompt.contains("Manitoba Oro"))
        #expect(lineupPrompt.contains("up to 12 genuinely OTHER flours"))

        // Single-flour lookup omits exclusion list so users can refresh/auto-fill an existing flour
        let singlePrompt = FlourWebSearchPromptBuilder.buildUserPrompt(
            query: "Molino Caputo Pizzeria",
            mode: .singleFlour,
            existingFlours: existingCatalog
        )
        #expect(!singlePrompt.contains("Already in BakerCalc Flour Database"))

        // 2. Client post-filter strips already-existing flours and caps new flours at 12
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockGeminiURLProtocol.self]
        let session = URLSession(configuration: config)
        let testURL = URL(string: "https://mock.generativelanguage.googleapis.com/v1/interactions/flour-search-dedupe")!
        let client = GeminiInteractionsClient(baseURL: testURL, session: session)

        // Build 2 existing Caputo flours + 14 brand-new Caputo flours -> expect 2 skipped and exactly 12 new returned
        var rawItems: [String] = [
            "{\"brand\":\"Molino Caputo\",\"name\":\"Pizzeria (Blue)\",\"country\":\"Italy\",\"classification\":\"Tipo 00\",\"grain_type\":\"Wheat\",\"milling_method\":\"Roller-Milled\",\"protein_percent\":12.7,\"ash_percent\":0.55,\"w_value\":280,\"pl_ratio\":0.55,\"water_absorption_percent\":62,\"falling_number_seconds\":300,\"extraction_rate_percent\":null,\"is_organic\":false,\"recommended_uses\":\"Pizza\",\"notes\":\"Existing\",\"source_note\":null}",
            "{\"brand\":\"Molino Caputo\",\"name\":\"Manitoba Oro\",\"country\":\"Italy\",\"classification\":\"Tipo 0\",\"grain_type\":\"Wheat\",\"milling_method\":\"Roller-Milled\",\"protein_percent\":14.3,\"ash_percent\":0.60,\"w_value\":375,\"pl_ratio\":0.50,\"water_absorption_percent\":72,\"falling_number_seconds\":320,\"extraction_rate_percent\":null,\"is_organic\":false,\"recommended_uses\":\"Panettone\",\"notes\":\"Existing\",\"source_note\":null}"
        ]
        for i in 1...14 {
            rawItems.append("{\"brand\":\"Molino Caputo\",\"name\":\"New Specialty \(i)\",\"country\":\"Italy\",\"classification\":\"Tipo 0\",\"grain_type\":\"Wheat\",\"milling_method\":\"Roller-Milled\",\"protein_percent\":13.0,\"ash_percent\":0.60,\"w_value\":300,\"pl_ratio\":0.55,\"water_absorption_percent\":65,\"falling_number_seconds\":null,\"extraction_rate_percent\":null,\"is_organic\":false,\"recommended_uses\":\"Artisan bread\",\"notes\":\"New flour \(i)\",\"source_note\":null}")
        }
        let payload = "{\"summary\":\"Found new Molino Caputo flours.\",\"flours\":[\(rawItems.joined(separator: ","))]}"
        let escapedPayload = payload
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let sse = """
        event: interaction.created
        data: {"interaction":{"id":"v1_dedupe_01","status":"in_progress"},"event_type":"interaction.created"}

        event: step.delta
        data: {"index":0,"delta":{"type":"text","text":"\(escapedPayload)"},"event_type":"step.delta"}

        event: interaction.completed
        data: {"interaction":{"id":"v1_dedupe_01","status":"completed"},"event_type":"interaction.completed"}

        event: done
        data: [DONE]

        """

        MockGeminiURLProtocol.setHandler(for: testURL) { _ in
            let response = HTTPURLResponse(
                url: testURL,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/event-stream"]
            )!
            return (response, Data(sse.utf8))
        }

        let result = try await client.searchFloursOnWeb(
            query: "Molino Caputo",
            mode: .millLineup,
            existingFlours: existingCatalog,
            model: .neon,
            apiKey: "test-key"
        )

        #expect(result.skippedExistingCount == 2)
        #expect(result.flours.count == 12)
        #expect(result.hasMoreNewFlours == true)
        #expect(result.additionalNewFloursCount == 2)
        #expect(!result.flours.contains(where: { $0.name == "Pizzeria (Blue)" }))
        #expect(!result.flours.contains(where: { $0.name == "Manitoba Oro" }))
        #expect(result.flours.first?.name == "New Specialty 1")
        #expect(result.flours.last?.name == "New Specialty 12")

        // Also verify decoding explicit model-reported overflow when <=12 items are returned
        let explicitOverflowJSON = """
        {"summary":"Found 19 new flours; returning first 12.","has_more_new_flours":true,"additional_new_flours_count":7,"flours":[{"brand":"Molino Grassi","name":"Tipo 00","country":"Italy","classification":"Tipo 00","grain_type":"Wheat","milling_method":"Roller-Milled","protein_percent":12.5,"ash_percent":0.55,"w_value":280,"pl_ratio":0.55,"water_absorption_percent":62,"falling_number_seconds":null,"extraction_rate_percent":null,"is_organic":false,"recommended_uses":"Pizza","notes":"Strong.","source_note":null}]}
        """
        let decodedOverflow = try JSONDecoder().decode(FlourWebSearchResponse.self, from: Data(explicitOverflowJSON.utf8))
        #expect(decodedOverflow.hasMoreNewFlours == true)
        #expect(decodedOverflow.additionalNewFloursCount == 7)
    }

    @Test("Semantic duplicate detection catches word-order, compound, and parenthetical duplicates without false positives")
    func semanticDuplicateDetectionAndLargeMillExclusion() throws {
        let brandA = "Grutterij-Molen De Hoop (Oud-Zevenaar)"
        let brandVariant = "Molen \"De Hoop\" Oud-Zevenaar"

        // Built-in Biologische Speltbloem must NOT claim non-existent Type 630 in classification
        let bioSpelt = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "dehoop-oz-bio-speltbloem" }))
        #expect(!bioSpelt.classification.contains("630"))
        #expect(bioSpelt.proteinPercent == 10.0)

        // True duplicates that MUST match
        let mustMatchPairs: [(String, FlourGrainType, Bool, String, FlourGrainType, Bool)] = [
            ("Biologische Speltbloem", .spelt, true, "Speltbloem Biologisch", .spelt, true),
            ("Biologisch Volkoren Speltmeel", .spelt, true, "Volkoren Speltmeel Biologisch", .spelt, true),
            ("Biologisch Volkoren Emmermeel", .emmer, true, "Emmer Volkorenmeel Biologisch", .emmer, true),
            ("Biologisch Volkoren Roggemeel", .rye, true, "Volkoren Roggemeel Biologisch", .rye, true),
            ("Biologisch Eenkoornmeel", .einkorn, true, "Volkoren Eenkoornmeel Biologisch", .einkorn, true),
            ("Biologisch Havermeel", .other, true, "Volkoren Havermeel Biologisch", .other, true),
            ("Gerstemeel", .other, false, "Volkoren Gerstemeel", .other, false),
            ("Italiaanse Bloem Tipo 00", .wheat, false, "Italiaanse Bloem Tipo 00 (Farina Speciale)", .wheat, false),
            ("Frans Meel T80", .wheat, false, "Franse Tarwemeel T80 (Farine de Meule)", .wheat, false),
            ("Biologische Broodmix Donker Meergranen", .multigrain, true, "Broodmix BIO (Donker Meergranen)", .multigrain, true)
        ]

        for pair in mustMatchPairs {
            #expect(
                FlourWebSearchPromptBuilder.areLikelySameFlour(
                    brandA: brandA, nameA: pair.0, grainA: pair.1, organicA: pair.2,
                    brandB: brandVariant, nameB: pair.3, grainB: pair.4, organicB: pair.5
                ),
                "Expected duplicate match for '\(pair.0)' vs '\(pair.3)'"
            )
        }

        // Genuinely distinct flours that MUST NOT match
        let mustNotMatchPairs: [(String, FlourGrainType, Bool, String, FlourGrainType, Bool)] = [
            ("Biologische Speltbloem", .spelt, true, "Speltbloem", .spelt, false),
            ("Slaege Volkoren Emmermeel (Zwarte Emmertarwe)", .emmer, false, "Slaege Volkoren Emmermeel (Rode Emmertarwe)", .emmer, false),
            ("Franse Bloem T65", .wheat, false, "Franse Tarwebloem T65 Biologisch", .wheat, true),
            ("Frans Meel T80", .wheat, false, "Franse Tarwemeel T85", .wheat, false),
            ("Volkoren Tarwemeel", .wholeWheat, false, "Volkoren Tarwemeel 'Extra'", .wholeWheat, false),
            ("Slaege Speltbloem", .spelt, false, "Speltbloem", .spelt, false),
            ("Speltbloem", .spelt, false, "Volkoren Speltmeel", .spelt, false)
        ]

        for pair in mustNotMatchPairs {
            #expect(
                !FlourWebSearchPromptBuilder.areLikelySameFlour(
                    brandA: brandA, nameA: pair.0, grainA: pair.1, organicA: pair.2,
                    brandB: brandA, nameB: pair.3, grainB: pair.4, organicB: pair.5
                ),
                "Expected distinct flours for '\(pair.0)' vs '\(pair.3)'"
            )
        }

        // Large mill (>100 flours) must NOT truncate built-in flours pushed past index 80
        var largeDB: [FlourProfile] = (1...90).map { i in
            FlourProfile(
                id: "custom-dehoop-\(i)",
                brand: brandA,
                name: "Broodmix Variant \(i)",
                country: "Netherlands",
                grainType: .multigrain
            )
        }
        largeDB.append(contentsOf: EuropeanFlourCatalog.allFlours)

        let excluded = FlourWebSearchPromptBuilder.relevantExistingFlours(
            for: "Grutterij-Molen De Hoop Oud-Zevenaar",
            in: largeDB
        )
        #expect(excluded.count == 90 + 27)
        #expect(excluded.contains(where: { $0.id == "dehoop-oz-bio-speltbloem" }))

        let prompt = FlourWebSearchPromptBuilder.buildUserPrompt(
            query: "Grutterij-Molen De Hoop Oud-Zevenaar",
            mode: .millLineup,
            existingFlours: largeDB
        )
        #expect(prompt.contains("Biologische Speltbloem"))
        #expect(prompt.contains("117 flours"))

        // Duplicate scanner detects the reversed-name duplicate cleanly
        let dupSpelt = FlourProfile(
            id: "dup-spelt",
            brand: brandA,
            name: "Speltbloem Biologisch",
            country: "Netherlands",
            classification: "Bio Speltbloem",
            grainType: .spelt,
            millingMethod: .stoneMilled,
            proteinPercent: 10.0,
            isOrganic: true
        )
        let pairs = FlourWebSearchPromptBuilder.findDuplicateFlours(in: [dupSpelt, bioSpelt])
        #expect(pairs.count == 1)
    }

    @Test("FlourProfile persists sourceURL backwards-compatibly and AI Web Search populates grounded source_url")
    func flourSourceURLPersistenceAndGroundingFallback() throws {
        // 1. Built-in European catalog flours have valid official sourceURLs
        let caputo = try #require(EuropeanFlourCatalog.allFlours.first(where: { $0.id == "caputo-pizzeria-00" }))
        #expect(caputo.sourceURL == "https://www.mulinocaputo.it")
        #expect(caputo.resolvedSourceURL?.host == "www.mulinocaputo.it")

        // 2. Legacy flour JSON without `sourceURL` decodes cleanly with sourceURL == nil
        let legacyFlourJSON = """
        {
          "id": "legacy-flour-1",
          "brand": "Test Mill",
          "name": "Classic White",
          "country": "Netherlands",
          "classification": "T55",
          "grainType": "Wheat",
          "millingMethod": "Roller-Milled",
          "isOrganic": false,
          "recommendedUses": "Bread",
          "notes": "",
          "isBuiltIn": false
        }
        """
        let decodedLegacy = try JSONDecoder().decode(FlourProfile.self, from: Data(legacyFlourJSON.utf8))
        #expect(decodedLegacy.sourceURL == nil)

        // 3. Round-trip save & load preserves sourceURL in FlourDatabaseStore
        let url = makeTempFlourStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FlourDatabaseStore(fileURL: url)
        let custom = FlourProfile(
            id: "with-url",
            brand: "Molino Pasini",
            name: "Verde",
            country: "Italy",
            sourceURL: "www.molinopasini.com/en/products/verde"
        )
        try store.upsert(custom)
        let reloaded = try #require(try store.loadFlours().first(where: { $0.id == "with-url" }))
        #expect(reloaded.sourceURL == "https://www.molinopasini.com/en/products/verde")
        #expect(reloaded.resolvedSourceURL != nil)

        // 4. Schema requires source_url field
        let schema = FlourWebSearchResponse.jsonSchema
        let props = try #require(schema["properties"] as? [String: Any])
        let floursProp = try #require(props["flours"] as? [String: Any])
        let items = try #require(floursProp["items"] as? [String: Any])
        let itemProps = try #require(items["properties"] as? [String: Any])
        #expect(itemProps["source_url"] != nil)

        // 5. resolveGroundedSourceURL prefers candidate's explicit sourceURL, and falls back to best matching Google Search citation
        let citations = [
            WebCitation(title: "baktotaal.nl", url: "https://www.baktotaal.nl/other-flour"),
            WebCitation(title: "molinopasini.com", url: "https://www.molinopasini.com/verde-tipo-00")
        ]
        let withoutExplicit = DiscoveredFlourCandidate(
            brand: "Molino Pasini",
            name: "Verde Tipo 00",
            country: "Italy",
            sourceURL: nil
        )
        let groundedFallback = FlourWebSearchPromptBuilder.resolveGroundedSourceURL(
            for: withoutExplicit,
            citations: citations
        )
        #expect(groundedFallback == "https://www.molinopasini.com/verde-tipo-00")

        let converted = withoutExplicit.withSourceURL(groundedFallback).toFlourProfile()
        #expect(converted.sourceURL == "https://www.molinopasini.com/verde-tipo-00")

        let withExplicit = DiscoveredFlourCandidate(
            brand: "Molino Pasini",
            name: "Verde Tipo 00",
            country: "Italy",
            sourceURL: "https://www.molinopasini.com/spec-sheet.pdf"
        )
        #expect(
            FlourWebSearchPromptBuilder.resolveGroundedSourceURL(for: withExplicit, citations: citations)
                == "https://www.molinopasini.com/spec-sheet.pdf"
        )
    }

    @Test("Omitted generic flour words, Type-vs-T notation, product URL equality, and Zuidmolen T65 duplicates are detected with zero catalog false positives")
    func zuidmolenFransType65AndExtendedDuplicateDetection() throws {
        // 1. Exact reported regression: "Frans type 65" vs "Franse tarwebloem type 65" from De Zuidmolen / Zuidmolen
        let existingFrans65 = FlourProfile(
            id: "zuidmolen-frans-type-65",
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

        let discoveredVariantNames = [
            "Franse tarwebloem type 65",
            "Franse Tarwebloem T65",
            "Franse bloem T65",
            "Franse bloem type 65",
            "Frans T65",
            "French Wheat Flour Type 65",
            "Franse tarwebloem type 65 (Tradition)"
        ]
        for variantName in discoveredVariantNames {
            let candidate = DiscoveredFlourCandidate(
                brand: "Zuidmolen",
                name: variantName,
                country: "Netherlands",
                classification: "T65",
                grainType: .wheat,
                millingMethod: .rollerMilled,
                proteinPercent: 11.0,
                ashPercent: 0.65,
                isOrganic: false
            )
            #expect(
                FlourWebSearchPromptBuilder.matchesExistingFlour(candidate, in: [existingFrans65]),
                "Expected '\(variantName)' to match existing 'Frans type 65'"
            )
        }

        // Also match when brand has hyphen/space spelling variation ("De Zuid-Molen" / "De Zuid Molen")
        #expect(FlourWebSearchPromptBuilder.brandsMatch("De Zuidmolen", "Zuidmolen"))
        #expect(FlourWebSearchPromptBuilder.brandsMatch("De Zuidmolen", "De Zuid-Molen"))
        #expect(FlourWebSearchPromptBuilder.brandsMatch("De Zuidmolen", "De Zuid Molen"))

        // Also match when type code is only in classification on one side
        let typeInClassOnly = DiscoveredFlourCandidate(
            brand: "De Zuidmolen",
            name: "Franse tarwebloem",
            country: "Netherlands",
            classification: "Type 65",
            grainType: .wheat,
            millingMethod: .rollerMilled,
            proteinPercent: 11.0,
            ashPercent: 0.65,
            isOrganic: false
        )
        #expect(FlourWebSearchPromptBuilder.matchesExistingFlour(typeInClassOnly, in: [existingFrans65]))

        // Also match when nationality word is omitted on one side AND same type code + identical specs corroborate
        let noNationalitySameSpecs = DiscoveredFlourCandidate(
            brand: "De Zuidmolen",
            name: "Tarwebloem T65",
            country: "Netherlands",
            classification: "T65",
            grainType: .wheat,
            millingMethod: .rollerMilled,
            proteinPercent: 11.0,
            ashPercent: 0.65,
            isOrganic: false
        )
        #expect(FlourWebSearchPromptBuilder.matchesExistingFlour(noNationalitySameSpecs, in: [existingFrans65]))

        // Also match German DIN & Italian Tipo omitted generic flour words
        #expect(FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Duits type 550", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Duitse tarwebloem type 550", grainB: .wheat, organicB: false
        ))
        #expect(FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Italiaans tipo 00", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Italiaanse tarwebloem tipo 00", grainB: .wheat, organicB: false
        ))

        // Product-page URL equality matches same SKU even with renamed product title; root homepage URL does NOT merge distinct flours
        #expect(FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Franse bloem voor stokbrood", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Frans type 65", grainB: .wheat, organicB: false,
            sourceURLA: "https://de-zuidmolen.nl/franse-tarwebloem-type-65/?utm_source=search",
            sourceURLB: "https://www.de-zuidmolen.nl/franse-tarwebloem-type-65"
        ))
        #expect(!FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "Molino Caputo", nameA: "Pizzeria", grainA: .wheat, organicA: false,
            brandB: "Molino Caputo", nameB: "Cuoco", grainB: .wheat, organicB: false,
            sourceURLA: "https://www.mulinocaputo.it",
            sourceURLB: "https://www.mulinocaputo.it"
        ))

        // Distinct products MUST NOT match (different type codes, organic vs conventional, sifted vs whole, distinct cuvées)
        #expect(!FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Frans type 65", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Franse tarwebloem type 55", grainB: .wheat, organicB: false
        ))
        #expect(!FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Frans type 65", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Franse tarwebloem type 65 biologisch", grainB: .wheat, organicB: true
        ))
        #expect(!FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Tarwebloem", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Tarwemeel", grainB: .wheat, organicB: false
        ))
        #expect(!FlourWebSearchPromptBuilder.areLikelySameFlour(
            brandA: "De Zuidmolen", nameA: "Tarwemeel", grainA: .wheat, organicA: false,
            brandB: "De Zuidmolen", nameB: "Volkoren Tarwemeel", grainB: .wheat, organicB: false
        ))

        // Database duplicate scanner detects already-imported Zuidmolen T65 duplicate pair
        let duplicateFrans65 = FlourProfile(
            id: "zuidmolen-franse-tarwebloem-type-65",
            brand: "De Zuidmolen",
            name: "Franse tarwebloem type 65",
            country: "Netherlands",
            classification: "Type 65",
            grainType: .wheat,
            millingMethod: .rollerMilled,
            proteinPercent: 11.0,
            ashPercent: 0.65,
            isOrganic: false
        )
        let dupPairs = FlourWebSearchPromptBuilder.findDuplicateFlours(in: [existingFrans65, duplicateFrans65])
        #expect(dupPairs.count == 1)

        // Built-in EuropeanFlourCatalog MUST have zero false-positive duplicate pairs (including Girardeau's 4 T65 flours!)
        let builtInFalsePositives = FlourWebSearchPromptBuilder.findDuplicateFlours(in: EuropeanFlourCatalog.allFlours)
        #expect(builtInFalsePositives.isEmpty, "Unexpected built-in catalog duplicates: \(builtInFalsePositives.map { "\($0.keep.displayName) vs \($0.duplicate.displayName)" })")
    }

    @Test("MillLineupCatalogResponse decodes lightweight entries, filters non-bread items, deduplicates variants, and matches existing DB entries")
    func millLineupCatalogDecodingFilteringAndMatching() throws {
        let json = """
        {
          "mill_name": "De Zuidmolen",
          "country": "Netherlands",
          "summary": "Dutch artisan mill offering wheat, spelt, rye, and heritage bread flours.",
          "has_more_in_catalog": false,
          "flours": [
            { "name": "Franse tarwebloem type 65", "classification": "Type 65", "grain_type": "Wheat", "is_organic": false, "product_url": "https://www.de-zuidmolen.nl/franse-tarwebloem-type-65" },
            { "name": "Frans T65", "classification": "", "grain_type": "Wheat", "is_organic": false, "product_url": null },
            { "name": "Speltbloem Biologisch", "classification": "", "grain_type": "Spelt", "is_organic": true, "product_url": "https://www.de-zuidmolen.nl/speltbloem-bio" },
            { "name": "Speltbloem", "classification": "", "grain_type": "Spelt", "is_organic": false, "product_url": null },
            { "name": "Zeeuwse bloem", "classification": "", "grain_type": "Wheat", "is_organic": false, "product_url": null },
            { "name": "Pannenkoekenmix", "classification": "", "grain_type": "Wheat", "is_organic": false, "product_url": null },
            { "name": "Volkoren Roggemeel", "classification": "", "grain_type": "Rye", "is_organic": false, "product_url": "not-a-valid-url" }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(MillLineupCatalogResponse.self, from: Data(json.utf8))
        #expect(decoded.millName == "De Zuidmolen")
        #expect(decoded.country == "Netherlands")
        #expect(decoded.hasMoreInCatalog == false)
        #expect(decoded.flours.count == 7)
        #expect(decoded.flours.allSatisfy { $0.brand == "De Zuidmolen" })

        // Invalid product_url was safely sanitized to nil
        let rye = try #require(decoded.flours.first(where: { $0.name == "Volkoren Roggemeel" }))
        #expect(rye.productURL == nil)

        // Non-bread filter drops Zeeuwse bloem and Pannenkoekenmix, retains all bread flours
        let breadOnly = decoded.flours.filter { !FlourWebSearchPromptBuilder.isClearlyNonBreadCatalogFlour($0) }
        #expect(breadOnly.count == 5)
        #expect(!breadOnly.contains(where: { $0.name == "Zeeuwse bloem" }))
        #expect(!breadOnly.contains(where: { $0.name == "Pannenkoekenmix" }))

        // Intra-catalog deduplication merges "Frans T65" into "Franse tarwebloem type 65" (preferring the richer entry with URL & classification)
        // while keeping Organic vs Conventional spelt distinct!
        let deduped = FlourWebSearchPromptBuilder.deduplicateCatalogFlours(breadOnly)
        #expect(deduped.count == 4)
        let keptT65 = try #require(deduped.first(where: { $0.name == "Franse tarwebloem type 65" }))
        #expect(keptT65.productURL == "https://www.de-zuidmolen.nl/franse-tarwebloem-type-65")
        #expect(deduped.contains(where: { $0.name == "Speltbloem Biologisch" && $0.isOrganic }))
        #expect(deduped.contains(where: { $0.name == "Speltbloem" && !$0.isOrganic }))

        // Non-destructive DB matching identifies "Frans type 65" as already in DB
        let existingDB = [
            FlourProfile(
                id: "existing-t65",
                brand: "De Zuidmolen",
                name: "Frans type 65",
                country: "Netherlands",
                classification: "Type 65",
                grainType: .wheat,
                isOrganic: false
            )
        ]
        #expect(FlourWebSearchPromptBuilder.findMatchingExistingFlour(forCatalogEntry: keptT65, in: existingDB)?.id == "existing-t65")
        let bioSpelt = try #require(deduped.first(where: { $0.name == "Speltbloem Biologisch" }))
        #expect(FlourWebSearchPromptBuilder.findMatchingExistingFlour(forCatalogEntry: bioSpelt, in: existingDB) == nil)
    }
}
