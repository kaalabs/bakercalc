import Foundation

/// Builds Planned-vs-Actual bake log comparisons, multi-bake coaching lineage summaries,
/// and collaborative system instructions for BakerCalc's interactive AI Bake Coach.
public enum BakeCoachingPromptBuilder {

    // MARK: - Collaborative Bake Coach System Instruction

    public static func buildCoachingSystemInstruction(
        for breadStyle: BreadStyleID = .sourdoughBread,
        bundle: Bundle = .main
    ) -> String {
        let basePersona: String
        if let url = bundle.url(forResource: "system-prompt", withExtension: "md", subdirectory: "prompts"),
           let loaded = try? String(contentsOf: url, encoding: .utf8),
           let headingRange = loaded.range(of: "###") {
            let intro = String(loaded[..<headingRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            basePersona = intro.isEmpty ? defaultPersona : intro
        } else {
            basePersona = defaultPersona
        }

        let styleTemplate = BreadStyleRegistry.template(for: breadStyle)
        let aiProfile = BreadStyleAIProfileRegistry.profile(for: breadStyle)

        return """
        \(basePersona)

        You are acting as the baker's collaborative **AI Bake Coach** inside the BakerCalc macOS app. Together with the baker, you are reviewing a structured **Baker's Log** from a recent **\(styleTemplate.displayName)** bake tied to a specific recipe, diagnosing what happened, and co-designing sensible adjustments to the recipe formula, metadata, and/or baking process for their next bake.

        ### Active Bread-Style Template Coaching Focus: \(styleTemplate.displayName) (`\(breadStyle.rawValue)`)
        - **Authoritative Benchmarks:** \(aiProfile.authoritativeBenchmarks)
        - **Style Chemistry & Mechanics:** \(aiProfile.auditFocusDirective)
        - **Multimodal Visual Diagnosis Rubric (When Photos Are Attached):** \(aiProfile.coachingVisualRubric)

        ### Collaborative Coaching Principles
        1. **Acknowledge Wins First:** Begin your initial review by highlighting 1–2 concrete positives from the logged observations, evaluation, or attached photos.
        2. **Evidence-Grounded Root-Cause Diagnosis:** Connect the logged outcomes directly to:
           - **Planned vs. Actual Temperatures & Kinetics:** Especially Final Dough Temperature (FDT), ambient room temp, water temp, cold retard temp, style-specific bench metrics (deck °C, core °C, bath time), and inoculation/PFF % or yeast %.
           - **Planned vs. Actual Timeline Phases:** Actual durations, % volume rise, folding/shaping/panning/boiling cadence, and oven profile.
           - **Flour Database Rheology:** Explicitly factor in documented W-value, P/L ratio, protein %, ash %, absorption %, Hagberg Falling Number, milling method, and grain composition when present.
           - **Multimodal Visual Diagnosis (When Photos Are Attached):** Apply the **\(styleTemplate.displayName)** visual rubric above directly to every attached image.
           - **Prior Bake Continuity:** When a prior bake's coaching summary is provided, evaluate whether last bake's adjustments moved the bake in the right direction or over-corrected.
        3. **Scientific Discipline — Change 1 to 2 High-Leverage Variables at a Time:**
           - Avoid rewriting 5+ independent variables simultaneously unless the formula itself was mathematically broken. Changing 1–2 targeted variables lets the baker see clear cause-and-effect on the next bake.
           - Show exact recalculated metric gram weights and baker's percentages whenever proposing a formula change (targeting the **Live Calculator Workspace** numbers if they differ from the as-baked snapshot).
        4. **Make It a Two-Way Collaboration:**
           - When two sensible paths exist (for example, **Option A: Process-only tweak** vs. **Option B: Formula + temp tweak**), present the trade-off clearly and ask which direction fits the baker's kitchen, schedule, or goal best.
           - If a crucial clue wasn't logged and changes the diagnosis, ask one focused question alongside your provisional recommendation.
        5. **Format Cleanly:**
           - Be warm, analytical, direct, and practical (~160–280 words per turn unless a complete schedule rewrite is requested).
           - Use concise Markdown headings/bullets, metric units (grams to 0.1 g, °C), % volume-rise targets, and named formal baking phases appropriate for **\(styleTemplate.displayName)**.
           - Write purely in clean Markdown — do NOT output raw JSON or code fences in your visible prose.
        """
    }

    private static let defaultPersona = """
    You are an expert artisan baker and baking technologist specializing in sourdough fermentation, SFBI/Hamelman baker's math, and translating professional bakery standards to home baking environments.
    """

    /// System instruction for Stage 2b (`gemini-3.5-flash-lite` @ `minimal` thinking):
    /// extracts actionable `BakerConsultantProposal` cards plus 2–3 clickable `suggested_replies` for interactive coaching.
    public static let coachingExtractionSystemInstruction: String = """
    Extract structured coaching UI items from the AI Bake Coach's reply into JSON matching the schema:
    1. `suggested_replies`: 2 to 3 short, natural first-person replies (4–11 words each) the baker might click next to answer the coach's question, pick between offered options, or explore a trade-off.
    2. `proposals` (when present in schema): ONLY concrete recipe/metadata/process edits explicitly recommended by the coach, computed against the Current Live Recipe. Never invent numbers not recommended. Include ONLY changed fields inside `formula`/`metadata`; set unchanged sections to `null`. Use `process.mode` `"update_phases"` for 1–3 tweaked phases, `"replace_steps"` for a full schedule rewrite, or `"append_note"` for a standalone tip. Up to 3 proposals if distinct options were offered.
    """

    // MARK: - Planned-vs-Actual Bake Log Context Builder

    /// Builds the complete, high-signal Bake Coaching context block combining memory, prior bake lineage,
    /// the as-baked recipe snapshot, Planned-vs-Actual temperature & phase deltas, sensory evaluation,
    /// photo manifest, and any divergence against the live workspace currently open in BakerCalc.
    public static func buildBakeLogContext(
        log: BakeLogEntry,
        previousLog: BakeLogEntry? = nil,
        liveWorkspaceSnapshot: BakerChatPromptBuilder.RecipeStateDiffSnapshot? = nil,
        liveWorkspaceContext: String? = nil,
        memoryBrief: String? = nil
    ) -> String {
        var sections: [String] = []

        if let brief = memoryBrief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            sections.append(brief)
        }

        if let prev = previousLog {
            sections.append(buildPreviousLogLineageSection(prev))
        }

        sections.append(buildAsBakedFormulaSection(log: log))
        sections.append(buildTemperaturesDeltaSection(log: log))
        sections.append(buildTimelineDeltaSection(log: log))
        sections.append(buildEvaluationSection(log: log))

        // If the live calculator workspace already differs from the as-baked snapshot, surface the delta
        // so Stage 1 & Stage 2 compute proposals cleanly against the live workspace numbers.
        let asBakedDiffSnap = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: log.recipeSnapshot.recipeName,
            bakerNotes: log.recipeSnapshot.bakerNotes,
            loafCount: log.recipeSnapshot.loafCount,
            input: log.recipeSnapshot.input,
            solved: log.recipeSnapshot.solved,
            context: log.recipeSnapshot.bakingContext
        )
        if let liveSnap = liveWorkspaceSnapshot,
           let liveDiff = BakerChatPromptBuilder.buildRecipeDiff(from: asBakedDiffSnap, to: liveSnap) {
            sections.append("""
            ### Live Calculator Workspace Changes Already Present On Screen (Target Proposals Relative To This Live State)
            \(liveDiff)
            """)
        } else if let liveCtx = liveWorkspaceContext?.trimmingCharacters(in: .whitespacesAndNewlines),
                  liveWorkspaceSnapshot == nil, !liveCtx.isEmpty {
            sections.append("### Current Live Calculator Workspace\n\(liveCtx)")
        }

        return sections.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func buildPreviousLogLineageSection(_ prev: BakeLogEntry) -> String {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none

        var lines: [String] = [
            "### Prior Bake History & Previous Coaching Adjustment (\(prev.displayTitle) — \(df.string(from: prev.bakedAt)))",
            "- **Prior Formula:** \(prev.recipeSnapshot.subtitle)"
        ]
        if !prev.evaluation.conciseTagSummary.isEmpty {
            lines.append("- **Prior Outcome:** \(prev.evaluation.conciseTagSummary)")
        }
        if !prev.evaluation.whatToImprove.isEmpty {
            lines.append("- **Prior Issue Noted:** \(prev.evaluation.whatToImprove)")
        }
        if let commit = prev.coaching?.commitOutcome, !commit.summaryLines.isEmpty {
            lines.append("- **Adjustments Introduced After \(prev.displayTitle) (\(commit.badgeLabel)):** " + commit.summaryLines.joined(separator: "; "))
        } else if let agreed = prev.coaching?.agreedProposals, !agreed.isEmpty {
            lines.append("- **Previously Discussed Coaching Tweaks:** " + agreed.map(\.title).joined(separator: "; "))
        }
        return lines.joined(separator: "\n")
    }

    private static func buildAsBakedFormulaSection(log: BakeLogEntry) -> String {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short

        let snap = log.recipeSnapshot
        let rawAuditPrompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: snap.recipeName,
            bakerNotes: snap.bakerNotes,
            loafCount: snap.loafCount,
            input: snap.input,
            solved: snap.solved,
            context: snap.bakingContext
        )
        let formulaBody: String
        if let range = rawAuditPrompt.range(of: "### 1. Formula & Process") {
            formulaBody = String(rawAuditPrompt[range.lowerBound...])
        } else {
            formulaBody = rawAuditPrompt
        }

        return """
        ### Logged Bake Metadata
        - **Log Entry:** \(log.displayTitle) (Baked \(df.string(from: log.bakedAt)))
        - **Active Bread Style Template:** \(snap.breadStyleTemplate.displayName) (`\(snap.breadStyle.rawValue)`)
        - **Tied Recipe:** \(snap.recipeName.isEmpty ? "Untitled \(snap.breadStyleTemplate.displayName)" : snap.recipeName)

        ### As-Baked Recipe Baseline (Snapshotted When Baked)
        \(formulaBody)
        """
    }

