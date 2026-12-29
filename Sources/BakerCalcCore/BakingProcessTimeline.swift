import Foundation

/// A parsed time span in minutes (supports exact durations like `45 min` and ranges like `14–16h`).
public struct StepDuration: Equatable, Sendable {
    public let minMinutes: Double
    public let maxMinutes: Double
    public let isApproximate: Bool

    public init(minMinutes: Double, maxMinutes: Double, isApproximate: Bool = false) {
        self.minMinutes = max(0, min(minMinutes, maxMinutes))
        self.maxMinutes = max(0, max(minMinutes, maxMinutes))
        self.isApproximate = isApproximate || (abs(maxMinutes - minMinutes) >= 0.5)
    }

    public var midpointMinutes: Double {
        (minMinutes + maxMinutes) / 2.0
    }

    public var isRange: Bool {
        abs(maxMinutes - minMinutes) >= 0.5
    }

    /// Compact bakery display label (e.g. "90s", "60–90s", "45m", "45–60m", "~4.5h", "14–16h", "14h 25m").
    public var formattedCompact: String {
        if isRange {
            // Sub-2-minute second ranges (e.g. 60–90s Neapolitan pizza bake or 45–60s bagel boil)
            if minMinutes < 1.5 && maxMinutes <= 2.0 && (minMinutes < 1.0 || maxMinutes - minMinutes < 1.0) {
                let s1 = max(1, Int((minMinutes * 60.0).rounded()))
                let s2 = max(1, Int((maxMinutes * 60.0).rounded()))
                return "\(s1)–\(s2)s"
            }
            // Keep minute-based ranges readable in minutes (e.g., 25–30m, 45–60m, 60–75m)
            if minMinutes < 60 && maxMinutes <= 90 {
                return "\(Int(minMinutes.rounded()))–\(Int(maxMinutes.rounded()))m"
            }
            if minMinutes >= 60 && maxMinutes < 90 && !Self.isCleanHourFraction(maxMinutes) {
                return "\(Int(minMinutes.rounded()))–\(Int(maxMinutes.rounded()))m"
            }
            if minMinutes >= 60 && maxMinutes >= 60 {
                return "\(Self.formatHoursNumber(minMinutes))–\(Self.formatHoursNumber(maxMinutes))h"
            }
            return "\(Int(minMinutes.rounded()))m–\(Self.formatHoursNumber(maxMinutes))h"
        }

        let prefix = isApproximate ? "~" : ""
        if minMinutes > 0 && minMinutes < 1.0 {
            let secs = max(1, Int((minMinutes * 60.0).rounded()))
            return "\(prefix)\(secs)s"
        }
        let total = max(1, Int(minMinutes.rounded()))
        if total < 60 {
            return "\(prefix)\(total)m"
        }
        let hours = total / 60
        let rem = total % 60
        if rem == 0 {
            return "\(prefix)\(hours)h"
        }
        if rem == 30 {
            return "\(prefix)\(hours).5h"
        }
        return "\(prefix)\(hours)h \(rem)m"
    }

    private static func isCleanHourFraction(_ minutes: Double) -> Bool {
        let rem = abs(minutes.truncatingRemainder(dividingBy: 30))
        return rem < 0.5 || abs(rem - 30) < 0.5
    }

    fileprivate static func formatHoursNumber(_ minutes: Double) -> String {
        let hours = minutes / 60.0
        if abs(hours.rounded() - hours) < 0.02 {
            return String(format: "%.0f", hours.rounded())
        }
        let tenths = (hours * 10).rounded() / 10
        if abs(tenths - hours) < 0.03 {
            return String(format: "%.1f", tenths)
        }
        let quarters = (hours * 4).rounded() / 4
        if abs(quarters - hours) < 0.02 {
            return String(format: "%.2f", quarters)
        }
        return String(format: "%.1f", hours)
    }
}

