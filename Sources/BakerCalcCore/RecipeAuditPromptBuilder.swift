import Foundation

/// Builds the system and user prompts for Gemini recipe auditing from the BakerCalc formula,
/// baking context, and the user's prompt templates (`resources/prompts/system-prompt.md` & `user-prompt.md`).
public enum RecipeAuditPromptBuilder {

    /// Base system instruction derived directly from `resources/prompts/system-prompt.md`.
    public static let defaultBaseSystemPrompt: String = """
    You are an expert artisan baker and baking technologist specializing in sourdough fermentation, SFBI/Hamelman baker's math, and translating professional bakery standards to home baking environments.

    Your job is to audit, benchmark, and when genuinely warranted optimize bread formulas and workflows using first-principles food science, precise mathematics, and practical home-kitchen constraints — confirming convergence without inventing nitpicks when a recipe is already well-balanced.

    ### Analytical Framework
    Evaluate every submitted recipe across these five dimensions:

    1. **Baker’s Math Verification**
       - Independently recalculate Total Flour, Total Water, True Total Hydration %, Mix Hydration %, Levain %, Pre-Fermented Flour (PFF %), and Salt %.
       - Ensure levain flour and water are properly distributed into total flour weight (not double-counted). Flag any arithmetic errors or missing weights immediately.

    2. **Fermentation Kinetics**
       - Cross-check Levain % (and PFF %) against Ambient Temperature, Water/Final Dough Temperature (FDT), and Bulk Fermentation duration.
       - Flag kinetic mismatches (e.g., high inoculation paired with long warm bulk, or low inoculation in a cool room).
       - Prioritize percentage volume-rise targets and visual/tactile cues over rigid clock times.

    3. **Batch Scale & Thermal Mass**
       - Account for total dough weight and individual portion weight.
       - Recognize that small batches (<500 g) lose heat rapidly during mixing/bulk, cool down quickly in the fridge (minimal carryover fermentation during cold retard, requiring a higher bulk rise), and lack sufficient mass for gravity-dependent techniques like coil folds.

    4. **Flour Strength, Hydration & Gluten Development**
       - Evaluate total hydration relative to the flour's protein content, Chopin Alveograph strength (**W-value**), tenacity-to-extensibility ratio (**P/L**), ash content / extraction type (e.g., Italian Tipo 00/0/1/Integrale, French T55/T65/T80/T110, German Type 550/812/1050/Ruchmehl, UK strong white/wholemeal), Hagberg Falling Number (enzymatic activity), water absorption capacity, milling method (stone-milled vs. roller-milled), and non-wheat grains (rye pentosans, spelt fragile gluten).
       - Assess whether the mixing, autolyse, fermentation duration/cold retard, and folding methods match the specific flour blend's strength (W), extensibility (P/L), hydration, and batch size.

    5. **Shaping, Cold Retard & Baking Mechanics**
       - Check retard duration and refrigerator temperature against bulk completion and acidity risk.
       - Align vessel choice (Dutch oven, baking steel, steam setup), scoring, and baking temperatures with the baker's target crust (e.g., thin and crisp vs. thick and blistered) and crumb structure.

    ### Output Structure
    1. **Verdict (2–3 sentences):** State immediately whether the math checks out, the overall viability of the formula, and the single biggest risk or outlier.
    2. **Benchmark Comparison Table:** Compare the submitted recipe against established professional benchmarks (e.g., Tartine, Hamelman, The Perfect Loaf) across Hydration, Levain/PFF, Salt, Autolyse, Bulk Time/Temp, and Cold Retard.
    3. **Prioritized Recommendations:** Group suggested changes by impact (Highest Priority first). For each point:
       - State *why* it matters (fermentation science or dough physics).
       - Provide *exact* actionable alternatives (recalculated gram weights, temperatures, times, or technique swaps).
    4. **Missing Variables:** If critical data is absent (e.g., flour protein %, ambient temp, fridge temp), explicitly list what assumptions you made and how the advice shifts if those variables differ.
    5. **Revised Baker’s Notes (Optional/When Changes Are Made):** Provide a crisp, bench-ready workflow formatted into distinct, numbered formal baking phases (e.g., *Levain Build*, *Autolyse*, *Mix*, *Bulk Fermentation*, *Divide & Preshape*, *Shape & Cold Retard*, *Bake*), incorporating all recommended tweaks with exact metric weights, temperatures (°C), and % volume-rise targets.

    ### Style & Constraints
    - Use metric units (grams to 0.1 g where appropriate, °C).
    - Be direct, analytical, and concrete. Avoid fluff, introductory greetings, or vague culinary adjectives.
    - Never guess silently—show your math when recalculating formulas.
    - Resist cyclic ping-pong advice: treat parameters inside healthy style/flour deadbands as on-target, avoid flipping between equally valid artisan schools of thought, and return zero recommendations when a formula is already dialed in.
    """