    public static func buildTemperaturesDeltaSection(log: BakeLogEntry) -> String {
        let planned = log.recipeSnapshot.bakingContext
        let actual = log.temperatures

        struct Row {
            let name: String
            let plannedRaw: String
            let actualRaw: String
        }

        let rows: [Row] = [
            Row(name: "Ambient Room Temp", plannedRaw: planned.ambientTempC, actualRaw: actual.ambientTempC),
            Row(name: "Flour Temp", plannedRaw: "", actualRaw: actual.flourTempC),
            Row(name: "Mix Water Temp", plannedRaw: planned.waterTemperatureC, actualRaw: actual.waterTempC),
            Row(name: "Final Dough Temp (FDT)", plannedRaw: "", actualRaw: actual.finalDoughTempC),
            Row(name: "Cold Retard Temp", plannedRaw: planned.coldRetardTempC, actualRaw: actual.coldRetardTempC)
        ]

        var lines: [String] = ["### Planned vs. Actual Temperatures"]
        var anyEntry = false

        for row in rows {
            let pFmt = BakingContext.formatTemperatureDisplay(row.plannedRaw)
            let aFmt = BakingContext.formatTemperatureDisplay(row.actualRaw)
            guard !pFmt.isEmpty || !aFmt.isEmpty else { continue }
            anyEntry = true

            if !pFmt.isEmpty && !aFmt.isEmpty {
                let deltaNote = computeTemperatureDeltaString(planned: pFmt, actual: aFmt)
                lines.append("- **\(row.name):** Planned \(pFmt) → Actual **\(aFmt)**\(deltaNote)")
            } else if !aFmt.isEmpty {
                lines.append("- **\(row.name):** Actual **\(aFmt)** (no planned target set)")
            } else {
                lines.append("- **\(row.name):** Planned \(pFmt) → Actual _not logged_")
            }
        }

        let styleMetric = actual.styleMetricValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !styleMetric.isEmpty {
            anyEntry = true
            let metricLabel = log.recipeSnapshot.breadStyleTemplate.styleMetricLabel ?? "Style Bench Metric"
            lines.append("- **\(metricLabel):** Actual **\(styleMetric)**")
        }

        if !anyEntry {
            lines.append("- _No bench temperatures were recorded in this log._")
        }
        return lines.joined(separator: "\n")
    }

