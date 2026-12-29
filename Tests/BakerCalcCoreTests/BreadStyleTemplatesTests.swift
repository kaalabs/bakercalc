import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Bread-Style Templates, Expanded Solver & AI Awareness Tests")
struct BreadStyleTemplatesTests {

    private func approx(_ a: Double?, _ b: Double, accuracy: Double = 0.05) -> Bool {
        guard let a else { return false }
        return abs(a - b) <= accuracy
    }

    // MARK: - 1. Registry Completeness & Starter Preset Mass Conservation

    @Test("All 11 bread-style templates are registered and every starter preset solves cleanly with mass conservation")
    func allTemplatesAndStarterPresetsSolveCleanly() {
        #expect(BreadStyleRegistry.allTemplates.count == 11)
        #expect(Set(BreadStyleRegistry.allTemplates.map(\.id)) == Set(BreadStyleID.allCases))

        for template in BreadStyleRegistry.allTemplates {
            #expect(!template.starterPresets.isEmpty, "Template \(template.id.rawValue) must include starter presets")
            #expect(!template.phaseSkeleton.isEmpty, "Template \(template.id.rawValue) must define phase skeleton")
            #expect(template.evaluationDimensions.count == 3, "Template \(template.id.rawValue) must define 3 evaluation dimensions")

            for starter in template.starterPresets {
                #expect(starter.input.breadStyle == template.id, "Starter \(starter.name) must match parent template style")
                let solved = BakerMathSolver.solve(starter.input)
                #expect(solved.status == .solved, "Starter '\(starter.name)' failed to solve: \(solved.issues.map(\.title))")

                guard let tf = solved.totalFlour?.value,
                      let tw = solved.totalWater?.value,
                      let nf = solved.netFlour?.value,
                      let nw = solved.netWater?.value,
                      let pref = solved.levainGrams?.value,
                      let yeast = solved.yeastGrams?.value,
                      let salt = solved.saltGrams?.value,
                      let fat = solved.fatGrams?.value,
                      let sweet = solved.sweetenerGrams?.value,
                      let egg = solved.eggGrams?.value,
                      let dairy = solved.dairyGrams?.value,
                      let total = solved.totalDoughWeight?.value else {
                    Issue.record("Starter '\(starter.name)' missing solved values")
                    continue
                }

                let scaldMassInBowl = (solved.scaldBreakdown?.isSubtractedFromNetMix == true) ? (solved.scaldBreakdown?.totalGrams ?? 0) : 0
                let externalSoakerMass = (solved.scaldBreakdown?.isSubtractedFromNetMix == false) ? (solved.scaldBreakdown?.totalGrams ?? 0) : 0
                let inclusionMass = solved.totalInclusionsGrams

                let baseMasterSum = tf + tw + yeast + salt + fat + sweet + egg + dairy
                let baseBowlSum = nf + nw + pref + scaldMassInBowl + yeast + salt + fat + sweet + egg + dairy

                #expect(abs(baseMasterSum - total) <= 0.1, "Base master mass conservation failed for '\(starter.name)': \(baseMasterSum) vs \(total)")
                #expect(abs(baseBowlSum - total) <= 0.1, "Base bowl mix mass conservation failed for '\(starter.name)': \(baseBowlSum) vs \(total)")
                if let batchTotal = solved.totalBatchWeightWithInclusions {
                    let expectedBatch = total + externalSoakerMass + inclusionMass
                    #expect(abs(batchTotal - expectedBatch) <= 0.1, "Total batch with mix-ins/soaker failed for '\(starter.name)': \(batchTotal) vs \(expectedBatch)")
                }
            }
        }
    }

    // MARK: - 2. Dual Hydration & Zero-Water Brioche

