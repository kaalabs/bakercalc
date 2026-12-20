import Foundation
import Observation
import BakerCalcCore

public enum FlourSortOption: String, CaseIterable, Identifiable, Sendable {
    case brand = "Brand (A–Z)"
    case proteinDesc = "Protein (High → Low)"
    case strengthDesc = "Strength W (High → Low)"
    case ashAsc = "Ash % (Low → High)"
    case country = "Country"

    public var id: String { rawValue }
}

/// Editable draft state for adding or modifying a flour in the Flour Database.
@MainActor
@Observable
public final class FlourEditorDraft: Identifiable {
    public let id: String
    public let isEditing: Bool
    public let isBuiltIn: Bool

    public var brand: String
    public var name: String
    public var country: String
    public var classification: String
    public var grainType: FlourGrainType
    public var millingMethod: FlourMillingMethod
    public var isOrganic: Bool

    public var proteinText: String
    public var wValueText: String
    public var plRatioText: String
    public var ashText: String
    public var absorptionText: String
    public var fallingNumberText: String
    public var extractionText: String

    public var recommendedUses: String
    public var notes: String
    public var sourceURLText: String
    public var validationError: String?

    public init(creatingNew: Bool = true) {
        self.id = UUID().uuidString
        self.isEditing = !creatingNew
        self.isBuiltIn = false
        self.brand = ""
        self.name = ""
        self.country = ""
        self.classification = ""
        self.grainType = .wheat
        self.millingMethod = .rollerMilled
        self.isOrganic = false
        self.proteinText = ""
        self.wValueText = ""
        self.plRatioText = ""
        self.ashText = ""
        self.absorptionText = ""
        self.fallingNumberText = ""
        self.extractionText = ""
        self.recommendedUses = ""
        self.notes = ""
        self.sourceURLText = ""
        self.validationError = nil
    }

    public init(editing flour: FlourProfile) {
        self.id = flour.id
        self.isEditing = true
        self.isBuiltIn = flour.isBuiltIn
        self.brand = flour.brand
        self.name = flour.name
        self.country = flour.country
        self.classification = flour.classification
        self.grainType = flour.grainType
        self.millingMethod = flour.millingMethod
        self.isOrganic = flour.isOrganic
        self.proteinText = flour.proteinPercent.map { String(format: "%.1f", $0) } ?? ""
        self.wValueText = flour.wValue.map(String.init) ?? ""
        self.plRatioText = flour.plRatio.map { String(format: "%.2f", $0) } ?? ""
        self.ashText = flour.ashPercent.map { String(format: "%.2f", $0) } ?? ""
        self.absorptionText = flour.waterAbsorptionPercent.map { String(format: "%.0f", $0) } ?? ""
        self.fallingNumberText = flour.fallingNumberSeconds.map(String.init) ?? ""
        self.extractionText = flour.extractionRatePercent.map { String(format: "%.0f", $0) } ?? ""
        self.recommendedUses = flour.recommendedUses
        self.notes = flour.notes
        self.sourceURLText = flour.sourceURL ?? ""
        self.validationError = nil
    }

    public convenience init(fromCandidate candidate: DiscoveredFlourCandidate, existingMatch: FlourProfile? = nil) {
        if let existingMatch {
            self.init(editing: existingMatch)
        } else {
            self.init(creatingNew: true)
        }
        apply(from: candidate, overwriteIdentity: existingMatch == nil)
    }

    /// Populates form fields from an AI-discovered flour candidate.
    public func apply(from candidate: DiscoveredFlourCandidate, overwriteIdentity: Bool = true) {
        if overwriteIdentity || brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !candidate.brand.isEmpty { brand = candidate.brand }
        }
        if overwriteIdentity || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !candidate.name.isEmpty { name = candidate.name }
        }
        if !candidate.country.isEmpty { country = candidate.country }
        if !candidate.classification.isEmpty { classification = candidate.classification }
        grainType = candidate.grainType
        if candidate.millingMethod != .unspecified {
            millingMethod = candidate.millingMethod
        }
        isOrganic = candidate.isOrganic

        if let p = candidate.proteinPercent { proteinText = String(format: "%.1f", p) }
        if let w = candidate.wValue { wValueText = "\(w)" }
        if let pl = candidate.plRatio { plRatioText = String(format: "%.2f", pl) }
        if let ash = candidate.ashPercent { ashText = String(format: "%.2f", ash) }
        if let absPct = candidate.waterAbsorptionPercent { absorptionText = String(format: "%.0f", absPct) }
        if let fn = candidate.fallingNumberSeconds { fallingNumberText = "\(fn)" }
        if let ext = candidate.extractionRatePercent { extractionText = String(format: "%.0f", ext) }
        if !candidate.recommendedUses.isEmpty { recommendedUses = candidate.recommendedUses }
        if !candidate.notes.isEmpty { notes = candidate.notes }
        if let url = candidate.sourceURL, !url.isEmpty { sourceURLText = url }
        validationError = nil
    }

    public var resolvedSourceURL: URL? {
        guard let cleaned = FlourProfile.cleanSourceURL(sourceURLText),
              let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    public var canSave: Bool {
        !brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var autoFillSearchQuery: String {
        [brand, name, classification, country]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Validates all fields and constructs a `FlourProfile`, or populates `validationError` and returns `nil`.
    public func buildValidatedFlour() -> FlourProfile? {
        let trimmedBrand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBrand.isEmpty, !trimmedName.isEmpty else {
            validationError = "Please enter both a brand/mill name and a flour name."
            return nil
        }

        func parseDouble(_ raw: String, fieldName: String) -> (Double?, Bool) {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return (nil, true) }
            guard let val = RecipeViewModel.parseNumber(t), val >= 0 else {
                validationError = "\(fieldName) must be a valid non-negative number."
                return (nil, false)
            }
            return (val, true)
        }

        func parseInt(_ raw: String, fieldName: String) -> (Int?, Bool) {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return (nil, true) }
            guard let val = RecipeViewModel.parseNumber(t), val >= 0 else {
                validationError = "\(fieldName) must be a valid non-negative whole number."
                return (nil, false)
            }
            return (Int(val.rounded()), true)
        }

        validationError = nil
        let (protein, ok1) = parseDouble(proteinText, fieldName: "Protein %")
        let (wVal, ok2) = parseInt(wValueText, fieldName: "Strength W")
        let (pl, ok3) = parseDouble(plRatioText, fieldName: "P/L Ratio")
        let (ash, ok4) = parseDouble(ashText, fieldName: "Ash %")
        let (absPct, ok5) = parseDouble(absorptionText, fieldName: "Water Absorption %")
        let (fn, ok6) = parseInt(fallingNumberText, fieldName: "Falling Number")
        let (ext, ok7) = parseDouble(extractionText, fieldName: "Extraction Rate %")

        guard ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7 else { return nil }

        let trimmedSourceURL = sourceURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanedSourceURL: String? = nil
        if !trimmedSourceURL.isEmpty {
            guard let validURL = DiscoveredFlourCandidate.validatedWebURLString(trimmedSourceURL) else {
                validationError = "Source URL must be a valid web URL (e.g. https://www.example.com/flour)."
                return nil
            }
            cleanedSourceURL = validURL
        }

        let finalCountry = country.trimmingCharacters(in: .whitespacesAndNewlines)
        return FlourProfile(
            id: id,
            brand: trimmedBrand,
            name: trimmedName,
            country: finalCountry.isEmpty ? "Europe" : finalCountry,
            classification: classification,
            grainType: grainType,
            millingMethod: millingMethod,
            proteinPercent: protein,
            ashPercent: ash,
            wValue: wVal,
            plRatio: pl,
            waterAbsorptionPercent: absPct,
            fallingNumberSeconds: fn,
            extractionRatePercent: ext,
            isOrganic: isOrganic,
            recommendedUses: recommendedUses,
            notes: notes,
            sourceURL: cleanedSourceURL,
            isBuiltIn: isBuiltIn,
            updatedAt: Date()
        )
    }
}

/// Active phase of the AI-Assisted Flour Web Search workflow.
public enum FlourWebSearchPhase: Equatable, Sendable {
    /// Initial state showing example search suggestions.
    case idle
    /// Phase A: Scope classification + lightweight full-lineup catalog discovery in flight.
    case discoveringCatalog
    /// Phase B: Interactive pause where the baker filters and selects flours from the discovered lineup.
    case selectingFromCatalog
    /// Phase C: Deep technical spec research, verification & Decision 1 grounding audit (Single Flour OR selected lineup flours).
    case researchingFlours
    /// Phase D: Researched flour cards ready for review and database import.
    case showingResults
}

/// Live visual state for one stage in the graphical Flour AI Web Search pipeline.
public struct FlourSearchStageDisplay: Identifiable, Equatable, Sendable {
    public let stage: FlourWebSearchStage
    public var status: FlourWebSearchStageStatus
    public var modelLabel: String
    public var detail: String
    public var elapsedSeconds: Double?
    public var expectedSeconds: Double

    public var id: Int { stage.rawValue }

    public init(
        stage: FlourWebSearchStage,
        status: FlourWebSearchStageStatus = .pending,
        modelLabel: String,
        detail: String = "",
        elapsedSeconds: Double? = nil,
        expectedSeconds: Double
    ) {
        self.stage = stage
        self.status = status
        self.modelLabel = modelLabel
        self.detail = detail
        self.elapsedSeconds = elapsedSeconds
        self.expectedSeconds = expectedSeconds
    }
}

/// Observable UI state for the Flour Database Browser, Editor, inline Picker, and AI Web Search.
@MainActor
@Observable
public final class FlourUIState {
    // Browser filters & sorting
    public var searchText: String = ""
    public var selectedBrand: String = "All Brands / Mills"
    public var selectedCountry: String = "All Countries"
    public var selectedGrain: FlourGrainType? = nil
    public var sortOption: FlourSortOption = .brand

