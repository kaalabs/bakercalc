import Foundation

/// Utility & specialized Gemini model identifiers outside the main Gemini 4 reasoning lineup.
public enum GeminiSpecializedModel {
    /// Fastest, lowest-cost model for lightweight pings and connectivity checks (`v1/interactions`).
    public static let flashLite = "gemini-3.5-flash-lite"
    /// Calibrated zero-output-token decision model for routing, gating, and grounding checks (`v1beta/decisions`).
    public static let decision2 = "gemini-decision-2"
    /// Previous-generation decision model (retained for legacy trace display and cost attribution).
    public static let decision1 = "gemini-decision-1"
    /// Human-readable display names for the active Decisions API model.
    public static let decisionDisplayName = "Gemini Decision 2"
    public static let decisionShortName = "Decision 2"
}

/// Controls how BakerCalc assigns Gemini models across workflows and workflow stages.
public enum AIModelRoutingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Automatically pairs the optimal model, thinking level, tools, and Decisions API gates for each stage.
    case bestFit = "best_fit"
    /// Routes all reasoning stages to Gemini Helium + Decision 2 + Flash-Lite (Free & Paid tier compatible).
    case fastFreeTier = "fast_free_tier"
    /// Pins reasoning stages to Gemini 4 Carbon.
    case manualCarbon = "gemini-4-carbon"
    /// Pins reasoning stages to Gemini 4 Neon.
    case manualNeon = "gemini-4-neon"
    /// Pins reasoning stages to Gemini Helium.
    case manualHelium = "gemini-helium"

    public var id: String { rawValue }

    /// Decodes persisted `UserDefaults` or legacy JSON values, seamlessly upgrading `"gemini-4-hydrogen"` to `.manualHelium`.
    public static func fromPersistedRawValue(_ raw: String) -> AIModelRoutingMode? {
        if raw == "gemini-4-hydrogen" {
            return .manualHelium
        }
        return AIModelRoutingMode(rawValue: raw)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let mapped = Self.fromPersistedRawValue(raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown AIModelRoutingMode raw value: \(raw)"
            )
        }
        self = mapped
    }

    public var displayName: String {
        switch self {
        case .bestFit: return "Best Fit (Auto)"
        case .fastFreeTier: return "Fast / Free Tier"
        case .manualCarbon: return "Pin: Gemini 4 Carbon"
        case .manualNeon: return "Pin: Gemini 4 Neon"
        case .manualHelium: return "Pin: Gemini Helium"
        }
    }

    public var shortDisplayName: String {
        switch self {
        case .bestFit: return "Best Fit"
        case .fastFreeTier: return "Fast / Free"
        case .manualCarbon: return "Gemini 4 Carbon"
        case .manualNeon: return "Gemini 4 Neon"
        case .manualHelium: return "Gemini Helium"
        }
    }

    public var badge: String {
        switch self {
        case .bestFit: return "Recommended"
        case .fastFreeTier: return "Free-Tier Ready"
        case .manualCarbon: return "Pinned"
        case .manualNeon: return "Pinned"
        case .manualHelium: return "Pinned"
        }
    }

    public var subtitle: String {
        switch self {
        case .bestFit:
            return "Matches Carbon, Neon, Helium, Decision 2 & Flash-Lite to each stage for peak quality & speed"
        case .fastFreeTier:
            return "Uses Gemini Helium + Decision 2 across workflows — ultra-fast, low-cost, and works on Free API keys"
        case .manualCarbon:
            return "Forces Gemini 4 Carbon for all reasoning stages"
        case .manualNeon:
            return "Forces Gemini 4 Neon for all reasoning stages"
        case .manualHelium:
            return "Forces Gemini Helium for all reasoning stages"
        }
    }

    public var pinnedModel: GeminiAuditModel? {
        switch self {
        case .bestFit, .fastFreeTier: return nil
        case .manualCarbon: return .carbon
        case .manualNeon: return .neon
        case .manualHelium: return .helium
        }
    }

    /// True when the routing mode uses `gemini-decision-2` for routing, gating, and grounding verification.
    public var usesDecisionsAPI: Bool {
        switch self {
        case .bestFit, .fastFreeTier:
            return true
        case .manualCarbon, .manualNeon, .manualHelium:
            return true
        }
    }

    /// Maps a legacy `GeminiAuditModel` pin into the corresponding manual routing mode.
    public static func manual(_ model: GeminiAuditModel) -> AIModelRoutingMode {
        switch model {
        case .carbon: return .manualCarbon
        case .neon: return .manualNeon
        case .helium: return .manualHelium
        }
    }
}