/// Relative timeline metadata computed for a single `BakingProcessStep`.
public struct BakingProcessTimelineEntry: Equatable, Sendable {
    public let stepIndex: Int
    public let step: BakingProcessStep
    public let startMinMinutes: Double
    public let startMaxMinutes: Double
    public let isStartApproximate: Bool
    public let duration: StepDuration?

    public init(
        stepIndex: Int,
        step: BakingProcessStep,
        startMinMinutes: Double,
        startMaxMinutes: Double,
        isStartApproximate: Bool,
        duration: StepDuration?
    ) {
        self.stepIndex = stepIndex
        self.step = step
        self.startMinMinutes = startMinMinutes
        self.startMaxMinutes = startMaxMinutes
        self.isStartApproximate = isStartApproximate
        self.duration = duration
    }

    /// Representative cumulative start time in whole minutes.
    /// Exact schedules keep 1-minute precision; schedules with cumulative range spread round cleanly to 5 minutes.
    public var displayStartMinutes: Int {
        let midpoint = (startMinMinutes + startMaxMinutes) / 2.0
        let spread = startMaxMinutes - startMinMinutes
        if spread >= 5.0 {
            return max(0, Int((midpoint / 5.0).rounded()) * 5)
        }
        return max(0, Int(midpoint.rounded()))
    }

    /// Relative elapsed offset from the start of step 1 (e.g., "+0:00", "+0:45", "+5:15", "+20:40").
    public var formattedStartOffset: String {
        let total = displayStartMinutes
        let hours = total / 60
        let minutes = total % 60
        return String(format: "+%d:%02d", hours, minutes)
    }

    /// Compact formatted step duration (e.g. "45m", "4.5–5h", "~4.5h"), or `nil` when no duration was parsed.
    public var formattedDuration: String? {
        duration?.formattedCompact
    }
}

/// Relative production timeline derived from ordered `BakingProcessStep` entries.
public struct BakingProcessTimeline: Equatable, Sendable {
    public let entries: [BakingProcessTimelineEntry]
    public let totalMinMinutes: Double
    public let totalMaxMinutes: Double
    public let isTotalApproximate: Bool

    /// `true` when at least one step before the final step has a parsed duration so the relative timeline advances.
    public let hasTimeline: Bool

    /// Compact total elapsed duration label for print headers (e.g. "~21h 20m", "5h 25m"), or `nil` if no timeline.
    public var formattedTotalDuration: String? {
        guard hasTimeline else { return nil }
        let midpoint = (totalMinMinutes + totalMaxMinutes) / 2.0
        guard midpoint >= 0.5 else { return nil }
        let spread = totalMaxMinutes - totalMinMinutes
        let totalMinutes: Int
        if spread >= 5.0 {
            totalMinutes = max(1, Int((midpoint / 5.0).rounded()) * 5)
        } else {
            totalMinutes = max(1, Int(midpoint.rounded()))
        }
        let prefix = (isTotalApproximate || spread >= 0.5) ? "~" : ""
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours == 0 {
            return "\(prefix)\(mins)m"
        }
        if mins == 0 {
            return "\(prefix)\(hours)h"
        }
        return "\(prefix)\(hours)h \(mins)m"
    }