    // Modals & confirmations
    public var editorDraft: FlourEditorDraft? = nil
    public var flourPendingDelete: FlourProfile? = nil
    public var showResetConfirm: Bool = false
    public var pendingDuplicatesCleanup: [(keep: FlourProfile, duplicate: FlourProfile)] = []
    public var showDuplicatesCleanupConfirm: Bool = false
    public var feedbackMessage: String? = nil

    // Inline recipe picker popover
    public var isQuickPickerPresented: Bool = false
    public var quickPickerQuery: String = ""
    public var quickPickerCountry: String = "All"

    // AI-Assisted Web Search sheet state
    public var isWebSearchSheetPresented: Bool = false
    public var webSearchQuery: String = ""
    public var webSearchMode: FlourSearchMode = .auto
    public var webSearchPhase: FlourWebSearchPhase = .idle
    public var isSearchingWeb: Bool = false
    public var webSearchPhaseText: String = ""
    public var webSearchStages: [FlourSearchStageDisplay] = []
    public var activeWebSearchStage: FlourWebSearchStage = .scopeClassification
    public var webSearchResolvedScope: FlourSearchMode = .auto
    public var webSearchProgress: Double = 0.0
    public var webSearchElapsedSeconds: Double = 0.0
    public var webSearchEstimatedRemainingSeconds: Double? = nil
    public var liveSearchQueries: [String] = []
    public var liveFetchedURLs: [String] = []
    public var liveSearchThought: String = ""
    public var isSearchThoughtExpanded: Bool = false
    public var webSearchError: String? = nil
    public var webSearchResult: FlourWebSearchResult? = nil
    public var selectedCandidateIDs: Set<String> = []
    public var importedCandidateIDs: Set<String> = []

    // Two-Phase Mill / Brand Lineup catalog selection & batching state
    public var catalogResult: MillLineupCatalogResult? = nil
    public var selectedCatalogIDs: Set<String> = []
    public var researchedCatalogIDs: Set<String> = []
    public var catalogFilterText: String = ""
    public var catalogSelectedGrainFilter: FlourGrainType? = nil
    public var catalogHideExistingInDB: Bool = false
    public var catalogOrganicOnly: Bool = false
    public var manualCatalogFlourNameDraft: String = ""
    public var isLoadingMoreCatalogNames: Bool = false
    public var activeDeepResearchSelectionCount: Int = 0
    public var activeDeepResearchBatchIndex: Int = 0
    public var activeDeepResearchBatchCount: Int = 1

    // Editor AI Auto-Fill state
    public var isAutoFillingEditor: Bool = false
    public var editorAutoFillStatus: String? = nil
    public var editorAutoFillError: String? = nil
    public var editorAutoFillCitations: [WebCitation] = []

    private let geminiClient = GeminiInteractionsClient()
    private var webSearchCache = FlourWebSearchResultCache()
    private var catalogCache = MillLineupCatalogCache()
    private var currentCatalogCacheKey: String? = nil
    @ObservationIgnored private var cachedCatalogMatchKey: String? = nil
    @ObservationIgnored private var cachedCatalogMatchesByID: [String: FlourProfile] = [:]
    @ObservationIgnored private var cachedResultMatchKey: String? = nil
    @ObservationIgnored private var cachedResultMatchesByID: [String: FlourProfile] = [:]
    private var toastTask: Task<Void, Never>?
    private var webSearchTask: Task<Void, Never>?
    private var webSearchTickerTask: Task<Void, Never>?
    private var editorAutoFillTask: Task<Void, Never>?

    private var webSearchStartDate: Date?
    private var activeStageStartDate: Date?
    private var webSearchActiveRoutingMode: AIModelRoutingMode = .bestFit
    private var webSearchThoughtChunkCount: Int = 0
    private var activeBatchSize: Int = 1
    private var priorScopeStageTrace: WorkflowStageTrace? = nil
    private var priorScopeUsage: AuditUsageStats? = nil

    /// Human-readable estimated remaining time string for the progress header.
    public var webSearchETAText: String {
        guard isSearchingWeb else { return "" }
        guard let rem = webSearchEstimatedRemainingSeconds else { return "Estimating…" }
        if activeWebSearchStage == .groundingAudit && activeDeepResearchBatchIndex >= activeDeepResearchBatchCount && rem <= 2.5 {
            return "Almost done…"
        }
        let rounded = Int(rem.rounded())
        if rounded <= 2 {
            return "Almost done…"
        }
        return "~\(rounded)s left"
    }

    /// Number of completed (or skipped) stages in the active workflow pipeline.
    public var completedWebSearchStageCount: Int {
        webSearchStages.filter { $0.status == .completed || $0.status == .skipped }.count
    }

    /// 1-based display index of the active stage inside `webSearchStages`.
    public var activeWebSearchStageDisplayNumber: Int {
        if let idx = webSearchStages.firstIndex(where: { $0.stage == activeWebSearchStage }) {
            return idx + 1
        }
        return 1
    }

    public init() {}

