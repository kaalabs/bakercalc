import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Persistent Agent Memory Store Tests")
struct AgentMemoryTests {

    private func makeTempStore() -> AgentMemoryStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BakerCalcMemoryTests-\(UUID().uuidString)", isDirectory: true)
        return AgentMemoryStore(fileURL: dir.appendingPathComponent("agent-memory.json"))
    }

    @Test("Atomic Persistence, Upsert, Supersede, and Delete Work Across Reloads")
    func persistenceAndLifecycle() throws {
        let store = makeTempStore()
        #expect((try store.loadMemories()).isEmpty)

        let m1 = AgentMemoryItem(
            id: "mem-oven-1",
            category: .equipmentAndEnvironment,
            title: "Home oven runs 15°C hot",
            content: "Measured with an oven thermometer: setting 235°C produces 250°C deck temperature.",
            tags: ["Oven", "Temperature", "oven"],
            importance: 5,
            confidence: 0.95,
            isPinned: true,
            source: .explicitFeedback
        )
        try store.upsert(m1)

        let loaded = try store.loadMemories()
        #expect(loaded.count == 1)
        #expect(loaded[0].tags == ["oven", "temperature"]) // deduplicated & lowercased
        #expect(loaded[0].isPinned == true)

        // Supersede older memory with refined learning
        let m2 = AgentMemoryItem(
            id: "mem-oven-2",
            category: .equipmentAndEnvironment,
            title: "Home oven calibrated to 10°C hot",
            content: "After recalibrating the dial, oven runs 10°C hot instead of 15°C.",
            tags: ["oven", "temperature"],
            importance: 5,
            confidence: 1.0,
            isPinned: true,
            source: .explicitFeedback
        )
        try store.upsert(m2)
        try store.supersede(oldID: "mem-oven-1", withNewID: "mem-oven-2")

        let afterSupersede = try store.loadMemories()
        let old = try #require(afterSupersede.first(where: { $0.id == "mem-oven-1" }))
        #expect(old.isSuperseded == true)
        #expect(old.supersededByID == "mem-oven-2")
        #expect(old.isPinned == false)

        // Active search excludes superseded by default
        let hits = store.search(query: "oven temperature", in: afterSupersede)
        #expect(hits.count == 1)
        #expect(hits[0].item.id == "mem-oven-2")

        // Delete removes permanently
        try store.delete(id: "mem-oven-1")
        #expect((try store.loadMemories()).count == 1)
    }

    @Test("Hybrid Ranked Search Matches Keywords, Tags, and Entity Links Accurately")
    func hybridSearchAndDuplicateDetection() throws {
        let store = makeTempStore()
        let items = [
            AgentMemoryItem(
                id: "m-flour",
                category: .flourObservation,
                title: "Zuidmolen T65 hydration ceiling",
                content: "Handles 76% hydration well at 21°C, starts slacking past 79%.",
                tags: ["zuidmolen", "hydration"],
                linkedFlourIDs: ["flour-zuidmolen-t65"],
                importance: 4,
                source: .bakeOutcome
            ),
            AgentMemoryItem(
                id: "m-bake",
                category: .bakeFeedback,
                title: "Country Sourdough gummy crumb fix",
                content: "Cut bulk fermentation to 50% rise at 22°C and cooled 3h before slicing.",
                tags: ["crumb", "bulk"],
                linkedRecipeIDs: ["rec-country-1"],
                importance: 4,
                source: .bakeOutcome
            ),
            AgentMemoryItem(
                id: "m-note",
                category: .agentNote,
                title: "Flour wishlist for next order",
                content: "Baker wants to test Molino Quaglia Petra 3 and Mulino Marino Tipo 1.",
                tags: ["wishlist", "shopping"],
                importance: 2,
                source: .agentInitiative
            )
        ]
        try store.saveMemories(items)

        let flourHits = store.search(linkedFlourID: "flour-zuidmolen-t65", in: items)
        #expect(flourHits.count == 1)
        #expect(flourHits[0].item.id == "m-flour")

        let recipeHits = store.search(query: "gummy crumb", linkedRecipeID: "rec-country-1", in: items)
        #expect(recipeHits.count == 1)
        #expect(recipeHits[0].item.id == "m-bake")

        let tagHits = store.search(tags: ["wishlist"], in: items)
        #expect(tagHits.count == 1)
        #expect(tagHits[0].item.id == "m-note")

        let dups = store.findPotentialDuplicates(
            title: "Zuidmolen T65 hydration ceiling",
            content: "Zuidmolen T65 handles 76% hydration well at 21°C.",
            in: items
        )
        #expect(dups.map(\.id).contains("m-flour"))
    }

    @Test("Token-Budgeted Core Memory Brief Prioritizes Pinned, Linked Entities, and Truncates Cleanly")
    func coreMemoryBriefRespectsBudget() throws {
        let store = makeTempStore()
        var items: [AgentMemoryItem] = [
            AgentMemoryItem(
                id: "pinned-1",
                category: .bakerPreference,
                title: "Prefers thin blistered crust",
                content: "Always favors 20 min steam covered + lower 215°C uncovered finish.",
                importance: 5,
                isPinned: true
            ),
            AgentMemoryItem(
                id: "linked-flour",
                category: .flourObservation,
                title: "Petra 1 absorbs extra water",
                content: "Can comfortably push +3% hydration compared to standard Tipo 0.",
                linkedFlourIDs: ["petra-1"],
                importance: 3
            )
        ]
        for i in 1...15 {
            items.append(AgentMemoryItem(
                id: "extra-\(i)",
                category: .agentNote,
                title: "Experiment note \(i)",
                content: String(repeating: "Detailed fermentation observation text. ", count: 6),
                importance: 2
            ))
        }
        try store.saveMemories(items)

        let brief = try #require(store.buildPromptMemoryBrief(
            activeRecipeID: nil,
            activeFlourIDs: ["petra-1"],
            maxChars: 900,
            in: items
        ))

        #expect(brief.contains("Prefers thin blistered crust"))
        #expect(brief.contains("Petra 1 absorbs extra water"))
        #expect(brief.contains("search_memories"))
        #expect(brief.count <= 1_050) // brief + footer line stays tightly bounded

        let md = store.exportMarkdown(from: items)
        #expect(md.contains("# BakerCalc Agent Memory"))
        #expect(md.contains("Prefers thin blistered crust"))
    }
}