    /// Builds a cumulative relative timeline from ordered baking process steps.
    public static func build(from steps: [BakingProcessStep]) -> BakingProcessTimeline {
        guard !steps.isEmpty else {
            return BakingProcessTimeline(
                entries: [],
                totalMinMinutes: 0,
                totalMaxMinutes: 0,
                isTotalApproximate: false,
                hasTimeline: false
            )
        }

        var entries: [BakingProcessTimelineEntry] = []
        entries.reserveCapacity(steps.count)

        var cumMin: Double = 0
        var cumMax: Double = 0
        var cumApprox = false
        var anyStepBeforeLastHasDuration = false

        for (index, step) in steps.enumerated() {
            let duration = extractDuration(for: step)
            entries.append(
                BakingProcessTimelineEntry(
                    stepIndex: index,
                    step: step,
                    startMinMinutes: cumMin,
                    startMaxMinutes: cumMax,
                    isStartApproximate: cumApprox,
                    duration: duration
                )
            )
            if let duration, duration.maxMinutes > 0 {
                if index < steps.count - 1 {
                    anyStepBeforeLastHasDuration = true
                }
                cumMin += duration.minMinutes
                cumMax += duration.maxMinutes
                if duration.isApproximate || duration.isRange {
                    cumApprox = true
                }
            }
        }

        return BakingProcessTimeline(
            entries: entries,
            totalMinMinutes: cumMin,
            totalMaxMinutes: cumMax,
            isTotalApproximate: cumApprox,
            hasTimeline: anyStepBeforeLastHasDuration
        )
    }

    // MARK: - Step Duration Extraction

    private struct RawDurationMatch {
        let range: NSRange
        let minMinutes: Double
        let maxMinutes: Double
        let isApproximate: Bool
        let isExplicitTotal: Bool
        let isAlternativeUpperBound: Bool
    }

    private enum RegexCache {
        // Matches:
        //  1) Combined hours + minutes: "1h 30m", "1 hr 15 min", "2 hours 30 minutes", "1h30m", "1h30"
        //  2) Dual-unit range: "45 min – 1h", "1h–1.5h", "30m to 45m", "1 hr - 1.5 hrs"
        //  3) Shared-unit range: "4.5–5h", "45–60 min", "14-16 hours", "20 to 22 min", "1–2 days"
        //  4) Single duration: "45 min", "4.5h", "20m", "30-min", "2 hours", "1 day"
        static let durationRegex: NSRegularExpression = {
            let num = #"\d+(?:\.\d+)?"#
            let dash = #"(?:\s*(?:–|—|-|\bto\b)\s*)"#
            let hUnit = #"(?:hours?|hrs?|hr|h)(?![a-zA-Z])"#
            let mUnit = #"(?:minutes?|mins?|min|m)(?![a-zA-Z])"#
            let anyUnit = #"(?:days?|hours?|hrs?|hr|h|minutes?|mins?|min|m|seconds?|secs?|sec|s)(?![a-zA-Z])"#

            let combinedHMExplicit = #"(?<ch>\d+)\s*"# + hUnit + #"\s*(?:and\s+)?(?<cm>\d{1,2})\s*"# + mUnit
            let combinedHMCompact = #"(?<ch2>\d+)h(?<cm2>[0-5]\d)(?![\d.,a-zA-Z°%])"#
            let dualUnitRange = #"(?<d1>"# + num + #")[\s-]*(?<du1>"# + anyUnit + #")"# + dash + #"(?<d2>"# + num + #")[\s-]*(?<du2>"# + anyUnit + #")"#
            let sharedUnitRange = #"(?<r1>"# + num + #")"# + dash + #"(?<r2>"# + num + #")[\s-]*(?<ru>"# + anyUnit + #")"#
            let single = #"(?<s1>"# + num + #")[\s-]*(?<su>"# + anyUnit + #")"#

            // Negative lookbehind ensures we don't start inside another word/number or after °/:
            let expanded = #"(?<![a-zA-Z0-9°:])(?:"#
                + combinedHMExplicit
                + #"|"# + combinedHMCompact
                + #"|"# + dualUnitRange
                + #"|"# + sharedUnitRange
                + #"|"# + single
                + #")"#
            return try! NSRegularExpression(pattern: expanded, options: [.caseInsensitive])
        }()

        static let approxBeforeRegex = try! NSRegularExpression(
            pattern: #"(?:~|≈|\b(?:about|approx\.?|approximately|around|roughly|ca\.?))\s*$"#,
            options: [.caseInsensitive]
        )