    public func showToast(_ message: String) {
        toastTask?.cancel()
        feedbackMessage = message
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            if self?.feedbackMessage == message {
                self?.feedbackMessage = nil
            }
        }
    }

    public func resetEditorAutoFillState() {
        cancelEditorAutoFill()
        editorAutoFillStatus = nil
        editorAutoFillError = nil
        editorAutoFillCitations = []
    }

    // MARK: - Mill Lineup Catalog Filtering & Selection Helpers

    public func catalogGrainTypesPresent() -> [FlourGrainType] {
        guard let flours = catalogResult?.flours, !flours.isEmpty else { return [] }
        let present = Set(flours.map(\.grainType))
        return FlourGrainType.allCases.filter { present.contains($0) }
    }

    public var catalogHasOrganicFlours: Bool {
        catalogResult?.flours.contains(where: \.isOrganic) == true
    }

    /// Memoized `O(1)` lookup map from `DiscoveredCatalogFlour.id` -> matching existing `FlourProfile`.
    /// Pre-filters `database` to same-brand entries once per `(catalog, database)` change instead of
    /// repeatedly running semantic regex matching inside SwiftUI render loops and `.sorted` comparators.
    public func catalogExistingMatches(against database: [FlourProfile]) -> [String: FlourProfile] {
        guard let catalog = catalogResult, !catalog.flours.isEmpty, !database.isEmpty else {
            return [:]
        }

        var hasher = Hasher()
        hasher.combine(catalog.interactionId)
        hasher.combine(catalog.flours.count)
        for entry in catalog.flours {
            hasher.combine(entry.id)
        }
        hasher.combine(database.count)
        for flour in database {
            hasher.combine(flour.id)
            hasher.combine(flour.updatedAt?.timeIntervalSinceReferenceDate)
        }
        let cacheKey = String(hasher.finalize())

        if cachedCatalogMatchKey == cacheKey {
            return cachedCatalogMatchesByID
        }

        // Pre-filter DB to only flours whose brand matches the catalog's mill/brand(s)
        let catalogBrands = Array(Set(catalog.flours.map(\.brand).filter { !$0.isEmpty } + (catalog.millName.isEmpty ? [] : [catalog.millName])))
        let candidateDB: [FlourProfile]
        if catalogBrands.isEmpty {
            candidateDB = database
        } else {
            candidateDB = database.filter { existing in
                catalogBrands.contains { FlourWebSearchPromptBuilder.brandsMatch($0, existing.brand) }
            }
        }

        var map: [String: FlourProfile] = [:]
        if !candidateDB.isEmpty {
            map.reserveCapacity(min(catalog.flours.count, candidateDB.count))
            for entry in catalog.flours {
                if let match = Self.findExistingMatch(forCatalogEntry: entry, in: candidateDB) {
                    map[entry.id] = match
                }
            }
        }

        cachedCatalogMatchKey = cacheKey
        cachedCatalogMatchesByID = map
        return map
    }

    /// Memoized `O(1)` lookup map from `DiscoveredFlourCandidate.id` -> matching existing `FlourProfile`
    /// for Phase D results cards so toggling checkboxes / Select All never re-scans the database.
    public func resultExistingMatches(against database: [FlourProfile]) -> [String: FlourProfile] {
        guard let result = webSearchResult, !result.flours.isEmpty, !database.isEmpty else {
            return [:]
        }

        var hasher = Hasher()
        hasher.combine(result.interactionId)
        hasher.combine(result.flours.count)
        for candidate in result.flours {
            hasher.combine(candidate.id)
        }
        hasher.combine(database.count)
        for flour in database {
            hasher.combine(flour.id)
            hasher.combine(flour.updatedAt?.timeIntervalSinceReferenceDate)
        }
        let cacheKey = String(hasher.finalize())

        if cachedResultMatchKey == cacheKey {
            return cachedResultMatchesByID
        }

        let candidateBrands = Array(Set(result.flours.map(\.brand).filter { !$0.isEmpty }))
        let candidateDB: [FlourProfile] = candidateBrands.isEmpty
            ? database
            : database.filter { existing in
                candidateBrands.contains { FlourWebSearchPromptBuilder.brandsMatch($0, existing.brand) }
            }

        var map: [String: FlourProfile] = [:]
        if !candidateDB.isEmpty {
            map.reserveCapacity(min(result.flours.count, candidateDB.count))
            for candidate in result.flours {
                if let match = Self.findExistingMatch(for: candidate, in: candidateDB) {
                    map[candidate.id] = match
                }
            }
        }

        cachedResultMatchKey = cacheKey
        cachedResultMatchesByID = map
        return map
    }

    public func catalogNewCount(against database: [FlourProfile]) -> Int {
        guard let flours = catalogResult?.flours else { return 0 }
        let matches = catalogExistingMatches(against: database)
        return flours.reduce(into: 0) { count, entry in
            if matches[entry.id] == nil { count += 1 }
        }
    }

    public func catalogExistingCount(against database: [FlourProfile]) -> Int {
        guard let flours = catalogResult?.flours else { return 0 }
        let matches = catalogExistingMatches(against: database)
        return flours.reduce(into: 0) { count, entry in
            if matches[entry.id] != nil { count += 1 }
        }
    }

    public func remainingUnimportedNewCatalogCount(against database: [FlourProfile]) -> Int {
        catalogNewCount(against: database)
    }

    /// Returns filtered catalog flours ordered with New flours first (A-Z), followed by Already-in-DB flours (A-Z).
    public func filteredCatalogFlours(
        against database: [FlourProfile],
        existingMatches providedMatches: [String: FlourProfile]? = nil
    ) -> [DiscoveredCatalogFlour] {
        guard let flours = catalogResult?.flours else { return [] }
        let matches = providedMatches ?? catalogExistingMatches(against: database)
        let queryNorm = Self.normalizeLookup(catalogFilterText)

        let filtered = flours.filter { entry in
            if let grainFilter = catalogSelectedGrainFilter, entry.grainType != grainFilter {
                return false
            }
            if catalogOrganicOnly && !entry.isOrganic {
                return false
            }
            if catalogHideExistingInDB && matches[entry.id] != nil {
                return false
            }
            if !queryNorm.isEmpty {
                let haystack = Self.normalizeLookup("\(entry.name) \(entry.classification) \(entry.grainType.rawValue) \(entry.isOrganic ? "organic bio" : "")")
                if !haystack.contains(queryNorm) {
                    return false
                }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            let lhsInDB = matches[lhs.id] != nil
            let rhsInDB = matches[rhs.id] != nil
            if lhsInDB != rhsInDB {
                return !lhsInDB
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public func toggleCatalogSelection(_ id: String) {
        var updated = selectedCatalogIDs
        if updated.contains(id) {
            updated.remove(id)
        } else {
            updated.insert(id)
        }
        selectedCatalogIDs = updated
        updateUserSelectionStageDetail()
    }

    public func selectAllNewVisibleCatalogFlours(against database: [FlourProfile]) {
        let matches = catalogExistingMatches(against: database)
        let visibleNewIDs = filteredCatalogFlours(against: database, existingMatches: matches)
            .filter { matches[$0.id] == nil }
            .map(\.id)
        // Single atomic Set assignment -> 1 @Observable notification instead of N!
        var updated = selectedCatalogIDs
        updated.formUnion(visibleNewIDs)
        selectedCatalogIDs = updated
        updateUserSelectionStageDetail()
    }

    public func clearCatalogSelection() {
        selectedCatalogIDs.removeAll()
        updateUserSelectionStageDetail()
    }

    public func addManualCatalogFlourName() {
        let trimmed = manualCatalogFlourNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let catalog = catalogResult else { return }

        // If an identical name already exists in the catalog, simply select it instead of duplicating
        let normTarget = Self.normalizeLookup(trimmed)
        if let existing = catalog.flours.first(where: { Self.normalizeLookup($0.name) == normTarget }) {
            selectedCatalogIDs.insert(existing.id)
            manualCatalogFlourNameDraft = ""
            updateUserSelectionStageDetail()
            return
        }

        let isBio = normTarget.contains("bio") || normTarget.contains("organic") || normTarget.contains("eko")
        let inferredGrain: FlourGrainType = {
            if normTarget.contains("volkoren") || normTarget.contains("whole") || normTarget.contains("integrale") || normTarget.contains("vollkorn") {
                return .wholeWheat
            }
            if normTarget.contains("spelt") || normTarget.contains("dinkel") || normTarget.contains("epeautre") {
                return .spelt
            }
            if normTarget.contains("rogge") || normTarget.contains("rye") || normTarget.contains("roggen") || normTarget.contains("seigle") {
                return .rye
            }
            if normTarget.contains("emmer") { return .emmer }
            if normTarget.contains("einkorn") || normTarget.contains("eenkoorn") { return .einkorn }
            if normTarget.contains("semola") || normTarget.contains("semolina") || normTarget.contains("durum") { return .durum }
            return .wheat
        }()

        let manual = DiscoveredCatalogFlour(
            brand: catalog.millName,
            name: trimmed,
            classification: "",
            grainType: inferredGrain,
            isOrganic: isBio,
            productURL: nil,
            isManualEntry: true
        )
        catalogResult = catalog.appendingManualFlour(manual)
        selectedCatalogIDs.insert(manual.id)
        manualCatalogFlourNameDraft = ""
        updateUserSelectionStageDetail()
    }

    private func updateUserSelectionStageDetail() {
        guard let idx = webSearchStages.firstIndex(where: { $0.stage == .userSelection }) else { return }
        if webSearchStages[idx].status == .waitingForUser {
            let count = selectedCatalogIDs.count
            webSearchStages[idx].detail = count == 0 ? "Pick flours" : "\(count) selected"
        }
    }

    // MARK: - AI Web Search Execution (Single Flour Fast Path & Two-Phase Mill Lineup)

    public func runWebSearch(
        query rawQuery: String? = nil,
        routingMode: AIModelRoutingMode = .bestFit,
        existingDatabase: [FlourProfile],
        forceRefresh: Bool = false,
        onMissingAPIKey: () -> Void
    ) {
        let query = (rawQuery ?? webSearchQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if rawQuery != nil {
            webSearchQuery = query
        }

        let requestedMode = webSearchMode
        let dbSnapshot = existingDatabase

        // Fast zero-token local routing for explicit modes & unambiguous .auto queries
        if requestedMode == .singleFlour {
            startSingleFlourSearch(
                query: query,
                routingMode: routingMode,
                existingDatabase: dbSnapshot,
                forceRefresh: forceRefresh,
                scopeAlreadyResolvedBy: nil,
                onMissingAPIKey: onMissingAPIKey
            )
            return
        }

        if requestedMode == .millLineup {
            startMillLineupCatalogDiscovery(
                query: query,
                routingMode: routingMode,
                forceRefresh: forceRefresh,
                scopeAlreadyResolvedBy: nil,
                onMissingAPIKey: onMissingAPIKey
            )
            return
        }

        // requestedMode == .auto: check zero-token local classifier first
        if let localScope = FlourWebSearchPromptBuilder.classifyScopeLocally(query) {
            if localScope == .singleFlour {
                startSingleFlourSearch(
                    query: query,
                    routingMode: routingMode,
                    existingDatabase: dbSnapshot,
                    forceRefresh: forceRefresh,
                    scopeAlreadyResolvedBy: "Local",
                    onMissingAPIKey: onMissingAPIKey
                )
            } else {
                startMillLineupCatalogDiscovery(
                    query: query,
                    routingMode: routingMode,
                    forceRefresh: forceRefresh,
                    scopeAlreadyResolvedBy: "Local",
                    onMissingAPIKey: onMissingAPIKey
                )
            }
            return
        }

        // Ambiguous .auto query: classify with Decision 1 first, then branch seamlessly
        let (apiKey, _) = APIKeyStore.loadKey()
        guard let apiKey, !apiKey.isEmpty else {
            onMissingAPIKey()
            return
        }

        cancelWebSearchInternal(resetPhaseToIdle: true)
        resetLineupCatalogSessionState()

        webSearchPhase = .discoveringCatalog
        isSearchingWeb = true
        webSearchActiveRoutingMode = routingMode
        webSearchResolvedScope = .auto
        webSearchStartDate = Date()
        activeStageStartDate = Date()
        webSearchElapsedSeconds = 0.0
        webSearchProgress = 0.03
        webSearchThoughtChunkCount = 0
        activeDeepResearchBatchIndex = 1
        activeDeepResearchBatchCount = 1
        activeBatchSize = 1
        webSearchStages = Self.makeInitialStages(routingMode: routingMode, scope: .auto, localScopeLabel: nil)
        activeWebSearchStage = .scopeClassification
        webSearchPhaseText = "Classifying search scope…"
        liveSearchQueries = []
        liveFetchedURLs = []
        liveSearchThought = ""
        webSearchError = nil
        webSearchResult = nil
        selectedCandidateIDs = []
        importedCandidateIDs = []

        updateWebSearchProgressAndETA()
        startWebSearchTicker()

        webSearchTask = Task { [weak self, geminiClient] in
            do {
                let classification = try await geminiClient.classifyFlourSearchScope(
                    query: query,
                    mode: .auto,
                    routingMode: routingMode,
                    apiKey: apiKey,
                    onStageUpdate: { [weak self] stageText in
                        Task { @MainActor [weak self] in
                            self?.webSearchPhaseText = stageText
                        }
                    },
                    onStageEvent: { [weak self] event in
                        Task { @MainActor [weak self] in
                            self?.applyWebSearchStageEvent(event)
                        }
                    }
                )
                guard let self, !Task.isCancelled else { return }

                self.priorScopeStageTrace = classification.stageTrace
                self.priorScopeUsage = classification.usage

                if classification.resolvedMode == .singleFlour {
                    // Collapse smoothly to the 4-stage Single Flour fast path
                    await self.executeSingleFlourTaskBody(
                        query: query,
                        routingMode: routingMode,
                        existingDatabase: dbSnapshot,
                        apiKey: apiKey,
                        forceRefresh: forceRefresh,
                        alreadyClassifiedByDecision1: true
                    )
                } else {
                    // Continue Phase A: Mill Lineup Catalog Discovery (checking 24h catalog cache first!)
                    await self.executeCatalogDiscoveryTaskBody(
                        query: query,
                        routingMode: routingMode,
                        apiKey: apiKey,
                        forceRefresh: forceRefresh,
                        priorScopeStageTrace: classification.stageTrace,
                        priorScopeUsage: classification.usage
                    )
                }
            } catch is CancellationError {
                guard let self else { return }
                self.finishCancelledWebSearch(returnToCatalogIfAvailable: false)
            } catch {
                guard let self else { return }
                self.finishFailedWebSearch(error.localizedDescription, returnToCatalogIfAvailable: false)
            }
        }
    }

    /// Forces a fresh web scan of the current mill lineup, bypassing the 24h catalog cache.
    public func rescanMillLineupCatalog(
        routingMode: AIModelRoutingMode = .bestFit,
        onMissingAPIKey: () -> Void
    ) {
        let query = webSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        startMillLineupCatalogDiscovery(
            query: query,
            routingMode: routingMode,
            forceRefresh: true,
            scopeAlreadyResolvedBy: nil,
            onMissingAPIKey: onMissingAPIKey
        )
    }

    /// Appends additional flour names when the mill's catalog exceeded one scan (`hasMoreInCatalog == true`).
    public func loadMoreCatalogNames(
        routingMode: AIModelRoutingMode = .bestFit,
        onMissingAPIKey: () -> Void
    ) {
        guard let existingCatalog = catalogResult, !isLoadingMoreCatalogNames else { return }
        let (apiKey, _) = APIKeyStore.loadKey()
        guard let apiKey, !apiKey.isEmpty else {
            onMissingAPIKey()
            return
        }

        let existingNames = existingCatalog.flours.map { entry -> String in
            entry.classification.isEmpty ? entry.name : "\(entry.name) (\(entry.classification))"
        }
        isLoadingMoreCatalogNames = true
        webSearchError = nil

        webSearchTask?.cancel()
        webSearchTask = Task { [weak self, geminiClient] in
            do {
                let extra = try await geminiClient.discoverMillLineupCatalog(
                    query: existingCatalog.query,
                    existingBrandHint: existingCatalog.millName,
                    existingCountryHint: existingCatalog.country,
                    excludingCatalogNames: existingNames,
                    routingMode: routingMode,
                    apiKey: apiKey
                )
                guard let self, !Task.isCancelled else { return }
                let beforeCount = existingCatalog.flours.count
                let merged = existingCatalog.mergingAdditional(extra)
                let addedCount = max(0, merged.flours.count - beforeCount)
                self.catalogResult = merged
                if let cacheKey = self.currentCatalogCacheKey {
                    self.catalogCache.store(merged, forKey: cacheKey)
                }
                self.isLoadingMoreCatalogNames = false
                if addedCount > 0 {
                    self.showToast("Found \(addedCount) additional bread flour\(addedCount == 1 ? "" : "s")")
                } else {
                    self.showToast("No additional bread flours found for \(merged.millName)")
                }
            } catch is CancellationError {
                guard let self else { return }
                self.isLoadingMoreCatalogNames = false
            } catch {
                guard let self else { return }
                self.isLoadingMoreCatalogNames = false
                self.webSearchError = error.localizedDescription
            }
        }
    }

    /// Phase C: Runs targeted deep property research, verification & Decision 1 grounding audit
    /// ONLY for the user's selected catalog flours (auto-batching >12 selections sequentially in chunks of 12).
    public func runTargetedDeepResearch(
        routingMode: AIModelRoutingMode = .bestFit,
        existingDatabase: [FlourProfile],
        forceRefresh: Bool = false,
        onMissingAPIKey: () -> Void
    ) {
        guard let catalog = catalogResult else { return }
        let selected = catalog.flours.filter { selectedCatalogIDs.contains($0.id) }
        guard !selected.isEmpty else { return }

        let dbSnapshot = existingDatabase
        let selectedKeys = selected.map(\.canonicalSelectionKey)
        let cacheKey = FlourWebSearchResultCache.makeKey(
            query: catalog.query,
            mode: .millLineup,
            routingMode: routingMode,
            brandHint: catalog.millName,
            countryHint: catalog.country,
            selectedFlourKeys: selectedKeys
        )

        if !forceRefresh, let cachedResult = webSearchCache.lookup(forKey: cacheKey) {
            cancelWebSearchInternal(resetPhaseToIdle: false)
            webSearchActiveRoutingMode = routingMode
            webSearchResolvedScope = .millLineup
            webSearchPhase = .showingResults
            isSearchingWeb = false
            webSearchProgress = 1.0
            webSearchElapsedSeconds = 0.0
            webSearchEstimatedRemainingSeconds = 0
            webSearchError = nil
            webSearchResult = cachedResult
            liveSearchQueries = cachedResult.searchQueries
            liveFetchedURLs = cachedResult.fetchedURLs
            liveSearchThought = cachedResult.thoughtSummary ?? ""
            importedCandidateIDs = []
            markAllStagesCompletedForLineup(selectedCount: selected.count)
            researchedCatalogIDs.formUnion(selected.map(\.id))
            preselectCandidatesAfterTargetedResearch(cachedResult)
            return
        }

        let (apiKey, _) = APIKeyStore.loadKey()
        guard let apiKey, !apiKey.isEmpty else {
            onMissingAPIKey()
            return
        }

        cancelWebSearchInternal(resetPhaseToIdle: false)

        let batchCount = max(1, (selected.count + FlourWebSearchPromptBuilder.maxFloursPerDeepBatch - 1) / FlourWebSearchPromptBuilder.maxFloursPerDeepBatch)
        let firstBatchSize = min(selected.count, FlourWebSearchPromptBuilder.maxFloursPerDeepBatch)

        webSearchPhase = .researchingFlours
        isSearchingWeb = true
        webSearchActiveRoutingMode = routingMode
        webSearchResolvedScope = .millLineup
        webSearchStartDate = Date()
        activeStageStartDate = Date()
        webSearchElapsedSeconds = 0.0
        webSearchProgress = 0.04
        webSearchThoughtChunkCount = 0
        activeDeepResearchSelectionCount = selected.count
        activeDeepResearchBatchIndex = 1
        activeDeepResearchBatchCount = batchCount
        activeBatchSize = firstBatchSize
        liveSearchQueries = []
        liveFetchedURLs = []
        liveSearchThought = ""
        webSearchError = nil
        webSearchResult = nil
        selectedCandidateIDs = []
        importedCandidateIDs = []

        configureStagesForPhaseC(routingMode: routingMode, selectedCount: selected.count, currentBatchSize: firstBatchSize)
        activeWebSearchStage = .webResearch
        webSearchPhaseText = batchCount > 1
            ? "Batch 1/\(batchCount): Researching \(firstBatchSize) selected flours…"
            : "Researching \(selected.count) selected flour\(selected.count == 1 ? "" : "s")…"

        updateWebSearchProgressAndETA()
        startWebSearchTicker()

        webSearchTask = Task { [weak self, geminiClient] in
            do {
                let result = try await geminiClient.researchSelectedLineupFloursWithBestFit(
                    originalQuery: catalog.query,
                    millName: catalog.millName,
                    countryHint: catalog.country,
                    selectedFlours: selected,
                    existingFlours: dbSnapshot,
                    routingMode: routingMode,
                    apiKey: apiKey,
                    onBatchProgress: { [weak self] batchIdx, totalBatches, batchSize in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.activeDeepResearchBatchIndex = batchIdx
                            self.activeDeepResearchBatchCount = totalBatches
                            self.activeBatchSize = batchSize
                            if batchIdx > 1 {
                                self.resetDeepStagesForNextBatch(
                                    routingMode: routingMode,
                                    batchIndex: batchIdx,
                                    batchCount: totalBatches,
                                    batchSize: batchSize
                                )
                            }
                        }
                    },
                    onStageUpdate: { [weak self] stageText in
                        Task { @MainActor [weak self] in
                            self?.webSearchPhaseText = stageText
                        }
                    },
                    onStageEvent: { [weak self] event in
                        Task { @MainActor [weak self] in
                            self?.applyWebSearchStageEvent(event)
                        }
                    },
                    onSearchQueries: { [weak self] queries in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            for q in queries where !self.liveSearchQueries.contains(q) {
                                self.liveSearchQueries.append(q)
                            }
                            self.refreshActiveWebResearchDetail()
                            self.updateWebSearchProgressAndETA()
                        }
                    },
                    onFetchedURLs: { [weak self] urls in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            for u in urls where !self.liveFetchedURLs.contains(u) {
                                self.liveFetchedURLs.append(u)
                            }
                            self.refreshActiveWebResearchDetail()
                            self.updateWebSearchProgressAndETA()
                        }
                    },
                    onThoughtDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.liveSearchThought.append(chunk)
                            self.webSearchThoughtChunkCount += 1
                            self.updateWebSearchProgressAndETA()
                        }
                    },
                    onGeneratingOutput: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let prefix = self.activeDeepResearchBatchCount > 1
                                ? "Batch \(self.activeDeepResearchBatchIndex)/\(self.activeDeepResearchBatchCount): "
                                : ""
                            self.webSearchPhaseText = "\(prefix)Verifying specs & structuring flour entries…"
                        }
                    }
                )

                guard let self, !Task.isCancelled else { return }
                self.stopWebSearchTicker()
                self.webSearchProgress = 1.0
                self.webSearchEstimatedRemainingSeconds = 0
                self.isSearchingWeb = false
                self.webSearchPhaseText = ""
                self.webSearchResult = result
                self.webSearchPhase = .showingResults
                self.webSearchCache.store(result, forKey: cacheKey)
                self.researchedCatalogIDs.formUnion(selected.map(\.id))
                self.preselectCandidatesAfterTargetedResearch(result)

                if result.flours.isEmpty {
                    self.webSearchError = result.summary.isEmpty
                        ? "Could not find published technical specifications for the selected flours."
                        : result.summary
                }
            } catch is CancellationError {
                guard let self else { return }
                self.finishCancelledWebSearch(returnToCatalogIfAvailable: true)
            } catch {
                guard let self else { return }
                self.finishFailedWebSearch(error.localizedDescription, returnToCatalogIfAvailable: true)
            }
        }
    }

    /// Returns cleanly from Phase D results back to the Phase B Mill Lineup checklist (0 tokens!).
    public func returnToCatalogSelection(existingDatabase: [FlourProfile]) {
        guard let catalog = catalogResult else { return }
        webSearchError = nil
        webSearchPhase = .selectingFromCatalog
        isSearchingWeb = false

        // Uncheck items that are now in the database (e.g. just imported) while preserving unimported picks
        let matches = catalogExistingMatches(against: existingDatabase)
        var updated = selectedCatalogIDs
        for entry in catalog.flours where updated.contains(entry.id) {
            if researchedCatalogIDs.contains(entry.id) || matches[entry.id] != nil {
                updated.remove(entry.id)
            }
        }
        selectedCatalogIDs = updated
        restoreStepperToUserSelectionState()
    }

    public func cancelWebSearch() {
        let shouldReturnToCatalog = (webSearchPhase == .researchingFlours && catalogResult != nil)
        cancelWebSearchInternal(resetPhaseToIdle: false)
        if shouldReturnToCatalog {
            webSearchPhase = .selectingFromCatalog
            restoreStepperToUserSelectionState()
        } else if webSearchPhase == .discoveringCatalog {
            webSearchPhase = (catalogResult != nil) ? .selectingFromCatalog : .idle
            if catalogResult != nil {
                restoreStepperToUserSelectionState()
            }
        }
    }

    // MARK: - Private Search Execution Helpers

    private func startSingleFlourSearch(
        query: String,
        routingMode: AIModelRoutingMode,
        existingDatabase: [FlourProfile],
        forceRefresh: Bool,
        scopeAlreadyResolvedBy: String?,
        onMissingAPIKey: () -> Void
    ) {
        let cacheKey = FlourWebSearchResultCache.makeKey(
            query: query,
            mode: .singleFlour,
            routingMode: routingMode,
            existingFlours: existingDatabase
        )

        if !forceRefresh, let cachedResult = webSearchCache.lookup(forKey: cacheKey) {
            cancelWebSearchInternal(resetPhaseToIdle: false)
            resetLineupCatalogSessionState()
            webSearchActiveRoutingMode = routingMode
            webSearchResolvedScope = .singleFlour
            webSearchPhase = .showingResults
            isSearchingWeb = false
            webSearchProgress = 1.0
            webSearchElapsedSeconds = 0.0
            webSearchEstimatedRemainingSeconds = 0
            webSearchError = nil
            webSearchResult = cachedResult
            liveSearchQueries = cachedResult.searchQueries
            liveFetchedURLs = cachedResult.fetchedURLs
            liveSearchThought = cachedResult.thoughtSummary ?? ""
            importedCandidateIDs = []
            selectedCandidateIDs = Set(cachedResult.flours.map(\.id))
            return
        }

        let (apiKey, _) = APIKeyStore.loadKey()
        guard let apiKey, !apiKey.isEmpty else {
            onMissingAPIKey()
            return
        }

        cancelWebSearchInternal(resetPhaseToIdle: true)
        resetLineupCatalogSessionState()

        webSearchPhase = .researchingFlours
        isSearchingWeb = true
        webSearchActiveRoutingMode = routingMode
        webSearchResolvedScope = .singleFlour
        webSearchStartDate = Date()
        activeStageStartDate = Date()
        webSearchElapsedSeconds = 0.0
        webSearchProgress = 0.04
        webSearchThoughtChunkCount = 0
        activeDeepResearchBatchIndex = 1
        activeDeepResearchBatchCount = 1
        activeBatchSize = 1
        webSearchStages = Self.makeInitialStages(routingMode: routingMode, scope: .singleFlour, localScopeLabel: scopeAlreadyResolvedBy)
        activeWebSearchStage = .webResearch
        webSearchPhaseText = "Searching mill specs with Google Search & URL Context…"
        liveSearchQueries = []
        liveFetchedURLs = []
        liveSearchThought = ""
        webSearchError = nil
        webSearchResult = nil
        selectedCandidateIDs = []
        importedCandidateIDs = []

        updateWebSearchProgressAndETA()
        startWebSearchTicker()

        webSearchTask = Task { [weak self] in
            guard let self else { return }
            await self.executeSingleFlourTaskBody(
                query: query,
                routingMode: routingMode,
                existingDatabase: existingDatabase,
                apiKey: apiKey,
                forceRefresh: forceRefresh,
                alreadyClassifiedByDecision1: false
            )
        }
    }

    private func executeSingleFlourTaskBody(
        query: String,
        routingMode: AIModelRoutingMode,
        existingDatabase: [FlourProfile],
        apiKey: String,
        forceRefresh: Bool,
        alreadyClassifiedByDecision1: Bool
    ) async {
        let cacheKey = FlourWebSearchResultCache.makeKey(
            query: query,
            mode: .singleFlour,
            routingMode: routingMode,
            existingFlours: existingDatabase
        )

        if !forceRefresh, let cachedResult = webSearchCache.lookup(forKey: cacheKey) {
            stopWebSearchTicker()
            webSearchResolvedScope = .singleFlour
            webSearchPhase = .showingResults
            isSearchingWeb = false
            webSearchProgress = 1.0
            webSearchEstimatedRemainingSeconds = 0
            webSearchPhaseText = ""
            webSearchResult = cachedResult
            liveSearchQueries = cachedResult.searchQueries
            liveFetchedURLs = cachedResult.fetchedURLs
            liveSearchThought = cachedResult.thoughtSummary ?? ""
            importedCandidateIDs = []
            selectedCandidateIDs = Set(cachedResult.flours.map(\.id))
            return
        }

        if alreadyClassifiedByDecision1 {
            webSearchPhase = .researchingFlours
            webSearchResolvedScope = .singleFlour
            webSearchStages = Self.makeInitialStages(routingMode: routingMode, scope: .singleFlour, localScopeLabel: "Decision 1")
            activeWebSearchStage = .webResearch
            activeStageStartDate = Date()
            webSearchProgress = 0.08
        }

        do {
            let result = try await geminiClient.searchFloursOnWebWithBestFit(
                query: query,
                mode: .singleFlour,
                existingFlours: existingDatabase,
                routingMode: routingMode,
                apiKey: apiKey,
                onStageUpdate: { [weak self] stageText in
                    Task { @MainActor [weak self] in
                        self?.webSearchPhaseText = stageText
                    }
                },
                onStageEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        // Preserve our Stage 0 label if already classified by Decision 1 / Local
                        if event.stage == .scopeClassification && alreadyClassifiedByDecision1 {
                            return
                        }
                        self?.applyWebSearchStageEvent(event)
                    }
                },
                onSearchQueries: { [weak self] queries in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        for q in queries where !self.liveSearchQueries.contains(q) {
                            self.liveSearchQueries.append(q)
                        }
                        self.webSearchPhaseText = "Reading mill technical sheets & product pages…"
                        self.refreshActiveWebResearchDetail()
                        self.updateWebSearchProgressAndETA()
                    }
                },
                onFetchedURLs: { [weak self] urls in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        for u in urls where !self.liveFetchedURLs.contains(u) {
                            self.liveFetchedURLs.append(u)
                        }
                        self.refreshActiveWebResearchDetail()
                        self.updateWebSearchProgressAndETA()
                    }
                },
                onThoughtDelta: { [weak self] chunk in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.liveSearchThought.append(chunk)
                        self.webSearchThoughtChunkCount += 1
                        self.updateWebSearchProgressAndETA()
                    }
                },
                onGeneratingOutput: { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.webSearchPhaseText = "Verifying specs & structuring flour database entry…"
                    }
                }
            )

            guard !Task.isCancelled else { return }
            stopWebSearchTicker()
            webSearchProgress = 1.0
            webSearchEstimatedRemainingSeconds = 0
            isSearchingWeb = false
            webSearchPhaseText = ""
            webSearchResult = result
            webSearchPhase = .showingResults
            webSearchCache.store(result, forKey: cacheKey)
            selectedCandidateIDs = Set(result.flours.map(\.id))

            if result.flours.isEmpty {
                webSearchError = result.summary.isEmpty
                    ? "Could not find published specifications for \"\(query)\"."
                    : result.summary
            }
        } catch is CancellationError {
            finishCancelledWebSearch(returnToCatalogIfAvailable: false)
        } catch {
            finishFailedWebSearch(error.localizedDescription, returnToCatalogIfAvailable: false)
        }
    }

    private func startMillLineupCatalogDiscovery(
        query: String,
        routingMode: AIModelRoutingMode,
        forceRefresh: Bool,
        scopeAlreadyResolvedBy: String?,
        onMissingAPIKey: () -> Void
    ) {
        let cacheKey = MillLineupCatalogCache.makeKey(query: query, routingMode: routingMode)

        // Zero-token 24h catalog cache hit (independent of DB imports!)
        if !forceRefresh, let cachedCatalog = catalogCache.lookup(forKey: cacheKey) {
            cancelWebSearchInternal(resetPhaseToIdle: false)
            resetLineupCatalogSessionState()
            currentCatalogCacheKey = cacheKey
            webSearchActiveRoutingMode = routingMode
            webSearchResolvedScope = .millLineup
            catalogResult = cachedCatalog
            webSearchPhase = .selectingFromCatalog
            isSearchingWeb = false
            webSearchProgress = 1.0
            webSearchElapsedSeconds = 0.0
            webSearchEstimatedRemainingSeconds = 0
            webSearchError = nil
            webSearchResult = nil
            liveSearchQueries = cachedCatalog.searchQueries
            liveFetchedURLs = cachedCatalog.fetchedURLs
            liveSearchThought = cachedCatalog.thoughtSummary ?? ""
            webSearchStages = Self.makeInitialStages(routingMode: routingMode, scope: .millLineup, localScopeLabel: scopeAlreadyResolvedBy)
            markCatalogPhaseCompletedInStepper(flourCount: cachedCatalog.flours.count, fromCache: true)
            return
        }

        let (apiKey, _) = APIKeyStore.loadKey()
        guard let apiKey, !apiKey.isEmpty else {
            onMissingAPIKey()
            return
        }

        cancelWebSearchInternal(resetPhaseToIdle: false)
        resetLineupCatalogSessionState()
        currentCatalogCacheKey = cacheKey

        webSearchPhase = .discoveringCatalog
        isSearchingWeb = true
        webSearchActiveRoutingMode = routingMode
        webSearchResolvedScope = .millLineup
        webSearchStartDate = Date()
        activeStageStartDate = Date()
        webSearchElapsedSeconds = 0.0
        webSearchProgress = 0.14
        webSearchThoughtChunkCount = 0
        activeDeepResearchBatchIndex = 1
        activeDeepResearchBatchCount = 1
        activeBatchSize = 1
        webSearchStages = Self.makeInitialStages(routingMode: routingMode, scope: .millLineup, localScopeLabel: scopeAlreadyResolvedBy)
        activeWebSearchStage = .catalogDiscovery
        webSearchPhaseText = "Scanning mill bread-flour lineup…"
        liveSearchQueries = []
        liveFetchedURLs = []
        liveSearchThought = ""
        webSearchError = nil
        webSearchResult = nil
        selectedCandidateIDs = []
        importedCandidateIDs = []

        updateWebSearchProgressAndETA()
        startWebSearchTicker()

        webSearchTask = Task { [weak self] in
            guard let self else { return }
            await self.executeCatalogDiscoveryTaskBody(
                query: query,
                routingMode: routingMode,
                apiKey: apiKey,
                forceRefresh: forceRefresh,
                priorScopeStageTrace: nil,
                priorScopeUsage: nil
            )
        }
    }

    private func executeCatalogDiscoveryTaskBody(
        query: String,
        routingMode: AIModelRoutingMode,
        apiKey: String,
        forceRefresh: Bool,
        priorScopeStageTrace: WorkflowStageTrace?,
        priorScopeUsage: AuditUsageStats?
    ) async {
        let cacheKey = MillLineupCatalogCache.makeKey(query: query, routingMode: routingMode)
        currentCatalogCacheKey = cacheKey

        if !forceRefresh, let cachedCatalog = catalogCache.lookup(forKey: cacheKey) {
            stopWebSearchTicker()
            webSearchResolvedScope = .millLineup
            catalogResult = cachedCatalog
            webSearchPhase = .selectingFromCatalog
            isSearchingWeb = false
            webSearchProgress = 1.0
            webSearchEstimatedRemainingSeconds = 0
            webSearchPhaseText = ""
            liveSearchQueries = cachedCatalog.searchQueries
            liveFetchedURLs = cachedCatalog.fetchedURLs
            liveSearchThought = cachedCatalog.thoughtSummary ?? ""
            markCatalogPhaseCompletedInStepper(flourCount: cachedCatalog.flours.count, fromCache: true)
            return
        }

        do {
            let catalog = try await geminiClient.discoverMillLineupCatalog(
                query: query,
                routingMode: routingMode,
                apiKey: apiKey,
                priorScopeStageTrace: priorScopeStageTrace,
                priorScopeUsage: priorScopeUsage,
                onStageUpdate: { [weak self] stageText in
                    Task { @MainActor [weak self] in
                        self?.webSearchPhaseText = stageText
                    }
                },
                onStageEvent: { [weak self] event in
                    Task { @MainActor [weak self] in
                        self?.applyWebSearchStageEvent(event)
                    }
                },
                onSearchQueries: { [weak self] queries in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        for q in queries where !self.liveSearchQueries.contains(q) {
                            self.liveSearchQueries.append(q)
                        }
                        self.refreshActiveDiscoveryDetail()
                        self.updateWebSearchProgressAndETA()
                    }
                },
                onFetchedURLs: { [weak self] urls in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        for u in urls where !self.liveFetchedURLs.contains(u) {
                            self.liveFetchedURLs.append(u)
                        }
                        self.refreshActiveDiscoveryDetail()
                        self.updateWebSearchProgressAndETA()
                    }
                },
                onThoughtDelta: { [weak self] chunk in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.liveSearchThought.append(chunk)
                        self.webSearchThoughtChunkCount += 1
                        self.updateWebSearchProgressAndETA()
                    }
                }
            )

            guard !Task.isCancelled else { return }
            stopWebSearchTicker()
            webSearchProgress = 1.0
            webSearchEstimatedRemainingSeconds = 0
            isSearchingWeb = false
            webSearchPhaseText = ""

            if catalog.flours.isEmpty {
                webSearchPhase = .idle
                if catalog.skippedNonBreadCount > 0 {
                    webSearchError = "Filtered out \(catalog.skippedNonBreadCount) non-bread flour\(catalog.skippedNonBreadCount == 1 ? "" : "s") (cake/pastry/pancake/dessert mixes). Switch scope to Single Flour if you want to look up a specific non-bread product."
                } else {
                    webSearchError = catalog.summary.isEmpty
                        ? "No bread-baking flours were found for \"\(query)\"."
                        : catalog.summary
                }
                return
            }

            catalogResult = catalog
            catalogCache.store(catalog, forKey: cacheKey)
            webSearchPhase = .selectingFromCatalog
            selectedCatalogIDs = [] // Starts with 0 checked per approved UX spec
            markCatalogPhaseCompletedInStepper(flourCount: catalog.flours.count, fromCache: false)
        } catch is CancellationError {
            finishCancelledWebSearch(returnToCatalogIfAvailable: false)
        } catch {
            finishFailedWebSearch(error.localizedDescription, returnToCatalogIfAvailable: false)
        }
    }

    private func preselectCandidatesAfterTargetedResearch(_ result: FlourWebSearchResult) {
        // Pre-select all researched flours EXCEPT those flagged by Decision 1 as potential multilingual DB duplicates
        let defaultChecked = result.flours.filter { !result.potentialDuplicateCandidateIDs.contains($0.id) }
        selectedCandidateIDs = Set(defaultChecked.map(\.id))
    }

    private func resetLineupCatalogSessionState() {
        catalogResult = nil
        selectedCatalogIDs = []
        researchedCatalogIDs = []
        catalogFilterText = ""
        catalogSelectedGrainFilter = nil
        catalogHideExistingInDB = false
        catalogOrganicOnly = false
        manualCatalogFlourNameDraft = ""
        isLoadingMoreCatalogNames = false
        currentCatalogCacheKey = nil
        cachedCatalogMatchKey = nil
        cachedCatalogMatchesByID = [:]
        priorScopeStageTrace = nil
        priorScopeUsage = nil
    }

    private func cancelWebSearchInternal(resetPhaseToIdle: Bool) {
        webSearchTask?.cancel()
        webSearchTask = nil
        stopWebSearchTicker()
        isSearchingWeb = false
        isLoadingMoreCatalogNames = false
        webSearchPhaseText = ""
        webSearchProgress = 0.0
        webSearchEstimatedRemainingSeconds = nil
        if resetPhaseToIdle {
            webSearchPhase = .idle
        }
    }

    private func finishCancelledWebSearch(returnToCatalogIfAvailable: Bool) {
        stopWebSearchTicker()
        isSearchingWeb = false
        webSearchPhaseText = ""
        webSearchProgress = 0.0
        webSearchEstimatedRemainingSeconds = nil
        if returnToCatalogIfAvailable && catalogResult != nil {
            webSearchPhase = .selectingFromCatalog
            restoreStepperToUserSelectionState()
        } else {
            webSearchPhase = .idle
        }
    }

    private func finishFailedWebSearch(_ message: String, returnToCatalogIfAvailable: Bool) {
        stopWebSearchTicker()
        isSearchingWeb = false
        webSearchPhaseText = ""
        webSearchProgress = 0.0
        webSearchEstimatedRemainingSeconds = nil
        webSearchError = message
        if returnToCatalogIfAvailable && catalogResult != nil {
            webSearchPhase = .selectingFromCatalog
            restoreStepperToUserSelectionState()
        } else {
            webSearchPhase = .idle
        }
    }

    // MARK: - Live Stage Progress & ETA Tracker

    private static func makeInitialStages(
        routingMode: AIModelRoutingMode,
        scope: FlourSearchMode,
        localScopeLabel: String?
    ) -> [FlourSearchStageDisplay] {
        let catalogModel = ModelRoutingPlan.flourLineupCatalogDiscovery(mode: routingMode).model.displayName
        let researchModel = ModelRoutingPlan.flourWebSearchResearch(mode: routingMode, resolvedScope: scope).model.displayName
        let verifyModel: String = {
            if scope == .singleFlour { return "Direct" }
            if routingMode == .bestFit { return "Neon / Lean" }
            return ModelRoutingPlan.flourWebSearchVerification(mode: routingMode, resolvedScope: scope).model.displayName
        }()

        let scopeStatus: FlourWebSearchStageStatus
        let scopeModelLabel: String
        let scopeDetail: String
        if let localLabel = localScopeLabel {
            scopeStatus = .completed
            scopeModelLabel = localLabel
            scopeDetail = scope.rawValue
        } else if scope == .auto && routingMode.usesDecisionsAPI {
            scopeStatus = .active
            scopeModelLabel = "Decision 1"
            scopeDetail = "Classifying…"
        } else {
            scopeStatus = .skipped
            scopeModelLabel = "Manual"
            scopeDetail = scope.rawValue
        }

        if scope == .singleFlour {
            return [
                FlourSearchStageDisplay(
                    stage: .scopeClassification,
                    status: scopeStatus,
                    modelLabel: scopeModelLabel,
                    detail: scopeDetail,
                    expectedSeconds: FlourWebSearchStage.scopeClassification.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .singleFlour)
                ),
                FlourSearchStageDisplay(
                    stage: .webResearch,
                    status: .active,
                    modelLabel: Self.compactModelName(researchModel),
                    detail: "Direct Search + URL JSON",
                    expectedSeconds: FlourWebSearchStage.webResearch.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .singleFlour)
                ),
                FlourSearchStageDisplay(
                    stage: .verifyAndStructure,
                    status: .pending,
                    modelLabel: Self.compactModelName(verifyModel),
                    detail: "Direct JSON",
                    expectedSeconds: FlourWebSearchStage.verifyAndStructure.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .singleFlour)
                ),
                FlourSearchStageDisplay(
                    stage: .groundingAudit,
                    status: .pending,
                    modelLabel: "Decision 1",
                    detail: "Spec grounding",
                    expectedSeconds: FlourWebSearchStage.groundingAudit.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .singleFlour)
                )
            ]
        }

        let isScopeActive = (scopeStatus == .active)
        return [
            FlourSearchStageDisplay(
                stage: .scopeClassification,
                status: scopeStatus,
                modelLabel: scopeModelLabel,
                detail: scopeDetail,
                expectedSeconds: FlourWebSearchStage.scopeClassification.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .millLineup)
            ),
            FlourSearchStageDisplay(
                stage: .catalogDiscovery,
                status: isScopeActive ? .pending : .active,
                modelLabel: Self.compactModelName(catalogModel),
                detail: "Full bread lineup",
                expectedSeconds: FlourWebSearchStage.catalogDiscovery.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .millLineup)
            ),
            FlourSearchStageDisplay(
                stage: .userSelection,
                status: .pending,
                modelLabel: "You",
                detail: "Pick flours",
                expectedSeconds: 0.0
            ),
            FlourSearchStageDisplay(
                stage: .webResearch,
                status: .pending,
                modelLabel: Self.compactModelName(researchModel),
                detail: "Selected specs",
                expectedSeconds: FlourWebSearchStage.webResearch.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .millLineup)
            ),
            FlourSearchStageDisplay(
                stage: .verifyAndStructure,
                status: .pending,
                modelLabel: Self.compactModelName(verifyModel),
                detail: "Verify & JSON",
                expectedSeconds: FlourWebSearchStage.verifyAndStructure.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .millLineup)
            ),
            FlourSearchStageDisplay(
                stage: .groundingAudit,
                status: .pending,
                modelLabel: "Decision 1",
                detail: "Spec grounding",
                expectedSeconds: FlourWebSearchStage.groundingAudit.expectedDurationSeconds(routingMode: routingMode, resolvedScope: .millLineup)
            )
        ]
    }

    private func markCatalogPhaseCompletedInStepper(flourCount: Int, fromCache: Bool) {
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .catalogDiscovery }) {
            webSearchStages[idx].status = .completed
            if fromCache {
                webSearchStages[idx].modelLabel = "Cache"
                webSearchStages[idx].elapsedSeconds = 0.0
            }
            webSearchStages[idx].detail = "\(flourCount) found"
        }
        restoreStepperToUserSelectionState()
    }

    private func restoreStepperToUserSelectionState() {
        activeWebSearchStage = .userSelection
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .userSelection }) {
            webSearchStages[idx].status = .waitingForUser
            webSearchStages[idx].modelLabel = "You"
            let count = selectedCatalogIDs.count
            webSearchStages[idx].detail = count == 0 ? "Pick flours" : "\(count) selected"
        }
        for stage in [FlourWebSearchStage.webResearch, .verifyAndStructure, .groundingAudit] {
            if let idx = webSearchStages.firstIndex(where: { $0.stage == stage }) {
                webSearchStages[idx].status = .pending
                webSearchStages[idx].elapsedSeconds = nil
            }
        }
    }

    private func configureStagesForPhaseC(
        routingMode: AIModelRoutingMode,
        selectedCount: Int,
        currentBatchSize: Int
    ) {
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .userSelection }) {
            webSearchStages[idx].status = .completed
            webSearchStages[idx].detail = "\(selectedCount) chosen"
        }
        let researchModel = ModelRoutingPlan.flourWebSearchResearch(mode: routingMode, resolvedScope: .millLineup).model.displayName
        let verifyModel: String = (currentBatchSize == 1)
            ? "Direct"
            : ModelRoutingPlan.flourWebSearchVerification(mode: routingMode, resolvedScope: .millLineup).model.displayName

        if let idx = webSearchStages.firstIndex(where: { $0.stage == .webResearch }) {
            webSearchStages[idx].status = .active
            webSearchStages[idx].modelLabel = Self.compactModelName(researchModel)
            webSearchStages[idx].detail = currentBatchSize == 1 ? "Direct Search + URL" : "\(currentBatchSize) flours"
            webSearchStages[idx].elapsedSeconds = 0
            webSearchStages[idx].expectedSeconds = FlourWebSearchStage.webResearch.expectedDurationSeconds(
                routingMode: routingMode,
                resolvedScope: .millLineup,
                selectedCount: currentBatchSize
            )
        }
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .verifyAndStructure }) {
            webSearchStages[idx].status = .pending
            webSearchStages[idx].modelLabel = Self.compactModelName(verifyModel)
            webSearchStages[idx].detail = currentBatchSize == 1 ? "Direct JSON" : "Verify & JSON"
            webSearchStages[idx].elapsedSeconds = nil
            webSearchStages[idx].expectedSeconds = FlourWebSearchStage.verifyAndStructure.expectedDurationSeconds(
                routingMode: routingMode,
                resolvedScope: .millLineup,
                selectedCount: currentBatchSize
            )
        }
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .groundingAudit }) {
            webSearchStages[idx].status = .pending
            webSearchStages[idx].modelLabel = "Decision 1"
            webSearchStages[idx].detail = "Spec grounding"
            webSearchStages[idx].elapsedSeconds = nil
            webSearchStages[idx].expectedSeconds = FlourWebSearchStage.groundingAudit.expectedDurationSeconds(
                routingMode: routingMode,
                resolvedScope: .millLineup,
                selectedCount: currentBatchSize
            )
        }
    }

    private func resetDeepStagesForNextBatch(
        routingMode: AIModelRoutingMode,
        batchIndex: Int,
        batchCount: Int,
        batchSize: Int
    ) {
        activeStageStartDate = Date()
        configureStagesForPhaseC(
            routingMode: routingMode,
            selectedCount: activeDeepResearchSelectionCount,
            currentBatchSize: batchSize
        )
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .webResearch }) {
            webSearchStages[idx].detail = "Batch \(batchIndex)/\(batchCount) · \(batchSize) flours"
        }
        updateWebSearchProgressAndETA()
    }

    private func markAllStagesCompletedForLineup(selectedCount: Int) {
        if let idx = webSearchStages.firstIndex(where: { $0.stage == .userSelection }) {
            webSearchStages[idx].status = .completed
            webSearchStages[idx].detail = "\(selectedCount) chosen"
        }
        for stage in [FlourWebSearchStage.webResearch, .verifyAndStructure, .groundingAudit] {
            if let idx = webSearchStages.firstIndex(where: { $0.stage == stage }) {
                webSearchStages[idx].status = .completed
                webSearchStages[idx].modelLabel = "Cache"
                webSearchStages[idx].detail = "0 tokens"
                webSearchStages[idx].elapsedSeconds = 0.0
            }
        }
    }

    private static func compactModelName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "Gemini 4 ", with: "")
            .replacingOccurrences(of: "Gemini ", with: "")
    }

    private func applyWebSearchStageEvent(_ event: FlourWebSearchStageEvent) {
        if let resolved = event.resolvedScope {
            webSearchResolvedScope = resolved
            let stage2Model = ModelRoutingPlan.flourWebSearchVerification(
                mode: webSearchActiveRoutingMode,
                resolvedScope: resolved
            ).model.displayName
            for idx in webSearchStages.indices {
                let stage = webSearchStages[idx].stage
                webSearchStages[idx].expectedSeconds = stage.expectedDurationSeconds(
                    routingMode: webSearchActiveRoutingMode,
                    resolvedScope: resolved,
                    selectedCount: webSearchPhase == .researchingFlours ? activeBatchSize : nil
                )
                if stage == .verifyAndStructure && webSearchStages[idx].status == .pending {
                    webSearchStages[idx].modelLabel = Self.compactModelName(stage2Model)
                }
            }
        }

        guard let idx = webSearchStages.firstIndex(where: { $0.stage == event.stage }) else { return }

        let now = Date()
        if event.status == .active {
            activeWebSearchStage = event.stage
            activeStageStartDate = now
            webSearchStages[idx].status = .active
            webSearchStages[idx].modelLabel = Self.compactModelName(event.modelName)
            if let detail = event.detail, !detail.isEmpty {
                webSearchStages[idx].detail = detail
            }
            webSearchStages[idx].elapsedSeconds = 0
            let mappedStart = mapProgressIntoCurrentBatch(event.stage.phaseProgressRange.start)
            if mappedStart > webSearchProgress {
                webSearchProgress = mappedStart
            }
        } else if event.status == .completed || event.status == .skipped {
            if event.status == .completed, activeWebSearchStage == event.stage, let start = activeStageStartDate {
                webSearchStages[idx].elapsedSeconds = now.timeIntervalSince(start)
            }
            webSearchStages[idx].status = event.status
            webSearchStages[idx].modelLabel = Self.compactModelName(event.modelName)
            if let detail = event.detail, !detail.isEmpty {
                webSearchStages[idx].detail = detail
            }
            let mappedEnd = mapProgressIntoCurrentBatch(event.stage.phaseProgressRange.end)
            if mappedEnd > webSearchProgress {
                webSearchProgress = mappedEnd
            }
        }

        updateWebSearchProgressAndETA()
    }

    private func mapProgressIntoCurrentBatch(_ stageFraction: Double) -> Double {
        guard webSearchPhase == .researchingFlours && activeDeepResearchBatchCount > 1 else {
            return stageFraction
        }
        let total = Double(activeDeepResearchBatchCount)
        let base = Double(max(0, activeDeepResearchBatchIndex - 1)) / total
        return min(0.99, base + stageFraction / total)
    }

    private func refreshActiveDiscoveryDetail() {
        guard let idx = webSearchStages.firstIndex(where: { $0.stage == .catalogDiscovery }),
              webSearchStages[idx].status == .active else { return }
        let q = liveSearchQueries.count
        let u = liveFetchedURLs.count
        if q > 0 && u > 0 {
            webSearchStages[idx].detail = "\(q) search\(q == 1 ? "" : "es") · \(u) page\(u == 1 ? "" : "s")"
        } else if u > 0 {
            webSearchStages[idx].detail = "\(u) page\(u == 1 ? "" : "s") read"
        } else if q > 0 {
            webSearchStages[idx].detail = "\(q) search\(q == 1 ? "" : "es")"
        }
    }

    private func refreshActiveWebResearchDetail() {
        guard let idx = webSearchStages.firstIndex(where: { $0.stage == .webResearch }),
              webSearchStages[idx].status == .active else { return }
        let q = liveSearchQueries.count
        let u = liveFetchedURLs.count
        if q > 0 && u > 0 {
            webSearchStages[idx].detail = "\(q) search\(q == 1 ? "" : "es") · \(u) page\(u == 1 ? "" : "s")"
        } else if u > 0 {
            webSearchStages[idx].detail = "\(u) page\(u == 1 ? "" : "s") read"
        } else if q > 0 {
            webSearchStages[idx].detail = "\(q) search\(q == 1 ? "" : "es")"
        }
    }

    private func startWebSearchTicker() {
        webSearchTickerTask?.cancel()
        webSearchTickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.isSearchingWeb else { break }
                self.updateWebSearchProgressAndETA()
            }
        }
    }

    private func stopWebSearchTicker() {
        webSearchTickerTask?.cancel()
        webSearchTickerTask = nil
    }

    private func updateWebSearchProgressAndETA() {
        let now = Date()
        if let start = webSearchStartDate {
            webSearchElapsedSeconds = now.timeIntervalSince(start)
        }

        let stageElapsed = activeStageStartDate.map { now.timeIntervalSince($0) } ?? 0.0
        var totalRemaining = 0.0

        // Only count stages belonging to the currently active execution phase
        let phaseStages: Set<FlourWebSearchStage> = {
            switch webSearchPhase {
            case .discoveringCatalog:
                return [.scopeClassification, .catalogDiscovery]
            case .researchingFlours:
                return [.webResearch, .verifyAndStructure, .groundingAudit]
            default:
                return []
            }
        }()

        for idx in webSearchStages.indices {
            let stage = webSearchStages[idx].stage
            guard phaseStages.contains(stage) else { continue }
            let expected = max(0.8, webSearchStages[idx].expectedSeconds)
            switch webSearchStages[idx].status {
            case .completed, .skipped, .waitingForUser:
                break
            case .active:
                webSearchStages[idx].elapsedSeconds = stageElapsed
                let range = stage.phaseProgressRange
                let span = max(0.02, range.end - range.start - 0.015)
                let timeFrac = 1.0 - exp(-stageElapsed / (expected * 0.65))
                let activityBonus: Double = {
                    guard stage == .webResearch || stage == .catalogDiscovery else { return 0.0 }
                    let qBoost = min(0.12, Double(liveSearchQueries.count) * 0.04)
                    let uBoost = min(0.18, Double(liveFetchedURLs.count) * 0.05)
                    let tBoost = min(0.08, Double(webSearchThoughtChunkCount) * 0.008)
                    return min(0.28, qBoost + uBoost + tBoost)
                }()
                let combinedFrac = min(0.96, timeFrac * 0.82 + activityBonus)
                let stageProgress = range.start + span * combinedFrac
                let mappedProgress = mapProgressIntoCurrentBatch(stageProgress)
                if mappedProgress > webSearchProgress {
                    webSearchProgress = mappedProgress
                }

                let activeRem: Double
                if stageElapsed < expected * 0.85 {
                    activeRem = expected - stageElapsed
                } else {
                    let overrun = stageElapsed - expected * 0.85
                    activeRem = max(1.5, expected * 0.25 * exp(-overrun / max(3.0, expected)))
                }
                totalRemaining += activeRem

            case .pending:
                totalRemaining += expected
            }
        }

        // Add estimated duration for any upcoming sequential batches when >12 flours were selected
        if webSearchPhase == .researchingFlours && activeDeepResearchBatchCount > activeDeepResearchBatchIndex {
            let remainingBatches = activeDeepResearchBatchCount - activeDeepResearchBatchIndex
            let perBatchEstimate =
                FlourWebSearchStage.webResearch.expectedDurationSeconds(routingMode: webSearchActiveRoutingMode, resolvedScope: .millLineup, selectedCount: 12) +
                FlourWebSearchStage.verifyAndStructure.expectedDurationSeconds(routingMode: webSearchActiveRoutingMode, resolvedScope: .millLineup, selectedCount: 12) +
                FlourWebSearchStage.groundingAudit.expectedDurationSeconds(routingMode: webSearchActiveRoutingMode, resolvedScope: .millLineup, selectedCount: 12)
            totalRemaining += Double(remainingBatches) * perBatchEstimate
        }

        webSearchEstimatedRemainingSeconds = totalRemaining
    }

    // MARK: - Editor AI Auto-Fill

    public func autoFillEditorDraft(
        _ draft: FlourEditorDraft,
        routingMode: AIModelRoutingMode = .bestFit,
        forceRefresh: Bool = false,
        onMissingAPIKey: () -> Void
    ) {
        let query = draft.autoFillSearchQuery
        guard !query.isEmpty else {
            editorAutoFillError = "Enter at least a Brand or Flour Name first so AI knows what to search."
            return
        }

        let brandHint = draft.brand
        let countryHint = draft.country
        let cacheKey = FlourWebSearchResultCache.makeKey(
            query: query,
            mode: .singleFlour,
            routingMode: routingMode,
            brandHint: brandHint,
            countryHint: countryHint
        )

        if !forceRefresh, let cachedResult = webSearchCache.lookup(forKey: cacheKey), let best = cachedResult.flours.first {
            cancelEditorAutoFill()
            editorAutoFillError = nil
            editorAutoFillCitations = cachedResult.citations
            draft.apply(from: best, overwriteIdentity: false)
            editorAutoFillStatus = "Auto-filled from local cache (0 tokens) — review before saving."
            return
        }

        let (apiKey, _) = APIKeyStore.loadKey()
        guard let apiKey, !apiKey.isEmpty else {
            onMissingAPIKey()
            return
        }

        cancelEditorAutoFill()
        isAutoFillingEditor = true
        editorAutoFillStatus = "Searching mill specs for \(query)…"
        editorAutoFillError = nil
        editorAutoFillCitations = []

        editorAutoFillTask = Task { [weak self, geminiClient] in
            do {
                let result = try await geminiClient.searchFloursOnWebWithBestFit(
                    query: query,
                    mode: .singleFlour,
                    existingBrandHint: brandHint,
                    existingCountryHint: countryHint,
                    routingMode: routingMode,
                    apiKey: apiKey,
                    onStageUpdate: { [weak self] stageText in
                        Task { @MainActor [weak self] in
                            self?.editorAutoFillStatus = stageText
                        }
                    },
                    onSearchQueries: { [weak self] queries in
                        Task { @MainActor [weak self] in
                            if let first = queries.first {
                                self?.editorAutoFillStatus = "Searching: \"\(first)\""
                            }
                        }
                    },
                    onFetchedURLs: { [weak self] urls in
                        Task { @MainActor [weak self] in
                            if let first = urls.first, let host = URL(string: first)?.host {
                                self?.editorAutoFillStatus = "Reading spec page on \(host)…"
                            }
                        }
                    },
                    onThoughtDelta: nil,
                    onGeneratingOutput: { [weak self] in
                        Task { @MainActor [weak self] in
                            self?.editorAutoFillStatus = "Verifying & filling technical properties…"
                        }
                    }
                )

                guard let self, !Task.isCancelled else { return }
                self.isAutoFillingEditor = false
                self.editorAutoFillCitations = result.citations
                self.webSearchCache.store(result, forKey: cacheKey)

                if let best = result.flours.first {
                    draft.apply(from: best, overwriteIdentity: false)
                    let sourceCount = result.citations.count
                    let pipeline = result.modelTrace.compactSummary
                    let pipelineSuffix = pipeline.isEmpty ? "" : " · \(pipeline)"
                    self.editorAutoFillStatus = sourceCount > 0
                        ? "Auto-filled from web (\(sourceCount) source\(sourceCount == 1 ? "" : "s")\(pipelineSuffix)) — review before saving."
                        : "Auto-filled verified specs\(pipelineSuffix) — review before saving."
                } else {
                    self.editorAutoFillStatus = nil
                    self.editorAutoFillError = result.summary.isEmpty
                        ? "Could not find published specs for \"\(query)\"."
                        : result.summary
                }
            } catch is CancellationError {
                guard let self else { return }
                self.isAutoFillingEditor = false
                self.editorAutoFillStatus = nil
            } catch {
                guard let self else { return }
                self.isAutoFillingEditor = false
                self.editorAutoFillStatus = nil
                self.editorAutoFillError = error.localizedDescription
            }
        }
    }

    public func cancelEditorAutoFill() {
        editorAutoFillTask?.cancel()
        editorAutoFillTask = nil
        isAutoFillingEditor = false
    }

    // MARK: - Duplicate Detection Helper

    public static func normalizeLookup(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "œ", with: "oe")
    }

    public static func findExistingMatch(
        for candidate: DiscoveredFlourCandidate,
        in database: [FlourProfile]
    ) -> FlourProfile? {
        FlourWebSearchPromptBuilder.findMatchingExistingFlour(for: candidate, in: database)
    }

    public static func findExistingMatch(
        forCatalogEntry entry: DiscoveredCatalogFlour,
        in database: [FlourProfile]
    ) -> FlourProfile? {
        FlourWebSearchPromptBuilder.findMatchingExistingFlour(forCatalogEntry: entry, in: database)
    }
}
