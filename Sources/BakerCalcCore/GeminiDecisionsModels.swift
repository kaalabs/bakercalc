import Foundation

/// A typed question submitted to the Gemini Decisions API (`POST /v1beta/decisions` with `gemini-decision-2`).
public enum GeminiDecisionQuestion: Equatable, Sendable {
    /// Calibrated yes/no probability (`0.0...1.0`).
    case noul(
        instructions: String,
        trueDescription: String? = nil,
        falseDescription: String? = nil
    )
    /// Calibrated single-choice selection across named options (`optionKey -> description`).
    case choice(
        instructions: String,
        criteria: [String: String]
    )
    /// Calibrated expected score across ordered rubric level descriptions (`0...N-1`).
    case score(
        instructions: String,
        criteria: [String]
    )

    public func toJSONObject() -> [String: Any] {
        switch self {
        case let .noul(instructions, trueDescription, falseDescription):
            var obj: [String: Any] = [
                "type": "noul",
                "instructions": instructions
            ]
            if trueDescription != nil || falseDescription != nil {
                var criteria: [String: String] = [:]
                if let trueDescription { criteria["true_description"] = trueDescription }
                if let falseDescription { criteria["false_description"] = falseDescription }
                obj["criteria"] = criteria
            }
            return obj

        case let .choice(instructions, criteria):
            return [
                "type": "choice",
                "instructions": instructions,
                "criteria": criteria
            ]

        case let .score(instructions, criteria):
            return [
                "type": "score",
                "instructions": instructions,
                "criteria": criteria
            ]
        }
    }
}

/// Calibrated answer returned by `gemini-decision-2` for a single decision question.
public struct GeminiDecisionAnswer: Equatable, Sendable {
    public let type: String
    /// Yes probability (`0.0...1.0`) for `noul` questions.
    public let noul: Double?
    /// Top option key for `choice` questions.
    public let choice: String?
    /// Expected rubric score for `score` questions.
    public let score: Double?
    /// Per-option or per-level probability map.
    public let probabilities: [String: Double]?
    /// Model calibration confidence (`0.5...1.0` for `noul`; clustering-based around `score` for `score` on `gemini-decision-2`).
    public let confidence: Double

    public init(
        type: String,
        noul: Double? = nil,
        choice: String? = nil,
        score: Double? = nil,
        probabilities: [String: Double]? = nil,
        confidence: Double
    ) {
        self.type = type
        self.noul = noul
        self.choice = choice
        self.score = score
        self.probabilities = probabilities
        self.confidence = confidence
    }
}

/// Complete response from `POST /v1beta/decisions` (`gemini-decision-2`, 0 output tokens).
public struct GeminiDecisionsResponse: Equatable, Sendable {
    public let answers: [String: GeminiDecisionAnswer]
    public let usage: AuditUsageStats?

    public init(answers: [String: GeminiDecisionAnswer], usage: AuditUsageStats? = nil) {
        self.answers = answers
        self.usage = usage
    }

    public func noul(_ key: String) -> GeminiDecisionAnswer? {
        guard let ans = answers[key], ans.noul != nil else { return nil }
        return ans
    }

    public func choice(_ key: String) -> GeminiDecisionAnswer? {
        guard let ans = answers[key], ans.choice != nil else { return nil }
        return ans
    }

    public static func parse(from data: Data) throws -> GeminiDecisionsResponse {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GeminiAPIError.decodingFailed("Decisions response is not a JSON object.")
        }

        let rawAnswers = root["answers"] as? [String: [String: Any]] ?? [:]
        var parsedAnswers: [String: GeminiDecisionAnswer] = [:]
        for (key, obj) in rawAnswers {
            let type = obj["type"] as? String ?? ""
            let noulVal = (obj["noul"] as? NSNumber)?.doubleValue
            let choiceVal = obj["choice"] as? String
            let scoreVal = (obj["score"] as? NSNumber)?.doubleValue
            let confidence = (obj["confidence"] as? NSNumber)?.doubleValue ?? 0.0

            var probs: [String: Double]? = nil
            if let rawProbs = obj["probabilities"] as? [String: Any] {
                var mapped: [String: Double] = [:]
                for (pk, pv) in rawProbs {
                    if let num = pv as? NSNumber {
                        mapped[pk] = num.doubleValue
                    }
                }
                if !mapped.isEmpty {
                    probs = mapped
                }
            }

            parsedAnswers[key] = GeminiDecisionAnswer(
                type: type,
                noul: noulVal,
                choice: choiceVal,
                score: scoreVal,
                probabilities: probs,
                confidence: confidence
            )
        }

        var usage: AuditUsageStats? = nil
        if let usageObj = root["usage"] as? [String: Any] {
            let input = (usageObj["total_input_tokens"] as? NSNumber)?.intValue ?? 0
            let output = (usageObj["total_output_tokens"] as? NSNumber)?.intValue ?? 0
            let total = (usageObj["total_tokens"] as? NSNumber)?.intValue ?? (input + output)
            if total > 0 || input > 0 {
                usage = AuditUsageStats(
                    inputTokens: input,
                    outputTokens: output,
                    thoughtTokens: 0,
                    totalTokens: total
                )
            }
        }

        return GeminiDecisionsResponse(answers: parsedAnswers, usage: usage)
    }
}

/// Pre-turn routing judgment from `gemini-decision-2` for AI Baker Consultant Chat.
public struct BakerChatRoutingDecision: Equatable, Sendable {
    public let complexity: ChatTurnComplexity
    public let needsWebSearch: Bool
    public let complexityConfidence: Double
    public let webSearchProbability: Double

    public init(
        complexity: ChatTurnComplexity = .standard,
        needsWebSearch: Bool = false,
        complexityConfidence: Double = 0.0,
        webSearchProbability: Double = 0.0
    ) {
        self.complexity = complexity
        self.needsWebSearch = needsWebSearch
        self.complexityConfidence = complexityConfidence
        self.webSearchProbability = webSearchProbability
    }
}

/// Post-turn proposal gate judgment from `gemini-decision-2` for AI Baker Consultant Chat.
public struct BakerChatProposalGateDecision: Equatable, Sendable {
    public let hasConcreteChanges: Bool
    public let changesFormula: Bool
    public let changesMetadata: Bool
    public let changesProcess: Bool
    public let probability: Double

    public init(
        hasConcreteChanges: Bool,
        changesFormula: Bool = true,
        changesMetadata: Bool = true,
        changesProcess: Bool = true,
        probability: Double = 1.0
    ) {
        self.hasConcreteChanges = hasConcreteChanges
        self.changesFormula = changesFormula
        self.changesMetadata = changesMetadata
        self.changesProcess = changesProcess
        self.probability = probability
    }
}

/// Helper to sum token usage across multi-stage workflows.
public extension AuditUsageStats {
    static func combining(_ items: [AuditUsageStats?]) -> AuditUsageStats? {
        let nonNil = items.compactMap { $0 }
        guard !nonNil.isEmpty else { return nil }
        return AuditUsageStats(
            inputTokens: nonNil.reduce(0) { $0 + $1.inputTokens },
            outputTokens: nonNil.reduce(0) { $0 + $1.outputTokens },
            thoughtTokens: nonNil.reduce(0) { $0 + $1.thoughtTokens },
            totalTokens: nonNil.reduce(0) { $0 + $1.totalTokens },
            cachedTokens: nonNil.reduce(0) { $0 + $1.cachedTokens },
            toolUseTokens: nonNil.reduce(0) { $0 + $1.toolUseTokens }
        )
    }
}
