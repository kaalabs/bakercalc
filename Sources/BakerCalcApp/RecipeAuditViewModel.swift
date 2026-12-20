import AppKit
import Foundation
import Observation
import BakerCalcCore

public enum AIInspectorTab: String, CaseIterable, Identifiable, Sendable {
    case chat = "Baker Chat"
    case audit = "Recipe Check"

    public var id: String { rawValue }
}

public enum AISettingsSection: String, CaseIterable, Identifiable, Sendable {
    case general = "General"
    case memory = "Persistent Memory"

    public var id: String { rawValue }
}

public struct FollowUpMessage: Identifiable, Equatable, Sendable {
    public enum Role: Sendable {
        case user
        case assistant
    }

    public let id: UUID
    public let role: Role
    public var text: String
    public var thoughtSummary: String
    public var isStreaming: Bool
    public var model: GeminiAuditModel?

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        thoughtSummary: String = "",
        isStreaming: Bool = false,
        model: GeminiAuditModel? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.thoughtSummary = thoughtSummary
        self.isStreaming = isStreaming
        self.model = model
    }
}

public struct BakerChatMessage: Identifiable, Equatable, Sendable {
    public enum Role: Sendable {
        case user
        case assistant
    }

    public let id: UUID
    public let role: Role
    public var model: GeminiAuditModel?
    public var modelTrace: WorkflowModelTrace
    public var liveStatusText: String
    public var rawText: String
    public var displayText: String
    public var thoughtSummary: String
    public var isStreaming: Bool
    public var isReceivingProposals: Bool
    public var proposals: [BakerConsultantProposal]
    public var citations: [WebCitation]
    public var appliedRecipeProposalIDs: Set<String>
    public var appliedProcessProposalIDs: Set<String>
    public var usage: AuditUsageStats?
    // Agentic capabilities state
    public var toolTraces: [AgentToolCallTrace]
    public var pendingPlan: AgentActionPlan?
    public var approvedPlans: [AgentActionPlan]
    public var memoryEvents: [AgentMemoryEvent]
    public var turnUndoGroupID: String?
    public var feedbackRating: Int?

    public init(
        id: UUID = UUID(),
        role: Role,
        model: GeminiAuditModel? = nil,
        modelTrace: WorkflowModelTrace = WorkflowModelTrace(),
        liveStatusText: String = "",
        rawText: String = "",
        displayText: String = "",
        thoughtSummary: String = "",
        isStreaming: Bool = false,
        isReceivingProposals: Bool = false,
        proposals: [BakerConsultantProposal] = [],
        citations: [WebCitation] = [],
        appliedRecipeProposalIDs: Set<String> = [],
        appliedProcessProposalIDs: Set<String> = [],
        usage: AuditUsageStats? = nil,
        toolTraces: [AgentToolCallTrace] = [],
        pendingPlan: AgentActionPlan? = nil,
        approvedPlans: [AgentActionPlan] = [],
        memoryEvents: [AgentMemoryEvent] = [],
        turnUndoGroupID: String? = nil,
        feedbackRating: Int? = nil
    ) {
        self.id = id
        self.role = role
        self.model = model
        self.modelTrace = modelTrace
        self.liveStatusText = liveStatusText
        self.rawText = rawText
        self.displayText = displayText
        self.thoughtSummary = thoughtSummary
        self.isStreaming = isStreaming
        self.isReceivingProposals = isReceivingProposals
        self.proposals = proposals
        self.citations = citations
        self.appliedRecipeProposalIDs = appliedRecipeProposalIDs
        self.appliedProcessProposalIDs = appliedProcessProposalIDs
        self.usage = usage
        self.toolTraces = toolTraces
        self.pendingPlan = pendingPlan
        self.approvedPlans = approvedPlans
        self.memoryEvents = memoryEvents
        self.turnUndoGroupID = turnUndoGroupID
        self.feedbackRating = feedbackRating
    }

    public func isProposalFullyApplied(_ proposal: BakerConsultantProposal) -> Bool {
        let recipeDone = !proposal.hasRecipeChanges || appliedRecipeProposalIDs.contains(proposal.id)
        let processDone = !proposal.hasProcessChanges || appliedProcessProposalIDs.contains(proposal.id)
        return proposal.hasAnyChanges && recipeDone && processDone
    }

    public func isProposalRecipeApplied(_ proposal: BakerConsultantProposal) -> Bool {
        appliedRecipeProposalIDs.contains(proposal.id)
    }

    public func isProposalProcessApplied(_ proposal: BakerConsultantProposal) -> Bool {
        appliedProcessProposalIDs.contains(proposal.id)
    }
}

/// Manages the AI Recipe Check workflow, AI Baker Consultant Chat, Gemini API key state,
/// streaming progress, one-click formula/process incorporation with undo, and stateful Q&A.
@MainActor
@Observable
public final class RecipeAuditViewModel {

    // MARK: - Presentation & Settings

    public var isInspectorPresented: Bool = true
    public var activeTab: AIInspectorTab = .chat
    public var isSettingsSheetPresented: Bool = false
    public var activeSettingsSection: AISettingsSection = .general
    public var isContextExpanded: Bool = true
    public var isThinkingExpanded: Bool = false
    public var showMissingVariables: Bool = false
    public var copiedConfirmation: Bool = false
    public var apiKeyDraft: String = ""
    public var saveFeedback: String?

    /// Controls model selection strategy across all AI workflows (defaults to `.bestFit`).
    public var routingMode: AIModelRoutingMode {
        didSet {
            UserDefaults.standard.set(routingMode.rawValue, forKey: Self.routingModeDefaultsKey)
            if let pinned = routingMode.pinnedModel {
                selectedModel = pinned
            }
        }
    }

    /// Legacy/manual fallback model reference kept in sync with `routingMode`.
    public var selectedModel: GeminiAuditModel {
        didSet {
            UserDefaults.standard.set(selectedModel.rawValue, forKey: Self.modelDefaultsKey)
        }
    }