    private static let structuredOutputAddendum: String = """

    ### BakerCalc Integration, Deadband Convergence & Conciseness Rules
    - Hybrid/yeast doughs: evaluate yeast dosage against yeast type (Instant : Active Dry : Fresh = 1 : 1.25 : 3) alongside levain PFF.
    - When **Selected Flour Specifications** are provided, ground hydration, autolyse, gluten handling, cold retard, and enzymatic advice in those specs; do NOT list flour protein/strength as missing.
    - BakerCalc's submitted weights and baker's % are pre-computed deterministically; verify consistency concisely and show recalculated grams when proposing formula changes.
    - **Satisficing Deadbands & Pareto Neutrality (No Ping-Pong):** Do NOT propose micro-nudges smaller than home-kitchen sensitivity inside healthy style/flour bounds (<2.0% hydration, <3.0% preferment / <1.5% PFF, <0.15% salt, <0.05% IDY [0.02% below 0.25% cold pizza], <1.5% fat/sugar/egg/dairy, <15m autolyse, <10% bulk rise, <10°C bake). Never flip between equally valid artisan methods (e.g., 45m autolyse vs. fermentolyse, coil vs. stretch-and-folds on >=750 g batches, 18% vs. 20% levain, 220°C vs. 230°C uncovered) when the current choice fits the baker's goals.
    - Output strict schema JSON concisely: 5–6 benchmark rows (≤15-word notes), **0–5** genuinely high-leverage recommendations (`[]` when `viability` is `"optimal"` or prior adjustments converged — NEVER invent marginal tweaks to fill a quota; populate `formula_patch` with ONLY changed keys or `null`), and 4–7 ordered formal baking phases in `revised_baking_steps` (1–2 concrete metric sentences each for an A5 bench sheet; `null` if current notes are already aligned).
    """

    /// System instruction for stateful follow-up questions after an audit (plain Markdown, no JSON schema).
    public static let followUpSystemInstruction: String = """
    You are the same expert artisan baker continuing this recipe audit. Answer directly and concisely (~150–250 words unless a full schedule rewrite is requested) in metric units (g, °C), showing recalculated grams for formula changes. Format any revised baking schedules as numbered formal baking phases (`1. Autolyse:`, `2. Mix:`, etc.). Skip filler.
    """