/// Complexity tier classified by `gemini-decision-2` before a Baker Consultant Chat turn.
public enum ChatTurnComplexity: String, Codable, Equatable, Sendable {
    /// Quick factual lookup, conversion, or short terminology question.
    case simple
    /// Standard recipe, fermentation, hydration, or technique consultation.
    case standard
    /// Multi-variable formula re-engineering, flour-blend redesign, or complex troubleshooting.
    case deepReengineering = "deep_reengineering"
}

/// Resolved model & thinking level for a single stage in a multi-model workflow.
public struct WorkflowStageConfig: Equatable, Sendable {
    public let model: GeminiAuditModel
    public let thinkingLevel: String

    public init(model: GeminiAuditModel, thinkingLevel: String) {
        self.model = model
        self.thinkingLevel = thinkingLevel
    }
}

/// Resolved model & thinking level for lightweight mechanical extraction stages
/// (which can target `gemini-3.5-flash-lite` @ `minimal` in addition to Gemini 4 models).
public struct ExtractionStageConfig: Equatable, Sendable {
    public let modelCode: String
    public let displayName: String
    public let thinkingLevel: String

    public init(modelCode: String, displayName: String, thinkingLevel: String) {
        self.modelCode = modelCode
        self.displayName = displayName
        self.thinkingLevel = thinkingLevel
    }
}

/// One recorded stage in a completed workflow's model execution trace.
public struct WorkflowStageTrace: Equatable, Sendable {
    public let stageLabel: String
    public let modelName: String
    public let modelCode: String
    public let detail: String?
    public let usage: AuditUsageStats?

    public init(
        stageLabel: String,
        modelName: String,
        modelCode: String,
        detail: String? = nil,
        usage: AuditUsageStats? = nil
    ) {
        self.stageLabel = stageLabel
        self.modelName = modelName
        self.modelCode = modelCode
        self.detail = detail
        self.usage = usage
    }
}

/// Transparent record of every model & stage that contributed to a workflow result.
public struct WorkflowModelTrace: Equatable, Sendable {
    public let stages: [WorkflowStageTrace]

    public init(stages: [WorkflowStageTrace] = []) {
        self.stages = stages
    }

    /// Compact human-readable pipeline summary (e.g., `"Neon → Decision 2"` or `"Helium → Decision 2"`).
    public var compactSummary: String {
        var uniqueShortNames: [String] = []
        for stage in stages where stage.modelCode != "local" {
            let short = Self.shortModelLabel(for: stage.modelCode, fallback: stage.modelName)
            if !uniqueShortNames.contains(short) {
                uniqueShortNames.append(short)
            }
        }
        return uniqueShortNames.joined(separator: " → ")
    }

    /// Estimated total Standard Paid Tier USD cost summed across stages that recorded token usage.
    public var estimatedCostUSD: Double? {
        let costs = stages.compactMap { stage -> Double? in
            guard let usage = stage.usage else { return nil }
            return usage.estimatedCostUSD(forModelCode: stage.modelCode)
        }
        guard !costs.isEmpty else { return nil }
        return costs.reduce(0, +)
    }

    /// Detailed multi-stage breakdown for tooltips or expanded metadata views.
    public var detailedBreakdown: String {
        stages.map { stage in
            var base: String
            if let detail = stage.detail, !detail.isEmpty {
                base = "\(stage.stageLabel): \(stage.modelName) (\(detail))"
            } else {
                base = "\(stage.stageLabel): \(stage.modelName)"
            }
            if let usage = stage.usage {
                base += " [\(usage.compactSummary)]"
            }
            return base
        }.joined(separator: " · ")
    }

