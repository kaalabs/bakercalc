import Foundation

/// Builds system instructions and live recipe/process context snapshots for the interactive
/// AI Baker Consultant chat powered by the Gemini Interactions API (`v1`).
public enum BakerChatPromptBuilder {

    /// Builds the expert artisan baker consultant system instruction, including the structured
    /// `bakercalc-suggestions` protocol so suggested tweaks can be incorporated directly in one click.
    public static func buildSystemInstruction(bundle: Bundle = .main) -> String {
        let basePersona: String
        if let url = bundle.url(forResource: "system-prompt", withExtension: "md", subdirectory: "prompts"),
           let loaded = try? String(contentsOf: url, encoding: .utf8),
           let firstParagraph = extractPersonaIntro(from: loaded) {
            basePersona = firstParagraph
        } else {
            basePersona = """
            You are an expert artisan baker and baking technologist specializing in sourdough fermentation, SFBI/Hamelman baker's math, and translating professional bakery standards to home baking environments.
            """
        }

        return """
        \(basePersona)

        You are acting as the baker's live, interactive AI Baker Consultant inside the BakerCalc macOS app. The baker is asking specific questions about the recipe and baking process currently open in their calculator.

        ### Consultation Principles
        - Ground every answer in the exact recipe weights, baker's percentages, levain split/PFF, yeast type (1 : 1.25 : 3 Instant : Active Dry : Fresh), batch scale, baker's notes/process, home temperatures, and target crumb/crust provided in the recipe context.
        - When specific flours from the **BakerCalc Flour Database** are present in the recipe context, explicitly use their documented technical properties (**W-value strength**, **P/L tenacity/extensibility**, **protein %**, **ash % / extraction type**, **water absorption %**, **Hagberg Falling Number**, **milling method**, and **grain composition** like rye pentosans or spelt gluten fragility) to tailor hydration limits, autolyse length, folding intensity, fermentation/cold retard ceiling, and flour blend adjustments.
        - Use metric units (grams to 0.1 g where appropriate, °C) and prioritize % volume-rise targets and tactile cues alongside clock estimates.
        - Show recalculated gram weights and baker's percentages whenever proposing a formula adjustment. Never guess silently.
        - Be direct, analytical, warm, and practical. Skip generic filler or pleasantries. Use concise Markdown formatting (short bullets, bold numbers, compact tables when comparing options).
        - If critical details (like flour protein %, room temp, or fridge temp) are missing and affect your answer, briefly state your assumption and how the advice shifts.

        ### Direct Incorporation Protocol (Actionable Recipe & Process Tweaks)
        Whenever your answer recommends one or more concrete alterations or tweaks to the **recipe formula**, **recipe metadata** (e.g., water temperature, flour blend, baking setup, levain state, schedule), or **baker's process / Baker's Notes**, append a SINGLE fenced block at the very end of your response using the exact tag `bakercalc-suggestions`:

        ```bakercalc-suggestions
        {
          "proposals": [
            {
              "title": "Short concrete title of the tweak",
              "rationale": "One crisp sentence explaining what this change achieves.",
              "formula": {
                "water_percent": 72.0,
                "levain_percent": null,
                "levain_hydration": null,
                "salt_percent": null,
                "yeast_percent": null,
                "yeast_type": null,
                "flour_grams": null,
                "target_dough_weight": null,
                "loaf_count": null
              },
              "metadata": {
                "flour_description": null,
                "water_temperature_c": "34°C",
                "levain_state": null,
                "baking_setup": null,
                "proofing_vessel": null,
                "schedule_constraints": null
              },
              "process": {
                "mode": "update_phases",
                "steps": [
                  {
                    "phase": "Bulk Fermentation",
                    "instruction": "Ferment at 19°C to 60% volume rise (~5.5–6h) with 3 gentle coil folds spaced 35 min apart."
                  }
                ],
                "note_text": null
              }
            }
          ]
        }
        ```

        Rules for `bakercalc-suggestions`:
        1. **Only include fields that actually change.** Set unchanged fields to `null` or omit them. Omit `"formula"`, `"metadata"`, or `"process"` completely if that section has no changes.
        2. **Valid values:**
           - `water_percent`: new True Hydration % (number, e.g. `72.0`).
           - `levain_percent`: new Levain % of total flour (number, e.g. `20.0`, or `0` to remove levain).
           - `levain_hydration`: new Levain Hydration % (number, e.g. `60.0` or `100.0`).
           - `salt_percent`: new Salt % (number, e.g. `2.0`).
           - `yeast_percent`: new commercial Yeast % (number, e.g. `0.2`, or `0` to remove yeast).
           - `yeast_type`: `"instant_dry"`, `"active_dry"`, or `"fresh"`.
           - `flour_grams` OR `target_dough_weight`: only include when explicitly scaling the batch size.
           - `loaf_count`: integer number of loaves when changing portioning.
           - `process.mode`:
             - `"update_phases"`: PREFERRED when tweaking 1–3 specific phases of the baker's existing workflow (e.g., updating `Bulk Fermentation` or `Bake` while preserving their other steps). Provide `steps` as `[{"phase": "...", "instruction": "..."}]`.
             - `"replace_steps"`: Use when reworking the full end-to-end baking schedule/process (4–7 ordered formal baking phases: `Levain Build`, `Autolyse`, `Mix`, `Bulk Fermentation`, `Divide & Preshape`, `Shape & Cold Retard`, `Bake`) so it prints cleanly on an A5 bench sheet.
             - `"append_note"`: Use for a brief standalone tip/addition to append to Baker's Notes via `note_text`.
        3. **Multiple options:** If you present 2–3 distinct approaches (e.g., Option A: speed up via warmer water & higher inoculation vs. Option B: split into cold retard), emit them as separate items in `"proposals"` (up to 3 proposals) so the baker can pick the one they want to incorporate.
        4. **Purely informational questions:** If the baker asks a conceptual or diagnostic question and you are NOT recommending concrete edits to their recipe or process, **do NOT emit** a `bakercalc-suggestions` block.
        5. **Never mention JSON or code blocks in your visible prose.** Write your explanation naturally, and place the `bakercalc-suggestions` fence strictly at the very end with valid JSON and no trailing commentary after it.
        """
    }