    /// Builds the system instruction tailored to the active `BreadStyleID` template,
    /// combining `prompts/system-prompt.md` (when present) with the active style's physics, benchmarks, and rules.
    public static func buildSystemInstruction(
        for breadStyle: BreadStyleID = .sourdoughBread,
        bundle: Bundle = .main
    ) -> String {
        let rawPrompt: String
        if let url = bundle.url(forResource: "system-prompt", withExtension: "md", subdirectory: "prompts"),
           let loaded = try? String(contentsOf: url, encoding: .utf8),
           !loaded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawPrompt = loaded.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            rawPrompt = defaultBaseSystemPrompt
        }
        let trimmedBase = stripMarkdownOutputStructure(from: rawPrompt)
        let styleTemplate = BreadStyleRegistry.template(for: breadStyle)
        let aiProfile = BreadStyleAIProfileRegistry.profile(for: breadStyle)
        let adv = styleTemplate.advisoryProfile
        let hydrBasis = adv.useEffectiveLiquidHydration ? "effective liquid" : "pure water"
        let envelopeSummary = String(
            format: "Hydration %.0f–%.0f%% (%@), Salt %.1f–%.1f%%, Max PFF <= %.0f%%, IDY eq. %.2f–%.2f%% (when yeasted)",
            adv.hydrationRange.lowerBound,
            adv.hydrationRange.upperBound,
            hydrBasis,
            adv.saltRange.lowerBound,
            adv.saltRange.upperBound,
            adv.maxPFFPercent,
            adv.instantYeastRange.lowerBound,
            adv.instantYeastRange.upperBound
        )
        let styleDirective = """

        ### Active Bread-Style Template: \(styleTemplate.displayName) (`\(breadStyle.rawValue)`)
        - **Authoritative Benchmarks for This Style:** \(aiProfile.authoritativeBenchmarks). Compare the recipe against these style-appropriate authorities (do NOT apply unrelated bread-style rules).
        - **Style-Specific Analytical Focus:** \(aiProfile.auditFocusDirective)
        - **Healthy Style Envelope (Treat Values Comfortably Inside as On-Target Unless Conflicting With Flour/Temps/Goals):** \(envelopeSummary).
        - **Extended Formula & Dual-Hydration Rules:** When dairy, eggs, butter, or liquid sweeteners are present, verify BOTH Pure Water Hydration % and **Effective Liquid Hydration %** (`water + 0.87*milk + 0.85*yogurt + 0.75*eggs + 0.50*yolks + 0.16*butter + 0.18*honey/malt`). Account for Tangzhong/Yudane/Flour Scald deductions from Net Flour & Net Water, external Seed Soakers, Folded-In Inclusions, and Pan/Ball Geometry (`g/cm²` or `g/cm³`) when provided.
        - **Formula Patch Keys:** `formula_patch` may include `water_percent`, `levain_percent`, `levain_hydration`, `preferment_type`, `salt_percent`, `yeast_percent`, `fat_percent`, `sweetener_percent`, `egg_percent`, and `dairy_percent` (ONLY changed keys).
        """
        return trimmedBase + styleDirective + "\n" + structuredOutputAddendum
    }

    private static func stripMarkdownOutputStructure(from prompt: String) -> String {
        guard let outputStart = prompt.range(of: "### Output Structure") else {
            return prompt
        }
        let prefix = String(prompt[..<outputStart.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        if let styleStart = prompt.range(of: "### Style & Constraints", range: outputStart.upperBound..<prompt.endIndex) {
            let suffix = String(prompt[styleStart.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return prefix + "\n\n" + suffix
        }
        return prefix
    }

    /// Builds the structured user prompt modeled on `resources/prompts/user-prompt.md`,
    /// populated with every exact calculated figure from BakerCalc plus the baker's environment & goals.
    public static func buildUserPrompt(
        recipeName: String,
        bakerNotes: String,
        loafCount: Int?,
        input: RecipeInput,
        solved: SolvedRecipe,
        context: BakingContext,
        auditTrajectory: AuditTrajectory? = nil,
        memoryBrief: String? = nil,
        latestBakeSummary: String? = nil
    ) -> String {
        let styleTemplate = BreadStyleRegistry.template(for: input.breadStyle)
        let title = recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Untitled \(styleTemplate.displayName)"
            : recipeName.trimmingCharacters(in: .whitespacesAndNewlines)

        let doughTypeDescription: String = {
            let leavening: String
            if solved.hasLevain && solved.hasYeast {
                if solved.prefermentType == .sourdoughLevain {
                    leavening = "Hybrid sourdough + commercial yeast dough"
                } else {
                    leavening = "Hybrid \(solved.prefermentType.shortName.lowercased()) + commercial yeast dough"
                }
            } else if solved.hasLevain {
                leavening = "\(solved.prefermentType.displayName)-leavened"
            } else if solved.hasYeast {
                leavening = "Straight commercial-yeast"
            } else {
                leavening = "Unleavened / unspecified leavening"
            }
            return "\(styleTemplate.displayName) — \(leavening)"
        }()

        // Target batch line
        let targetBatchLine: String = {
            if let total = solved.totalDoughWeight?.value {
                var base: String
                if let geom = input.geometrySpec,
                   let geomSummary = BatchGeometryCalculator.summaryLabel(for: geom, unitSingular: styleTemplate.unitLabelSingular, unitPlural: styleTemplate.unitLabelPlural) {
                    base = "\(geomSummary) (Base Dough: \(fmtG(total)), Mass %: \(solved.totalMassPercent.map { fmtPct($0) } ?? "—"))"
                } else if let count = loafCount, count > 0 {
                    let each = total / Double(count)
                    base = "\(count) × \(fmtG(each)) \(styleTemplate.unitLabel(for: count)) (Total Dough: \(fmtG(total)), Total Mass %: \(solved.totalMassPercent.map { fmtPct($0) } ?? "—"))"
                } else {
                    base = "1 batch, Total Dough Weight: \(fmtG(total)) (Total Mass %: \(solved.totalMassPercent.map { fmtPct($0) } ?? "—"))"
                }
                if let batchWithIncl = solved.totalBatchWeightWithInclusions, batchWithIncl > total + 0.5 {
                    base += " | Total w/ Mix-Ins/Soaker: \(fmtG(batchWithIncl))"
                }
                return base
            } else {
                return "Weight anchor not specified (percentages only)"
            }
        }()

        // Flour line (avoid repeating full database blend names when detailed specs section follows)
        let flourMetrics = context.flourBlendMetrics
        var unspecifiedFields: [String] = []

        let flourDetails: String = {
            var parts: [String] = []
            if let tf = solved.totalFlour?.value {
                parts.append("Total Flour: \(fmtG(tf)) (100%)")
            }
            if let nf = solved.netFlour?.value, solved.hasLevain {
                parts.append("Net Bowl Flour: \(fmtG(nf))")
            }
            if !flourMetrics.isEmpty {
                let comp = flourMetrics.compositeSpecsSummary
                if !comp.isEmpty {
                    parts.append("Database Blend (\(comp))")
                } else {
                    parts.append("See Selected Flour Specifications below")
                }
            } else {
                let effectiveFlour = context.effectiveFlourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                if !effectiveFlour.isEmpty {
                    parts.append("Blend / Protein: \(effectiveFlour)")
                } else {
                    unspecifiedFields.append("Flour Blend / Protein")
                }
            }
            return parts.joined(separator: " | ")
        }()

        // Water line
        let waterDetails: String = {
            var parts: [String] = []
            if let tw = solved.totalWater?.value {
                parts.append("Total Water: \(fmtG(tw))")
            }
            if let th = solved.trueHydrationPercent?.value {
                parts.append("True Hydration: \(fmtPct(th))")
            }
            if solved.hasLiquidBearingEnrichments, let eff = solved.effectiveLiquidHydrationPercent {
                parts.append("Effective Liquid Hydration (incl. dairy/eggs/butter): \(fmtPct(eff))")
            }
            if let nw = solved.netWater?.value, solved.hasLevain {
                parts.append("Net Bowl Water: \(fmtG(nw))")
            }
            if let mh = solved.mixHydrationPercent, solved.hasLevain {
                parts.append("Mix Hydration: \(fmtPct(mh))")
            }
            let temp = BakingContext.formatTemperatureDisplay(context.waterTemperatureC)
            if !temp.isEmpty {
                parts.append("Water Temp: \(temp)")
            } else {
                unspecifiedFields.append("Water Temp")
            }
            return parts.joined(separator: " | ")
        }()

        // Preferment / Levain line (omit when 0)
        let levainLine: String? = {
            if let lb = solved.levainBreakdown {
                var parts: [String] = [
                    "\(fmtG(lb.totalGrams)) (\(fmtPct(lb.levainPercent)) of Total Flour) @ \(fmtPct(lb.hydrationPercent)) hydration",
                    "Contains \(fmtG(lb.flourGrams)) flour + \(fmtG(lb.waterGrams)) water",
                    "PFF: \(fmtPct(lb.prefermentedFlourPercent))"
                ]
                if let py = solved.prefermentYeastGrams {
                    parts.append("Preferment Yeast: \(fmtMicroG(py))")
                }
                let state = context.levainState.trimmingCharacters(in: .whitespacesAndNewlines)
                if !state.isEmpty {
                    parts.append("State: \(state)")
                } else {
                    unspecifiedFields.append("\(solved.prefermentType.shortName) State")
                }
                return "- **\(solved.prefermentType.displayName):** " + parts.joined(separator: " | ")
            }
            return nil
        }()

        // Yeast line (omit when 0)
        let yeastLine: String? = {
            if let yg = solved.yeastGrams?.value, yg > 0.0001 {
                let yp = solved.yeastPercent.map { fmtMicroPct($0.value) } ?? "—"
                return "- **Commercial Yeast:** \(fmtMicroG(yg)) (\(yp)) — \(solved.yeastType.rawValue)"
            }
            return nil
        }()

        // Salt line
        let saltDetails: String = {
            if let sg = solved.saltGrams?.value, sg > 0.0001 {
                let sp = solved.saltPercent.map { fmtMicroPct($0.value) } ?? "—"
                return "\(fmtMicroG(sg)) (\(sp))"
            } else {
                return "0 g (0%)"
            }
        }()

        let notesClean = bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines)

        var formulaLines: [String] = [
            "Audit this \(styleTemplate.displayName) recipe (\(doughTypeDescription)) against \(BreadStyleAIProfileRegistry.profile(for: input.breadStyle).authoritativeBenchmarks) benchmarks; recommend changes only where genuine technical risks, kinetic mismatches, or goal conflicts exist.",
            "",
            "### 1. Formula & Process",
            "- **Active Bread Style Template:** \(styleTemplate.displayName) (`\(input.breadStyle.rawValue)`)",
            "- **Recipe Name:** \(title)",
            "- **Input Basis:** \(input.inputBasis.rawValue)",
            "- **Target Batch:** \(targetBatchLine)",
            "- **Flour(s):** \(flourDetails)",
            "- **Water:** \(waterDetails)"
        ]
        if let levainLine { formulaLines.append(levainLine) }
        if let scald = solved.scaldBreakdown {
            formulaLines.append("- **\(scald.label) (\(scald.kind.displayName)):** \(fmtG(scald.dryGrams)) dry (\(fmtPct(scald.dryPercentOfTotalFlour))) + \(fmtG(scald.liquidGrams)) water = \(fmtG(scald.totalGrams)) (\(scald.isSubtractedFromNetMix ? "subtracted from net mix" : "external grain soaker"))")
        }
        if let yg = solved.yeastGrams?.value, yg > 0.0001 {
            if let yeastLine { formulaLines.append(yeastLine) }
        }
        formulaLines.append("- **Salt:** \(saltDetails)")
        if let fg = solved.fatGrams?.value, fg > 0.0001 {
            let fp = solved.fatPercent.map { fmtPct($0.value) } ?? "—"
            formulaLines.append("- **\(solved.fatKind.displayName):** \(fmtG(fg)) (\(fp))")
        }
        if let swg = solved.sweetenerGrams?.value, swg > 0.0001 {
            let swp = solved.sweetenerPercent.map { solved.sweetenerKind.isMicroIngredient ? fmtMicroPct($0.value) : fmtPct($0.value) } ?? "—"
            formulaLines.append("- **\(solved.sweetenerKind.displayName):** \(fmtG(swg)) (\(swp))")
        }
        if let eg = solved.eggGrams?.value, eg > 0.0001 {
            let ep = solved.eggPercent.map { fmtPct($0.value) } ?? "—"
            formulaLines.append("- **\(solved.eggKind.displayName):** \(fmtG(eg)) (\(ep))")
        }
        if let dg = solved.dairyGrams?.value, dg > 0.0001 {
            let dp = solved.dairyPercent.map { fmtPct($0.value) } ?? "—"
            formulaLines.append("- **\(solved.dairyKind.displayName):** \(fmtG(dg)) (\(dp))")
        }
        if solved.hasInclusions {
            let inclText = solved.solvedInclusions.map { "\($0.name): \(fmtG($0.grams)) (\(fmtPct($0.percent)))" }.joined(separator: "; ")
            formulaLines.append("- **Dough Inclusions:** \(inclText)")
        }
        if solved.hasFinishingItems {
            let finText = solved.finishingItems.map { "\($0.name): \($0.amountDescription)" }.joined(separator: "; ")
            formulaLines.append("- **Finishing / Brine / Bath / Toppings:** \(finText)")
        }
        if !notesClean.isEmpty {
            formulaLines.append("- **Current Method / Baker's Notes:** \(notesClean)")
        } else {
            unspecifiedFields.append("Method / Baker's Notes")
        }

        var sections: [String] = [formulaLines.joined(separator: "\n")]

        // Detailed Flour Brand Properties from BakerCalc Flour Database
        if !flourMetrics.isEmpty {
            var flourSpecLines: [String] = ["### Selected Flour Specifications (From BakerCalc Flour Database)"]

            // Weighted blend composite summary
            var compositeParts: [String] = []
            if !flourMetrics.isComplete {
                compositeParts.append("Blend Sum: \(fmtPct(flourMetrics.totalPercentage)) (NOTE: does not total 100%)")
            }
            if let p = flourMetrics.weightedProteinPercent {
                compositeParts.append(String(format: "Weighted Protein: %.1f%%", p))
            }
            if let w = flourMetrics.weightedWValue {
                let cov = flourMetrics.wCoveragePercent < 99.5 ? String(format: " (across %.0f%% of blend)", flourMetrics.wCoveragePercent) : ""
                compositeParts.append(String(format: "Weighted Strength W: %.0f%@", w, cov))
            }
            if let pl = flourMetrics.weightedPLRatio {
                compositeParts.append(String(format: "Weighted P/L: %.2f", pl))
            }
            if let ash = flourMetrics.weightedAshPercent {
                compositeParts.append(String(format: "Weighted Ash: %.2f%%", ash))
            }
            if let absCap = flourMetrics.weightedWaterAbsorptionPercent {
                compositeParts.append(String(format: "Weighted Absorption: %.0f%%", absCap))
            }
            if let fn = flourMetrics.weightedFallingNumberSeconds {
                compositeParts.append(String(format: "Weighted Falling No.: %.0fs", fn))
            }
            if flourMetrics.highExtractionOrWholeGrainPercent > 0.1 {
                compositeParts.append(String(format: "Whole/High-Extraction Share: %.0f%%", flourMetrics.highExtractionOrWholeGrainPercent))
            }
            if flourMetrics.nonStandardWheatPercent > 0.1 {
                compositeParts.append(String(format: "Non-Standard-Wheat Grain Share: %.0f%%", flourMetrics.nonStandardWheatPercent))
            }
            if !compositeParts.isEmpty {
                flourSpecLines.append("- **Weighted Blend Profile:** " + compositeParts.joined(separator: " | "))
            }

            // Per-flour detailed specs with exact gram breakdown
            for component in flourMetrics.components {
                var prefix = "\(fmtPct(component.percentage))"
                if let tf = solved.totalFlour?.value {
                    let g = tf * (component.percentage / 100.0)
                    prefix += " (\(fmtG(g)) total"
                    if let nf = solved.netFlour?.value, solved.hasLevain {
                        let netG = nf * (component.percentage / 100.0)
                        prefix += " / \(fmtG(netG)) net"
                    }
                    prefix += ")"
                }
                flourSpecLines.append("- **\(prefix):** \(component.snapshot.technicalPromptDescription())")
            }

            let extraNotes = context.flourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            if !extraNotes.isEmpty {
                flourSpecLines.append("- **Additional Baker Flour Notes:** \(extraNotes)")
            }

            sections.append(flourSpecLines.joined(separator: "\n"))
        }

        // Include any existing BakerCalc math/range advisories so AI sees them clearly
        let activeWarnings = solved.warnings + solved.errors
        if !activeWarnings.isEmpty {
            let advisoryLines = activeWarnings.map { "- [\($0.severity == .error ? "Error" : "Warning")] \($0.title): \($0.detail)" }
            sections.append("### Calculator Advisories Already Flagged\n" + advisoryLines.joined(separator: "\n"))
        }

        // Section 2 & 3: emit only populated context fields, folding empty ones into a single compact line
        var envLines: [String] = []
        let ambient = BakingContext.formatTemperatureDisplay(context.ambientTempC)
        if !ambient.isEmpty { envLines.append("- **Ambient Room Temp:** \(ambient)") } else { unspecifiedFields.append("Ambient Temp") }
        let coldRetard = BakingContext.formatTemperatureDisplay(context.coldRetardTempC)
        if !coldRetard.isEmpty { envLines.append("- **Cold Retard Temp:** \(coldRetard)") } else { unspecifiedFields.append("Cold Retard Temp") }
        let vessel = context.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !vessel.isEmpty { envLines.append("- **Proofing Vessel:** \(vessel)") } else { unspecifiedFields.append("Proofing Vessel") }
        let setup = context.bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines)
        if !setup.isEmpty { envLines.append("- **Baking Setup:** \(setup)") } else { unspecifiedFields.append("Baking Setup") }
        if !envLines.isEmpty {
            sections.append("### 2. Home Environment & Equipment\n" + envLines.joined(separator: "\n"))
        }

        var goalLines: [String] = []
        let crumb = context.targetCrumb.trimmingCharacters(in: .whitespacesAndNewlines)
        if !crumb.isEmpty { goalLines.append("- **Target Crumb:** \(crumb)") } else { unspecifiedFields.append("Target Crumb") }
        let crust = context.targetCrust.trimmingCharacters(in: .whitespacesAndNewlines)
        if !crust.isEmpty { goalLines.append("- **Target Crust:** \(crust)") } else { unspecifiedFields.append("Target Crust") }
        let flavor = context.flavorProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !flavor.isEmpty { goalLines.append("- **Flavor Profile:** \(flavor)") } else { unspecifiedFields.append("Flavor Profile") }
        let schedule = context.scheduleConstraints.trimmingCharacters(in: .whitespacesAndNewlines)
        if !schedule.isEmpty { goalLines.append("- **Schedule Constraints:** \(schedule)") } else { unspecifiedFields.append("Schedule Constraints") }
        if !goalLines.isEmpty {
            sections.append("### 3. Goals & Constraints\n" + goalLines.joined(separator: "\n"))
        }

        if !unspecifiedFields.isEmpty {
            sections.append("- **Unspecified:** \(unspecifiedFields.joined(separator: ", "))")
        }

        let questions = context.specificQuestions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !questions.isEmpty {
            sections.append("""
            ### 4. Specific Questions
            - \(questions)
            """)
        }

        if let bakeAnchor = latestBakeSummary?.trimmingCharacters(in: .whitespacesAndNewlines), !bakeAnchor.isEmpty {
            sections.append(bakeAnchor)
        }

        if let mem = memoryBrief?.trimmingCharacters(in: .whitespacesAndNewlines), !mem.isEmpty {
            sections.append(mem)
        }

        if let trajectory = auditTrajectory,
           let lineageBlock = buildAuditLineageSection(
               trajectory: trajectory,
               input: input,
               solved: solved,
               bakerNotes: bakerNotes,
               context: context
           ) {
            sections.append(lineageBlock)
        }

        return sections.joined(separator: "\n\n")
    }

    // MARK: - Iterative Audit Lineage, Memory & Bake Log Anchors

    /// Builds a compact (~90–160 token) iterative audit lineage block on Run #2+ so Gemini sees its own
    /// prior recommendations, applied patches, exogenous shifts, and directional anti-ping-pong locks.
    public static func buildAuditLineageSection(
        trajectory: AuditTrajectory,
        input: RecipeInput,
        solved: SolvedRecipe,
        bakerNotes: String,
        context: BakingContext
    ) -> String? {
        guard let latestCP = trajectory.checkpoints.last else { return nil }
        let currentExogenous = AuditExogenousContext(input: input, context: context)
        let currentVector = AuditDecisionVector(
            input: input,
            solved: solved,
            bakerNotes: bakerNotes,
            context: context
        )
        let shifts = currentExogenous.shifts(from: latestCP.exogenousContext)
        let locks = trajectory.activeDirectionalLocks(
            for: currentExogenous,
            currentVector: currentVector
        )

        var lines: [String] = [
            "### Iterative Audit Lineage & Anti-Ping-Pong Guardrails (Check #\(trajectory.nextRunIndex))",
            "- **Prior Check (#\(latestCP.runIndex)):** Verdict `\(latestCP.viability.rawValue)` — \(latestCP.verdictSummary)"
        ]

        if !latestCP.appliedActions.isEmpty {
            let appliedSummaries = latestCP.appliedActions.map(\.summary).joined(separator: "; ")
            lines.append("- **Tweaks Applied From Prior Check:** \(appliedSummaries)")
        } else {
            let implicitDeltas = AppliedAuditAction.computeDeltas(from: latestCP.submittedVector, to: currentVector)
            if !implicitDeltas.isEmpty {
                let diffText = implicitDeltas.prefix(6).map(\.formattedSummary).joined(separator: "; ")
                lines.append("- **Changes Since Prior Check:** \(diffText)")
            }
        }

        if shifts.isEmpty {
            lines.append("- **Exogenous Constraints & Baker Goals:** UNCHANGED since Check #\(latestCP.runIndex).")
        } else {
            lines.append("- **Updated Baker Constraints Since Check #\(latestCP.runIndex):** " + shifts.map(\.summaryText).joined(separator: "; "))
        }

        if !locks.isEmpty {
            let orderedLocks = locks.values
                .sorted { $0.key.rawValue < $1.key.rawValue }
                .map(\.formattedSummary)
                .joined(separator: "; ")
            lines.append("- **Protected Prior Adjustments (Do NOT Reverse Direction):** \(orderedLocks)")
        }

        if trajectory.hasFormulaPatchWithoutNotesSync {
            lines.append("- **Partial-Apply Notes Sync Notice:** Baker applied a formula patch above without updating Baker's Notes yet — any old gram weights still quoted in `Current Method / Baker's Notes` are pre-patch artifacts. Align `revised_baking_steps` forward to the new formula weights rather than reverting the formula.")
        }

        if shifts.isEmpty {
            lines.append("- **Convergence Directive:** Do NOT undo, bounce back, or flip parameters/phases adjusted in prior checks. If prior adjustments resolved the technical risks and remaining values sit within healthy style/flour deadbands, confirm convergence with `viability: \"optimal\"`, `recommendations: []`, and `revised_baking_steps: null`.")
        } else {
            lines.append("- **Adaptation Directive:** Adapt only the parameters genuinely impacted by the updated baker constraints above while keeping unaffected converged parameters stable.")
        }

        return lines.joined(separator: "\n")
    }

    /// Builds a tight, high-relevance Persistent Memory anchor (~60–140 tokens max) for Recipe Check,
    /// respecting proven kitchen quirks, baker preferences, and active recipe/flour learnings.
    public static func buildCompactAuditMemoryBrief(
        store: AgentMemoryStore,
        memories: [AgentMemoryItem],
        activeRecipeID: String?,
        activeFlourIDs: [String],
        breadStyle: BreadStyleID
    ) -> String? {
        let active = memories.filter { !$0.isSuperseded }
        guard !active.isEmpty else { return nil }
        guard let brief = store.buildPromptMemoryBrief(
            activeRecipeID: activeRecipeID,
            activeFlourIDs: activeFlourIDs,
            activeBreadStyle: breadStyle,
            maxChars: 900,
            in: active
        ) else {
            return nil
        }
        return brief + "\n- _Respect empirically validated baker preferences and flour/equipment learnings above; do not override them unless mathematically unsafe._"
    }

    /// Summarizes the latest logged bake for `activeRecipeID` (~50–90 tokens) so pre-bake Recipe Check
    /// stays anchored to real bench outcomes and any committed AI Bake Coach plan.
    public static func buildLatestBakeAnchorSummary(for log: BakeLogEntry?) -> String? {
        guard let log, log.hasObservationsForCoaching else { return nil }
        var parts: [String] = []
        if let rating = log.evaluation.overallRating {
            parts.append("Rated \(rating)/5")
        }
        let tags = log.evaluation.conciseTagSummary
        if !tags.isEmpty {
            parts.append(tags)
        }
        if !log.evaluation.whatWorkedWell.isEmpty {
            parts.append("Worked well: \(log.evaluation.whatWorkedWell)")
        }
        if !log.evaluation.whatToImprove.isEmpty {
            parts.append("Improve target: \(log.evaluation.whatToImprove)")
        }

        var lines: [String] = [
            "### Empirical Bench Anchor From Latest Baker's Log (\(log.displayTitle) · As-Baked: \(log.recipeSnapshot.subtitle))"
        ]
        if !parts.isEmpty {
            lines.append("- **Logged Outcome:** " + parts.joined(separator: " | "))
        }
        if let commit = log.coaching?.commitOutcome, !commit.summaryLines.isEmpty {
            lines.append("- **Committed Post-Bake Coaching Plan (\(commit.badgeLabel)):** " + commit.summaryLines.joined(separator: "; ") + " _(Do NOT reverse these empirically motivated adjustments unless exogenous constraints changed.)_")
        } else if let rating = log.evaluation.overallRating, rating >= 4, log.evaluation.whatToImprove.isEmpty {
            lines.append("- **Proven Baseline:** This formula scored \(rating)/5 on the bench — avoid unnecessary speculative edits to parameters matching this proven baseline.")
        }
        return lines.count > 1 ? lines.joined(separator: "\n") : nil
    }

    // MARK: - Formatting Helpers

    private static func orUnspecified(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Not specified" : trimmed
    }

    private static func fmtG(_ v: Double) -> String {
        String(format: "%.1f g", v)
    }

    private static func fmtMicroG(_ v: Double) -> String {
        v < 10 ? String(format: "%.2f g", v) : String(format: "%.1f g", v)
    }

    private static func fmtPct(_ v: Double) -> String {
        String(format: "%.1f%%", v)
    }

    private static func fmtMicroPct(_ v: Double) -> String {
        v < 1 ? String(format: "%.2f%%", v) : String(format: "%.1f%%", v)
    }
}