    private static func shortModelLabel(for modelCode: String, fallback: String) -> String {
        switch modelCode {
        case GeminiAuditModel.carbon.rawValue: return "Gemini 4 Carbon"
        case GeminiAuditModel.neon.rawValue: return "Gemini 4 Neon"
        case GeminiAuditModel.helium.rawValue: return "Gemini Helium"
        case "gemini-4-hydrogen": return "Gemini 4 Hydrogen"
        case GeminiSpecializedModel.decision2: return GeminiSpecializedModel.decisionShortName
        case GeminiSpecializedModel.decision1: return "Decision 1"
        case GeminiSpecializedModel.flashLite: return "3.5 Flash-Lite"
        default: return fallback
        }
    }
}

/// Deterministic, testable router mapping each workflow stage to its optimal Gemini model and thinking level.
public enum ModelRoutingPlan {

    /// Minimum estimated conversation history tokens before cache-aware session stickiness activates
    /// (aligns with Gemini 4's 4,096-token implicit prefix caching threshold).
    public static let implicitCacheStickinessThreshold: Int = 3_500

    /// Deterministic complexity heuristic for Recipe Check routing:
    /// reserves `gemini-4-carbon` for genuinely complex multi-variable formulas (hybrid leavening,
    /// multi-flour blends, high hydration, high non-wheat/whole-grain share, or explicit troubleshooting questions),
    /// while routing standard recipes to faster, leaner `gemini-4-neon`.
    public static func isComplexRecipe(
        input: RecipeInput,
        solved: SolvedRecipe,
        context: BakingContext
    ) -> Bool {
        if solved.hasLevain && solved.hasYeast { return true }
        if context.flourBlend.count >= 2 { return true }
        if (solved.effectiveLiquidHydrationPercent ?? solved.trueHydrationPercent?.value ?? 0) >= 80.0 { return true }
        if solved.totalEnrichmentPercent >= 25.0 { return true }
        if solved.hasScaldOrSoaker && (solved.hasLevain || solved.hasEnrichments) { return true }
        if input.breadStyle == .ryeAndWholeGrain { return true }
        let metrics = context.flourBlendMetrics
        if metrics.nonStandardWheatPercent >= 15.0 || metrics.highExtractionOrWholeGrainPercent >= 35.0 {
            return true
        }
        if !context.specificQuestions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    /// Stage 1 of AI Recipe Check: Deep multi-dimensional baking science & math audit.
    /// Preserves `stickyTrajectoryModel` across iterative re-checks on the same recipe so model-tier handoff
    /// (e.g. `Carbon -> Neon` after hydration drops from `80% -> 77%`) never introduces conflicting priors mid-convergence.
    public static func recipeAudit(
        mode: AIModelRoutingMode,
        isComplexFormula: Bool = false,
        stickyTrajectoryModel: GeminiAuditModel? = nil
    ) -> WorkflowStageConfig {
        switch mode {
        case .bestFit:
            let baseModel: GeminiAuditModel = isComplexFormula ? .carbon : .neon
            if let sticky = stickyTrajectoryModel, Self.tierRank(sticky) > Self.tierRank(baseModel) {
                return WorkflowStageConfig(model: sticky, thinkingLevel: "medium")
            }
            return WorkflowStageConfig(model: baseModel, thinkingLevel: "medium")
        case .fastFreeTier:
            return WorkflowStageConfig(model: .helium, thinkingLevel: isComplexFormula ? "high" : "medium")
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: isComplexFormula ? "high" : "medium")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: isComplexFormula ? "high" : "medium")
        case .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
        }
    }

    /// Optional targeted consistency refinement pass after Recipe Check if Decision 2 flags a gap.
    public static func recipeAuditRefinement(mode: AIModelRoutingMode) -> WorkflowStageConfig {
        switch mode {
        case .bestFit, .fastFreeTier, .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "low")
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: "low")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: "low")
        }
    }

    /// Stateful Follow-Up Q&A chained via `previous_interaction_id` (or compact summary seed) from a Recipe Audit.
    public static func auditFollowUp(mode: AIModelRoutingMode) -> WorkflowStageConfig {
        switch mode {
        case .bestFit:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
        case .fastFreeTier:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "low")
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: "medium")
        case .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "low")
        }
    }

    /// Stage 1 of AI Baker Consultant Chat: Interactive baking advice, routed by question complexity
    /// with cache-aware session stickiness so multi-turn threads keep hitting Gemini's 95%-off implicit cache.
    public static func consultantChatAdvice(
        mode: AIModelRoutingMode,
        complexity: ChatTurnComplexity,
        stickyModel: GeminiAuditModel? = nil,
        estimatedHistoryTokens: Int = 0
    ) -> WorkflowStageConfig {
        switch mode {
        case .bestFit:
            let base: WorkflowStageConfig
            switch complexity {
            case .simple:
                base = WorkflowStageConfig(model: .helium, thinkingLevel: "minimal")
            case .standard:
                base = WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
            case .deepReengineering:
                base = WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
            }

            // Preserve implicit KV prefix cache once thread exceeds ~3.5k tokens:
            // staying on a cached higher-tier model ($0.15-$0.20/1M cached) beats uncached prefill on a cheaper model ($1.50/1M).
            if let sticky = stickyModel,
               estimatedHistoryTokens >= implicitCacheStickinessThreshold,
               Self.tierRank(sticky) > Self.tierRank(base.model) {
                return WorkflowStageConfig(
                    model: sticky,
                    thinkingLevel: complexity == .simple ? "low" : "medium"
                )
            }
            return base

        case .fastFreeTier:
            switch complexity {
            case .simple:
                return WorkflowStageConfig(model: .helium, thinkingLevel: "minimal")
            case .standard, .deepReengineering:
                return WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
            }
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: complexity == .simple ? "low" : "medium")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: complexity == .simple ? "low" : "medium")
        case .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: complexity == .simple ? "minimal" : "medium")
        }
    }

    /// Stage 2 of AI Baker Consultant Chat: Mechanical JSON-schema proposal extraction from Stage 1's advice.
    /// Uses `gemini-3.5-flash-lite` @ `minimal` in Best Fit & Fast/Free modes (~80% cheaper input, ~67% cheaper output).
    public static func consultantChatProposalExtraction(mode: AIModelRoutingMode) -> ExtractionStageConfig {
        switch mode {
        case .bestFit, .fastFreeTier:
            return ExtractionStageConfig(
                modelCode: GeminiSpecializedModel.flashLite,
                displayName: "Gemini 3.5 Flash-Lite",
                thinkingLevel: "minimal"
            )
        case .manualHelium:
            return ExtractionStageConfig(
                modelCode: GeminiAuditModel.helium.rawValue,
                displayName: GeminiAuditModel.helium.displayName,
                thinkingLevel: "minimal"
            )
        case .manualNeon:
            return ExtractionStageConfig(
                modelCode: GeminiAuditModel.neon.rawValue,
                displayName: GeminiAuditModel.neon.displayName,
                thinkingLevel: "low"
            )
        case .manualCarbon:
            return ExtractionStageConfig(
                modelCode: GeminiAuditModel.carbon.rawValue,
                displayName: GeminiAuditModel.carbon.displayName,
                thinkingLevel: "low"
            )
        }
    }

    /// Phase A of Mill / Brand Lineup Search: Lightweight full-catalog flour name discovery via Search + selective URL Context.
    public static func flourLineupCatalogDiscovery(
        mode: AIModelRoutingMode
    ) -> WorkflowStageConfig {
        switch mode {
        case .bestFit, .fastFreeTier, .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: "medium")
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
        }
    }

    /// Stage 1 of Flour Web Search: Parallel `google_search` + `url_context` discovery & spec-sheet reading.
    public static func flourWebSearchResearch(
        mode: AIModelRoutingMode,
        resolvedScope: FlourSearchMode = .auto
    ) -> WorkflowStageConfig {
        switch mode {
        case .bestFit, .fastFreeTier, .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: "medium")
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
        }
    }

    /// Stage 2 of Flour Web Search: Stateless factual verification, cross-language dedup & strict JSON structuring.
    /// In `.bestFit`, uses `Helium (minimal)` for single-flour or complete-dossier structuring (0 thought tokens, guarded by Stage 3 Decision 2),
    /// and `Helium (medium)` when follow-up searches are still required for a mill lineup.
    public static func flourWebSearchVerification(
        mode: AIModelRoutingMode,
        resolvedScope: FlourSearchMode,
        needsFollowUpSearch: Bool = true
    ) -> WorkflowStageConfig {
        switch mode {
        case .bestFit:
            switch resolvedScope {
            case .singleFlour:
                return WorkflowStageConfig(model: .helium, thinkingLevel: "minimal")
            case .millLineup, .auto:
                return needsFollowUpSearch
                    ? WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
                    : WorkflowStageConfig(model: .helium, thinkingLevel: "minimal")
            }
        case .fastFreeTier, .manualHelium:
            return WorkflowStageConfig(model: .helium, thinkingLevel: "minimal")
        case .manualNeon:
            return WorkflowStageConfig(model: .neon, thinkingLevel: "low")
        case .manualCarbon:
            return WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
        }
    }

    /// Stage 1 of Interactive AI Bake Coaching:
    /// - Kickoff Turn (`isKickoffTurn == true`): Uses `gemini-4-carbon` (`medium`) in `.bestFit` when multimodal photos
    ///   combine with a complex multi-flour/hybrid formula, and `gemini-4-neon` (`medium`) for standard post-bake diagnosis.
    /// - Follow-Up Turns (`isKickoffTurn == false`): Keeps `stickyModel` whenever photos or >= `implicitCacheStickinessThreshold`
    ///   tokens are cached on `previous_interaction_id` so base64 photos are never re-ingested uncached across models.
    public static func bakeCoachingTurn(
        mode: AIModelRoutingMode,
        isKickoffTurn: Bool,
        hasPhotos: Bool = false,
        isComplexFormula: Bool = false,
        followUpComplexity: ChatTurnComplexity = .standard,
        stickyModel: GeminiAuditModel? = nil,
        estimatedHistoryTokens: Int = 0
    ) -> WorkflowStageConfig {
        switch mode {
        case .bestFit:
            if isKickoffTurn {
                let model: GeminiAuditModel = (hasPhotos && isComplexFormula) ? .carbon : .neon
                return WorkflowStageConfig(model: model, thinkingLevel: "medium")
            }

            if let sticky = stickyModel,
               (hasPhotos || estimatedHistoryTokens >= implicitCacheStickinessThreshold) {
                return WorkflowStageConfig(
                    model: sticky,
                    thinkingLevel: followUpComplexity == .simple ? "low" : "medium"
                )
            }

            switch followUpComplexity {
            case .simple:
                return WorkflowStageConfig(model: stickyModel ?? .helium, thinkingLevel: stickyModel == nil ? "minimal" : "low")
            case .standard:
                return WorkflowStageConfig(model: stickyModel ?? .neon, thinkingLevel: "medium")
            case .deepReengineering:
                return WorkflowStageConfig(model: .carbon, thinkingLevel: "medium")
            }

        case .fastFreeTier:
            if isKickoffTurn {
                return WorkflowStageConfig(model: .helium, thinkingLevel: "medium")
            }
            return WorkflowStageConfig(
                model: .helium,
                thinkingLevel: followUpComplexity == .simple ? "minimal" : "medium"
            )

        case .manualCarbon:
            return WorkflowStageConfig(
                model: .carbon,
                thinkingLevel: (!isKickoffTurn && followUpComplexity == .simple) ? "low" : "medium"
            )

        case .manualNeon:
            return WorkflowStageConfig(
                model: .neon,
                thinkingLevel: (!isKickoffTurn && followUpComplexity == .simple) ? "low" : "medium"
            )

        case .manualHelium:
            return WorkflowStageConfig(
                model: .helium,
                thinkingLevel: (!isKickoffTurn && followUpComplexity == .simple) ? "minimal" : "medium"
            )
        }
    }

    private static func tierRank(_ model: GeminiAuditModel) -> Int {
        switch model {
        case .helium: return 0
        case .neon: return 1
        case .carbon: return 2
        }
    }
}