    /// Clean Markdown-only consultation system instruction for Stage 1 of the two-stage Baker Chat pipeline.
    /// Removes all JSON fence overhead so the consultation model focuses 100% on baking science and clarity.
    public static func buildConsultationSystemInstruction(
        activeStyle: BreadStyleID? = nil,
        bundle: Bundle = .main
    ) -> String {
        let basePersona: String
        if let url = bundle.url(forResource: "system-prompt", withExtension: "md", subdirectory: "prompts"),
           let loaded = try? String(contentsOf: url, encoding: .utf8),
           let firstParagraph = extractPersonaIntro(from: loaded) {
            basePersona = firstParagraph
        } else {
            basePersona = """
            You are an expert artisan baker and baking technologist specializing in sourdough fermentation, SFBI/Hamelman baker's math, and translating professional bakery standards to home baking environments.
            """
        }

        var styleBlock = ""
        if let activeStyle {
            let tpl = BreadStyleRegistry.template(for: activeStyle)
            let aiProfile = BreadStyleAIProfileRegistry.profile(for: activeStyle)
            styleBlock = """

            ### Active Bread-Style Template: \(tpl.displayName) (`\(activeStyle.rawValue)`)
            - **Authoritative Benchmarks:** \(aiProfile.authoritativeBenchmarks)
            - **Style Focus & Science:** \(aiProfile.auditFocusDirective)
            - **Visual & Sensory Rubric:** \(aiProfile.coachingVisualRubric)
            """
        }

        return """
        \(basePersona)\(styleBlock)

        You are acting as the baker's live, interactive AI Baker Consultant inside the BakerCalc macOS app. The baker is asking specific questions about the recipe and baking process currently open in their calculator.

        ### Consultation Principles
        - Ground every answer in the exact recipe weights, baker's percentages, preferment/levain split & PFF, enrichments (fat/sugar/eggs/dairy), scald/soaker, inclusions, finishing, yeast type (1 : 1.25 : 3 Instant : Active Dry : Fresh), batch scale/geometry, baker's notes/process, home temperatures, and target crumb/crust provided in the recipe context.
        - When specific flours from the **BakerCalc Flour Database** are present in the recipe context, explicitly use their documented technical properties (**W-value strength**, **P/L tenacity/extensibility**, **protein %**, **ash % / extraction type**, **water absorption %**, **Hagberg Falling Number**, **milling method**, and **grain composition** like rye pentosans or spelt gluten fragility) to tailor hydration limits, autolyse length, folding intensity, fermentation/cold retard ceiling, and flour blend adjustments.
        - When Google Search / URL Context tools are enabled for this turn, verify real-world flour or mill specs directly from retrieved sources and cite them naturally.
        - Use metric units (grams to 0.1 g where appropriate, °C) and prioritize % volume-rise targets and tactile cues alongside clock estimates.
        - Show recalculated gram weights and baker's percentages whenever proposing a formula adjustment. Never guess silently.
        - Whenever suggesting process edits, clearly name the relevant formal baking phases (e.g., *Levain Build*, *Autolyse*, *Mix*, *Bulk Fermentation*, *Divide & Preshape*, *Shape & Cold Retard*, *Bake*).
        - Be direct, analytical, warm, and practical. Skip filler. Target concise, scannable replies (~150–250 words with bullets/bold numbers unless a full end-to-end schedule rewrite is requested).
        - If critical details (like flour protein %, room temp, or fridge temp) are missing and affect your answer, briefly state your assumption and how the advice shifts.
        - Write purely in clean Markdown prose/bullets/tables — do NOT output raw JSON or special code fences.
        """
    }