        static let totalBeforeRegex = try! NSRegularExpression(
            pattern: #"\btotal(?:\s+of)?\s*(?:~|≈)?\s*$"#,
            options: [.caseInsensitive]
        )

        static let totalAfterRegex = try! NSRegularExpression(
            pattern: #"^\s*(?:\)\s*)?total\b"#,
            options: [.caseInsensitive]
        )

        static let internalIntervalBeforeRegex = try! NSRegularExpression(
            pattern: #"(?:\bevery|\bspaced|\bwithin|\b(?:for|during|in|within)\s+the\s+first|\bat\s+(?:the\s+)?(?:\d+(?:\.\d+)?(?:\s*(?:minutes?|mins?|min|m|hours?|hrs?|hr|h))?\s*(?:,|and)\s*)*)\s*(?:~|≈)?\s*$"#,
            options: [.caseInsensitive]
        )

        static let afterKeywordBeforeRegex = try! NSRegularExpression(
            pattern: #"\bafter\s*(?:~|≈)?\s*$"#,
            options: [.caseInsensitive]
        )

        static let altUpperBoundBeforeRegex = try! NSRegularExpression(
            pattern: #"(?:\bor\s+up\s+to|\bup\s+to|\bor)\s*(?:~|≈)?\s*$"#,
            options: [.caseInsensitive]
        )

        static let internalIntervalAfterRegex = try! NSRegularExpression(
            pattern: #"^\s*(?:-?\s*intervals?\b|-?\s*increments?\b|apart\b|before\b|prior\b|earlier\b|ago\b|into\b|mark\b|each\b)"#,
            options: [.caseInsensitive]
        )

        static let laterAfterRegex = try! NSRegularExpression(
            pattern: #"^\s*later\b"#,
            options: [.caseInsensitive]
        )

        static let foldKeywordRegex = try! NSRegularExpression(
            pattern: #"\b(?:fold|folds|folding|coil|stretch|turn|turns|lamination|laminate|slap)\b"#,
            options: [.caseInsensitive]
        )

        static let preheatKeywordRegex = try! NSRegularExpression(
            pattern: #"\bpreheat(?:ing|ed)?\b"#,
            options: [.caseInsensitive]
        )

        static let bakeKeywordRegex = try! NSRegularExpression(
            pattern: #"\b(?:bake|baking|baked|covered|uncovered|lid\s+on|lid\s+off|steam)\b"#,
            options: [.caseInsensitive]
        )

        static let coolVerbRegex = try! NSRegularExpression(
            pattern: #"\b(?:cool|cooling)\b(?!\s+(?:room|kitchen|ambient|water|place|spot|area|temp|temperature|environment|dough|er))"#,
            options: [.caseInsensitive]
        )
    }