    public func toggleInspector(tab: AIInspectorTab) {
        if isInspectorPresented && activeTab == tab {
            isInspectorPresented = false
        } else {
            activeTab = tab
            isInspectorPresented = true
        }
    }

    public func openInspector(tab: AIInspectorTab) {
        activeTab = tab
        isInspectorPresented = true
    }

    // MARK: - API Key State

    public private(set) var apiKeySource: APIKeySource = .none
    public var hasAPIKey: Bool { apiKeySource != .none }
    public var isTestingConnection: Bool = false
    public var connectionTestMessage: String?
    public var connectionTestSucceeded: Bool?

    // MARK: - Audit Run State

    public enum Phase: Equatable {
        case idle
        case thinking
        case generatingReport
        case completed
        case failed(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var liveAuditStageText: String = ""
    public private(set) var liveThoughtSummary: String = ""
    public private(set) var auditProgress: Double = 0.0
    public private(set) var auditElapsedSeconds: Double = 0.0
    public private(set) var hasReceivedThoughtSignal: Bool = false
    public private(set) var result: RecipeAuditResult?
    public private(set) var auditedFingerprint: AuditFingerprint?

    // Undo support for applied formula patches / revised baker's notes / chat proposals
    public private(set) var lastUndoSnapshot: RecipeViewModel.FormulaSnapshot?
    public private(set) var lastAppliedDescription: String?
    private var lastAppliedChatAction: (messageId: UUID, proposalId: String, scope: ProposalApplyScope)?

    // MARK: - Stateful Follow-Up Conversation (Audit Tab)

    public var followUpMessages: [FollowUpMessage] = []
    public var followUpInput: String = ""
    public private(set) var isSendingFollowUp: Bool = false
    public private(set) var followUpError: String?
    private var latestInteractionId: String?
    private var latestFollowUpModel: GeminiAuditModel?
    private var lastAuditPrompt: String?

    // MARK: - Interactive AI Baker Consultant Chat (Per-Session + Agentic)

    public var chatMessages: [BakerChatMessage] = []
    public var chatInput: String = ""
    public var expandedChatThoughtMessageIDs: Set<UUID> = []
    public var expandedAgentActivityMessageIDs: Set<UUID> = []
    public var collapsedChatProcessProposalIDs: Set<String> = []
    public var planRevisionDraft: String = ""
    public var isShowingPlanRevisionInput: Bool = false
    public var feedbackPopoverMessageID: UUID? = nil
    public var feedbackDraftNote: String = ""
    public var feedbackDraftIsPositive: Bool = false
    public let memoryUI = AgentMemoryUIState()
    // Selective previous-context discarding for fresh chats
    public var excludeAuditContextInChat: Bool = false
    public var excludeActiveRecipeInChat: Bool = false
    public var excludeMemoryInChat: Bool = false
    public var isNewChatOptionsPresented: Bool = false
    public var newChatDiscardAuditDraft: Bool = false
    public var newChatDiscardRecipeDraft: Bool = false
    public var newChatDiscardMemoryDraft: Bool = false
    public var hasActiveChatContextExclusions: Bool {
        excludeAuditContextInChat || excludeActiveRecipeInChat || excludeMemoryInChat
    }
    public var effectiveChatMemoryEnabled: Bool {
        isMemoryEnabled && !excludeMemoryInChat
    }
    public private(set) var isSendingChat: Bool = false
    public private(set) var chatError: String?
    private var chatInteractionId: String?
    private var lastChatStage1Model: GeminiAuditModel?
    private var estimatedChatHistoryTokens: Int = 0
    private var lastChatRecipeFingerprint: AuditFingerprint?
    private var lastChatDiffSnapshot: BakerChatPromptBuilder.RecipeStateDiffSnapshot?
    private var forceRecipeResyncNextTurn: Bool = false
    private var activeChatTask: Task<Void, Never>?

    // Agentic Capabilities: Persistent Memory, Web Access, End-to-End Plan Confirmation & Undo
    public var isWebAccessEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isWebAccessEnabled, forKey: Self.webAccessDefaultsKey)
        }
    }
    public var isMemoryEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isMemoryEnabled, forKey: Self.memoryEnabledDefaultsKey)
        }
    }
    public var isMemorySheetPresented: Bool = false
    public var selectedMemoryIDForSheet: String? = nil
    public private(set) var memories: [AgentMemoryItem] = []
    public var activeMemoryCount: Int { memories.filter { !$0.isSuperseded }.count }

    public let memoryStore: AgentMemoryStore
    public let undoJournal = AgentActionUndoJournal()
    private let webCrawler: WebCrawlerService
    private var pendingPlanApprovalContinuation: CheckedContinuation<AgentPlanApprovalDecision, Never>?
    private var pendingPlanMessageID: UUID?

    // MARK: - Internals

    public struct AuditFingerprint: Equatable {
        let recipeName: String
        let input: RecipeInput
        let bakerNotes: String
        let loafCount: Int?
        let bakingContext: BakingContext
    }

    private let client: GeminiInteractionsClient
    private var auditCache = RecipeAuditResultCache()
    private var activeAuditTask: Task<Void, Never>?
    private var progressTickerTask: Task<Void, Never>?
    private var activeFollowUpTask: Task<Void, Never>?
    private var auditStartDate: Date?
    private var thoughtChunkCount: Int = 0

    private static let modelDefaultsKey = "bakercalc.ai.selectedModel"
    private static let routingModeDefaultsKey = "bakercalc.ai.routingMode"
    private static let webAccessDefaultsKey = "bakercalc.ai.webAccessEnabled"
    private static let memoryEnabledDefaultsKey = "bakercalc.ai.memoryEnabled"

    public init(
        client: GeminiInteractionsClient = GeminiInteractionsClient(),
        memoryStore: AgentMemoryStore = .default,
        webCrawler: WebCrawlerService = WebCrawlerService()
    ) {
        self.client = client
        self.memoryStore = memoryStore
        self.webCrawler = webCrawler

        if UserDefaults.standard.object(forKey: Self.webAccessDefaultsKey) != nil {
            self.isWebAccessEnabled = UserDefaults.standard.bool(forKey: Self.webAccessDefaultsKey)
        } else {
            self.isWebAccessEnabled = true
        }
        if UserDefaults.standard.object(forKey: Self.memoryEnabledDefaultsKey) != nil {
            self.isMemoryEnabled = UserDefaults.standard.bool(forKey: Self.memoryEnabledDefaultsKey)
        } else {
            self.isMemoryEnabled = true
        }

        if let rawRouting = UserDefaults.standard.string(forKey: Self.routingModeDefaultsKey),
           let savedRouting = AIModelRoutingMode(rawValue: rawRouting) {
            self.routingMode = savedRouting
        } else {
            self.routingMode = .bestFit
        }

        if let rawModel = UserDefaults.standard.string(forKey: Self.modelDefaultsKey),
           let savedModel = GeminiAuditModel(rawValue: rawModel) {
            self.selectedModel = savedModel
        } else {
            self.selectedModel = .carbon
        }

        self.memories = (try? memoryStore.loadMemories()) ?? []
        refreshAPIKeyStatus()
    }

    // MARK: - API Key Management

    public func refreshAPIKeyStatus() {
        let (_, source) = APIKeyStore.loadKey()
        apiKeySource = source
    }

    public func saveAPIKey(_ key: String) -> Bool {
        let ok = APIKeyStore.saveToKeychain(key)
        refreshAPIKeyStatus()
        connectionTestMessage = nil
        connectionTestSucceeded = nil
        return ok
    }

    public func removeStoredAPIKey() {
        _ = APIKeyStore.deleteFromKeychain()
        refreshAPIKeyStatus()
        connectionTestMessage = nil
        connectionTestSucceeded = nil
    }

    public func testConnection(candidateKey: String? = nil) {
        let keyToTest: String?
        if let candidate = candidateKey?.trimmingCharacters(in: .whitespacesAndNewlines), !candidate.isEmpty {
            keyToTest = candidate
        } else {
            keyToTest = APIKeyStore.loadKey().key
        }

        guard let keyToTest, !keyToTest.isEmpty else {
            connectionTestSucceeded = false
            connectionTestMessage = "Enter a Gemini API key first."
            return
        }

        isTestingConnection = true
        connectionTestMessage = nil
        connectionTestSucceeded = nil

        Task {
            do {
                try await client.validateAPIKey(keyToTest)
                isTestingConnection = false
                connectionTestSucceeded = true
                connectionTestMessage = "Connected to Gemini API (verified via Gemini 3.5 Flash-Lite)."
            } catch {
                isTestingConnection = false
                connectionTestSucceeded = false
                connectionTestMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Audit Execution

    public var isRunningAudit: Bool {
        phase == .thinking || phase == .generatingReport
    }

    public func isFormulaModifiedSinceAudit(recipeVM: RecipeViewModel) -> Bool {
        guard let auditedFingerprint else { return false }
        let current = AuditFingerprint(
            recipeName: recipeVM.recipeName,
            input: recipeVM.currentInput,
            bakerNotes: recipeVM.bakerNotes,
            loafCount: recipeVM.loafCount,
            bakingContext: recipeVM.bakingContext
        )
        return current != auditedFingerprint
    }

    public func runAudit(for recipeVM: RecipeViewModel, forceRefresh: Bool = false) {
        let solved = recipeVM.solved
        guard solved.status == .solved else {
            phase = .failed("Complete the formula (add Flour/Target Weight and Water) before running an AI check.")
            return
        }

        let recipeName = recipeVM.recipeName
        let bakerNotes = recipeVM.bakerNotes
        let loafCount = recipeVM.loafCount
        let input = recipeVM.currentInput
        let context = recipeVM.bakingContext
        let mode = routingMode
        let isComplex = ModelRoutingPlan.isComplexRecipe(input: input, solved: solved, context: context)
        let primaryModel = ModelRoutingPlan.recipeAudit(mode: mode, isComplexFormula: isComplex).model

        let fingerprint = AuditFingerprint(
            recipeName: recipeName,
            input: input,
            bakerNotes: bakerNotes,
            loafCount: loafCount,
            bakingContext: context
        )

        let auditPromptSnapshot = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: recipeName,
            bakerNotes: bakerNotes,
            loafCount: loafCount,
            input: input,
            solved: solved,
            context: context
        )
        let cacheKey = RecipeAuditResultCache.makeKey(auditPrompt: auditPromptSnapshot, routingMode: mode)

        // Zero-token cache hit when re-running an unchanged formula + context + routing mode
        if !forceRefresh, let cachedResult = auditCache.lookup(forKey: cacheKey) {
            cancelAudit()
            cancelFollowUp()
            stopProgressTicker()
            result = cachedResult
            latestInteractionId = cachedResult.isCompleted ? cachedResult.interactionId : nil
            latestFollowUpModel = cachedResult.model
            auditedFingerprint = fingerprint
            lastAuditPrompt = auditPromptSnapshot
            auditProgress = 1.0
            auditElapsedSeconds = 0.0
            liveAuditStageText = ""
            isContextExpanded = false
            phase = .completed
            return
        }

        let (apiKey, source) = APIKeyStore.loadKey()
        apiKeySource = source
        guard let apiKey, !apiKey.isEmpty else {
            isSettingsSheetPresented = true
            return
        }

        cancelAudit()
        cancelFollowUp()

        phase = .thinking
        liveAuditStageText = "Sending formula to \(primaryModel.displayName)…"
        liveThoughtSummary = ""
        auditProgress = 0.04
        auditElapsedSeconds = 0.0
        hasReceivedThoughtSignal = false
        thoughtChunkCount = 0
        auditStartDate = Date()
        result = nil
        followUpMessages = []
        followUpError = nil
        latestInteractionId = nil
        latestFollowUpModel = nil
        lastAuditPrompt = auditPromptSnapshot
        lastUndoSnapshot = nil
        lastAppliedDescription = nil
        isContextExpanded = false

        startProgressTicker(for: primaryModel)

        activeAuditTask = Task { [weak self, client] in
            do {
                let auditResult = try await client.auditRecipeWithBestFit(
                    recipeName: recipeName,
                    bakerNotes: bakerNotes,
                    loafCount: loafCount,
                    input: input,
                    solved: solved,
                    context: context,
                    routingMode: mode,
                    apiKey: apiKey,
                    enableCodeExecution: nil,
                    enableConsistencyGate: true,
                    onStageUpdate: { [weak self] stageText in
                        Task { @MainActor [weak self] in
                            self?.liveAuditStageText = stageText
                        }
                    },
                    onThoughtDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.liveThoughtSummary.append(chunk)
                            self.hasReceivedThoughtSignal = true
                            self.thoughtChunkCount += 1
                            self.updateEstimatedProgress(for: primaryModel)
                        }
                    },
                    onGeneratingOutput: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self, self.phase == .thinking else { return }
                            self.phase = .generatingReport
                            self.auditProgress = max(self.auditProgress, 0.74)
                        }
                    }
                )

                guard let self, !Task.isCancelled else { return }
                self.stopProgressTicker()
                self.auditProgress = 1.0
                self.liveAuditStageText = ""
                self.result = auditResult
                self.auditCache.store(auditResult, forKey: cacheKey)
                self.latestInteractionId = auditResult.isCompleted ? auditResult.interactionId : nil
                self.latestFollowUpModel = auditResult.model
                self.auditedFingerprint = fingerprint
                self.phase = .completed
            } catch is CancellationError {
                guard let self else { return }
                self.stopProgressTicker()
                self.auditProgress = 0.0
                self.liveAuditStageText = ""
                self.phase = self.result == nil ? .idle : .completed
            } catch {
                self?.stopProgressTicker()
                self?.auditProgress = 0.0
                self?.liveAuditStageText = ""
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    public func cancelAudit() {
        activeAuditTask?.cancel()
        activeAuditTask = nil
        stopProgressTicker()
        auditProgress = 0.0
        if isRunningAudit {
            phase = result == nil ? .idle : .completed
        }
    }

    private func startProgressTicker(for model: GeminiAuditModel) {
        progressTickerTask?.cancel()
        progressTickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.isRunningAudit else { break }
                self.updateEstimatedProgress(for: model)
            }
        }
    }

    private func stopProgressTicker() {
        progressTickerTask?.cancel()
        progressTickerTask = nil
    }

    private func updateEstimatedProgress(for model: GeminiAuditModel) {
        let elapsed = auditStartDate.map { Date().timeIntervalSince($0) } ?? 0
        auditElapsedSeconds = elapsed

        // Model-calibrated expected thinking time for smooth asymptotic progress
        let expectedThinkingSeconds: Double = {
            switch model {
            case .hydrogen: return 5.5
            case .neon: return 10.0
            case .carbon: return 16.0
            }
        }()

        let target: Double
        switch phase {
        case .thinking:
            if !hasReceivedThoughtSignal {
                // Stage 1: Connecting & sending formula (0.04 -> 0.18)
                let frac = 1.0 - exp(-elapsed / 2.0)
                target = 0.04 + 0.14 * frac
            } else {
                // Stage 2: Analyzing formula, fermentation kinetics & benchmarks (0.22 -> 0.72)
                let timeFrac = 1.0 - exp(-elapsed / expectedThinkingSeconds)
                let chunkBonus = min(0.12, Double(thoughtChunkCount) * 0.006)
                target = min(0.72, 0.22 + 0.44 * timeFrac + chunkBonus)
            }
        case .generatingReport:
            // Stage 3: Streaming structured JSON report & baking phases (0.74 -> 0.95)
            let step = (0.95 - auditProgress) * 0.06
            target = min(0.95, max(0.74, auditProgress + max(0.004, step)))
        case .completed:
            target = 1.0
        case .idle, .failed:
            target = 0.0
        }

        if target > auditProgress {
            auditProgress = target
        }
    }

    // MARK: - Apply Recommendations & Undo

    public func applyRecommendationPatch(
        _ patch: FormulaPatch,
        title: String,
        to recipeVM: RecipeViewModel
    ) {
        guard patch.hasChanges else { return }
        lastUndoSnapshot = recipeVM.takeSnapshot()
        recipeVM.applyFormulaPatch(patch)
        lastAppliedDescription = "Applied: \(patch.autoSummary)"
    }

    public func applyRevisedBakersNotes(_ notes: String, to recipeVM: RecipeViewModel) {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = BakingProcessStep.parse(from: trimmed)
            .map { BakingProcessStep.formatAsPlainText($0) } ?? trimmed
        lastUndoSnapshot = recipeVM.takeSnapshot()
        recipeVM.bakerNotes = normalized
        lastAppliedDescription = "Updated Baker's Notes for printing"
    }

    public func undoLastAppliedChange(on recipeVM: RecipeViewModel) {
        guard let snapshot = lastUndoSnapshot else { return }
        recipeVM.restore(from: snapshot)
        if let action = lastAppliedChatAction,
           let idx = chatMessages.firstIndex(where: { $0.id == action.messageId }) {
            switch action.scope {
            case .all:
                chatMessages[idx].appliedRecipeProposalIDs.remove(action.proposalId)
                chatMessages[idx].appliedProcessProposalIDs.remove(action.proposalId)
            case .recipeOnly:
                chatMessages[idx].appliedRecipeProposalIDs.remove(action.proposalId)
            case .processOnly:
                chatMessages[idx].appliedProcessProposalIDs.remove(action.proposalId)
            }
        }
        lastUndoSnapshot = nil
        lastAppliedDescription = nil
        lastAppliedChatAction = nil
    }

    public func copyReportMarkdown(recipeName: String) {
        guard let report = result?.report else { return }
        let markdown = report.toMarkdown(recipeName: recipeName)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
    }

    // MARK: - Stateful Follow-Up Questions

    public func sendFollowUp(question rawQuestion: String? = nil) {
        let prompt = (rawQuestion ?? followUpInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isSendingFollowUp else { return }
        guard let auditResult = result else { return }

        let (apiKey, source) = APIKeyStore.loadKey()
        apiKeySource = source
        guard let apiKey, !apiKey.isEmpty else {
            isSettingsSheetPresented = true
            return
        }

        if rawQuestion == nil {
            followUpInput = ""
        }
        followUpError = nil
        isSendingFollowUp = true

        // Snapshot minimal data for lazy stateless fallback & compact cross-model seeding
        let previousId = latestInteractionId
        let previousModel = latestFollowUpModel ?? auditResult.model
        let isFirstFollowUp = followUpMessages.isEmpty
        let recipeNameSnapshot = auditedFingerprint?.recipeName ?? "Recipe"
        let originalPromptSnapshot = lastAuditPrompt
        let priorMessagesSnapshot = Array(
            followUpMessages
                .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .suffix(8)
        )
        let compactSeed: String? = isFirstFollowUp
            ? auditResult.report.toCompactSummaryMarkdown(recipeName: recipeNameSnapshot)
            : nil

        let mode = routingMode
        let followUpModel = ModelRoutingPlan.auditFollowUp(mode: mode).model

        followUpMessages.append(FollowUpMessage(role: .user, text: prompt))
        let assistantId = UUID()
        followUpMessages.append(FollowUpMessage(id: assistantId, role: .assistant, text: "", isStreaming: true, model: followUpModel))

        activeFollowUpTask = Task { [weak self, client] in
            do {
                let response = try await client.sendFollowUpWithBestFit(
                    question: prompt,
                    previousInteractionId: previousId,
                    previousModel: previousModel,
                    compactSeedContext: compactSeed,
                    fallbackContextProvider: {
                        Self.buildFollowUpFallbackContext(
                            originalPrompt: originalPromptSnapshot,
                            recipeName: recipeNameSnapshot,
                            auditResult: auditResult,
                            priorTurns: priorMessagesSnapshot
                        )
                    },
                    routingMode: mode,
                    apiKey: apiKey,
                    onThoughtDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.followUpMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.followUpMessages[idx].thoughtSummary.append(chunk)
                        }
                    },
                    onTextDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.followUpMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.followUpMessages[idx].text.append(chunk)
                        }
                    }
                )

                guard let self, !Task.isCancelled else { return }
                if let idx = self.followUpMessages.firstIndex(where: { $0.id == assistantId }) {
                    self.followUpMessages[idx].text = response.text
                    self.followUpMessages[idx].model = response.model ?? followUpModel
                    self.followUpMessages[idx].isStreaming = false
                }
                self.latestInteractionId = response.isCompleted ? response.interactionId : nil
                self.latestFollowUpModel = response.model ?? followUpModel
                self.isSendingFollowUp = false
            } catch is CancellationError {
                guard let self else { return }
                self.isSendingFollowUp = false
                if let idx = self.followUpMessages.firstIndex(where: { $0.id == assistantId }) {
                    self.followUpMessages[idx].isStreaming = false
                }
            } catch {
                guard let self else { return }
                self.isSendingFollowUp = false
                self.followUpError = error.localizedDescription
                self.followUpMessages.removeAll { $0.id == assistantId && $0.text.isEmpty }
            }
        }
    }

    nonisolated private static func buildFollowUpFallbackContext(
        originalPrompt: String?,
        recipeName: String,
        auditResult: RecipeAuditResult,
        priorTurns: [FollowUpMessage]
    ) -> String {
        var sections: [String] = []
        if let originalPrompt, !originalPrompt.isEmpty {
            sections.append("### Submitted Recipe & Environment\n\(originalPrompt)")
        }
        sections.append("### Completed Audit Summary\n\(auditResult.report.toCompactSummaryMarkdown(recipeName: recipeName))")

        if !priorTurns.isEmpty {
            let transcript = priorTurns.map { msg in
                let speaker = msg.role == .user ? "Baker" : "Assistant"
                return "**\(speaker):** \(msg.text)"
            }.joined(separator: "\n\n")
            sections.append("### Prior Follow-Up Discussion\n\(transcript)")
        }
        return sections.joined(separator: "\n\n")
    }

    public func cancelFollowUp() {
        activeFollowUpTask?.cancel()
        activeFollowUpTask = nil
        isSendingFollowUp = false
    }

    // MARK: - Interactive AI Baker Consultant Chat

    public func hasRecipeChangedSinceLastChatTurn(recipeVM: RecipeViewModel) -> Bool {
        guard !excludeActiveRecipeInChat else { return false }
        if forceRecipeResyncNextTurn { return true }
        guard let lastFingerprint = lastChatRecipeFingerprint else { return false }
        return makeFingerprint(for: recipeVM) != lastFingerprint
    }

    private func makeFingerprint(for recipeVM: RecipeViewModel) -> AuditFingerprint {
        AuditFingerprint(
            recipeName: recipeVM.recipeName,
            input: recipeVM.currentInput,
            bakerNotes: recipeVM.bakerNotes,
            loafCount: recipeVM.loafCount,
            bakingContext: recipeVM.bakingContext
        )
    }

    public func sendChatMessage(question rawQuestion: String? = nil, for recipeVM: RecipeViewModel) {
        let prompt = (rawQuestion ?? chatInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isSendingChat else { return }

        let (apiKey, source) = APIKeyStore.loadKey()
        apiKeySource = source
        guard let apiKey, !apiKey.isEmpty else {
            isSettingsSheetPresented = true
            return
        }

        if rawQuestion == nil {
            chatInput = ""
        }
        chatError = nil
        isSendingChat = true

        let currentFingerprint = makeFingerprint(for: recipeVM)
        let recipeChanged = !excludeActiveRecipeInChat && (
            forceRecipeResyncNextTurn || (lastChatRecipeFingerprint != nil && lastChatRecipeFingerprint != currentFingerprint)
        )
        let currentDiffSnapshot = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: recipeVM.recipeName,
            bakerNotes: recipeVM.bakerNotes,
            loafCount: recipeVM.loafCount,
            input: recipeVM.currentInput,
            solved: recipeVM.solved,
            context: recipeVM.bakingContext
        )
        let compactRecipeDiff: String? = {
            guard recipeChanged, !forceRecipeResyncNextTurn, let prev = lastChatDiffSnapshot else { return nil }
            return BakerChatPromptBuilder.buildRecipeDiff(from: prev, to: currentDiffSnapshot)
        }()

        // Include the latest completed audit report summary if it matches this recipe and wasn't discarded
        let matchingAuditReport: RecipeAuditReport? = {
            guard !excludeAuditContextInChat,
                  let auditResult = result,
                  auditedFingerprint?.recipeName == recipeVM.recipeName else {
                return nil
            }
            return auditResult.report
        }()

        let recipeContext: String = excludeActiveRecipeInChat
            ? ""
            : BakerChatPromptBuilder.buildRecipeStateContext(
                recipeName: recipeVM.recipeName,
                bakerNotes: recipeVM.bakerNotes,
                loafCount: recipeVM.loafCount,
                input: recipeVM.currentInput,
                solved: recipeVM.solved,
                context: recipeVM.bakingContext,
                auditReport: matchingAuditReport
            )

        let priorTurns: [BakerChatHistoryTurn] = chatMessages.compactMap { msg in
            let text = msg.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return BakerChatHistoryTurn(isUser: msg.role == .user, text: text)
        }

        let previousId = chatInteractionId
        let stickyModel = lastChatStage1Model
        let currentHistoryTokens = estimatedChatHistoryTokens
        let mode = routingMode
        let initialModel = ModelRoutingPlan.consultantChatAdvice(
            mode: mode,
            complexity: .standard,
            stickyModel: stickyModel,
            estimatedHistoryTokens: currentHistoryTokens
        ).model

        chatMessages.append(BakerChatMessage(
            role: .user,
            rawText: prompt,
            displayText: prompt
        ))

        let assistantId = UUID()
        chatMessages.append(BakerChatMessage(
            id: assistantId,
            role: .assistant,
            model: initialModel,
            liveStatusText: mode.usesDecisionsAPI ? "Routing question…" : "Consulting \(initialModel.displayName)…",
            isStreaming: true
        ))

        let useMemoryForTurn = effectiveChatMemoryEnabled
        let memoryBrief: String? = useMemoryForTurn
            ? memoryStore.buildPromptMemoryBrief(
                activeRecipeID: excludeActiveRecipeInChat ? nil : recipeVM.activeRecipeID,
                activeFlourIDs: excludeActiveRecipeInChat ? [] : recipeVM.bakingContext.flourBlend.map(\.flourID),
                in: memories
            )
            : nil

        let gateway = LiveAgentWorkspaceGateway(
            recipeVM: recipeVM,
            memoryStore: memoryStore,
            undoJournal: undoJournal,
            onMemoriesChanged: { [weak self] updated in
                self?.memories = updated
            }
        )
        let dispatcher = AgentToolDispatcher(
            gateway: gateway,
            memoryStore: memoryStore,
            webCrawler: webCrawler,
            enableWebAccess: isWebAccessEnabled,
            enableMemory: useMemoryForTurn
        )
        let runner = AgenticChatRunner(client: client, dispatcher: dispatcher)

        activeChatTask = Task { [weak self] in
            do {
                let callbacks = AgentTurnCallbacks(
                    onStageUpdate: { [weak self] stageText in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.chatMessages[idx].liveStatusText = stageText
                        }
                    },
                    onModelSelected: { [weak self] chosenModel in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.chatMessages[idx].model = chosenModel
                        }
                    },
                    onSearchQueries: { [weak self] queries in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }),
                                  let first = queries.first else { return }
                            self.chatMessages[idx].liveStatusText = "Searching web: \"\(first)\""
                        }
                    },
                    onFetchedURLs: { [weak self] urls in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }),
                                  let first = urls.first else { return }
                            let host = URL(string: first)?.host ?? first
                            self.chatMessages[idx].liveStatusText = "Reading \(host)…"
                        }
                    },
                    onThoughtDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.chatMessages[idx].thoughtSummary.append(chunk)
                        }
                    },
                    onTextDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.chatMessages[idx].rawText.append(chunk)
                            let displayState = BakerChatResponseParser.streamingDisplayState(for: self.chatMessages[idx].rawText)
                            self.chatMessages[idx].displayText = displayState.visibleText
                            self.chatMessages[idx].isReceivingProposals = displayState.isReceivingProposals
                        }
                    },
                    onToolTraceUpserted: { [weak self] trace in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            if let tIdx = self.chatMessages[idx].toolTraces.firstIndex(where: { $0.id == trace.id }) {
                                self.chatMessages[idx].toolTraces[tIdx] = trace
                            } else {
                                self.chatMessages[idx].toolTraces.append(trace)
                            }
                        }
                    },
                    onMemoryEvent: { [weak self] event in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            if !self.chatMessages[idx].memoryEvents.contains(where: { $0.id == event.id }) {
                                self.chatMessages[idx].memoryEvents.append(event)
                            }
                        }
                    },
                    onExtractingProposals: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) else { return }
                            self.chatMessages[idx].isReceivingProposals = true
                        }
                    },
                    onRequestPlanApproval: { [weak self] plan in
                        guard let self else { return .cancelled }
                        return await self.awaitUserPlanApproval(plan: plan, forMessageID: assistantId)
                    }
                )

                let response = try await runner.runTurn(
                    question: prompt,
                    recipeContext: recipeContext,
                    memoryBrief: memoryBrief,
                    previousInteractionId: previousId,
                    recipeChangedSinceLastTurn: recipeChanged,
                    recipeDiff: compactRecipeDiff,
                    stickyModel: stickyModel,
                    estimatedHistoryTokens: currentHistoryTokens,
                    priorTurns: priorTurns,
                    routingMode: mode,
                    apiKey: apiKey,
                    callbacks: callbacks
                )

                guard let self, !Task.isCancelled else { return }
                if let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) {
                    self.chatMessages[idx].model = response.modelUsed ?? self.chatMessages[idx].model
                    self.chatMessages[idx].modelTrace = response.modelTrace
                    self.chatMessages[idx].liveStatusText = ""
                    self.chatMessages[idx].rawText = response.rawText
                    self.chatMessages[idx].displayText = response.displayText
                    self.chatMessages[idx].proposals = response.proposals
                    self.chatMessages[idx].citations = response.citations
                    self.chatMessages[idx].usage = response.usage
                    self.chatMessages[idx].toolTraces = response.toolTraces
                    self.chatMessages[idx].pendingPlan = nil
                    self.chatMessages[idx].approvedPlans = response.approvedPlans
                    self.chatMessages[idx].memoryEvents = response.memoryEvents
                    self.chatMessages[idx].turnUndoGroupID = response.turnUndoGroupID
                    self.chatMessages[idx].isStreaming = false
                    self.chatMessages[idx].isReceivingProposals = false
                }
                self.chatInteractionId = response.isCompleted ? response.interactionId : nil
                if let usedModel = response.modelUsed {
                    self.lastChatStage1Model = usedModel
                }
                if let stage1Usage = response.modelTrace.stages.first(where: { $0.stageLabel == "Consultation" })?.usage {
                    self.estimatedChatHistoryTokens = max(
                        self.estimatedChatHistoryTokens + stage1Usage.outputTokens + 200,
                        stage1Usage.inputTokens + stage1Usage.outputTokens
                    )
                } else {
                    self.estimatedChatHistoryTokens += (prompt.count + response.displayText.count) / 4
                }
                // Refresh snapshot AFTER agent tools may have mutated the active recipe
                if !self.excludeActiveRecipeInChat {
                    self.lastChatRecipeFingerprint = self.makeFingerprint(for: recipeVM)
                    self.lastChatDiffSnapshot = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
                        recipeName: recipeVM.recipeName,
                        bakerNotes: recipeVM.bakerNotes,
                        loafCount: recipeVM.loafCount,
                        input: recipeVM.currentInput,
                        solved: recipeVM.solved,
                        context: recipeVM.bakingContext
                    )
                    self.forceRecipeResyncNextTurn = false
                } else {
                    self.lastChatRecipeFingerprint = nil
                    self.lastChatDiffSnapshot = nil
                }
                self.isSendingChat = false
            } catch is CancellationError {
                guard let self else { return }
                self.isSendingChat = false
                if let idx = self.chatMessages.firstIndex(where: { $0.id == assistantId }) {
                    self.chatMessages[idx].pendingPlan = nil
                    self.chatMessages[idx].isStreaming = false
                    self.chatMessages[idx].isReceivingProposals = false
                    if self.chatMessages[idx].displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && self.chatMessages[idx].toolTraces.isEmpty {
                        self.chatMessages.remove(at: idx)
                    }
                }
            } catch {
                guard let self else { return }
                self.isSendingChat = false
                self.chatError = error.localizedDescription
                self.chatMessages.removeAll {
                    $0.id == assistantId && $0.displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.toolTraces.isEmpty
                }
            }
        }
    }

    // MARK: - End-to-End Plan Confirmation Controls

    private func awaitUserPlanApproval(plan: AgentActionPlan, forMessageID messageID: UUID) async -> AgentPlanApprovalDecision {
        // Resolve any stale continuation defensively
        if let existing = pendingPlanApprovalContinuation {
            pendingPlanApprovalContinuation = nil
            existing.resume(returning: .cancelled)
        }
        planRevisionDraft = ""
        pendingPlanMessageID = messageID
        if let idx = chatMessages.firstIndex(where: { $0.id == messageID }) {
            chatMessages[idx].pendingPlan = plan
        }
        return await withCheckedContinuation { continuation in
            pendingPlanApprovalContinuation = continuation
        }
    }

    public func approvePendingPlan() {
        resolvePendingPlan(.approved)
    }

    public func revisePendingPlan(feedback: String) {
        let trimmed = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        planRevisionDraft = ""
        resolvePendingPlan(.revised(feedback: trimmed))
    }

    public func cancelPendingPlan() {
        planRevisionDraft = ""
        resolvePendingPlan(.cancelled)
    }

    private func resolvePendingPlan(_ decision: AgentPlanApprovalDecision) {
        if let msgID = pendingPlanMessageID,
           let idx = chatMessages.firstIndex(where: { $0.id == msgID }) {
            chatMessages[idx].pendingPlan = nil
        }
        isShowingPlanRevisionInput = false
        pendingPlanMessageID = nil
        if let cont = pendingPlanApprovalContinuation {
            pendingPlanApprovalContinuation = nil
            cont.resume(returning: decision)
        }
    }

    // MARK: - Agent Action Undo & Feedback Learning

    public func undoAgentAction(token: String, in messageID: UUID) {
        do {
            if let label = try undoJournal.undo(token: token) {
                if let idx = chatMessages.firstIndex(where: { $0.id == messageID }) {
                    for tIdx in chatMessages[idx].toolTraces.indices where chatMessages[idx].toolTraces[tIdx].undoToken == token {
                        chatMessages[idx].toolTraces[tIdx].status = .undone
                    }
                }
                lastAppliedDescription = "Undid: \(label)"
            }
        } catch {
            chatError = "Could not undo action: \(error.localizedDescription)"
        }
    }

    public func undoAgentTurn(groupID: String, in messageID: UUID) {
        do {
            let undoneTokens = Set(try undoJournal.undoTurn(groupID: groupID))
            guard !undoneTokens.isEmpty else { return }
            if let idx = chatMessages.firstIndex(where: { $0.id == messageID }) {
                for tIdx in chatMessages[idx].toolTraces.indices {
                    if let tok = chatMessages[idx].toolTraces[tIdx].undoToken, undoneTokens.contains(tok) {
                        chatMessages[idx].toolTraces[tIdx].status = .undone
                    }
                }
            }
            lastAppliedDescription = "Undid \(undoneTokens.count) agent action\(undoneTokens.count == 1 ? "" : "s")"
        } catch {
            chatError = "Could not undo turn changes: \(error.localizedDescription)"
        }
    }

    public func submitMessageFeedback(
        messageID: UUID,
        isPositive: Bool,
        note: String? = nil,
        for recipeVM: RecipeViewModel
    ) {
        if let idx = chatMessages.firstIndex(where: { $0.id == messageID }) {
            chatMessages[idx].feedbackRating = isPositive ? 1 : -1
        }
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedNote.isEmpty else { return }

        if isMemoryEnabled {
            let linkedRecipes = recipeVM.activeRecipeID.map { [$0] } ?? []
            let linkedFlours = recipeVM.bakingContext.flourBlend.map(\.flourID)
            let item = AgentMemoryItem(
                category: isPositive ? .bakerPreference : .bakeFeedback,
                title: String(trimmedNote.prefix(70)),
                content: trimmedNote,
                tags: [isPositive ? "positive-feedback" : "correction"],
                linkedRecipeIDs: linkedRecipes,
                linkedFlourIDs: linkedFlours,
                importance: 4,
                confidence: 1.0,
                isPinned: false,
                source: .explicitFeedback
            )
            saveMemoryFromUI(item)
            lastAppliedDescription = "Saved feedback to persistent memory"
        }
    }

    // MARK: - Persistent Memory UI Helpers

    public func refreshMemories() {
        memories = (try? memoryStore.loadMemories()) ?? []
    }

    public func openMemoryManager(selecting memoryID: String? = nil) {
        refreshMemories()
        selectedMemoryIDForSheet = memoryID
        isMemorySheetPresented = true
    }

    public func saveMemoryFromUI(_ item: AgentMemoryItem) {
        if let updated = try? memoryStore.upsert(item) {
            memories = updated
        }
    }

    public func toggleMemoryPin(id: String) {
        guard var item = memories.first(where: { $0.id == id }) else { return }
        item.isPinned.toggle()
        saveMemoryFromUI(item)
    }

    public func deleteMemoryFromUI(id: String) {
        if let updated = try? memoryStore.delete(id: id) {
            memories = updated
        }
    }

    public func exportMemoriesMarkdown() -> String {
        memoryStore.exportMarkdown(from: memories)
    }

    public func cancelChatMessage() {
        resolvePendingPlan(.cancelled)
        activeChatTask?.cancel()
        activeChatTask = nil
        isSendingChat = false
    }

    public func openNewChatOptions() {
        newChatDiscardAuditDraft = excludeAuditContextInChat
        newChatDiscardRecipeDraft = excludeActiveRecipeInChat
        newChatDiscardMemoryDraft = excludeMemoryInChat
        isNewChatOptionsPresented = true
    }

    public func startNewChat(
        discardAuditContext: Bool = false,
        discardActiveRecipe: Bool = false,
        discardMemoryForSession: Bool = false
    ) {
        cancelChatMessage()
        chatMessages = []
        chatInput = ""
        chatError = nil
        chatInteractionId = nil
        lastChatStage1Model = nil
        estimatedChatHistoryTokens = 0
        lastChatRecipeFingerprint = nil
        lastChatDiffSnapshot = nil
        forceRecipeResyncNextTurn = false
        expandedChatThoughtMessageIDs = []
        expandedAgentActivityMessageIDs = []
        collapsedChatProcessProposalIDs = []
        planRevisionDraft = ""
        isShowingPlanRevisionInput = false
        feedbackPopoverMessageID = nil
        feedbackDraftNote = ""
        feedbackDraftIsPositive = false
        if lastAppliedChatAction != nil {
            lastAppliedChatAction = nil
            lastAppliedDescription = nil
        }
        excludeAuditContextInChat = discardAuditContext
        excludeActiveRecipeInChat = discardActiveRecipe
        excludeMemoryInChat = discardMemoryForSession
        isNewChatOptionsPresented = false
    }

    public func clearChat() {
        startNewChat(
            discardAuditContext: false,
            discardActiveRecipe: false,
            discardMemoryForSession: false
        )
    }

    public func reincludeAuditContextInChat() {
        excludeAuditContextInChat = false
        if !chatMessages.isEmpty && !excludeActiveRecipeInChat {
            forceRecipeResyncNextTurn = true
        }
    }

    public func reincludeActiveRecipeInChat() {
        excludeActiveRecipeInChat = false
        if !chatMessages.isEmpty {
            forceRecipeResyncNextTurn = true
        }
    }

    public func reincludeMemoryInChat() {
        excludeMemoryInChat = false
    }

    public func applyChatProposal(
        _ proposal: BakerConsultantProposal,
        scope: ProposalApplyScope = .all,
        in messageId: UUID,
        to recipeVM: RecipeViewModel
    ) {
        guard proposal.hasAnyChanges else { return }
        lastUndoSnapshot = recipeVM.takeSnapshot()
        recipeVM.applyConsultantProposal(proposal, scope: scope)

        if let idx = chatMessages.firstIndex(where: { $0.id == messageId }) {
            switch scope {
            case .all:
                if proposal.hasRecipeChanges {
                    chatMessages[idx].appliedRecipeProposalIDs.insert(proposal.id)
                }
                if proposal.hasProcessChanges {
                    chatMessages[idx].appliedProcessProposalIDs.insert(proposal.id)
                }
            case .recipeOnly:
                chatMessages[idx].appliedRecipeProposalIDs.insert(proposal.id)
            case .processOnly:
                chatMessages[idx].appliedProcessProposalIDs.insert(proposal.id)
            }
        }

        let scopeNote: String = {
            switch scope {
            case .all: return proposal.kindLabel
            case .recipeOnly: return "Recipe"
            case .processOnly: return "Process"
            }
        }()

        lastAppliedChatAction = (messageId: messageId, proposalId: proposal.id, scope: scope)
        lastAppliedDescription = "Incorporated \"\(proposal.title)\" (\(scopeNote))"
    }
}