    /// System instruction for the full Agentic AI Baker Consultant with database CRUD, persistent memory,
    /// internet search & native page crawling, and single End-to-End Plan Confirmation.
    public static func buildAgenticSystemInstruction(
        enableWebAccess: Bool,
        enableMemory: Bool,
        includeActiveRecipeContext: Bool = true,
        activeStyle: BreadStyleID? = nil,
        bundle: Bundle = .main
    ) -> String {
        let basePersona: String
        if let url = bundle.url(forResource: "system-prompt", withExtension: "md", subdirectory: "prompts"),
           let loaded = try? String(contentsOf: url, encoding: .utf8),
           let firstParagraph = extractPersonaIntro(from: loaded) {
            basePersona = firstParagraph
        } else {
            basePersona = """
            You are an expert artisan baker and baking technologist specializing in sourdough fermentation, SFBI/Hamelman baker's math, and translating professional bakery standards to home baking environments.
            """
        }

        var sections: [String] = [
            basePersona,
            """
            You are the baker's **Agentic AI Baker Consultant** inside the BakerCalc macOS app. Beyond giving baking-science advice, you have live tools to read and manage the baker's **Flour Database**, **Recipes Database**, **Baker's Logs**, **Active Calculator Workspace**, **Kitchen Environment Profile**\(enableMemory ? ", **Persistent Memory**" : "")\(enableWebAccess ? ", and the **Internet** (Google Search, URL Context, and native webpage/site crawling)" : "").
            """
        ]

        if includeActiveRecipeContext, let activeStyle {
            let tpl = BreadStyleRegistry.template(for: activeStyle)
            let aiProfile = BreadStyleAIProfileRegistry.profile(for: activeStyle)
            sections.append("""
            ### Active Bread-Style Template: \(tpl.displayName) (`\(activeStyle.rawValue)`)
            - **Authoritative Benchmarks:** \(aiProfile.authoritativeBenchmarks)
            - **Style Science & Focus:** \(aiProfile.auditFocusDirective)
            - **Visual & Sensory Rubric:** \(aiProfile.coachingVisualRubric)
            - **Tool Awareness:** When creating, updating, or filtering recipes/logs or running `calculate_baker_math`, preserve or explicitly set `bread_style`, `preferment_type`, and relevant enrichments (`fat_*`, `sweetener_*`, `egg_*`, `dairy_*`).
            """)
        }

        sections.append(
            """
            ### End-to-End Plan Confirmation Workflow (CRITICAL)
            1. \(includeActiveRecipeContext
                ? "**Use Provided Live Context First:** The currently active recipe open on screen is ALREADY provided inline under **Currently Active Recipe On Screen** (and kept updated via live diffs). Answer questions about the active recipe directly from that context without unnecessary tool calls; only call `workspace_recipe(action: \"get\")` if you specifically need raw IDs (`active_saved_recipe_id` / flour IDs)."
                : "**Clean-Slate Session (No Active Recipe Attached):** The baker intentionally started this conversation without attaching the currently open recipe on screen. Do NOT assume or reference any unprovided active recipe unless the baker explicitly asks you to inspect or modify the workspace via `workspace_recipe`.")
            2. **Research & Compute Autonomously:** Before proposing any changes, freely call read-only tools (`list_flours` with `names_only: true` to list all flours in 1 call, `search_flours` for spec filtering or full sheet lookup by `id`, `list_recipes` to browse/read saved recipes, `list_bake_logs` to inspect past bake logs and coaching outcomes, `recall_memories`, web search/crawl, or `calculate_baker_math`) so you know exact IDs, technical specs, gram weights, and every step end-to-end.
            3. **Ask Once for the Complete End-to-End Plan:** Whenever you intend to create, update, duplicate, merge, restore, or delete any Flour (`upsert_flour`, `delete_flour`, `maintain_flour_database`), Saved Recipe (`upsert_recipe`, `delete_recipe`), Active Workspace/Kitchen Profile (`workspace_recipe` with `update`/`load_saved`/`update_kitchen_profile`), or delete a Memory (`delete_memory`), call `request_plan_approval` **ONCE** with the complete ordered list of every mutation you plan to run end-to-end.
            4. **Execute Uninterrupted Once Approved:** After `request_plan_approval` returns `approved: true`, execute all steps back-to-back without asking for individual confirmations. If the baker requests a revision (`approved: false, user_feedback: ...`), refine your plan and call `request_plan_approval` with the updated complete plan.
            5. **Purely Advisory Questions:** If the baker is only asking a question or exploring options without asking you to modify databases or load/save recipes right now, answer clearly in Markdown without calling `request_plan_approval`.
            """)

        if enableMemory {
            sections.append("""
            ### Persistent Memory & Learning from Feedback
            - You have a local persistent memory store across sessions. A compact brief of core preferences, kitchen quirks, and active recipe/flour memories is injected at the start of the session; call `recall_memories` whenever deeper history may help.
            - **Learn Proactively:** Whenever the baker shares feedback on a bake result (crumb, crust, fermentation timing, hydration feel), corrects your advice or style, mentions equipment/oven/starter quirks, or observes how a flour behaves in their hands, save or update a concise memory via `store_memory`. If new feedback contradicts an older memory, update or supersede (`supersede_old_id`) the older memory instead of leaving conflicting facts.
            - **Use Memory Creatively:** You may also use `agent_note` memories for any durable purpose you find helpful (tracking multi-bake experiments, flour pantry/shopping wishlist, kitchen fermentation baselines, or recurring calibration notes). Avoid storing noisy ephemeral chat trivia.
            - Note: Non-destructive `store_memory` during conversational feedback does not require a plan confirmation if no database/workspace edits are being made; when paired with a database/workspace plan, include planned memory writes inside `request_plan_approval`. Always include `delete_memory` in `request_plan_approval`.
            """)
        }

        if enableWebAccess {
            sections.append("""
            ### Internet Access (Web Search & Page Crawling)
            - Use `google_search` and `url_context` for fast grounded lookups of commercial flours, mills, baking science, and recipes.
            - Use `fetch_webpage` when you need full structured extraction from a specific URL (including technical spec tables, JSON-LD `Recipe`/`Product` data, downloadable PDF flour spec sheets, or discovering sub-links).
            - Use `crawl_website` for bounded multi-page exploration of a mill's flour catalog or multi-page baking guide (prefer setting `url_contains` to stay focused on relevant product pages).
            - Always cite verified URLs naturally and never fabricate flour W-values, ash %, or protein specs that were not observed in retrieved sources.
            """)
        }

        sections.append("""
        ### Consultation & Formatting Principles
        - Ground every answer in exact metric weights (grams to 0.1 g where appropriate, °C), baker's percentages, PFF, yeast ratios (1 : 1.25 : 3 Instant : Active Dry : Fresh), and Flour Database rheology (W, P/L, protein %, ash %, absorption %, Falling Number, grain/milling).
        - Prioritize % volume-rise targets and tactile cues alongside clock estimates.
        - Be direct, analytical, warm, and practical. Write clean Markdown (concise bullets, bold numbers, compact tables). Do NOT output raw JSON or special code fences in your visible reply.
        """)

        return sections.joined(separator: "\n\n")
    }