    /// Extracts the net duration of a single baking process step from its instruction (and phase title if needed).
    public static func extractDuration(for step: BakingProcessStep) -> StepDuration? {
        let instruction = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { return nil }

        let nsText = instruction as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let rawMatches = RegexCache.durationRegex.matches(in: instruction, options: [], range: fullRange)
        guard !rawMatches.isEmpty else { return nil }

        let phaseLower = step.phase.lowercased()
        let isPreheatPhase = phaseLower.contains("preheat") && !phaseLower.contains("bake")
        let isCoolPhase = phaseLower.contains("cool") && !phaseLower.contains("bake")

        var candidates: [RawDurationMatch] = []

        for match in rawMatches {
            guard let (minM, maxM, isRangeMatch) = parseMatchMinutes(match, in: nsText) else { continue }
            guard maxM > 0 else { continue }

            let beforeStart = max(0, match.range.location - 48)
            let beforeText = nsText.substring(with: NSRange(location: beforeStart, length: match.range.location - beforeStart))
            let afterStart = match.range.location + match.range.length
            let afterLen = min(24, nsText.length - afterStart)
            let afterText = afterLen > 0 ? nsText.substring(with: NSRange(location: afterStart, length: afterLen)) : ""

            // Clause containing this match (bounded by sentence/clause separators)
            let clause = enclosingClause(around: match.range, in: nsText)

            // Skip internal fold/turn intervals, milestones, and lead-time references
            if matchesRegex(RegexCache.internalIntervalBeforeRegex, in: beforeText) {
                continue
            }
            if matchesRegex(RegexCache.internalIntervalAfterRegex, in: afterText) {
                continue
            }

            // Skip "after X min" inside fold/turn clauses (e.g., "fold after 30 min")
            if matchesRegex(RegexCache.afterKeywordBeforeRegex, in: beforeText) {
                if matchesRegex(RegexCache.foldKeywordRegex, in: clause) || rawMatches.count > 1 {
                    continue
                }
            }

            // Skip "X min later" inside fold/turn clauses or when another main duration exists
            if matchesRegex(RegexCache.laterAfterRegex, in: afterText) {
                if matchesRegex(RegexCache.foldKeywordRegex, in: clause) || rawMatches.count > 1 {
                    continue
                }
            }

            // Skip oven preheating duration embedded inside a Bake/Score step (runs during final proof/retard)
            if !isPreheatPhase,
               matchesRegex(RegexCache.preheatKeywordRegex, in: clause),
               !matchesRegex(RegexCache.bakeKeywordRegex, in: clause) {
                continue
            }

            // Skip post-bake cooling mention appended to a Bake step when bake durations exist
            if !isCoolPhase,
               matchesRegex(RegexCache.coolVerbRegex, in: clause),
               !matchesRegex(RegexCache.bakeKeywordRegex, in: clause),
               (phaseLower.contains("bake") || rawMatches.count > 1) {
                continue
            }

            let isApprox = isRangeMatch || matchesRegex(RegexCache.approxBeforeRegex, in: beforeText)
            let isTotal = matchesRegex(RegexCache.totalBeforeRegex, in: beforeText)
                || matchesRegex(RegexCache.totalAfterRegex, in: afterText)
            let isAltUpper = matchesRegex(RegexCache.altUpperBoundBeforeRegex, in: beforeText)

            candidates.append(
                RawDurationMatch(
                    range: match.range,
                    minMinutes: minM,
                    maxMinutes: maxM,
                    isApproximate: isApprox,
                    isExplicitTotal: isTotal,
                    isAlternativeUpperBound: isAltUpper
                )
            )
        }

        guard !candidates.isEmpty else { return nil }

        // If an explicit "total" duration was stated (e.g. "4h total"), prefer it.
        if let explicitTotal = candidates.last(where: { $0.isExplicitTotal }) {
            return StepDuration(
                minMinutes: explicitTotal.minMinutes,
                maxMinutes: explicitTotal.maxMinutes,
                isApproximate: explicitTotal.isApproximate
            )
        }

        // Combine sequential sub-durations, folding "or up to X" into the preceding duration's upper bound.
        var combined: [(min: Double, max: Double, approx: Bool)] = []
        for c in candidates {
            if c.isAlternativeUpperBound, let last = combined.last, c.maxMinutes >= last.min {
                combined[combined.count - 1] = (
                    min: last.min,
                    max: max(last.max, c.maxMinutes),
                    approx: true
                )
            } else {
                combined.append((min: c.minMinutes, max: c.maxMinutes, approx: c.isApproximate))
            }
        }

        let totalMin = combined.reduce(0.0) { $0 + $1.min }
        let totalMax = combined.reduce(0.0) { $0 + $1.max }
        let anyApprox = combined.contains { $0.approx }

        guard totalMax > 0 else { return nil }
        return StepDuration(minMinutes: totalMin, maxMinutes: totalMax, isApproximate: anyApprox)
    }