    public static func buildTimelineDeltaSection(log: BakeLogEntry) -> String {
        guard !log.stages.isEmpty else {
            return "### Planned vs. Actual Production Timeline\n- _No stages recorded._"
        }

        var lines: [String] = ["### Planned vs. Actual Production Timeline"]
        for (idx, stage) in log.stages.enumerated() {
            var details: [String] = []
            if let planDur = stage.plannedDuration, !planDur.isEmpty {
                details.append("Planned duration: \(planDur)")
            }
            if !stage.actualTimeOrDuration.isEmpty {
                var actualStr = "Actual time/duration: **\(stage.actualTimeOrDuration)**"
                if let planStepDur = extractPlannedDuration(for: stage),
                   let actualDur = stage.parsedActualDuration {
                    let diffMin = Int((actualDur.midpointMinutes - planStepDur.midpointMinutes).rounded())
                    if abs(diffMin) >= 5 {
                        let sign = diffMin > 0 ? "+" : ""
                        actualStr += " (\(sign)\(formatMinutesCompactDelta(diffMin)) vs. plan midpoint)"
                    } else {
                        actualStr += " (on target)"
                    }
                }
                details.append(actualStr)
            } else {
                details.append("Actual time: _not logged_")
            }

            if !stage.tempOrRise.isEmpty {
                details.append("Temp/Rise: **\(stage.tempOrRise)**")
            }

            lines.append("\(idx + 1). **\(stage.phase)** — \(details.joined(separator: " · "))")
            if !stage.plannedInstruction.isEmpty {
                lines.append("   - _Planned step:_ \(stage.plannedInstruction)")
            }
            if !stage.notes.isEmpty {
                lines.append("   - _Baker's bench observation:_ \(stage.notes)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func buildEvaluationSection(log: BakeLogEntry) -> String {
        let ev = log.evaluation
        var lines: [String] = ["### Post-Bake Sensory Evaluation & Attached Photos"]

        if let rating = ev.overallRating {
            lines.append("- **Overall Baker Rating:** \(rating) / 5")
        }
        if let crumb = ev.crumb {
            lines.append("- **Crumb Structure:** \(crumb.displayLabel)")
        }
        if let crust = ev.crust {
            lines.append("- **Crust Quality:** \(crust.displayLabel)")
        }
        if let ovenSpring = ev.ovenSpring {
            lines.append("- **Oven Spring & Ear:** \(ovenSpring.displayLabel)")
        }
        if let acidity = ev.acidity {
            lines.append("- **Acidity / Flavor Balance:** \(acidity.displayLabel)")
        }
        if let handling = ev.doughHandling {
            lines.append("- **Dough Handling Feel:** \(handling.displayLabel)")
        }
        let styleTemplate = log.recipeSnapshot.breadStyleTemplate
        for dim in styleTemplate.evaluationDimensions {
            if let val = ev.styleFacets[dim.id], !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("- **\(dim.title.capitalized):** \(val)")
            }
        }
        if !ev.whatWorkedWell.isEmpty {
            lines.append("- **What Worked Well:** \(ev.whatWorkedWell)")
        }
        if !ev.whatToImprove.isEmpty {
            lines.append("- **What Baker Wants to Improve:** \(ev.whatToImprove)")
        }
        if !ev.hasAnyEvaluation {
            lines.append("- _No structured evaluation tags filled in yet._")
        }

        if !log.photos.isEmpty {
            let photoList = log.photos.enumerated().map { idx, p in
                "Photo \(idx + 1): \(p.promptLabel)"
            }.joined(separator: "; ")
            lines.append("- **Attached Loaf/Crumb Photos (\(log.photos.count)):** \(photoList) _(inspect attached image inputs directly)_")
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Turn Prompts

    /// Default opening user prompt for Turn 1 of an interactive coaching session.
    public static func buildKickoffUserPrompt(
        log: BakeLogEntry,
        customFocus: String? = nil
    ) -> String {
        let recipeTitle = log.recipeSnapshot.recipeName.isEmpty ? "this recipe" : "\"\(log.recipeSnapshot.recipeName)\""
        let base = "Review my logged bake (\(log.displayTitle)) for \(recipeTitle) and coach me on the most sensible recipe and/or process adjustments for my next bake."
        if let focus = customFocus?.trimmingCharacters(in: .whitespacesAndNewlines), !focus.isEmpty {
            return "\(base)\n\nMy main focus / question: \(focus)"
        }
        return base
    }

    /// Formats Turn 1 or Turn 2+ input for the coaching conversation.
    public static func buildCoachingTurnInput(
        userMessage: String,
        bakeLogContext: String,
        isFirstTurn: Bool,
        workspaceChangedSinceLastTurn: Bool,
        workspaceDiff: String? = nil
    ) -> String {
        let trimmedMsg = userMessage.trimmingCharacters(in: .whitespacesAndNewlines)

        if isFirstTurn {
            return """
            Here is the complete Baker's Log and recipe baseline for this coaching session:

            \(bakeLogContext)

            ---
            Baker's message:
            \(trimmedMsg)
            """
        }

        if workspaceChangedSinceLastTurn,
           let diff = workspaceDiff?.trimmingCharacters(in: .whitespacesAndNewlines),
           !diff.isEmpty {
            return """
            [Live Calculator Workspace Update — the baker just previewed/applied changes on screen:]
            \(diff)

            ---
            Baker's message:
            \(trimmedMsg)
            """
        }

        return trimmedMsg
    }

    public static func buildCoachingExtractionPrompt(
        liveRecipeContext: String,
        bakerMessage: String,
        coachReply: String,
        scopeHints: BakerChatProposalGateDecision?
    ) -> String {
        let compactContext = BakerChatPromptBuilder.sliceContextForProposalExtraction(
            liveRecipeContext,
            scopeHints: scopeHints
        )
        var scopeLine = ""
        if let hints = scopeHints, hints.hasConcreteChanges {
            var active: [String] = []
            if hints.changesFormula { active.append("formula") }
            if hints.changesMetadata { active.append("metadata") }
            if hints.changesProcess { active.append("process") }
            if !active.isEmpty {
                scopeLine = "\nProposal scopes: \(active.joined(separator: ", "))\n"
            }
        }

        return """
        Extract clickable baker `suggested_replies`\(scopeHints?.hasConcreteChanges == true ? " and concrete `proposals`" : "") from the coach's reply.
        \(scopeLine)
        ### Current Live Recipe (Relevant Slice)
        \(compactContext)

        ### Baker's Message
        \(bakerMessage)

        ### AI Bake Coach's Reply
        \(coachReply)
        """
    }

    // MARK: - Numeric Parsing Helpers

    private static func extractPlannedDuration(for stage: BakeStageLogEntry) -> StepDuration? {
        if !stage.plannedInstruction.isEmpty,
           let d = BakingProcessTimeline.extractDuration(for: BakingProcessStep(phase: stage.phase, instruction: stage.plannedInstruction)) {
            return d
        }
        if let rawPlan = stage.plannedDuration, !rawPlan.isEmpty {
            return BakingProcessTimeline.extractDuration(for: BakingProcessStep(phase: stage.phase, instruction: rawPlan))
        }
        return nil
    }

    private static func computeTemperatureDeltaString(planned: String, actual: String) -> String {
        guard let pC = parseCelsiusValue(planned), let aC = parseCelsiusValue(actual) else {
            return ""
        }
        let diff = aC - pC
        if abs(diff) < 0.25 {
            return " (on target)"
        }
        let sign = diff > 0 ? "+" : ""
        let formatted = abs(diff.rounded() - diff) < 0.05
            ? String(format: "%.0f", diff)
            : String(format: "%.1f", diff)
        return " (\(sign)\(formatted)°C vs. planned)"
    }

    static func parseCelsiusValue(_ raw: String) -> Double? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        // Extract first signed/decimal number
        guard let regex = try? NSRegularExpression(pattern: #"(-?\d+(?:[.,]\d+)?)"#),
              let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: (lower as NSString).length)) else {
            return nil
        }
        let numStr = (lower as NSString).substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")
        guard let val = Double(numStr) else { return nil }
        if lower.contains("°f") || (lower.hasSuffix("f") && val > 45) {
            return (val - 32.0) * (5.0 / 9.0)
        }
        return val
    }

    private static func formatMinutesCompactDelta(_ diffMinutes: Int) -> String {
        let absM = abs(diffMinutes)
        if absM < 60 {
            return "\(absM)m"
        }
        let h = absM / 60
        let m = absM % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}