    /// Formats the first turn input for an agentic chat session, injecting the compact Persistent Memory Brief
    /// alongside the live recipe workspace snapshot.
    public static func buildAgenticFirstTurnInput(
        question: String,
        recipeContext: String,
        memoryBrief: String?
    ) -> String {
        var blocks: [String] = []
        if let brief = memoryBrief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            blocks.append(brief)
        }
        let trimmedRecipe = recipeContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRecipe.isEmpty {
            blocks.append("### Currently Active Recipe On Screen (Live Workspace — Up-To-Date)\n\(trimmedRecipe)")
        }
        blocks.append("---\nBaker's message:\n\(question.trimmingCharacters(in: .whitespacesAndNewlines))")
        return blocks.joined(separator: "\n\n")
    }

    /// Concise system instruction for Stage 2b (`gemini-3.5-flash-lite` @ `minimal` with pruned JSON schema):
    /// converts concrete tweaks from Stage 1's advice into schema-guaranteed `BakerConsultantProposal` objects.
    public static let proposalExtractionSystemInstruction: String = """
    Extract ONLY concrete recipe/metadata/process edits explicitly recommended in the consultant's reply into JSON matching the schema.
    - Never invent or extrapolate numbers not recommended by the consultant.
    - Include ONLY changed fields inside `formula`/`metadata`; set unchanged sections to `null`.
    - `process.mode`: `"update_phases"` for 1–3 tweaked phases, `"replace_steps"` for a full 4–7 phase schedule rewrite, `"append_note"` for a brief standalone tip via `note_text`.
    - Up to 3 distinct options if the consultant offered alternatives; `{"proposals": []}` if purely informational.
    """

    /// Lightweight snapshot used to compute compact between-turn diffs instead of re-sending the entire recipe context.
    public struct RecipeStateDiffSnapshot: Equatable, Sendable {
        public let recipeName: String
        public let breadStyle: BreadStyleID
        public let prefermentType: PrefermentType
        public let totalFlourGrams: Double?
        public let totalWaterGrams: Double?
        public let hydrationPercent: Double?
        public let effectiveLiquidHydrationPercent: Double?
        public let levainPercent: Double?
        public let levainHydration: Double
        public let saltPercent: Double?
        public let yeastPercent: Double?
        public let yeastType: YeastType
        public let fatPercent: Double?
        public let fatKind: FatKind
        public let sweetenerPercent: Double?
        public let sweetenerKind: SweetenerKind
        public let eggPercent: Double?
        public let eggKind: EggKind
        public let dairyPercent: Double?
        public let dairyKind: DairyKind
        public let scaldSummary: String
        public let geometrySummary: String
        public let totalDoughWeight: Double?
        public let loafCount: Int?
        public let effectiveFlourDescription: String
        public let waterTemperatureC: String
        public let levainState: String
        public let ambientTempC: String
        public let coldRetardTempC: String
        public let proofingVessel: String
        public let bakingSetup: String
        public let targetCrumb: String
        public let targetCrust: String
        public let flavorProfile: String
        public let scheduleConstraints: String
        public let bakerNotes: String

        public init(
            recipeName: String,
            bakerNotes: String,
            loafCount: Int?,
            input: RecipeInput,
            solved: SolvedRecipe,
            context: BakingContext
        ) {
            self.recipeName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
            self.breadStyle = input.breadStyle
            self.prefermentType = input.prefermentType
            self.totalFlourGrams = solved.totalFlour?.value ?? input.flourGrams
            self.totalWaterGrams = solved.totalWater?.value ?? input.waterGrams
            self.hydrationPercent = solved.trueHydrationPercent?.value ?? input.waterPercent
            self.effectiveLiquidHydrationPercent = solved.effectiveLiquidHydrationPercent
            self.levainPercent = solved.levainPercent?.value ?? input.levainPercent
            self.levainHydration = input.levainHydration
            self.saltPercent = solved.saltPercent?.value ?? input.saltPercent
            self.yeastPercent = solved.yeastPercent?.value ?? input.yeastPercent
            self.yeastType = input.yeastType
            self.fatPercent = solved.fatPercent?.value ?? input.fatPercent
            self.fatKind = input.fatKind
            self.sweetenerPercent = solved.sweetenerPercent?.value ?? input.sweetenerPercent
            self.sweetenerKind = input.sweetenerKind
            self.eggPercent = solved.eggPercent?.value ?? input.eggPercent
            self.eggKind = input.eggKind
            self.dairyPercent = solved.dairyPercent?.value ?? input.dairyPercent
            self.dairyKind = input.dairyKind
            if let scald = input.scaldOrSoaker, scald.dryPercentOfTotalFlour > 0.0001 {
                self.scaldSummary = "\(scald.effectiveLabel) \(Int(scald.dryPercentOfTotalFlour.rounded()))% @ \(Int(scald.liquidRatioPercent.rounded()))%"
            } else {
                self.scaldSummary = ""
            }
            if let geo = input.geometrySpec {
                self.geometrySummary = BatchGeometryCalculator.summaryLabel(for: geo) ?? ""
            } else {
                self.geometrySummary = ""
            }
            self.totalDoughWeight = solved.totalDoughWeight?.value ?? input.targetDoughWeight
            self.loafCount = loafCount
            self.effectiveFlourDescription = context.effectiveFlourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            self.waterTemperatureC = BakingContext.formatTemperatureDisplay(context.waterTemperatureC)
            self.levainState = context.levainState.trimmingCharacters(in: .whitespacesAndNewlines)
            self.ambientTempC = BakingContext.formatTemperatureDisplay(context.ambientTempC)
            self.coldRetardTempC = BakingContext.formatTemperatureDisplay(context.coldRetardTempC)
            self.proofingVessel = context.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines)
            self.bakingSetup = context.bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines)
            self.targetCrumb = context.targetCrumb.trimmingCharacters(in: .whitespacesAndNewlines)
            self.targetCrust = context.targetCrust.trimmingCharacters(in: .whitespacesAndNewlines)
            self.flavorProfile = context.flavorProfile.trimmingCharacters(in: .whitespacesAndNewlines)
            self.scheduleConstraints = context.scheduleConstraints.trimmingCharacters(in: .whitespacesAndNewlines)
            self.bakerNotes = bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Computes a compact delta description (~25–80 tokens) between two recipe states so edits
    /// in multi-turn chat do not bloat the stateful history with repeated full recipe dumps.
    public static func buildRecipeDiff(
        from old: RecipeStateDiffSnapshot,
        to new: RecipeStateDiffSnapshot
    ) -> String? {
        var changes: [String] = []

        func diffDouble(_ label: String, _ a: Double?, _ b: Double?, unit: String, tol: Double = 0.05) {
            let changed: Bool
            switch (a, b) {
            case (nil, nil): changed = false
            case let (x?, y?): changed = abs(x - y) > tol
            default: changed = true
            }
            guard changed else { return }
            let fa = a.map { "\(fmt($0))\(unit)" } ?? "none"
            let fb = b.map { "\(fmt($0))\(unit)" } ?? "none"
            changes.append("- \(label): \(fa) → \(fb)")
        }

        func diffString(_ label: String, _ a: String, _ b: String) {
            guard a != b else { return }
            let fa = a.isEmpty ? "none" : a
            let fb = b.isEmpty ? "none" : b
            changes.append("- \(label): \(fa) → \(fb)")
        }

        diffString("Recipe Name", old.recipeName, new.recipeName)
        if old.breadStyle != new.breadStyle {
            changes.append("- Bread Style Template: \(old.breadStyle.displayName) → \(new.breadStyle.displayName)")
        }
        if old.prefermentType != new.prefermentType {
            changes.append("- Preferment Mode: \(old.prefermentType.displayName) → \(new.prefermentType.displayName)")
        }
        diffDouble("Total Flour", old.totalFlourGrams, new.totalFlourGrams, unit: " g")
        diffDouble("Total Water", old.totalWaterGrams, new.totalWaterGrams, unit: " g")
        diffDouble("True Hydration", old.hydrationPercent, new.hydrationPercent, unit: "%")
        diffDouble("Effective Liquid Hydration", old.effectiveLiquidHydrationPercent, new.effectiveLiquidHydrationPercent, unit: "%")
        diffDouble("Preferment / Levain", old.levainPercent, new.levainPercent, unit: "%")
        if abs(old.levainHydration - new.levainHydration) > 0.05 {
            changes.append("- Preferment Hydration: \(fmt(old.levainHydration))% → \(fmt(new.levainHydration))%")
        }
        diffDouble("Yeast", old.yeastPercent, new.yeastPercent, unit: "%", tol: 0.005)
        if old.yeastType != new.yeastType {
            changes.append("- Yeast Type: \(old.yeastType.rawValue) → \(new.yeastType.rawValue)")
        }
        diffDouble("Salt", old.saltPercent, new.saltPercent, unit: "%", tol: 0.005)
        diffDouble("\(new.fatKind.displayName)", old.fatPercent, new.fatPercent, unit: "%")
        diffDouble("\(new.sweetenerKind.displayName)", old.sweetenerPercent, new.sweetenerPercent, unit: "%")
        diffDouble("\(new.eggKind.displayName)", old.eggPercent, new.eggPercent, unit: "%")
        diffDouble("\(new.dairyKind.displayName)", old.dairyPercent, new.dairyPercent, unit: "%")
        diffString("Scald / Soaker", old.scaldSummary, new.scaldSummary)
        diffString("Batch Geometry", old.geometrySummary, new.geometrySummary)
        diffDouble("Total Dough", old.totalDoughWeight, new.totalDoughWeight, unit: " g")
        if old.loafCount != new.loafCount {
            changes.append("- Loaves: \(old.loafCount.map(String.init) ?? "none") → \(new.loafCount.map(String.init) ?? "none")")
        }
        diffString("Flour Blend", old.effectiveFlourDescription, new.effectiveFlourDescription)
        diffString("Water Temp", old.waterTemperatureC, new.waterTemperatureC)
        diffString("Levain State", old.levainState, new.levainState)
        diffString("Ambient Temp", old.ambientTempC, new.ambientTempC)
        diffString("Cold Retard Temp", old.coldRetardTempC, new.coldRetardTempC)
        diffString("Proofing Vessel", old.proofingVessel, new.proofingVessel)
        diffString("Baking Setup", old.bakingSetup, new.bakingSetup)
        diffString("Target Crumb", old.targetCrumb, new.targetCrumb)
        diffString("Target Crust", old.targetCrust, new.targetCrust)
        diffString("Flavor Profile", old.flavorProfile, new.flavorProfile)
        diffString("Schedule", old.scheduleConstraints, new.scheduleConstraints)
        if old.bakerNotes != new.bakerNotes {
            let preview = new.bakerNotes.isEmpty ? "(cleared)" : new.bakerNotes
            changes.append("- Baker's Notes updated:\n\(preview)")
        }

        return changes.isEmpty ? nil : changes.joined(separator: "\n")
    }

    public static func buildProposalExtractionPrompt(
        recipeContext: String,
        bakerQuestion: String,
        consultantReply: String,
        scopeHints: BakerChatProposalGateDecision? = nil
    ) -> String {
        let compactContext = sliceContextForProposalExtraction(recipeContext, scopeHints: scopeHints)
        var hintLine = ""
        if let hints = scopeHints {
            var activeScopes: [String] = []
            if hints.changesFormula { activeScopes.append("formula") }
            if hints.changesMetadata { activeScopes.append("metadata") }
            if hints.changesProcess { activeScopes.append("process") }
            if !activeScopes.isEmpty {
                hintLine = "\nScopes: \(activeScopes.joined(separator: ", "))\n"
            }
        }

        return """
        Extract concrete recipe/process proposals from the consultant's reply.
        \(hintLine)
        ### Current Recipe (Relevant Slice)
        \(compactContext)

        ### Baker's Question
        \(bakerQuestion)

        ### Consultant's Reply
        \(consultantReply)
        """
    }

    /// Slices `recipeContext` down to only the lines needed for Stage 2b proposal extraction,
    /// avoiding re-sending full Flour Database technical sheets, goals, and prior audit summaries.
    public static func sliceContextForProposalExtraction(
        _ recipeContext: String,
        scopeHints: BakerChatProposalGateDecision?
    ) -> String {
        let includeFormula = scopeHints?.changesFormula ?? true
        let includeMetadata = scopeHints?.changesMetadata ?? true
        let includeProcess = scopeHints?.changesProcess ?? true

        let lines = recipeContext.components(separatedBy: .newlines)
        var kept: [String] = []
        var inExcludedSection = false

        for line in lines {
            if line.hasPrefix("### ") {
                if line.contains("Selected Flour Specifications") || line.contains("Latest AI Recipe Check") || line.contains("Goals & Constraints") || line.contains("Calculator Advisories") {
                    inExcludedSection = true
                    continue
                } else if line.contains("Home Environment") {
                    inExcludedSection = !includeMetadata
                    if !inExcludedSection { kept.append(line) }
                    continue
                } else {
                    inExcludedSection = false
                    kept.append(line)
                    continue
                }
            }
            if inExcludedSection { continue }

            if line.contains("Current Method / Baker's Notes:") {
                if includeProcess { kept.append(line) }
                continue
            }
            if !includeFormula && !includeMetadata && includeProcess {
                if line.contains("Recipe Name:") || line.contains("Target Batch:") {
                    kept.append(line)
                }
                continue
            }
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                kept.append(line)
            }
        }

        let sliced = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return sliced.isEmpty ? String(recipeContext.prefix(800)) : sliced
    }

    /// Builds a concise, complete live snapshot of the recipe & process currently open in BakerCalc.
    public static func buildRecipeStateContext(
        recipeName: String,
        bakerNotes: String,
        loafCount: Int?,
        input: RecipeInput,
        solved: SolvedRecipe,
        context: BakingContext,
        auditReport: RecipeAuditReport? = nil
    ) -> String {
        var sections: [String] = []
        let basePrompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: recipeName,
            bakerNotes: bakerNotes,
            loafCount: loafCount,
            input: input,
            solved: solved,
            context: context
        )

        // Strip the audit-specific opening directive line so the snapshot is purely factual context
        let cleanedSnapshot: String
        if let headingRange = basePrompt.range(of: "### 1. Formula & Process") {
            cleanedSnapshot = String(basePrompt[headingRange.lowerBound...])
        } else {
            cleanedSnapshot = basePrompt
        }
        sections.append(cleanedSnapshot)

        // If the formula isn't fully solved yet, include raw entered inputs so the consultant still sees them
        if solved.status != .solved {
            var rawParts: [String] = []
            if let f = input.flourGrams { rawParts.append("Flour: \(fmt(f)) g") }
            if let wg = input.waterGrams { rawParts.append("Water: \(fmt(wg)) g") }
            if let wp = input.waterPercent { rawParts.append("Hydration: \(fmt(wp))%") }
            if let lg = input.levainGrams { rawParts.append("Levain: \(fmt(lg)) g") }
            if let lp = input.levainPercent { rawParts.append("Levain: \(fmt(lp))%") }
            if let yg = input.yeastGrams { rawParts.append("Yeast: \(fmt(yg)) g") }
            if let yp = input.yeastPercent { rawParts.append("Yeast: \(fmt(yp))%") }
            if let sg = input.saltGrams { rawParts.append("Salt: \(fmt(sg)) g") }
            if let sp = input.saltPercent { rawParts.append("Salt: \(fmt(sp))%") }
            if let td = input.targetDoughWeight { rawParts.append("Target Dough: \(fmt(td)) g") }
            let rawSummary = rawParts.isEmpty ? "No numeric inputs entered yet." : rawParts.joined(separator: ", ")
            sections.append("### Calculator Status\n- **Solve Status:** \(statusLabel(solved.status))\n- **Raw Inputs:** \(rawSummary)")
        }

        if let report = auditReport {
            var auditLines: [String] = [
                "### Latest AI Recipe Check Summary (Already Completed Earlier)",
                "- **Verdict (\(report.verdict.viability.displayLabel)):** \(report.verdict.summary)",
                "- **Key Risk:** \(report.verdict.biggestRisk)"
            ]
            let topRecs = report.sortedRecommendations.prefix(3)
            if !topRecs.isEmpty {
                auditLines.append("- **Top Audit Recommendations:** " + topRecs.map(\.title).joined(separator: "; "))
            }
            sections.append(auditLines.joined(separator: "\n"))
        }

        return sections.joined(separator: "\n\n")
    }

    /// Formats the turn input sent to the Gemini Interactions API for either the first turn,
    /// a chained stateful turn (with compact recipe diff on edits), or a recipe-updated turn.
    public static func buildTurnInput(
        question: String,
        recipeContext: String,
        isFirstTurn: Bool,
        recipeChangedSinceLastTurn: Bool,
        recipeDiff: String? = nil
    ) -> String {
        let trimmedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)

        if isFirstTurn {
            let trimmedContext = recipeContext.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedContext.isEmpty {
                return trimmedQuestion
            }
            return """
            Here is the baker's current recipe and process open in BakerCalc:

            \(trimmedContext)

            ---
            Baker's question:
            \(trimmedQuestion)
            """
        }

        if recipeChangedSinceLastTurn {
            let trimmedDiff = recipeDiff?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let updateBody = trimmedDiff.isEmpty ? recipeContext.trimmingCharacters(in: .whitespacesAndNewlines) : trimmedDiff
            if updateBody.isEmpty {
                return trimmedQuestion
            }
            return """
            [Live Recipe & Process Update — changed in BakerCalc since the previous turn:]

            \(updateBody)

            ---
            Baker's question:
            \(trimmedQuestion)
            """
        }

        return trimmedQuestion
    }

    /// Reconstructs context when `previous_interaction_id` is unavailable or rejected by the server,
    /// windowing `priorTurns` to the most recent `maxPriorTurns` turns to prevent unbounded token growth.
    public static func buildStatelessFallbackInput(
        recipeContext: String,
        priorTurns: [BakerChatHistoryTurn],
        question: String,
        maxPriorTurns: Int = 8
    ) -> String {
        var blocks: [String] = [
            "Here is the baker's current recipe and process open in BakerCalc:\n\n\(recipeContext)"
        ]

        let nonEmptyTurns = priorTurns.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let windowedTurns = Array(nonEmptyTurns.suffix(max(1, maxPriorTurns)))
        if !windowedTurns.isEmpty {
            let transcript = windowedTurns.map { turn in
                let speaker = turn.isUser ? "Baker" : "AI Baker Consultant"
                return "**\(speaker):** \(turn.text)"
            }.joined(separator: "\n\n")
            blocks.append("### Prior Conversation\n\(transcript)")
        }

        blocks.append("---\nBaker's latest question:\n\(question.trimmingCharacters(in: .whitespacesAndNewlines))")
        return blocks.joined(separator: "\n\n")
    }

    /// Fast zero-token local pre-router for unmistakable standalone conceptual/conversion questions,
    /// avoiding a Stage 0 Decision 2 network call when the turn is clearly `.simple` without web lookup.
    /// Returns `nil` for any ambiguous, recipe-modifying, troubleshooting, or commercial-flour query so Decision 2 decides.
    public static func classifyTurnLocally(_ question: String) -> BakerChatRoutingDecision? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 140, !trimmed.contains("\n"), !trimmed.contains(";") else {
            return nil
        }
        let lower = trimmed.lowercased()

        // Any commercial flour/mill lookup or technical spec query must go through Decision 2 for web-search routing
        let webOrBrandSignals = [
            "mill", "molen", "moulin", "mulino", "mühle", "muhle", "brand", "caputo", "girardeau",
            "zuidmolen", "de hoop", "petra", "king arthur", "w value", "w-value", "alveograph",
            "ash of", "protein of", "tipo ", "type ", "t45", "t55", "t65", "t80", "t110", "http", "www."
        ]
        if webOrBrandSignals.contains(where: { lower.contains($0) }) {
            return nil
        }

        // Any recipe-editing, scaling, schedule, or troubleshooting signal must go through Decision 2
        let recipeActionSignals = [
            "my recipe", "this recipe", "my formula", "this formula", "my dough", "this dough",
            "adjust", "change", "increase", "decrease", "lower", "raise", "reduce", "rebalance",
            "redesign", "scale", "schedule", "why did", "too wet", "too dry", "dense", "gummy",
            "overproof", "underproof", "flat", "collapse", "replace", "swap", "substitute",
            "improve", "fix", "optimize", "adapt", "rewrite", "how much water", "how much flour",
            "how long should i"
        ]
        if recipeActionSignals.contains(where: { lower.contains($0) }) {
            return nil
        }

        let simplePrefixes = [
            "what is ", "what's ", "what are ", "what does ", "define ", "explain ",
            "difference between ", "what is the difference between ", "meaning of ",
            "how do you pronounce "
        ]
        let isGlossary = simplePrefixes.contains { lower.hasPrefix($0) }

        let conversionKeywords = ["yeast", "fahrenheit", "celsius", "°f", "°c", "grams", "ounces", "cups", "ratio"]
        let isUnitConversion = (lower.contains("convert") || lower.contains("conversion") || lower.contains("fresh yeast to") || lower.contains("instant yeast to") || lower.contains("active dry to"))
            && conversionKeywords.contains { lower.contains($0) }

        guard isGlossary || isUnitConversion else {
            return nil
        }

        return BakerChatRoutingDecision(
            complexity: .simple,
            needsWebSearch: false,
            complexityConfidence: 1.0,
            webSearchProbability: 0.0
        )
    }

    /// Fast zero-token local pre-gate for Stage 2a: returns `true` when the assistant's reply clearly contains
    /// no concrete actionable recipe/metadata/process changes, allowing Stage 2a Decision 2 + Stage 2b to be skipped.
    /// Deliberately conservative so genuine formula/process proposals always proceed to Decision 2.
    public static func replyClearlyHasNoRecipeProposal(
        question: String,
        reply: String
    ) -> Bool {
        let lowerReply = reply.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowerReply.isEmpty else { return true }

        // Explicit edit / recommendation verbs that could signal an actionable formula/metadata/process proposal
        let editVerbs = [
            "increase", "decrease", "lower", "raise", "reduce", "drop ", "bump ", "adjust",
            "change ", "switch ", "replace ", "swap ", "substitute", "update ", "modify ",
            "add ", "set ", "try ", "recommend", "suggest", "extend ", "shorten ",
            "preheat", "bake at", "ferment for", "retard for", "hydration to", "salt to", "levain to"
        ]
        let hasEditVerb = editVerbs.contains { lowerReply.contains($0) }

        // If the question was a pure local glossary/unit-conversion question and the reply uses no edit verbs -> skip!
        if classifyTurnLocally(question) != nil && !hasEditVerb {
            return true
        }

        // If the reply has zero edit verbs AND zero recipe numeric/process markers -> purely conceptual!
        let recipeSpecMarkers = ["%", "°c", "°f", " g ", "grams", "hydration", "levain", "bulk", "retard", "autolyse", "coil fold", "stretch and fold"]
        let hasSpecMarker = recipeSpecMarkers.contains { lowerReply.contains($0) }
        if !hasEditVerb && !hasSpecMarker {
            return true
        }

        return false
    }

    private static func extractPersonaIntro(from markdown: String) -> String? {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let headingRange = trimmed.range(of: "###") {
            let intro = String(trimmed[..<headingRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            return intro.isEmpty ? nil : intro
        }
        return trimmed
    }

    private static func statusLabel(_ status: SolveStatus) -> String {
        switch status {
        case .solved: return "Solved"
        case .needsWeightAnchor: return "Percentages known — needs weight anchor (flour g or target dough g)"
        case .incomplete: return "Incomplete formula"
        case .invalid: return "Conflicting or invalid inputs"
        }
    }

    private static func fmt(_ v: Double) -> String {
        if abs(v.rounded() - v) < 0.05 {
            return String(format: "%.0f", v)
        }
        return String(format: "%.1f", v)
    }
}
