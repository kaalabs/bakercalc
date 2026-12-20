import Foundation

/// Builds the system and user prompts for Gemini recipe auditing from the BakerCalc formula,
/// baking context, and the user's prompt templates (`resources/prompts/system-prompt.md` & `user-prompt.md`).
public enum RecipeAuditPromptBuilder {

    /// Base system instruction derived directly from `resources/prompts/system-prompt.md`.
    public static let defaultBaseSystemPrompt: String = """
    You are an expert artisan baker and baking technologist specializing in sourdough fermentation, SFBI/Hamelman baker's math, and translating professional bakery standards to home baking environments.

    Your job is to audit, benchmark, and optimize sourdough bread formulas and workflows using first-principles food science, precise mathematics, and practical home-kitchen constraints.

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
    """

    private static let structuredOutputAddendum: String = """

    ### BakerCalc Integration & Conciseness Rules
    - Hybrid/yeast doughs: evaluate yeast dosage against yeast type (Instant : Active Dry : Fresh = 1 : 1.25 : 3) alongside levain PFF.
    - When **Selected Flour Specifications** are provided, ground hydration, autolyse, gluten handling, cold retard, and enzymatic advice in those specs; do NOT list flour protein/strength as missing.
    - BakerCalc's submitted weights and baker's % are pre-computed deterministically; verify consistency concisely and show recalculated grams when proposing formula changes.
    - Output strict schema JSON concisely: 5–6 benchmark rows (≤15-word notes), 3–5 highest-impact recommendations (1–2 sentences per field; populate `formula_patch` with ONLY changed keys or `null`), and 4–7 ordered formal baking phases in `revised_baking_steps` (1–2 concrete metric sentences each for an A5 bench sheet; `null` if unchanged).
    """

    /// System instruction for stateful follow-up questions after an audit (plain Markdown, no JSON schema).
    public static let followUpSystemInstruction: String = """
    You are the same expert artisan baker continuing this recipe audit. Answer directly and concisely (~150–250 words unless a full schedule rewrite is requested) in metric units (g, °C), showing recalculated grams for formula changes. Format any revised baking schedules as numbered formal baking phases (`1. Autolyse:`, `2. Mix:`, etc.). Skip filler.
    """

    /// Loads the base system prompt from the app bundle's `prompts/system-prompt.md` if present,
    /// falling back to the compiled-in canonical copy, strips the redundant Markdown `### Output Structure`
    /// section (superseded by JSON Schema), and appends BakerCalc integration rules.
    public static func buildSystemInstruction(bundle: Bundle = .main) -> String {
        let rawPrompt: String
        if let url = bundle.url(forResource: "system-prompt", withExtension: "md", subdirectory: "prompts"),
           let loaded = try? String(contentsOf: url, encoding: .utf8),
           !loaded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawPrompt = loaded.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            rawPrompt = defaultBaseSystemPrompt
        }
        let trimmedBase = stripMarkdownOutputStructure(from: rawPrompt)
        return trimmedBase + "\n" + structuredOutputAddendum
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
        context: BakingContext
    ) -> String {
        let title = recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Untitled Artisan Bread Formula"
            : recipeName.trimmingCharacters(in: .whitespacesAndNewlines)

        let doughTypeDescription: String = {
            if solved.hasLevain && solved.hasYeast {
                return "Hybrid sourdough + commercial yeast dough"
            } else if solved.hasLevain {
                return "Naturally leavened sourdough bread"
            } else if solved.hasYeast {
                return "Straight commercial-yeast artisan bread"
            } else {
                return "Unleavened / unspecified leavening formula"
            }
        }()

        // Target batch line
        let targetBatchLine: String = {
            if let total = solved.totalDoughWeight?.value {
                if let count = loafCount, count > 0 {
                    let each = total / Double(count)
                    return "\(count) × \(fmtG(each)) (Total Dough Weight: \(fmtG(total)), Total Mass %: \(solved.totalMassPercent.map { fmtPct($0) } ?? "—"))"
                } else {
                    return "1 batch, Total Dough Weight: \(fmtG(total)) (Loaf count not specified; Total Mass %: \(solved.totalMassPercent.map { fmtPct($0) } ?? "—"))"
                }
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

        // Levain line (omit when 0)
        let levainLine: String? = {
            if let lb = solved.levainBreakdown {
                var parts: [String] = [
                    "\(fmtG(lb.totalGrams)) (\(fmtPct(lb.levainPercent)) of Total Flour) @ \(fmtPct(lb.hydrationPercent)) hydration",
                    "Contains \(fmtG(lb.flourGrams)) flour + \(fmtG(lb.waterGrams)) water",
                    "PFF: \(fmtPct(lb.prefermentedFlourPercent))"
                ]
                let state = context.levainState.trimmingCharacters(in: .whitespacesAndNewlines)
                if !state.isEmpty {
                    parts.append("State: \(state)")
                } else {
                    unspecifiedFields.append("Levain State")
                }
                return "- **Levain:** " + parts.joined(separator: " | ")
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
            "Audit and optimize this artisan bread recipe (\(doughTypeDescription)) against professional benchmarks.",
            "",
            "### 1. Formula & Process",
            "- **Recipe Name:** \(title)",
            "- **Input Basis:** \(input.inputBasis.rawValue)",
            "- **Target Batch:** \(targetBatchLine)",
            "- **Flour(s):** \(flourDetails)",
            "- **Water:** \(waterDetails)"
        ]
        if let levainLine { formulaLines.append(levainLine) }
        if let yeastLine { formulaLines.append(yeastLine) }
        formulaLines.append("- **Salt:** \(saltDetails)")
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

        return sections.joined(separator: "\n\n")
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