    @Test("Zero-water Brioche solves cleanly with eggs, milk, and butter computing Effective Liquid Hydration")
    func zeroWaterBriocheDualHydration() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 500,
            waterPercent: 0,
            yeastPercent: 1.0,
            yeastType: .instantDry,
            saltPercent: 2.0,
            breadStyle: .enrichedAndBrioche,
            prefermentType: .straightDough,
            fatPercent: 50,
            fatKind: .butter,
            sweetenerPercent: 12,
            sweetenerKind: .sugar,
            eggPercent: 50,
            eggKind: .wholeEgg,
            dairyPercent: 12,
            dairyKind: .wholeMilk
        )

        let solved = BakerMathSolver.solve(input)
        #expect(solved.status == .solved)
        #expect(approx(solved.totalWater?.value, 0))
        #expect(approx(solved.trueHydrationPercent?.value, 0))
        #expect(approx(solved.eggGrams?.value, 250))
        #expect(approx(solved.dairyGrams?.value, 60))
        #expect(approx(solved.fatGrams?.value, 250))
        #expect(approx(solved.sweetenerGrams?.value, 60))

        // Effective liquid hydration = 0% water + 50%*0.75 (eggs) + 12%*0.87 (milk) + 50%*0.16 (butter) = 55.94%
        let expectedEffective = (0.0 + 50.0 * 0.75 + 12.0 * 0.87 + 50.0 * 0.16)
        #expect(approx(solved.effectiveLiquidHydrationPercent, expectedEffective, accuracy: 0.15))

        // Total dough weight = 500 * (1 + 0 + 0.01 + 0.02 + 0.50 + 0.12 + 0.50 + 0.12) = 1135g
        #expect(approx(solved.totalDoughWeight?.value, 1135.0, accuracy: 0.5))
        // Should NOT emit a "low hydration" warning since effective liquid hydration is ~56%
        #expect(!solved.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("low hydration") }))
    }

    // MARK: - 3. Scald / Tangzhong Subtraction vs External Seed Soaker

    @Test("Tangzhong flour scald subtracts from Net Flour and Net Water without double-counting")
    func tangzhongSubtractsFromNetMix() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 500,
            waterPercent: 65,
            yeastPercent: 1.0,
            saltPercent: 2.0,
            breadStyle: .panAndSandwich,
            prefermentType: .straightDough,
            fatPercent: 8,
            fatKind: .butter,
            sweetenerPercent: 6,
            sweetenerKind: .sugar,
            scaldOrSoaker: ScaldOrSoakerInput(kind: .tangzhong, dryPercentOfTotalFlour: 6, liquidRatioPercent: 500)
        )

        let solved = BakerMathSolver.solve(input)
        #expect(solved.status == .solved)
        // 6% of 500g = 30g flour cooked with 500% = 150g water -> 180g Tangzhong paste
        #expect(approx(solved.scaldBreakdown?.dryGrams, 30))
        #expect(approx(solved.scaldBreakdown?.liquidGrams, 150))
        #expect(approx(solved.scaldBreakdown?.totalGrams, 180))
        // Net Flour = 500 - 30 = 470g; Net Water = 325 - 150 = 175g
        #expect(approx(solved.netFlour?.value, 470))
        #expect(approx(solved.netWater?.value, 175))
        // Total dough weight = 500 + 325 + 5 + 10 + 40 + 30 = 910g (Tangzhong not double-counted)
        #expect(approx(solved.totalDoughWeight?.value, 910))
    }

    @Test("External Seed Soaker (Quellstueck) sits outside base flour and adds to Total Dough Weight")
    func externalSeedSoakerAddsToTotalMass() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterPercent: 75,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.2,
            breadStyle: .ryeAndWholeGrain,
            prefermentType: .ryeSauerteig,
            scaldOrSoaker: ScaldOrSoakerInput(kind: .seedOrGrainSoaker, dryPercentOfTotalFlour: 15, liquidRatioPercent: 100)
        )

        let solved = BakerMathSolver.solve(input)
        #expect(solved.status == .solved)
        #expect(solved.scaldBreakdown?.kind.isPartOfTotalFlour == false)
        #expect(approx(solved.scaldBreakdown?.dryGrams, 150))
        #expect(approx(solved.scaldBreakdown?.liquidGrams, 150))
        // Base flour/water are NOT subtracted for external seed soaker (only levain subtracts 100g/100g)
        #expect(approx(solved.netFlour?.value, 900))
        #expect(approx(solved.netWater?.value, 650))
        // Base dough = 1000 + 750 + 22 = 1772g; Total batch including 300g external soaker = 2072g
        #expect(approx(solved.totalDoughWeight?.value, 1772))
        #expect(approx(solved.totalBatchWeightWithInclusions, 2072))
    }

    // MARK: - 4. Backwards Scaling & Batch Geometry Scalers

    @Test("Backwards scaling from target dough weight works accurately with enrichments and inclusions")
    func backwardsScalingWithEnrichments() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            waterPercent: 60,
            yeastPercent: 0.5,
            saltPercent: 2.5,
            targetDoughWeight: 1000,
            breadStyle: .regularPizza,
            prefermentType: .straightDough,
            fatPercent: 3.0,
            fatKind: .oliveOil,
            sweetenerPercent: 1.0,
            sweetenerKind: .sugar
        )
        // Total Mass % = 100 + 60 + 0.5 + 2.5 + 3.0 + 1.0 = 167.0%
        let solved = BakerMathSolver.solve(input)
        #expect(solved.status == .solved)
        #expect(approx(solved.totalDoughWeight?.value, 1000, accuracy: 0.1))
        #expect(approx(solved.totalFlour?.value, 1000.0 / 1.67, accuracy: 0.2))
        #expect(approx(solved.fatGrams?.value, (1000.0 / 1.67) * 0.03, accuracy: 0.2))
    }

    @Test("BatchGeometryCalculator computes pizza round, focaccia pan area, and Pullman tin volume weights")
    func batchGeometryCalculatorModes() {
        // 4 × 30 cm Neapolitan pizzas at 0.37 g/cm²
        let pizzaRound = BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, diameterCm: 30, densityFactor: 0.37)
        let eachPizza = BatchGeometryCalculator.singleUnitWeightGrams(for: pizzaRound)
        #expect(approx(eachPizza, Double.pi * 15 * 15 * 0.37, accuracy: 1.0))
        #expect(approx(BatchGeometryCalculator.recommendedTotalDoughWeight(for: pizzaRound), (eachPizza ?? 0) * 4, accuracy: 2.0))

        // 30 × 40 cm Focaccia pan at 0.65 g/cm² -> 1200 * 0.65 = 780 g
        let focacciaPan = BatchGeometrySpec(mode: .focacciaPan, unitCount: 1, lengthCm: 40, widthCm: 30, densityFactor: 0.65)
        #expect(approx(BatchGeometryCalculator.singleUnitAreaCm2(for: focacciaPan), 1200))
        #expect(approx(BatchGeometryCalculator.recommendedTotalDoughWeight(for: focacciaPan), 780))

        // 23 × 10 × 10 cm Pullman tin (2300 cm³) at 0.22 g/cm³ -> 506 g
        let tinSpec = BatchGeometrySpec(mode: .tinVolume, unitCount: 2, lengthCm: 23, widthCm: 10, heightCm: 10, densityFactor: 0.22)
        #expect(approx(BatchGeometryCalculator.singleUnitVolumeCm3(for: tinSpec), 2300))
        #expect(approx(BatchGeometryCalculator.singleUnitWeightGrams(for: tinSpec), 506))
        #expect(approx(BatchGeometryCalculator.recommendedTotalDoughWeight(for: tinSpec), 1012))
    }

    // MARK: - 5. Style-Calibrated Solver Advisories

    @Test("Style-calibrated advisories suppress false alarms for bagels, focaccia, pizza, and rye")
    func styleCalibratedAdvisories() {
        // 54% hydration bagels: valid for bagelsAndPretzels (no low-hydration advisory)
        let bagel = BakerMathSolver.solve(RecipeInput(
            flourGrams: 500, waterPercent: 54, yeastPercent: 0.8, saltPercent: 2.0,
            breadStyle: .bagelsAndPretzels, prefermentType: .straightDough
        ))
        #expect(!bagel.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("hydration") }))

        // 85% hydration focaccia: valid for focaccia (no high-hydration advisory)
        let focaccia = BakerMathSolver.solve(RecipeInput(
            flourGrams: 500, waterPercent: 85, yeastPercent: 0.6, saltPercent: 2.2,
            breadStyle: .focaccia, prefermentType: .straightDough, fatPercent: 5, fatKind: .oliveOil
        ))
        #expect(!focaccia.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("hydration") }))

        // 2.8% salt Neapolitan pizza: valid for regularPizza & sourdoughPizza (no high-salt advisory)
        let pizza = BakerMathSolver.solve(RecipeInput(
            flourGrams: 500, waterPercent: 65, yeastPercent: 0.2, saltPercent: 2.8,
            breadStyle: .regularPizza, prefermentType: .straightDough
        ))
        #expect(!pizza.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("salt") }))

        let sourdoughPizza = BakerMathSolver.solve(RecipeInput(
            flourGrams: 500, waterPercent: 66, levainPercent: 15, levainHydration: 100, saltPercent: 2.8,
            breadStyle: .sourdoughPizza, prefermentType: .sourdoughLevain
        ))
        #expect(sourdoughPizza.status == .solved)
        #expect(!sourdoughPizza.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("salt") }))

        // 50% PFF rye Sauerteig: valid for ryeAndWholeGrain (no high-PFF warning)
        let rye = BakerMathSolver.solve(RecipeInput(
            flourGrams: 500, waterPercent: 85, levainPercent: 100, levainHydration: 100, saltPercent: 2.2,
            breadStyle: .ryeAndWholeGrain, prefermentType: .ryeSauerteig
        ))
        #expect(!rye.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("pre-fermented") || $0.title.localizedCaseInsensitiveContains("PFF") }))

        // 16% sugar brioche triggers osmotic yeast advisory
        let sweetBrioche = BakerMathSolver.solve(RecipeInput(
            flourGrams: 500, waterPercent: 20, yeastPercent: 1.0, saltPercent: 2.0,
            breadStyle: .enrichedAndBrioche, prefermentType: .straightDough,
            fatPercent: 40, fatKind: .butter, sweetenerPercent: 16, sweetenerKind: .sugar, eggPercent: 40, eggKind: .wholeEgg
        ))
        #expect(sweetBrioche.issues.contains(where: { $0.title.localizedCaseInsensitiveContains("osmo") || $0.detail.localizedCaseInsensitiveContains("osmotolerant") }))
    }

    // MARK: - 6. Lossless Legacy JSON Migration & Timeline Seconds Parsing

    @Test("Legacy RecipeInput JSON without breadStyle migrates losslessly with inferred style")
    func legacyRecipeInputMigration() throws {
        let legacyYeastJSON = """
        {
          "inputBasis": "Total Formula",
          "flourGrams": 500,
          "waterPercent": 65,
          "yeastPercent": 1.0,
          "yeastType": "Instant Dry (IDY)",
          "levainHydration": 100,
          "saltPercent": 2.0
        }
        """.data(using: .utf8)!
        let decodedYeast = try JSONDecoder().decode(RecipeInput.self, from: legacyYeastJSON)
        #expect(decodedYeast.breadStyle == .regularBread)
        #expect(decodedYeast.prefermentType == .straightDough)

        let legacySourdoughJSON = """
        {
          "inputBasis": "Total Formula",
          "flourGrams": 500,
          "waterPercent": 75,
          "levainPercent": 20,
          "levainHydration": 100,
          "yeastType": "Instant Dry (IDY)",
          "saltPercent": 2.0
        }
        """.data(using: .utf8)!
        let decodedSourdough = try JSONDecoder().decode(RecipeInput.self, from: legacySourdoughJSON)
        #expect(decodedSourdough.breadStyle == .sourdoughBread)
        #expect(decodedSourdough.prefermentType == .sourdoughLevain)

        // Legacy v0.9.0 "pizza" style migrates cleanly to regularPizza or sourdoughPizza based on levain
        let legacyRegularPizzaJSON = """
        {
          "inputBasis": "Total Formula",
          "flourGrams": 500,
          "waterPercent": 65,
          "yeastPercent": 0.15,
          "yeastType": "Instant Dry (IDY)",
          "levainHydration": 100,
          "saltPercent": 2.8,
          "breadStyle": "pizza",
          "prefermentType": "none"
        }
        """.data(using: .utf8)!
        let decodedRegularPizza = try JSONDecoder().decode(RecipeInput.self, from: legacyRegularPizzaJSON)
        #expect(decodedRegularPizza.breadStyle == .regularPizza)

        let legacySourdoughPizzaJSON = """
        {
          "inputBasis": "Total Formula",
          "flourGrams": 500,
          "waterPercent": 66,
          "levainPercent": 15,
          "levainHydration": 100,
          "yeastType": "Instant Dry (IDY)",
          "saltPercent": 2.6,
          "breadStyle": "pizza",
          "prefermentType": "sourdough_levain"
        }
        """.data(using: .utf8)!
        let decodedSourdoughPizza = try JSONDecoder().decode(RecipeInput.self, from: legacySourdoughPizzaJSON)
        #expect(decodedSourdoughPizza.breadStyle == .sourdoughPizza)
        #expect(decodedSourdoughPizza.prefermentType == .sourdoughLevain)
    }

    @Test("Legacy KitchenEnvironmentProfile migrates cleanly into two-layer KitchenDefaultsProfile")
    func legacyKitchenDefaultsMigration() throws {
        let legacy = KitchenEnvironmentProfile(
            ambientTempC: "21°C",
            coldRetardTempC: "4°C",
            proofingVessel: "9-inch oval banneton",
            bakingSetup: "Challenger Bread Pan"
        )
        let migrated = KitchenDefaultsProfile(migrating: legacy)
        #expect(migrated.ambientTempC == "21°C")
        #expect(migrated.coldRetardTempC == "4°C")
        #expect(migrated.savedEquipment(for: .sourdoughBread)?.bakingSetup == "Challenger Bread Pan")
        #expect(migrated.savedEquipment(for: .sourdoughBread)?.proofingVessel == "9-inch oval banneton")
        // Other styles fall back to their curated template equipment defaults when requested
        var pizzaCtx = BakingContext()
        migrated.apply(to: &pizzaCtx, for: .regularPizza, fallbackToTemplateDefaults: true)
        #expect(pizzaCtx.bakingSetup == BreadStyleRegistry.template(for: .regularPizza).defaultEquipment.bakingSetup)

        // Legacy v0.9.0 "pizza" saved equipment migrates to both regularPizza and sourdoughPizza
        let legacyKitchenJSON = """
        {
          "ambientTempC": "22°C",
          "coldRetardTempC": "4°C",
          "styleEquipment": {
            "pizza": {
              "proofingVessel": "Ooni Dough Box",
              "bakingSetup": "Ooni Koda 16 @ 450°C"
            }
          }
        }
        """.data(using: .utf8)!
        let decodedKitchen = try JSONDecoder().decode(KitchenDefaultsProfile.self, from: legacyKitchenJSON)
        #expect(decodedKitchen.savedEquipment(for: .regularPizza)?.bakingSetup == "Ooni Koda 16 @ 450°C")
        #expect(decodedKitchen.savedEquipment(for: .sourdoughPizza)?.bakingSetup == "Ooni Koda 16 @ 450°C")
    }

    @Test("BakingProcessTimeline parses seconds durations for pizza and flatbread bakes")
    func timelineParsesSecondsDurations() {
        let notes = """
        1. Bulk Fermentation: Ferment 2 hours at 24°C.
        2. Bake: Bake on 450°C stone for 60–90 sec until leopard-spotted.
        3. Skillet Finish: Sear 45s per side on cast iron.
        """
        let steps = BakingProcessStep.parse(from: notes) ?? []
        let timeline = BakingProcessTimeline.build(from: steps)
        #expect(timeline.entries.count == 3)
        #expect(timeline.entries[1].duration?.formattedCompact == "60–90s")
        #expect(timeline.entries[2].duration?.formattedCompact == "45s")
    }

    // MARK: - 7. Universal AI Template Awareness

    @Test("RecipeAuditPromptBuilder, BakerChatPromptBuilder, and BakeCoachingPromptBuilder inject active bread style")
    func aiPromptBuildersAreStyleAware() {
        let pizzaStarter = BreadStyleRegistry.template(for: .sourdoughPizza).starterPresets[0]
        let solved = BakerMathSolver.solve(pizzaStarter.input)
        let context = BakingContext(ambientTempC: "22°C", coldRetardTempC: "4°C", bakingSetup: "Ooni Koda 16 @ 450°C")

        let auditSys = RecipeAuditPromptBuilder.buildSystemInstruction(for: .sourdoughPizza)
        #expect(auditSys.localizedCaseInsensitiveContains("Sourdough Pizza"))
        #expect(auditSys.localizedCaseInsensitiveContains("levain") || auditSys.localizedCaseInsensitiveContains("pasta madre"))

        let regularPizzaAuditSys = RecipeAuditPromptBuilder.buildSystemInstruction(for: .regularPizza)
        #expect(regularPizzaAuditSys.localizedCaseInsensitiveContains("AVPN") || regularPizzaAuditSys.localizedCaseInsensitiveContains("cornicione"))

        let auditUser = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: pizzaStarter.name,
            bakerNotes: pizzaStarter.notes,
            loafCount: pizzaStarter.loafCount,
            input: pizzaStarter.input,
            solved: solved,
            context: context
        )
        #expect(auditUser.contains("Bread Style Template"))
        #expect(auditUser.contains("Pizza"))

        let chatSys = BakerChatPromptBuilder.buildAgenticSystemInstruction(
            enableWebAccess: true,
            enableMemory: true,
            includeActiveRecipeContext: true,
            activeStyle: .focaccia
        )
        #expect(chatSys.contains("Focaccia"))

        let coachSys = BakeCoachingPromptBuilder.buildCoachingSystemInstruction(for: .bagelsAndPretzels)
        #expect(coachSys.localizedCaseInsensitiveContains("Bagels") || coachSys.localizedCaseInsensitiveContains("Pretzels"))

        // Diff detects breadStyle switch
        let snapA = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: "Test", bakerNotes: "", loafCount: 1,
            input: RecipeInput(flourGrams: 500, waterPercent: 72, breadStyle: .sourdoughBread),
            solved: BakerMathSolver.solve(RecipeInput(flourGrams: 500, waterPercent: 72, breadStyle: .sourdoughBread)),
            context: context
        )
        let snapB = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: "Test", bakerNotes: "", loafCount: 1,
            input: RecipeInput(flourGrams: 500, waterPercent: 72, breadStyle: .focaccia, fatPercent: 6, fatKind: .oliveOil),
            solved: BakerMathSolver.solve(RecipeInput(flourGrams: 500, waterPercent: 72, breadStyle: .focaccia, fatPercent: 6, fatKind: .oliveOil)),
            context: context
        )
        let diff = BakerChatPromptBuilder.buildRecipeDiff(from: snapA, to: snapB) ?? ""
        #expect(diff.contains("Bread Style Template"))
        #expect(diff.contains("Focaccia"))
        #expect(diff.contains("Olive Oil"))
    }

    @Test("ModelRoutingPlan flags enriched brioche and scald/rye formulas as complex, and AgentMemoryStore boosts active style memories")
    func modelRoutingAndMemoryStyleBoost() {
        let briocheInput = BreadStyleRegistry.template(for: .enrichedAndBrioche).starterPresets[0].input
        let briocheSolved = BakerMathSolver.solve(briocheInput)
        #expect(ModelRoutingPlan.isComplexRecipe(input: briocheInput, solved: briocheSolved, context: BakingContext()))

        let memories = [
            AgentMemoryItem(
                category: .bakeFeedback,
                title: "Sourdough oven spring note",
                content: "Preheat Challenger pan 45 min at 250°C.",
                tags: ["style:sourdough_bread"],
                importance: 3
            ),
            AgentMemoryItem(
                category: .bakeFeedback,
                title: "Ooni stone launch temp",
                content: "Launch pizza at 425°C center stone to avoid charring rim.",
                tags: ["style:regular_pizza"],
                importance: 3
            )
        ]
        let brief = AgentMemoryStore.default.buildPromptMemoryBrief(
            activeRecipeID: nil,
            activeFlourIDs: [],
            activeBreadStyle: .regularPizza,
            in: memories
        ) ?? ""
        #expect(brief.contains("Relevant to Open Recipe, Flours & Regular Pizza"))
        #expect(brief.contains("Ooni stone launch temp"))
    }

    @Test("AgentToolCatalog keeps 17 consolidated custom tools and AgentToolDispatcher supports enrichments")
    func agentToolsRemainConsolidatedAndSupportEnrichments() async {
        let decls = AgentToolCatalog.customFunctionDeclarations(enableWebAccess: true, enableMemory: true)
        #expect(decls.count == 17)

        // Verify decodeRecipePatch handles bread_style, preferment_type, and enrichments
        let patch = AgentToolDispatcher.decodeRecipePatch(from: [
            "bread_style": .string("focaccia"),
            "preferment_type": .string("poolish"),
            "flour_grams": .double(500),
            "water_percent": .double(82),
            "fat_percent": .double(6),
            "fat_kind": .string("olive_oil")
        ])
        #expect(patch.breadStyle == .focaccia)
        #expect(patch.prefermentType == .poolish)
        #expect(approx(patch.fatPercent, 6.0))
        #expect(patch.fatKind == .oliveOil)
    }

    @Test("FlourWebSearchPromptBuilder injects active bread-style hint when provided")
    func flourWebSearchIncludesStyleHint() {
        let prompt = FlourWebSearchPromptBuilder.buildUserPrompt(
            query: "Molino Caputo",
            mode: .millLineup,
            activeBreadStyle: .sourdoughPizza
        )
        #expect(prompt.contains("Active BakerCalc Bread Style"))
        #expect(prompt.contains("Sourdough Pizza"))
    }
}
