import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Agentic Interactions, Database Tools & End-to-End Plan Confirmation Tests")
struct AgenticChatTests {

    private func makeIsolatedEnvironment() -> (
        gateway: DiskAgentWorkspaceGateway,
        memoryStore: AgentMemoryStore,
        bakeLogStore: BakeLogStore,
        dispatcher: AgentToolDispatcher
    ) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BakerCalcAgentTests-\(UUID().uuidString)", isDirectory: true)
        let flourStore = FlourDatabaseStore(fileURL: dir.appendingPathComponent("flours.json"))
        let recipeStore = SavedRecipeStore(fileURL: dir.appendingPathComponent("recipes.json"))
        let memoryStore = AgentMemoryStore(fileURL: dir.appendingPathComponent("memory.json"))
        let bakeLogStore = BakeLogStore(fileURL: dir.appendingPathComponent("bake-logs.json"))
        let gateway = DiskAgentWorkspaceGateway(
            flourStore: flourStore,
            recipeStore: recipeStore,
            memoryStore: memoryStore,
            bakeLogStore: bakeLogStore
        )
        let dispatcher = AgentToolDispatcher(
            gateway: gateway,
            memoryStore: memoryStore,
            webCrawler: WebCrawlerService(validateDNS: false, politeDelayMs: 0),
            enableWebAccess: true,
            enableMemory: true
        )
        return (gateway, memoryStore, bakeLogStore, dispatcher)
    }

    // MARK: - 1. SSE Streaming Function Calls (Parallel + Combined Google Search)

    @Test("SSE Parser Accumulates Parallel Function Calls, Fragmented Arguments, and Combined Web Grounding")
    func sseParserHandlesParallelFunctionCalls() {
        var parser = InteractionSSEParser()
        let sseLines: [String] = [
            "event: interaction.created",
            "data: {\"event_type\":\"interaction.created\",\"interaction\":{\"id\":\"int_agent_1\",\"status\":\"in_progress\"}}",
            "",
            "event: step.start",
            "data: {\"index\":0,\"event_type\":\"step.start\",\"step\":{\"id\":\"gs_1\",\"type\":\"google_search_call\"}}",
            "",
            "event: step.delta",
            "data: {\"index\":0,\"event_type\":\"step.delta\",\"delta\":{\"type\":\"google_search_call\",\"arguments\":{\"queries\":[\"Molino Quaglia Petra 3 W value\"]}}}",
            "",
            "event: step.stop",
            "data: {\"index\":0,\"event_type\":\"step.stop\"}",
            "",
            "event: step.start",
            "data: {\"index\":1,\"event_type\":\"step.start\",\"step\":{\"id\":\"fc_1\",\"type\":\"function_call\",\"name\":\"search_flours\",\"arguments\":{}}}",
            "",
            "event: step.delta",
            "data: {\"index\":1,\"event_type\":\"step.delta\",\"delta\":{\"type\":\"arguments_delta\",\"arguments\":\"{\\\"query\\\":\\\"Petra\"}}",
            "",
            "event: step.delta",
            "data: {\"index\":1,\"event_type\":\"step.delta\",\"delta\":{\"type\":\"arguments_delta\",\"arguments\":\" 3\\\",\\\"limit\\\":5}\"}}",
            "",
            "event: step.stop",
            "data: {\"index\":1,\"event_type\":\"step.stop\"}",
            "",
            "event: step.start",
            "data: {\"index\":2,\"event_type\":\"step.start\",\"step\":{\"id\":\"fc_2\",\"type\":\"function_call\",\"name\":\"list_recipes\",\"arguments\":{}}}",
            "",
            "event: step.delta",
            "data: {\"index\":2,\"event_type\":\"step.delta\",\"delta\":{\"type\":\"arguments_delta\",\"arguments\":\"{\\\"limit\\\":10}\"}}",
            "",
            "event: step.stop",
            "data: {\"index\":2,\"event_type\":\"step.stop\"}",
            "",
            "event: interaction.completed",
            "data: {\"event_type\":\"interaction.completed\",\"interaction\":{\"id\":\"int_agent_1\",\"status\":\"requires_action\",\"usage\":{\"total_input_tokens\":200,\"total_output_tokens\":40,\"total_tokens\":240}}}",
            ""
        ]

        var completedStatus: String?
        for line in sseLines {
            if let ev = parser.feedLine(line) {
                if case .completed(_, let status, _, _) = ev {
                    completedStatus = status
                }
            }
        }

        #expect(completedStatus == "requires_action")
        #expect(parser.collectedSearchQueries == ["Molino Quaglia Petra 3 W value"])
        #expect(parser.collectedFunctionCalls.count == 2)
        #expect(parser.collectedFunctionCalls[0].id == "fc_1")
        #expect(parser.collectedFunctionCalls[0].name == "search_flours")
        #expect(parser.collectedFunctionCalls[0].arguments["query"]?.stringValue == "Petra 3")
        #expect(parser.collectedFunctionCalls[0].arguments["limit"]?.intValue == 5)
        #expect(parser.collectedFunctionCalls[1].id == "fc_2")
        #expect(parser.collectedFunctionCalls[1].name == "list_recipes")
        #expect(parser.collectedFunctionCalls[1].arguments["limit"]?.intValue == 10)
    }

    // MARK: - 2. Full-Rights Database Tools & Deterministic Baker Math

    @Test("Agent Tool Dispatcher Executes Full Flour DB, Recipe DB, Workspace, and Baker Math Operations")
    func fullDatabaseAndWorkspaceTools() async throws {
        let (gateway, _, _, dispatcher) = makeIsolatedEnvironment()
        let groupID = "turn-1"

        // 1. Create a new flour
        let createFlourRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "c1",
                name: AgentToolCatalog.Name.createFlour,
                arguments: [
                    "brand": .string("De Zuidmolen"),
                    "name": .string("Franse T65 Test"),
                    "country": .string("Netherlands"),
                    "classification": .string("T65"),
                    "protein_percent": .double(12.2),
                    "w_value": .int(275)
                ]
            ),
            turnGroupID: groupID
        )
        #expect(!createFlourRes.isError)
        let createdFlours = await gateway.allFlours()
        let zuidFlour = try #require(createdFlours.first(where: { $0.name == "Franse T65 Test" }))

        // Duplicate detection skips second identical insert
        let dupRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "c2",
                name: AgentToolCatalog.Name.createFlour,
                arguments: [
                    "brand": .string("De Zuidmolen"),
                    "name": .string("Franse T65 Test"),
                    "country": .string("Netherlands"),
                    "classification": .string("T65")
                ]
            ),
            turnGroupID: groupID
        )
        #expect(dupRes.resultText.contains("duplicate_detected"))

        // 2. Update flour W-value
        let updateFlourRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "c3",
                name: AgentToolCatalog.Name.updateFlour,
                arguments: ["id": .string(zuidFlour.id), "w_value": .int(290)]
            ),
            turnGroupID: groupID
        )
        #expect(!updateFlourRes.isError)
        #expect((await gateway.allFlours()).first(where: { $0.id == zuidFlour.id })?.wValue == 290)

        // 3. Create a saved recipe referencing the new flour + load into workspace
        let createRecipeRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "c4",
                name: AgentToolCatalog.Name.createRecipe,
                arguments: [
                    "name": .string("Winter T65 Country Loaf"),
                    "flour_grams": .double(900),
                    "water_percent": .double(74),
                    "levain_percent": .double(20),
                    "salt_percent": .double(2.0),
                    "loaf_count": .int(2),
                    "flour_blend": .array([
                        .object(["flour_id": .string(zuidFlour.id), "percentage": .double(100)])
                    ]),
                    "load_into_workspace": .bool(true)
                ]
            ),
            turnGroupID: groupID
        )
        #expect(!createRecipeRes.isError)
        let recipes = await gateway.allRecipes()
        #expect(recipes.count == 1)
        #expect(recipes[0].name == "Winter T65 Country Loaf")
        #expect(recipes[0].metadataDefaults.flourBlend.first?.flourID == zuidFlour.id)
        #expect((await gateway.activeWorkspace()).recipeName == "Winter T65 Country Loaf")

        // 4. Deterministic baker's math tool
        let mathRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "c5",
                name: AgentToolCatalog.Name.calculateBakerMath,
                arguments: [
                    "flour_grams": .double(1000),
                    "water_percent": .double(75),
                    "levain_percent": .double(20),
                    "levain_hydration": .double(100),
                    "salt_percent": .double(2)
                ]
            ),
            turnGroupID: groupID
        )
        #expect(!mathRes.isError)
        #expect(mathRes.resultText.contains("\"net_flour_g\":900"))
        #expect(mathRes.resultText.contains("\"net_water_g\":650"))

        // 5. Delete recipe & flour cleanly
        let delRec = await dispatcher.execute(
            call: AgentFunctionCall(id: "c6", name: AgentToolCatalog.Name.deleteRecipe, arguments: ["id": .string(recipes[0].id)]),
            turnGroupID: groupID
        )
        #expect(!delRec.isError)
        #expect((await gateway.allRecipes()).isEmpty)

        let delFlour = await dispatcher.execute(
            call: AgentFunctionCall(id: "c7", name: AgentToolCatalog.Name.deleteFlour, arguments: ["id": .string(zuidFlour.id)]),
            turnGroupID: groupID
        )
        #expect(!delFlour.isError)
        #expect(!(await gateway.allFlours()).contains(where: { $0.id == zuidFlour.id }))
    }

    // MARK: - 2b. Full Catalog Listing & Pagination

    @Test("list_flours Returns All Catalog Flours in One Compact Call and search_flours Paginates Cleanly")
    func listFloursAndPagination() async throws {
        let (gateway, _, _, dispatcher) = makeIsolatedEnvironment()
        let totalCatalog = (await gateway.allFlours()).count
        #expect(totalCatalog >= 80)

        // 1. Single call to list_flours returns every flour in the database with has_more == false
        let listRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "lf-1", name: AgentToolCatalog.Name.listFlours, arguments: [:]),
            turnGroupID: "t-list"
        )
        #expect(!listRes.isError)
        let listObj = try #require(JSONSerialization.jsonObject(with: Data(listRes.resultText.utf8)) as? [String: Any])
        #expect(listObj["total_database_flours"] as? Int == totalCatalog)
        #expect(listObj["returned_count"] as? Int == totalCatalog)
        #expect(listObj["has_more"] as? Bool == false)
        let listedFlours = try #require(listObj["flours"] as? [[String: Any]])
        #expect(listedFlours.count == totalCatalog)

        // 2. search_flours paginates across the entire catalog with offset / next_offset without gaps or duplicates
        var seenIDs = Set<String>()
        var offset = 0
        var pages = 0
        while pages < 10 {
            pages += 1
            let pageRes = await dispatcher.execute(
                call: AgentFunctionCall(
                    id: "sf-\(pages)",
                    name: AgentToolCatalog.Name.searchFlours,
                    arguments: ["limit": .int(30), "offset": .int(offset)]
                ),
                turnGroupID: "t-page"
            )
            #expect(!pageRes.isError)
            let obj = try #require(JSONSerialization.jsonObject(with: Data(pageRes.resultText.utf8)) as? [String: Any])
            let items = try #require(obj["flours"] as? [[String: Any]])
            for item in items {
                if let id = item["id"] as? String {
                    #expect(seenIDs.insert(id).inserted, "Duplicate flour ID across pages: \(id)")
                }
            }
            if (obj["has_more"] as? Bool) == true, let next = obj["next_offset"] as? Int {
                offset = next
            } else {
                break
            }
        }
        #expect(seenIDs.count == totalCatalog)

        // 3. Pure inventory listing & tool scoping detection
        #expect(AgenticChatRunner.classifyToolScope("list the current active recipe") == .activeRecipeDirect)
        #expect(AgenticChatRunner.classifyToolScope("show my current formula") == .activeRecipeDirect)
        #expect(AgenticChatRunner.classifyToolScope("list all flour names in the flour database") == .localDatabaseReadOnly)
        #expect(AgenticChatRunner.classifyToolScope("show all my saved recipes") == .localDatabaseReadOnly)
        #expect(AgenticChatRunner.classifyToolScope("add Caputo Red to my flour database") == .full)
        #expect(AgenticChatRunner.classifyToolScope("compare my flours and suggest a blend") == .full)

        // 4. Consolidated tool counts stay lean (<= 19 total tools in full mode, 0 in activeRecipeDirect, <= 6 in localDatabaseReadOnly)
        let fullTools = AgentToolCatalog.buildInteractionsTools(enableWebAccess: true, enableMemory: true, scope: .full)
        #expect(fullTools.count <= 19)
        #expect(AgentToolCatalog.buildInteractionsTools(enableWebAccess: true, enableMemory: true, scope: .activeRecipeDirect).isEmpty)
        let readTools = AgentToolCatalog.buildInteractionsTools(enableWebAccess: true, enableMemory: true, scope: .localDatabaseReadOnly)
        #expect(readTools.count == 6)

        // 5. Call-aware plan gating treats workspace_recipe(action: "get") as read-only and gates mutations
        #expect(AgentToolCatalog.requiresPlanApproval(for: AgentFunctionCall(id: "g1", name: AgentToolCatalog.Name.workspaceRecipe, arguments: ["action": .string("get")])) == false)
        #expect(AgentToolCatalog.requiresPlanApproval(for: AgentFunctionCall(id: "g2", name: AgentToolCatalog.Name.workspaceRecipe, arguments: ["action": .string("update")])) == true)
        #expect(AgentToolCatalog.requiresPlanApproval(for: AgentFunctionCall(id: "g3", name: AgentToolCatalog.Name.maintainFlourDatabase, arguments: ["action": .string("find_duplicates")])) == false)
        #expect(AgentToolCatalog.requiresPlanApproval(for: AgentFunctionCall(id: "g4", name: AgentToolCatalog.Name.maintainFlourDatabase, arguments: ["action": .string("merge_duplicate")])) == true)
    }

    @Test("Flour Classification Search Matches T110/Type 110 Strictly and Rejects Type 1050 Notes Mentions & Type 1100")
    func flourClassificationSearchPrecision() async throws {
        let (gateway, _, _, dispatcher) = makeIsolatedEnvironment()

        // Add a German Type 1050 flour whose notes mention "comparable to French T110" (exact user bug scenario!)
        _ = try await gateway.createFlour(
            FlourProfile(
                id: "zuidmolen-type-1050-test",
                brand: "De Zuidmolen",
                name: "Duits Tarwemeel Type 1050",
                country: "Netherlands",
                classification: "Type 1050",
                grainType: .wheat,
                proteinPercent: 11.3,
                ashPercent: 1.05,
                notes: "German high-extraction wheat flour, functionally comparable to French T110."
            ),
            turnGroupID: "t-cls"
        )
        // Add a French flour labeled "Type 110" (spaced notation, not "T110")
        _ = try await gateway.createFlour(
            FlourProfile(
                id: "moulin-type-110-test",
                brand: "Moulin Test",
                name: "Farine Semi-Complète Type 110",
                country: "France",
                classification: "Type 110",
                grainType: .wholeWheat,
                proteinPercent: 12.1,
                ashPercent: 1.10
            ),
            turnGroupID: "t-cls"
        )

        let res = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-t110", name: AgentToolCatalog.Name.searchFlours, arguments: ["query": .string("t110")]),
            turnGroupID: "t-cls"
        )
        #expect(!res.isError)
        let obj = try #require(JSONSerialization.jsonObject(with: Data(res.resultText.utf8)) as? [String: Any])
        let flours = try #require(obj["flours"] as? [[String: Any]])
        let matchedIDs = Set(flours.compactMap { $0["id"] as? String })

        // Must match genuine T110 AND Type 110 flours
        #expect(matchedIDs.contains("bourgeois-t110"))
        #expect(matchedIDs.contains("moulin-type-110-test"))
        #expect(matchedIDs.contains("girardeau-complet-arthur")) // "Complet (T110–T150)"

        // Must NOT match German Type 1050 (which only mentioned T110 in notes) OR Swiss/German Type 1100 Ruchmehl!
        #expect(!matchedIDs.contains("zuidmolen-type-1050-test"))
        #expect(!matchedIDs.contains("adler-ruchmehl"))
        #expect(!matchedIDs.contains("swissmill-ruchmehl"))

        // Also verify list_flours(classification: "T110") applies the same strict matching
        let listRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "l-t110", name: AgentToolCatalog.Name.listFlours, arguments: ["classification": .string("T110")]),
            turnGroupID: "t-cls"
        )
        #expect(!listRes.isError)
        let listObj = try #require(JSONSerialization.jsonObject(with: Data(listRes.resultText.utf8)) as? [String: Any])
        let listFlours = try #require(listObj["flours"] as? [[String: Any]])
        let listIDs = Set(listFlours.compactMap { $0["id"] as? String })
        #expect(listIDs.contains("bourgeois-t110"))
        #expect(listIDs.contains("moulin-type-110-test"))
        #expect(!listIDs.contains("zuidmolen-type-1050-test"))
    }

    @Test("Structural Local Search: Diacritic Folding, Word Boundaries, Grain/Country Normalization, and Recipe Notes Separation")
    func structuralLocalSearchPrecision() async throws {
        let (gateway, _, _, dispatcher) = makeIsolatedEnvironment()

        // Seed targeted flours covering accents, compound words, grain types, countries, and notes
        _ = try await gateway.createFlour(
            FlourProfile(
                id: "zuidmolen-tarwe-test",
                brand: "De Zuidmolen",
                name: "Duits Tarwemeel Type 1050",
                country: "Netherlands",
                classification: "Type 1050",
                grainType: .wheat,
                millingMethod: .stoneMilled,
                notes: "Comparable to French T110; prepared for rustic loaves."
            ),
            turnGroupID: "t-struct"
        )
        _ = try await gateway.createFlour(
            FlourProfile(
                id: "adler-ww-test",
                brand: "Adler Mühle",
                name: "Weizenvollkornmehl Type 550",
                country: "Germany",
                classification: "Type 550",
                grainType: .wholeWheat,
                millingMethod: .rollerMilled,
                notes: "Prepared from organic whole grain."
            ),
            turnGroupID: "t-struct"
        )
        _ = try await gateway.createFlour(
            FlourProfile(
                id: "moulin-complete-t110",
                brand: "Moulin du Nord",
                name: "Farine Complète Type 110",
                country: "France",
                classification: "Type 110",
                grainType: .wholeWheat,
                millingMethod: .stoneMilled
            ),
            turnGroupID: "t-struct"
        )

        // 1. Multi-word query with country demonym + embedded classification ("french t110")
        let frenchT110Res = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-fr-t110", name: AgentToolCatalog.Name.searchFlours, arguments: ["query": .string("french t110")]),
            turnGroupID: "t-struct"
        )
        let frenchT110Obj = try #require(JSONSerialization.jsonObject(with: Data(frenchT110Res.resultText.utf8)) as? [String: Any])
        let frenchT110IDs = Set((frenchT110Obj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(frenchT110IDs.contains("bourgeois-t110"))
        #expect(frenchT110IDs.contains("moulin-complete-t110"))
        #expect(!frenchT110IDs.contains("zuidmolen-tarwe-test"))

        // 2. Diacritic folding + Dutch compound word prefix + word-boundary rejection
        let muhleRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-muhle", name: AgentToolCatalog.Name.searchFlours, arguments: ["brand": .string("muhle")]),
            turnGroupID: "t-struct"
        )
        let muhleObj = try #require(JSONSerialization.jsonObject(with: Data(muhleRes.resultText.utf8)) as? [String: Any])
        let muhleIDs = Set((muhleObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(muhleIDs.contains("adler-ww-test"))

        let completeRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-complete", name: AgentToolCatalog.Name.searchFlours, arguments: ["query": .string("complete")]),
            turnGroupID: "t-struct"
        )
        let completeObj = try #require(JSONSerialization.jsonObject(with: Data(completeRes.resultText.utf8)) as? [String: Any])
        let completeIDs = Set((completeObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(completeIDs.contains("moulin-complete-t110"))

        let tarweRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-tarwe", name: AgentToolCatalog.Name.searchFlours, arguments: ["query": .string("tarwe")]),
            turnGroupID: "t-struct"
        )
        let tarweObj = try #require(JSONSerialization.jsonObject(with: Data(tarweRes.resultText.utf8)) as? [String: Any])
        let tarweIDs = Set((tarweObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(tarweIDs.contains("zuidmolen-tarwe-test"))

        // Numeric boundary: "55" must NOT match "Type 550"; "red" must NOT match "prepared"
        let fiftyFiveRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-55", name: AgentToolCatalog.Name.searchFlours, arguments: ["query": .string("55")]),
            turnGroupID: "t-struct"
        )
        let fiftyFiveObj = try #require(JSONSerialization.jsonObject(with: Data(fiftyFiveRes.resultText.utf8)) as? [String: Any])
        let fiftyFiveIDs = Set((fiftyFiveObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(!fiftyFiveIDs.contains("adler-ww-test"))

        let redRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "s-red", name: AgentToolCatalog.Name.searchFlours, arguments: ["query": .string("red"), "include_notes": .bool(true)]),
            turnGroupID: "t-struct"
        )
        let redObj = try #require(JSONSerialization.jsonObject(with: Data(redRes.resultText.utf8)) as? [String: Any])
        let redNotesIDs = Set((redObj["mentioned_in_notes_only"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(!redNotesIDs.contains("zuidmolen-tarwe-test"))
        #expect(!redNotesIDs.contains("adler-ww-test"))

        // 3. Exact grain_type filter ("wheat" does NOT bleed into Whole Wheat) + aliases ("wholewheat", "stoneground") + country demonyms ("Dutch", "NL")
        let wheatOnlyRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "l-wheat", name: AgentToolCatalog.Name.listFlours, arguments: ["grain_type": .string("wheat"), "names_only": .bool(false)]),
            turnGroupID: "t-struct"
        )
        let wheatOnlyObj = try #require(JSONSerialization.jsonObject(with: Data(wheatOnlyRes.resultText.utf8)) as? [String: Any])
        let wheatOnlyIDs = Set((wheatOnlyObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(wheatOnlyIDs.contains("zuidmolen-tarwe-test"))
        #expect(!wheatOnlyIDs.contains("adler-ww-test"))
        #expect(!wheatOnlyIDs.contains("moulin-complete-t110"))

        let dutchStoneRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "l-nl-stone",
                name: AgentToolCatalog.Name.listFlours,
                arguments: ["country": .string("Dutch"), "milling_method": .string("stoneground")]
            ),
            turnGroupID: "t-struct"
        )
        let dutchStoneObj = try #require(JSONSerialization.jsonObject(with: Data(dutchStoneRes.resultText.utf8)) as? [String: Any])
        let dutchStoneIDs = Set((dutchStoneObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(dutchStoneIDs.contains("zuidmolen-tarwe-test"))
        #expect(!dutchStoneIDs.contains("adler-ww-test"))

        let wwAliasRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "l-ww", name: AgentToolCatalog.Name.listFlours, arguments: ["grain_type": .string("wholewheat")]),
            turnGroupID: "t-struct"
        )
        let wwAliasObj = try #require(JSONSerialization.jsonObject(with: Data(wwAliasRes.resultText.utf8)) as? [String: Any])
        let wwAliasIDs = Set((wwAliasObj["flours"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        #expect(wwAliasIDs.contains("adler-ww-test"))
        #expect(wwAliasIDs.contains("moulin-complete-t110"))
        #expect(!wwAliasIDs.contains("zuidmolen-tarwe-test"))

        // 4. Recipe search separates primary fields (name/subtitle/flour_blend) from notes mentions
        var whitePatch = AgentRecipePatch()
        whitePatch.name = "White Country Sourdough"
        whitePatch.flourGrams = 1000
        whitePatch.waterPercent = 75
        whitePatch.levainPercent = 20
        whitePatch.saltPercent = 2.0
        whitePatch.flourDescription = "100% White Bread Wheat T65"
        whitePatch.notes = "Next bake try swapping 20% for dark rye for deeper flavor."
        _ = try await gateway.createRecipe(
            patch: whitePatch,
            loadIntoWorkspace: false,
            turnGroupID: "t-struct"
        )

        var ryePatch = AgentRecipePatch()
        ryePatch.name = "Nordic Rye Loaf"
        ryePatch.flourGrams = 800
        ryePatch.waterPercent = 80
        ryePatch.levainPercent = 25
        ryePatch.saltPercent = 2.2
        ryePatch.flourDescription = "60% Whole Rye, 40% Wheat"
        _ = try await gateway.createRecipe(
            patch: ryePatch,
            loadIntoWorkspace: false,
            turnGroupID: "t-struct"
        )

        let ryeRecipesRes = await dispatcher.execute(
            call: AgentFunctionCall(id: "r-rye", name: AgentToolCatalog.Name.listRecipes, arguments: ["query": .string("rye")]),
            turnGroupID: "t-struct"
        )
        #expect(!ryeRecipesRes.isError)
        let ryeRecipesObj = try #require(JSONSerialization.jsonObject(with: Data(ryeRecipesRes.resultText.utf8)) as? [String: Any])
        let primaryRecipeNames = Set((ryeRecipesObj["recipes"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String })
        let notesRecipeNames = Set((ryeRecipesObj["mentioned_in_notes_only"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String })

        #expect(primaryRecipeNames == ["Nordic Rye Loaf"])
        #expect(notesRecipeNames == ["White Country Sourdough"])
    }

    @Test("Clean-Slate New Chat Omits Discarded Active Recipe and Memory Context")
    func cleanSlateNewChatDiscardsSelectedContext() async throws {
        let promptNoContext = BakerChatPromptBuilder.buildAgenticFirstTurnInput(
            question: "What is the difference between T65 and T80?",
            recipeContext: "",
            memoryBrief: nil
        )
        #expect(!promptNoContext.contains("Currently Active Recipe On Screen"))
        #expect(promptNoContext.contains("What is the difference between T65 and T80?"))

        let sysCleanSlate = BakerChatPromptBuilder.buildAgenticSystemInstruction(
            enableWebAccess: true,
            enableMemory: false,
            includeActiveRecipeContext: false
        )
        #expect(sysCleanSlate.contains("Clean-Slate Session (No Active Recipe Attached)"))
        #expect(!sysCleanSlate.contains("Persistent Memory & Learning from Feedback"))
    }

    @Test("Direct Active-Recipe Question Injects Fresh Live Context With Zero Tools for Instant 1-Turn Answer")
    func directActiveRecipeQuestionUsesZeroTools() async throws {
        let (_, _, _, dispatcher) = makeIsolatedEnvironment()
        let host = "agent-active-\(UUID().uuidString.prefix(8).lowercased()).test"
        let mockURL = URL(string: "https://\(host)/v1/interactions")!
        let recorder = MockRequestCounter()

        MockAgentURLProtocol.register(host: host) { request in
            _ = recorder.nextStep(request: request)
            let sse = Self.sseTextFrame(id: "int_active_1", text: "**Active Recipe:** Country Sourdough — 1,000 g flour, 75% hydration, 20% levain, 2% salt.")
            let resp = HTTPURLResponse(url: mockURL, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }
        defer { MockAgentURLProtocol.unregister(host: host) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAgentURLProtocol.self]
        let client = GeminiInteractionsClient(baseURL: mockURL, session: URLSession(configuration: config))
        let runner = AgenticChatRunner(client: client, dispatcher: dispatcher)

        let result = try await runner.runTurn(
            question: "list the current active recipe",
            recipeContext: "### 1. Formula & Process\n- **Recipe Name:** Country Sourdough\n- **Flour(s):** Total Flour: 1,000 g (100%)",
            previousInteractionId: "prev_turn_1",
            recipeChangedSinceLastTurn: false,
            routingMode: .bestFit,
            apiKey: "test-key"
        )

        #expect(result.displayText.contains("Country Sourdough"))
        #expect(result.toolTraces.isEmpty)
        let bodies = recorder.capturedBodies()
        #expect(bodies.count == 1)
        #expect(bodies[0]["tools"] == nil) // Zero tools sent!
        #expect((bodies[0]["input"] as? String)?.contains("Currently Active Recipe On Screen") == true)
        #expect((bodies[0]["input"] as? String)?.contains("Country Sourdough") == true)
    }

    // MARK: - 3. Multi-Step Agentic Loop with Single End-to-End Plan Confirmation

    @Test("Agentic Runner Pauses Once for End-to-End Plan Approval Then Executes Dependent Mutations Uninterrupted")
    func endToEndPlanConfirmationFlow() async throws {
        let (gateway, _, _, dispatcher) = makeIsolatedEnvironment()
        let host = "agent-loop-\(UUID().uuidString.prefix(8).lowercased()).test"
        let mockURL = URL(string: "https://\(host)/v1/interactions")!

        let recorder = MockRequestCounter()
        MockAgentURLProtocol.register(host: host) { request in
            let step = recorder.nextStep(request: request)
            let sse: String
            switch step {
            case 1:
                // Step 1: Autonomous discovery (read-only search_flours — zero user prompt!)
                sse = Self.sseFrame(id: "int_1", status: "requires_action", steps: [
                    ["type": "function_call", "id": "call_1", "name": "search_flours", "arguments": ["query": "Caputo"]]
                ])
            case 2:
                // Step 2: Agent now knows full end-to-end plan -> calls request_plan_approval ONCE!
                sse = Self.sseFrame(id: "int_2", status: "requires_action", steps: [
                    [
                        "type": "function_call",
                        "id": "call_plan",
                        "name": "request_plan_approval",
                        "arguments": [
                            "title": "Add Custom Flour & Save Sourdough Recipe",
                            "summary": "Creates Test Mill T65 and saves a 74% hydration recipe using it.",
                            "steps": [
                                ["category": "flour_database", "operation": "create", "target": "Test Mill T65", "detail": "12.5% protein, W 280"],
                                ["category": "recipe_database", "operation": "create", "target": "Agent Sourdough", "detail": "1000g flour, 74% hydr, 20% levain, 2% salt"]
                            ]
                        ]
                    ]
                ])
            case 3:
                // Step 3: Approved! Execute step 1 of plan (create_flour) without prompting again
                sse = Self.sseFrame(id: "int_3", status: "requires_action", steps: [
                    [
                        "type": "function_call",
                        "id": "call_flour",
                        "name": "create_flour",
                        "arguments": ["brand": "Test Mill", "name": "Artisan T65", "country": "France", "protein_percent": 12.5, "w_value": 280]
                    ]
                ])
            case 4:
                // Step 4: Execute dependent step 2 (create_recipe) without prompting again!
                sse = Self.sseFrame(id: "int_4", status: "requires_action", steps: [
                    [
                        "type": "function_call",
                        "id": "call_recipe",
                        "name": "create_recipe",
                        "arguments": ["name": "Agent Sourdough", "flour_grams": 1000, "water_percent": 74, "levain_percent": 20, "salt_percent": 2.0, "load_into_workspace": true]
                    ]
                ])
            default:
                // Step 5: Final synthesis
                sse = Self.sseTextFrame(id: "int_5", text: "Done! I added **Test Mill Artisan T65** and saved **Agent Sourdough** to your recipes.")
            }

            let resp = HTTPURLResponse(url: mockURL, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }
        defer { MockAgentURLProtocol.unregister(host: host) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAgentURLProtocol.self]
        let client = GeminiInteractionsClient(baseURL: mockURL, session: URLSession(configuration: config))
        let runner = AgenticChatRunner(client: client, dispatcher: dispatcher)

        let approvalCount = LockedCounter()
        let result = try await runner.runTurn(
            question: "Add Test Mill Artisan T65 to my flour database and create a 74% sourdough recipe.",
            recipeContext: "Empty workspace",
            previousInteractionId: nil,
            recipeChangedSinceLastTurn: false,
            routingMode: .manualHelium,
            apiKey: "test-key",
            callbacks: AgentTurnCallbacks(
                onRequestPlanApproval: { plan in
                    approvalCount.increment()
                    #expect(plan.steps.count == 2)
                    return .approved
                }
            )
        )

        // Asked for confirmation EXACTLY ONCE end-to-end!
        #expect(approvalCount.value == 1)
        #expect(result.didMutateWorkspaceOrDatabases == true)
        #expect(result.approvedPlans.count == 1)
        #expect(result.displayText.contains("Agent Sourdough"))
        #expect((await gateway.allFlours()).contains(where: { $0.name == "Artisan T65" }))
        #expect((await gateway.allRecipes()).contains(where: { $0.name == "Agent Sourdough" }))
        #expect((await gateway.activeWorkspace()).recipeName == "Agent Sourdough")

        // Verify interaction-scoped `tools` and `system_instruction` were resent on every continuation request
        let bodies = recorder.capturedBodies()
        #expect(bodies.count == 5)
        for idx in 1..<bodies.count {
            #expect(bodies[idx]["previous_interaction_id"] != nil)
            #expect(bodies[idx]["tools"] != nil)
            #expect(bodies[idx]["system_instruction"] != nil)
        }
    }

    @Test("list_bake_logs Filters by recipe_id or Keyword Query and Fetches Full Details by id")
    func listBakeLogsToolExecution() async throws {
        let (_, _, bakeLogStore, dispatcher) = makeIsolatedEnvironment()

        let snapA = BakedRecipeSnapshot(
            recipeName: "Country Sourdough",
            input: RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        )
        let snapB = BakedRecipeSnapshot(
            recipeName: "French Baguette",
            input: RecipeInput(flourGrams: 500, waterPercent: 68, yeastPercent: 0.4, saltPercent: 2)
        )

        var logA = BakeLogEntry(
            id: "log-country-1",
            recipeID: "rec-country",
            bakeNumber: 1,
            title: "Winter Cold Kitchen",
            recipeSnapshot: snapA,
            temperatures: BakeTemperaturesLog(finalDoughTempC: "23.5°C"),
            evaluation: BakeEvaluation(overallRating: 4, crumb: .open, whatToImprove: "Extend bulk by 30m")
        )
        logA.coaching = BakeCoachingRecord(
            commitOutcome: CoachingCommitOutcome(
                kind: .updatedRecipeInPlace,
                targetRecipeID: "rec-country",
                targetRecipeName: "Country Sourdough",
                summaryLines: ["Water Temp: 28°C → 33°C"]
            )
        )
        let logB = BakeLogEntry(
            id: "log-baguette-1",
            recipeID: "rec-baguette",
            bakeNumber: 1,
            title: "Crisp Evening Bake",
            recipeSnapshot: snapB,
            evaluation: BakeEvaluation(overallRating: 5, crust: .crisp)
        )

        try bakeLogStore.saveLogs([logA, logB])

        // Filter by recipe_id
        let filteredRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "bl-1",
                name: AgentToolCatalog.Name.listBakeLogs,
                arguments: ["recipe_id": .string("rec-country")]
            ),
            turnGroupID: "t-logs"
        )
        #expect(!filteredRes.isError)
        let filteredObj = try #require(JSONSerialization.jsonObject(with: Data(filteredRes.resultText.utf8)) as? [String: Any])
        #expect(filteredObj["matched_count"] as? Int == 1)

        // Lookup full details by id
        let fullRes = await dispatcher.execute(
            call: AgentFunctionCall(
                id: "bl-2",
                name: AgentToolCatalog.Name.listBakeLogs,
                arguments: ["id": .string("log-country-1")]
            ),
            turnGroupID: "t-logs"
        )
        #expect(!fullRes.isError)
        let fullObj = try #require(JSONSerialization.jsonObject(with: Data(fullRes.resultText.utf8)) as? [String: Any])
        #expect(fullObj["recipe_name"] as? String == "Country Sourdough")
        let coachingObj = try #require(fullObj["coaching_outcome"] as? [String: Any])
        #expect((coachingObj["adjustments"] as? [String]) == ["Water Temp: 28°C → 33°C"])
    }

    @Test("Safety Net Gates Unapproved Direct Mutations and Respects User Cancellation")
    func safetyNetBlocksUnapprovedMutationsOnCancel() async throws {
        let (gateway, _, _, dispatcher) = makeIsolatedEnvironment()
        let host = "agent-cancel-\(UUID().uuidString.prefix(8).lowercased()).test"
        let mockURL = URL(string: "https://\(host)/v1/interactions")!

        let recorder = MockRequestCounter()
        MockAgentURLProtocol.register(host: host) { request in
            let step = recorder.nextStep(request: request)
            let sse: String
            if step == 1 {
                // Model tries to call create_recipe directly without calling request_plan_approval first!
                sse = Self.sseFrame(id: "int_c1", status: "requires_action", steps: [
                    ["type": "function_call", "id": "fc_direct", "name": "create_recipe", "arguments": ["name": "Should Not Be Saved", "flour_grams": 500, "water_percent": 70]]
                ])
            } else {
                sse = Self.sseTextFrame(id: "int_c2", text: "Understood—I cancelled the planned changes.")
            }
            let resp = HTTPURLResponse(url: mockURL, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }
        defer { MockAgentURLProtocol.unregister(host: host) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAgentURLProtocol.self]
        let client = GeminiInteractionsClient(baseURL: mockURL, session: URLSession(configuration: config))
        let runner = AgenticChatRunner(client: client, dispatcher: dispatcher)

        let approvalCount = LockedCounter()
        let result = try await runner.runTurn(
            question: "Create a recipe",
            recipeContext: "Empty",
            previousInteractionId: nil,
            recipeChangedSinceLastTurn: false,
            routingMode: .manualHelium,
            apiKey: "test-key",
            callbacks: AgentTurnCallbacks(
                onRequestPlanApproval: { _ in
                    approvalCount.increment()
                    return .cancelled
                }
            )
        )

        #expect(approvalCount.value == 1)
        #expect(result.didMutateWorkspaceOrDatabases == false)
        #expect((await gateway.allRecipes()).isEmpty)
    }

    // MARK: - SSE Fixture Helpers

    private static func sseFrame(id: String, status: String, steps: [[String: Any]]) -> String {
        let obj: [String: Any] = [
            "event_type": "interaction.completed",
            "interaction": [
                "id": id,
                "status": status,
                "steps": steps,
                "usage": ["total_input_tokens": 100, "total_output_tokens": 25, "total_tokens": 125]
            ]
        ]
        let json = String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
        return "event: interaction.completed\ndata: \(json)\n\nevent: done\ndata: [DONE]\n\n"
    }

    private static func sseTextFrame(id: String, text: String) -> String {
        let delta: [String: Any] = [
            "event_type": "step.delta",
            "delta": ["type": "text", "text": text]
        ]
        let comp: [String: Any] = [
            "event_type": "interaction.completed",
            "interaction": [
                "id": id,
                "status": "completed",
                "usage": ["total_input_tokens": 120, "total_output_tokens": 30, "total_tokens": 150]
            ]
        ]
        let dJSON = String(data: try! JSONSerialization.data(withJSONObject: delta), encoding: .utf8)!
        let cJSON = String(data: try! JSONSerialization.data(withJSONObject: comp), encoding: .utf8)!
        return "event: step.delta\ndata: \(dJSON)\n\nevent: interaction.completed\ndata: \(cJSON)\n\nevent: done\ndata: [DONE]\n\n"
    }
}

// MARK: - Thread-Safe Test Doubles

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return _value }
    func increment() { lock.lock(); _value += 1; lock.unlock() }
}

private final class MockRequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var bodies: [[String: Any]] = []

    func nextStep(request: URLRequest) -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        if let bodyData = readBody(from: request),
           let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
            bodies.append(json)
        }
        return count
    }

    func capturedBodies() -> [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return bodies
    }

    private func readBody(from request: URLRequest) -> Data? {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buf, maxLength: buf.count)
            if n > 0 { out.append(buf, count: n) } else { break }
        }
        return out.isEmpty ? nil : out
    }
}

private final class MockAgentURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)] = [:]

    static func register(host: String, handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handlers[host.lowercased()] = handler
        lock.unlock()
    }

    static func unregister(host: String) {
        lock.lock()
        handlers.removeValue(forKey: host.lowercased())
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        lock.lock()
        let exists = handlers[host] != nil
        lock.unlock()
        return exists
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let host = request.url?.host?.lowercased() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let handler = Self.handlers[host]
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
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