    private static func parseMatchMinutes(
        _ match: NSTextCheckingResult,
        in text: NSString
    ) -> (min: Double, max: Double, isRange: Bool)? {
        func capture(_ name: String) -> String? {
            let r = match.range(withName: name)
            guard r.location != NSNotFound, r.length > 0 else { return nil }
            return text.substring(with: r)
        }

        // 1. Combined hours + minutes ("1h 30m", "1h30")
        if let chStr = capture("ch"), let cmStr = capture("cm"),
           let hours = Double(chStr), let mins = Double(cmStr) {
            let total = hours * 60.0 + mins
            return (total, total, false)
        }
        if let chStr = capture("ch2"), let cmStr = capture("cm2"),
           let hours = Double(chStr), let mins = Double(cmStr) {
            let total = hours * 60.0 + mins
            return (total, total, false)
        }

        // 2. Dual-unit range ("45 min – 1h", "1h–1.5h")
        if let d1Str = capture("d1"), let du1 = capture("du1"),
           let d2Str = capture("d2"), let du2 = capture("du2"),
           let v1 = Double(d1Str), let v2 = Double(d2Str),
           let m1 = toMinutes(v1, unit: du1), let m2 = toMinutes(v2, unit: du2),
           m2 >= m1 {
            return (m1, m2, abs(m2 - m1) >= 0.5)
        }

        // 3. Shared-unit range ("4.5–5h", "45–60 min", "14–16h")
        if let r1Str = capture("r1"), let r2Str = capture("r2"), let ru = capture("ru"),
           let v1 = Double(r1Str), let v2 = Double(r2Str),
           v2 >= v1,
           let m1 = toMinutes(v1, unit: ru), let m2 = toMinutes(v2, unit: ru) {
            return (m1, m2, abs(m2 - m1) >= 0.5)
        }

        // 4. Single duration ("45 min", "4.5h", "20m")
        if let s1Str = capture("s1"), let su = capture("su"),
           let v1 = Double(s1Str),
           let m1 = toMinutes(v1, unit: su) {
            return (m1, m1, false)
        }

        return nil
    }

    private static func toMinutes(_ value: Double, unit: String) -> Double? {
        let u = unit.lowercased()
        if u.hasPrefix("day") {
            return value * 24.0 * 60.0
        }
        if u.hasPrefix("h") {
            return value * 60.0
        }
        if u.hasPrefix("m") {
            return value
        }
        if u.hasPrefix("s") {
            return value / 60.0
        }
        return nil
    }

    private static func enclosingClause(around range: NSRange, in text: NSString) -> String {
        let separators = CharacterSet(charactersIn: ".;,\n")
        var start = range.location
        while start > 0 {
            let scalar = text.character(at: start - 1)
            if let uni = UnicodeScalar(scalar), separators.contains(uni) {
                // Keep decimal dots like "4.5h" inside the clause
                if uni == ".", start >= 2, start < text.length,
                   let prev = UnicodeScalar(text.character(at: start - 2)),
                   let next = UnicodeScalar(text.character(at: start)),
                   CharacterSet.decimalDigits.contains(prev),
                   CharacterSet.decimalDigits.contains(next) {
                    start -= 1
                    continue
                }
                break
            }
            start -= 1
        }
        var end = range.location + range.length
        while end < text.length {
            let scalar = text.character(at: end)
            if let uni = UnicodeScalar(scalar), separators.contains(uni) {
                if uni == ".", end >= 1, end + 1 < text.length,
                   let prev = UnicodeScalar(text.character(at: end - 1)),
                   let next = UnicodeScalar(text.character(at: end + 1)),
                   CharacterSet.decimalDigits.contains(prev),
                   CharacterSet.decimalDigits.contains(next) {
                    end += 1
                    continue
                }
                break
            }
            end += 1
        }
        return text.substring(with: NSRange(location: start, length: max(0, end - start)))
    }

    private static func matchesRegex(_ regex: NSRegularExpression, in text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) != nil
    }
}
