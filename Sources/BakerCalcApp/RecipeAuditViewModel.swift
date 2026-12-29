import AppKit
import Foundation
import Observation
import BakerCalcCore

public enum AIInspectorTab: String, CaseIterable, Identifiable, Sendable {
    case chat = "Baker Chat"
    case coach = "Bake Coach"
    case audit = "Recipe Check"

    public var id: String { rawValue }
}

public enum AISettingsSection: String, CaseIterable, Identifiable, Sendable {
    case general = "General"
    case memory = "Persistent Memory"
    case updates = "Updates"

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

/// Single toggleable modification row presented in the final Recipe Check approval card.
public struct AuditApprovalItem: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case formula(recommendationID: String, priority: RecommendationPriority, patch: FormulaPatch)
        case process(formattedNotes: String, steps: [BakingProcessStep]?)
    }

    public let id: String
    public let title: String
    public let diffs: [ChangeDiffItem]
    public let kind: Kind
    public let isApplied: Bool

    public var isProcessNotes: Bool {
        if case .process = kind { return true }
        return false
    }
}

/// Manages the AI Recipe Check workflow, AI Baker Consultant Chat, Gemini API key state,
/// streaming progress, one-click formula/process incorporation with undo, and stateful Q&A.
@MainActor
@Observable
public final class RecipeAuditViewModel {

    public static let revisedNotesApprovalItemID = "revised-bakers-notes"

    // MARK: - Presentation & Settings

    public let isInspectorPresented: Bool = true
    public var activeTab: AIInspectorTab = .chat
    public var composerFocusTrigger: Int = 0
    public var isSettingsSheetPresented: Bool = false
    public var activeSettingsSection: AISettingsSection = .general
    public var isContextExpanded: Bool = false
    public var isThinkingExpanded: Bool = false
    public var selectedApprovalItemIDs: Set<String> = []
    public var isApprovalDismissed: Bool = false
    public var isApprovalNotesPreviewExpanded: Bool = false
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

    public func openInspector(tab: AIInspectorTab) {
        activeTab = tab
        if tab == .chat {
            composerFocusTrigger += 1
        }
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
    public private(set) var auditedScopeKey: String?
    public private(set) var appliedRecommendationIDs: Set<String> = []
    public private(set) var isRevisedNotesApplied: Bool = false
    private var trajectoryRevision: Int = 0

    // Undo support for applied formula patches / revised baker's notes / chat proposals
    public private(set) var lastUndoSnapshot: RecipeViewModel.FormulaSnapshot?
    public private(set) var lastAppliedDescription: String?
    private var lastAppliedChatAction: (messageId: UUID, proposalId: String, scope: ProposalApplyScope)?
    private var lastAppliedAuditActionContext: (scopeKey: String, actionID: String, recIDs: Set<String>, appliedNotes: Bool)?
    public var hasActiveAuditUndoContext: Bool {
        lastUndoSnapshot != nil && lastAppliedAuditActionContext != nil
    }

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

    // MARK: - Interactive AI Bake Coaching Session State

    public var activeCoachingLogID: String?
    public var coachingMessages: [BakerChatMessage] = []
    public var coachingQuickReplies: [String] = []
    public var coachingInput: String = ""
    public var coachingKickoffFocusDraft: String = ""
    public var isCoachingLogDetailsExpanded: Bool = false
    public var expandedCoachingThoughtMessageIDs: Set<UUID> = []
    public private(set) var isSendingCoaching: Bool = false
    public private(set) var coachingError: String?
    public private(set) var coachingBaselineSnapshot: RecipeViewModel.FormulaSnapshot?
    public private(set) var coachingBaselineRecipeName: String = ""
    public private(set) var coachingBaselineRecipeID: String?
    public private(set) var coachingLastStepUndoSnapshot: RecipeViewModel.FormulaSnapshot?
    public private(set) var coachingLastAppliedDescription: String?
    public private(set) var coachingCommitConfirmation: String?
    public private(set) var isPendingCoachingIterationSave: Bool = false
    private var coachingInteractionId: String?
    private var lastCoachingModel: GeminiAuditModel?
    private var estimatedCoachingHistoryTokens: Int = 0
    private var lastCoachingWorkspaceDiffSnapshot: BakerChatPromptBuilder.RecipeStateDiffSnapshot?
    private var activeCoachingTask: Task<Void, Never>?
    private var lastAppliedCoachingAction: (messageId: UUID, proposalId: String, scope: ProposalApplyScope)?

    public let memoryStore: AgentMemoryStore
    public let trajectoryStore: AuditTrajectoryStore
    public let bakeLogStore: BakeLogStore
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
        trajectoryStore: AuditTrajectoryStore = .default,
        bakeLogStore: BakeLogStore = .default,
        webCrawler: WebCrawlerService = WebCrawlerService()
    ) {
        self.client = client
        self.memoryStore = memoryStore
        self.trajectoryStore = trajectoryStore
        self.bakeLogStore = bakeLogStore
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
           let savedRouting = AIModelRoutingMode.fromPersistedRawValue(rawRouting) {
            self.routingMode = savedRouting
        } else {
            self.routingMode = .bestFit
        }

        if let rawModel = UserDefaults.standard.string(forKey: Self.modelDefaultsKey),
           let savedModel = GeminiAuditModel.fromPersistedRawValue(rawModel) {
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

    public func isDifferentRecipeSinceAudit(recipeVM: RecipeViewModel) -> Bool {
        guard let auditedScopeKey else { return false }
        return auditedScopeKey != recipeVM.auditTrajectoryScopeKey
    }

    public func currentTrajectory(for recipeVM: RecipeViewModel) -> AuditTrajectory? {
        _ = trajectoryRevision
        return trajectoryStore.trajectory(for: recipeVM.auditTrajectoryScopeKey)
    }

    /// True when the formula changed since the last audit solely via applied AI suggestions (with unchanged exogenous context).
    public func hasOnlyAppliedAIChangesSinceAudit(recipeVM: RecipeViewModel) -> Bool {
        guard !isDifferentRecipeSinceAudit(recipeVM: recipeVM),
              isFormulaModifiedSinceAudit(recipeVM: recipeVM),
              let traj = currentTrajectory(for: recipeVM) else {
            return false
        }
        let currentExogenous = AuditExogenousContext(
            input: recipeVM.currentInput,
            context: recipeVM.bakingContext
        )
        return traj.hasOnlyAppliedAIChanges(currentExogenous: currentExogenous)
    }

    /// Clears stored convergence history for the currently open recipe so the next check runs unanchored.
    public func resetAuditBaseline(for recipeVM: RecipeViewModel) {
        trajectoryStore.reset(scopeKey: recipeVM.auditTrajectoryScopeKey)
        trajectoryRevision += 1
        appliedRecommendationIDs = []
        isRevisedNotesApplied = false
        lastAppliedAuditActionContext = nil
        resetApprovalState(for: result?.report)
        auditCache.clear()
    }

    /// Clears convergence history for the open recipe and immediately runs a fresh unanchored AI Recipe Check.
    public func runFreshBaselineAudit(for recipeVM: RecipeViewModel, bakeLogs: [BakeLogEntry]? = nil) {
        resetAuditBaseline(for: recipeVM)
        runAudit(for: recipeVM, bakeLogs: bakeLogs, forceRefresh: true)
    }

    public func runAudit(
        for recipeVM: RecipeViewModel,
        bakeLogs: [BakeLogEntry]? = nil,
        forceRefresh: Bool = false
    ) {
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
        let scopeKey = recipeVM.auditTrajectoryScopeKey
        let activeRecipeID = recipeVM.activeRecipeID
        let priorTrajectory = trajectoryStore.trajectory(for: scopeKey)
        let mode = routingMode
        let isComplex = ModelRoutingPlan.isComplexRecipe(input: input, solved: solved, context: context)
        let primaryModel = ModelRoutingPlan.recipeAudit(
            mode: mode,
            isComplexFormula: isComplex,
            stickyTrajectoryModel: priorTrajectory?.stickyModel
        ).model

        let memoryBrief: String? = isMemoryEnabled
            ? RecipeAuditPromptBuilder.buildCompactAuditMemoryBrief(
                store: memoryStore,
                memories: memories,
                activeRecipeID: activeRecipeID,
                activeFlourIDs: context.flourBlend.map(\.flourID),
                breadStyle: input.breadStyle
            )
            : nil

        let latestBakeSummary: String? = {
            guard let rid = activeRecipeID, !rid.isEmpty else { return nil }
            let latestLog = bakeLogs != nil
                ? bakeLogStore.latestLog(forRecipeID: rid, in: bakeLogs)
                : bakeLogStore.latestLog(forRecipeID: rid)
            return RecipeAuditPromptBuilder.buildLatestBakeAnchorSummary(for: latestLog)
        }()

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
            context: context,
            auditTrajectory: priorTrajectory,
            memoryBrief: memoryBrief,
            latestBakeSummary: latestBakeSummary
        )
        let cacheKey = RecipeAuditResultCache.makeKey(auditPrompt: auditPromptSnapshot, routingMode: mode)

        // Zero-token cache hit when re-running an unchanged formula + context + trajectory + routing mode
        if !forceRefresh, let cachedResult = auditCache.lookup(forKey: cacheKey) {
            cancelAudit()
            cancelFollowUp()
            stopProgressTicker()
            result = cachedResult
            latestInteractionId = cachedResult.isCompleted ? cachedResult.interactionId : nil
            latestFollowUpModel = cachedResult.model
            auditedFingerprint = fingerprint
            auditedScopeKey = scopeKey
            appliedRecommendationIDs = []
            isRevisedNotesApplied = false
            resetApprovalState(for: cachedResult.report)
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
        lastAppliedAuditActionContext = nil
        appliedRecommendationIDs = []
        isRevisedNotesApplied = false
        resetApprovalState(for: nil)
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
                    auditTrajectory: priorTrajectory,
                    memoryBrief: memoryBrief,
                    latestBakeSummary: latestBakeSummary,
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
                self.auditedScopeKey = scopeKey
                self.resetApprovalState(for: auditResult.report)
                self.recordAuditCheckpoint(
                    scopeKey: scopeKey,
                    recipeName: recipeName,
                    input: input,
                    solved: solved,
                    bakerNotes: bakerNotes,
                    context: context,
                    auditResult: auditResult
                )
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
            case .helium: return 4.0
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

    private func recordAuditCheckpoint(
        scopeKey: String,
        recipeName: String,
        input: RecipeInput,
        solved: SolvedRecipe,
        bakerNotes: String,
        context: BakingContext,
        auditResult: RecipeAuditResult
    ) {
        var traj = trajectoryStore.trajectory(for: scopeKey) ?? AuditTrajectory(scopeKey: scopeKey, recipeName: recipeName)
        traj.recipeName = recipeName
        let submittedVector = AuditDecisionVector(
            input: input,
            solved: solved,
            bakerNotes: bakerNotes,
            context: context
        )
        let stepVector: AuditDecisionVector? = auditResult.report.effectiveBakingSteps.map {
            AuditDecisionVector(input: input, solved: solved, stepsOverride: $0, context: context)
        }
        let checkpoint = AuditCheckpoint(
            runIndex: traj.nextRunIndex,
            modelUsed: auditResult.model,
            exogenousContext: AuditExogenousContext(input: input, context: context),
            submittedVector: submittedVector,
            viability: auditResult.report.verdict.viability,
            verdictSummary: auditResult.report.verdict.summary,
            recommendedPatches: auditResult.report.sortedRecommendations.compactMap(\.formulaPatch).filter(\.hasChanges),
            recommendedStepVector: stepVector,
            recommendedTitles: auditResult.report.sortedRecommendations.map(\.title)
        )
        traj.appendCheckpoint(checkpoint)
        trajectoryStore.save(traj)
        trajectoryRevision += 1
    }

    private func recordAppliedActionInTrajectory(
        scopeKey: String,
        recommendationIDs: Set<String>,
        summary: String,
        formulaPatch: FormulaPatch?,
        appliedRevisedNotes: Bool,
        beforeVector: AuditDecisionVector,
        afterVector: AuditDecisionVector,
        previousPreferment: PrefermentType,
        newPreferment: PrefermentType
    ) {
        guard var traj = trajectoryStore.trajectory(for: scopeKey), traj.hasPriorCheckpoints else {
            lastAppliedAuditActionContext = (scopeKey, "", recommendationIDs, appliedRevisedNotes)
            return
        }
        let runIndex = traj.checkpoints.last?.runIndex ?? 1
        let actionID = UUID().uuidString
        let action = AppliedAuditAction(
            id: actionID,
            sourceRunIndex: runIndex,
            recommendationID: recommendationIDs.first,
            summary: summary,
            formulaPatch: formulaPatch,
            appliedRevisedNotes: appliedRevisedNotes,
            parameterDeltas: AppliedAuditAction.computeDeltas(from: beforeVector, to: afterVector),
            previousPrefermentType: previousPreferment != newPreferment ? previousPreferment : nil,
            newPrefermentType: previousPreferment != newPreferment ? newPreferment : nil
        )
        traj.recordAppliedAction(action)
        trajectoryStore.save(traj)
        trajectoryRevision += 1
        lastAppliedAuditActionContext = (scopeKey, actionID, recommendationIDs, appliedRevisedNotes)
    }

    private func resetApprovalState(for report: RecipeAuditReport?) {
        isApprovalDismissed = false
        isApprovalNotesPreviewExpanded = false
        guard let report else {
            selectedApprovalItemIDs = []
            return
        }
        var ids: Set<String> = []
        for rec in report.sortedRecommendations where rec.formulaPatch?.hasChanges == true {
            ids.insert(rec.id)
        }
        if let notes = report.formattedRevisedBakersNotes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            ids.insert(Self.revisedNotesApprovalItemID)
        }
        selectedApprovalItemIDs = ids
    }

    /// Returns all concrete formula and process modifications proposed by the active Recipe Check,
    /// anchored with deterministic `before → after` percentage & gram diffs against the audited baseline.
    public func approvalItems(for recipeVM: RecipeViewModel) -> [AuditApprovalItem] {
        guard !isDifferentRecipeSinceAudit(recipeVM: recipeVM),
              let report = result?.report else {
            return []
        }

        let baseInput = auditedFingerprint?.input ?? recipeVM.currentInput
        let baseSolved = BakerMathSolver.solve(baseInput)
        let baseNotes = (auditedFingerprint?.bakerNotes ?? recipeVM.bakerNotes)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var items: [AuditApprovalItem] = []

        for rec in report.sortedRecommendations {
            guard let patch = rec.formulaPatch, patch.hasChanges else { continue }
            let diffs = patch.diffItems(currentInput: baseInput, currentSolved: baseSolved)
            guard !diffs.isEmpty else { continue }
            items.append(AuditApprovalItem(
                id: rec.id,
                title: rec.title,
                diffs: diffs,
                kind: .formula(recommendationID: rec.id, priority: rec.priority, patch: patch),
                isApplied: appliedRecommendationIDs.contains(rec.id)
            ))
        }

        if let formattedNotes = report.formattedRevisedBakersNotes?.trimmingCharacters(in: .whitespacesAndNewlines),
           !formattedNotes.isEmpty,
           formattedNotes != baseNotes {
            let steps = report.effectiveBakingSteps
            let phaseCount = steps?.count ?? 0
            let afterSummary = phaseCount > 0
                ? "\(phaseCount) bench phase\(phaseCount == 1 ? "" : "s")"
                : "Updated notes"
            let beforeSummary: String = {
                if baseNotes.isEmpty { return "Empty" }
                if let parsed = BakingProcessStep.parse(from: baseNotes) {
                    return "\(parsed.count) phase\(parsed.count == 1 ? "" : "s")"
                }
                return "Current notes"
            }()
            let notesAlreadyActive = isRevisedNotesApplied
                || recipeVM.bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines) == formattedNotes
            items.append(AuditApprovalItem(
                id: Self.revisedNotesApprovalItemID,
                title: "Sync Baker's Notes",
                diffs: [
                    ChangeDiffItem(
                        id: "process-notes",
                        label: "Bench Workflow",
                        before: beforeSummary,
                        after: afterSummary,
                        category: .process
                    )
                ],
                kind: .process(formattedNotes: formattedNotes, steps: steps),
                isApplied: notesAlreadyActive
            ))
        }

        return items
    }

    public func isApprovalItemSelected(_ id: String) -> Bool {
        selectedApprovalItemIDs.contains(id)
    }

    public func toggleApprovalItem(_ id: String) {
        if selectedApprovalItemIDs.contains(id) {
            selectedApprovalItemIDs.remove(id)
        } else {
            selectedApprovalItemIDs.insert(id)
        }
    }

    public func dismissModifications() {
        isApprovalDismissed = true
    }

    public func restoreDismissedModifications() {
        isApprovalDismissed = false
    }

    /// Atomically applies all checked pending modifications from the final approval card in a single undoable snapshot.
    public func approveSelectedModifications(to recipeVM: RecipeViewModel) {
        let pendingSelected = approvalItems(for: recipeVM).filter {
            !$0.isApplied && selectedApprovalItemIDs.contains($0.id)
        }
        guard !pendingSelected.isEmpty else { return }

        let beforeVector = AuditDecisionVector(
            input: recipeVM.currentInput,
            solved: recipeVM.solved,
            bakerNotes: recipeVM.bakerNotes,
            context: recipeVM.bakingContext
        )
        let prevPref = recipeVM.prefermentType

        lastUndoSnapshot = recipeVM.takeSnapshot()
        lastAppliedChatAction = nil

        // Merge selected formula patches in priority order (first non-nil wins since items are sorted high -> low)
        var mergedWater: Double?
        var mergedLevain: Double?
        var mergedLevainHydr: Double?
        var mergedPref: PrefermentType?
        var mergedSalt: Double?
        var mergedYeast: Double?
        var mergedFat: Double?
        var mergedSweet: Double?
        var mergedEgg: Double?
        var mergedDairy: Double?
        var newlyAppliedIDs: Set<String> = []
        var notesToApply: String?

        for item in pendingSelected {
            switch item.kind {
            case .formula(let recID, _, let p):
                newlyAppliedIDs.insert(recID)
                if mergedWater == nil, let v = p.waterPercent { mergedWater = v }
                if mergedLevain == nil, let v = p.levainPercent { mergedLevain = v }
                if mergedLevainHydr == nil, let v = p.levainHydration { mergedLevainHydr = v }
                if mergedPref == nil, let v = p.prefermentType { mergedPref = v }
                if mergedSalt == nil, let v = p.saltPercent { mergedSalt = v }
                if mergedYeast == nil, let v = p.yeastPercent { mergedYeast = v }
                if mergedFat == nil, let v = p.fatPercent { mergedFat = v }
                if mergedSweet == nil, let v = p.sweetenerPercent { mergedSweet = v }
                if mergedEgg == nil, let v = p.eggPercent { mergedEgg = v }
                if mergedDairy == nil, let v = p.dairyPercent { mergedDairy = v }
            case .process(let formattedNotes, _):
                notesToApply = formattedNotes
            }
        }

        let mergedPatch = FormulaPatch(
            waterPercent: mergedWater,
            levainPercent: mergedLevain,
            levainHydration: mergedLevainHydr,
            prefermentType: mergedPref,
            saltPercent: mergedSalt,
            yeastPercent: mergedYeast,
            fatPercent: mergedFat,
            sweetenerPercent: mergedSweet,
            eggPercent: mergedEgg,
            dairyPercent: mergedDairy
        )
        if mergedPatch.hasChanges {
            recipeVM.applyFormulaPatch(mergedPatch)
            appliedRecommendationIDs.formUnion(newlyAppliedIDs)
        }

        var didUpdateNotes = false
        if let rawNotes = notesToApply?.trimmingCharacters(in: .whitespacesAndNewlines), !rawNotes.isEmpty {
            let normalized = BakingProcessStep.parse(from: rawNotes)
                .map { BakingProcessStep.formatAsPlainText($0) } ?? rawNotes
            recipeVM.bakerNotes = normalized
            isRevisedNotesApplied = true
            didUpdateNotes = true
        }

        let afterVector = AuditDecisionVector(
            input: recipeVM.currentInput,
            solved: recipeVM.solved,
            bakerNotes: recipeVM.bakerNotes,
            context: recipeVM.bakingContext
        )

        let summary: String = {
            if mergedPatch.hasChanges && didUpdateNotes {
                return "\(mergedPatch.autoSummary) + Baker's Notes"
            } else if mergedPatch.hasChanges {
                return mergedPatch.autoSummary
            } else {
                return "Baker's Notes"
            }
        }()

        recordAppliedActionInTrajectory(
            scopeKey: recipeVM.auditTrajectoryScopeKey,
            recommendationIDs: newlyAppliedIDs,
            summary: summary,
            formulaPatch: mergedPatch.hasChanges ? mergedPatch : nil,
            appliedRevisedNotes: didUpdateNotes,
            beforeVector: beforeVector,
            afterVector: afterVector,
            previousPreferment: prevPref,
            newPreferment: recipeVM.prefermentType
        )
        lastAppliedDescription = "Approved: \(summary)"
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
        if let auditActionCtx = lastAppliedAuditActionContext {
            appliedRecommendationIDs.subtract(auditActionCtx.recIDs)
            selectedApprovalItemIDs.formUnion(auditActionCtx.recIDs)
            if auditActionCtx.appliedNotes {
                isRevisedNotesApplied = false
                selectedApprovalItemIDs.insert(Self.revisedNotesApprovalItemID)
            }
            isApprovalDismissed = false
            if !auditActionCtx.actionID.isEmpty,
               var traj = trajectoryStore.trajectory(for: auditActionCtx.scopeKey) {
                traj.popLastAppliedAction(matchingID: auditActionCtx.actionID)
                trajectoryStore.save(traj)
                trajectoryRevision += 1
            }
            lastAppliedAuditActionContext = nil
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

        let activeBreadStyleForTurn: BreadStyleID? = excludeActiveRecipeInChat ? nil : recipeVM.breadStyle
        let useMemoryForTurn = effectiveChatMemoryEnabled
        let memoryBrief: String? = useMemoryForTurn
            ? memoryStore.buildPromptMemoryBrief(
                activeRecipeID: excludeActiveRecipeInChat ? nil : recipeVM.activeRecipeID,
                activeFlourIDs: excludeActiveRecipeInChat ? [] : recipeVM.bakingContext.flourBlend.map(\.flourID),
                activeBreadStyle: activeBreadStyleForTurn,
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
                    activeBreadStyle: activeBreadStyleForTurn,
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
                tags: [
                    isPositive ? "positive-feedback" : "correction",
                    "style:\(recipeVM.breadStyle.rawValue)"
                ],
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

    // MARK: - Interactive AI Bake Coaching Lifecycle

    /// Selects a `BakeLogEntry` for interactive coaching, synchronizes the calculator workspace to its tied recipe,
    /// restores any existing coaching transcript, or kicks off Turn 1 diagnosis automatically when observations exist.
    public func startOrResumeBakeCoaching(
        for log: BakeLogEntry,
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel,
        autoKickoff: Bool = true
    ) {
        let isSwitchingLog = (activeCoachingLogID != log.id)
        if isSwitchingLog {
            cancelCoachingTurn()
        }

        // Sync calculator workspace to the recipe tied to this bake log if another recipe is currently loaded
        if recipeVM.activeRecipeID != log.recipeID,
           let savedRecipe = recipeVM.savedRecipes.first(where: { $0.id == log.recipeID }) {
            recipeVM.applyPreset(savedRecipe)
        }

        if isSwitchingLog || coachingBaselineSnapshot == nil {
            captureCoachingBaseline(from: recipeVM)
            coachingLastStepUndoSnapshot = nil
            coachingLastAppliedDescription = nil
            coachingCommitConfirmation = nil
            lastAppliedCoachingAction = nil
            coachingError = nil
        }

        activeCoachingLogID = log.id
        activeTab = .coach

        let freshLog = bakeLogVM.logs.first(where: { $0.id == log.id }) ?? log
        if isSwitchingLog || coachingMessages.isEmpty {
            if let record = freshLog.coaching, record.hasConversation {
                hydrateCoachingState(from: record)
                lastCoachingWorkspaceDiffSnapshot = makeDiffSnapshot(from: recipeVM)
            } else {
                coachingMessages = []
                coachingQuickReplies = []
                coachingInteractionId = nil
                lastCoachingModel = nil
                estimatedCoachingHistoryTokens = 0
                lastCoachingWorkspaceDiffSnapshot = nil

                if autoKickoff && hasAPIKey && freshLog.hasObservationsForCoaching {
                    sendCoachingTurn(
                        customText: nil,
                        isKickoff: true,
                        recipeVM: recipeVM,
                        bakeLogVM: bakeLogVM
                    )
                }
            }
        }
    }

    /// Clears the coaching conversation for the active bake log and starts a fresh Turn 1 diagnosis
    /// (helpful after adding new photos or updating evaluation/phase observations).
    public func restartActiveCoaching(
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        guard let logID = activeCoachingLogID,
              let log = bakeLogVM.logs.first(where: { $0.id == logID }) else {
            return
        }
        cancelCoachingTurn()
        coachingMessages = []
        coachingQuickReplies = []
        coachingError = nil
        coachingInteractionId = nil
        lastCoachingModel = nil
        estimatedCoachingHistoryTokens = 0
        lastCoachingWorkspaceDiffSnapshot = nil
        coachingCommitConfirmation = nil

        var clearedRecord = BakeCoachingRecord(
            lastInteractionId: nil,
            lastModelUsed: nil,
            turns: [],
            agreedProposals: [],
            commitOutcome: log.coaching?.commitOutcome
        )
        clearedRecord.updatedAt = Date()
        bakeLogVM.saveCoachingRecord(clearedRecord, forLogID: logID)

        let focus = coachingKickoffFocusDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        coachingKickoffFocusDraft = ""
        sendCoachingTurn(
            customText: focus.isEmpty ? nil : focus,
            isKickoff: true,
            recipeVM: recipeVM,
            bakeLogVM: bakeLogVM
        )
    }

    public func cancelCoachingTurn() {
        activeCoachingTask?.cancel()
        activeCoachingTask = nil
        isSendingCoaching = false
    }

    /// Sends either Turn 1 kickoff diagnosis or an interactive follow-up message/quick-reply to the AI Bake Coach.
    public func sendCoachingTurn(
        customText: String? = nil,
        isKickoff: Bool = false,
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        guard !isSendingCoaching else { return }
        guard let logID = activeCoachingLogID,
              let log = bakeLogVM.logs.first(where: { $0.id == logID }) else {
            return
        }

        let (apiKey, source) = APIKeyStore.loadKey()
        apiKeySource = source
        guard let apiKey, !apiKey.isEmpty else {
            isSettingsSheetPresented = true
            return
        }

        let userPrompt: String
        if isKickoff {
            let focus = (customText ?? coachingKickoffFocusDraft).trimmingCharacters(in: .whitespacesAndNewlines)
            coachingKickoffFocusDraft = ""
            userPrompt = BakeCoachingPromptBuilder.buildKickoffUserPrompt(
                log: log,
                customFocus: focus.isEmpty ? nil : focus
            )
        } else {
            let typed = (customText ?? coachingInput).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !typed.isEmpty else { return }
            if customText == nil {
                coachingInput = ""
            }
            userPrompt = typed
        }

        if coachingBaselineSnapshot == nil {
            captureCoachingBaseline(from: recipeVM)
        }

        coachingError = nil
        coachingQuickReplies = []
        isSendingCoaching = true

        let currentLiveDiffSnap = makeDiffSnapshot(from: recipeVM)
        let workspaceChanged = (lastCoachingWorkspaceDiffSnapshot != nil && lastCoachingWorkspaceDiffSnapshot != currentLiveDiffSnap)
        let workspaceDiff: String? = {
            guard workspaceChanged, let prev = lastCoachingWorkspaceDiffSnapshot else { return nil }
            return BakerChatPromptBuilder.buildRecipeDiff(from: prev, to: currentLiveDiffSnap)
        }()

        let memoryBrief: String? = isMemoryEnabled
            ? memoryStore.buildPromptMemoryBrief(
                activeRecipeID: log.recipeID,
                activeFlourIDs: recipeVM.bakingContext.flourBlend.map(\.flourID),
                activeBreadStyle: log.recipeSnapshot.breadStyle,
                in: memories
            )
            : nil

        let previousLog = bakeLogVM.previousLog(for: log)
        let bakeLogContext = BakeCoachingPromptBuilder.buildBakeLogContext(
            log: log,
            previousLog: previousLog,
            liveWorkspaceSnapshot: currentLiveDiffSnap,
            memoryBrief: memoryBrief
        )
        let liveRecipeContext = BakerChatPromptBuilder.buildRecipeStateContext(
            recipeName: recipeVM.recipeName,
            bakerNotes: recipeVM.bakerNotes,
            loafCount: recipeVM.loafCount,
            input: recipeVM.currentInput,
            solved: recipeVM.solved,
            context: recipeVM.bakingContext
        )

        let inputImages = bakeLogVM.store.loadInputImages(for: log)
        let hasPhotos = !inputImages.isEmpty
        let isComplex = ModelRoutingPlan.isComplexRecipe(
            input: log.recipeSnapshot.input,
            solved: log.recipeSnapshot.solved,
            context: log.recipeSnapshot.bakingContext
        )

        let priorTurns: [BakerChatHistoryTurn] = coachingMessages.compactMap { msg in
            let text = msg.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return BakerChatHistoryTurn(isUser: msg.role == .user, text: text)
        }

        let prevId = coachingInteractionId
        let stickyModel = lastCoachingModel
        let historyTokens = estimatedCoachingHistoryTokens
        let mode = routingMode
        let webEnabled = isWebAccessEnabled

        let predictedModel = ModelRoutingPlan.bakeCoachingTurn(
            mode: mode,
            isKickoffTurn: prevId == nil && priorTurns.isEmpty,
            hasPhotos: hasPhotos,
            isComplexFormula: isComplex,
            stickyModel: stickyModel,
            estimatedHistoryTokens: historyTokens
        ).model

        coachingMessages.append(BakerChatMessage(
            role: .user,
            rawText: userPrompt,
            displayText: userPrompt
        ))

        let assistantID = UUID()
        coachingMessages.append(BakerChatMessage(
            id: assistantID,
            role: .assistant,
            model: predictedModel,
            liveStatusText: (prevId == nil && priorTurns.isEmpty)
                ? (hasPhotos
                    ? "Analyzing bake log & loaf photos with \(predictedModel.displayName)…"
                    : "Analyzing bake log with \(predictedModel.displayName)…")
                : "Coaching with \(predictedModel.displayName)…",
            isStreaming: true
        ))

        activeCoachingTask = Task { [weak self, client] in
            do {
                let result = try await client.sendBakeCoachingTurnWithBestFit(
                    userMessage: userPrompt,
                    bakeLogContext: bakeLogContext,
                    liveRecipeContext: liveRecipeContext,
                    breadStyle: log.recipeSnapshot.breadStyle,
                    inputImages: inputImages,
                    hasPhotosInSession: hasPhotos,
                    isComplexFormula: isComplex,
                    previousInteractionId: prevId,
                    workspaceChangedSinceLastTurn: workspaceChanged,
                    workspaceDiff: workspaceDiff,
                    stickyModel: stickyModel,
                    estimatedHistoryTokens: historyTokens,
                    priorTurns: priorTurns,
                    routingMode: mode,
                    enableWebGrounding: webEnabled,
                    apiKey: apiKey,
                    onStageUpdate: { [weak self] status in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) else { return }
                            self.coachingMessages[idx].liveStatusText = status
                        }
                    },
                    onModelSelected: { [weak self] chosen in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) else { return }
                            self.coachingMessages[idx].model = chosen
                        }
                    },
                    onSearchQueries: { [weak self] queries in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }),
                                  let first = queries.first else { return }
                            self.coachingMessages[idx].liveStatusText = "Searching web: \"\(first)\""
                        }
                    },
                    onThoughtDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) else { return }
                            self.coachingMessages[idx].thoughtSummary.append(chunk)
                        }
                    },
                    onTextDelta: { [weak self] chunk in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) else { return }
                            self.coachingMessages[idx].rawText.append(chunk)
                            let state = BakerChatResponseParser.streamingDisplayState(for: self.coachingMessages[idx].rawText)
                            self.coachingMessages[idx].displayText = state.visibleText
                            self.coachingMessages[idx].isReceivingProposals = state.isReceivingProposals
                        }
                    },
                    onExtractingProposals: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self,
                                  let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) else { return }
                            self.coachingMessages[idx].isReceivingProposals = true
                        }
                    }
                )

                guard let self, !Task.isCancelled else { return }
                if let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) {
                    self.coachingMessages[idx].model = result.modelUsed ?? self.coachingMessages[idx].model
                    self.coachingMessages[idx].modelTrace = result.modelTrace
                    self.coachingMessages[idx].liveStatusText = ""
                    self.coachingMessages[idx].rawText = result.rawText
                    self.coachingMessages[idx].displayText = result.displayText
                    self.coachingMessages[idx].proposals = result.proposals
                    self.coachingMessages[idx].citations = result.citations
                    self.coachingMessages[idx].usage = result.usage
                    self.coachingMessages[idx].isStreaming = false
                    self.coachingMessages[idx].isReceivingProposals = false
                }
                self.coachingQuickReplies = result.suggestedReplies
                self.coachingInteractionId = result.isCompleted ? result.interactionId : nil
                if let used = result.modelUsed {
                    self.lastCoachingModel = used
                }
                if let usage = result.usage {
                    self.estimatedCoachingHistoryTokens = max(
                        self.estimatedCoachingHistoryTokens + usage.outputTokens + 200,
                        usage.inputTokens + usage.outputTokens
                    )
                } else {
                    self.estimatedCoachingHistoryTokens += (userPrompt.count + result.displayText.count) / 4
                }
                self.lastCoachingWorkspaceDiffSnapshot = self.makeDiffSnapshot(from: recipeVM)
                self.isSendingCoaching = false
                self.persistActiveCoachingRecord(to: bakeLogVM)
            } catch is CancellationError {
                guard let self else { return }
                self.isSendingCoaching = false
                if let idx = self.coachingMessages.firstIndex(where: { $0.id == assistantID }) {
                    self.coachingMessages[idx].isStreaming = false
                    self.coachingMessages[idx].isReceivingProposals = false
                    if self.coachingMessages[idx].displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.coachingMessages.remove(at: idx)
                    }
                }
            } catch {
                guard let self else { return }
                self.isSendingCoaching = false
                self.coachingError = error.localizedDescription
                self.coachingMessages.removeAll {
                    $0.id == assistantID && $0.displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }
        }
    }

    // MARK: - Coaching Workspace Preview, Undo & Finalize Next-Bake Plan

    public func applyCoachingProposal(
        _ proposal: BakerConsultantProposal,
        scope: ProposalApplyScope = .all,
        in messageId: UUID,
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        guard proposal.hasAnyChanges else { return }
        if coachingBaselineSnapshot == nil {
            captureCoachingBaseline(from: recipeVM)
        }
        coachingLastStepUndoSnapshot = recipeVM.takeSnapshot()
        recipeVM.applyConsultantProposal(proposal, scope: scope)

        if let idx = coachingMessages.firstIndex(where: { $0.id == messageId }) {
            switch scope {
            case .all:
                if proposal.hasRecipeChanges { coachingMessages[idx].appliedRecipeProposalIDs.insert(proposal.id) }
                if proposal.hasProcessChanges { coachingMessages[idx].appliedProcessProposalIDs.insert(proposal.id) }
            case .recipeOnly:
                coachingMessages[idx].appliedRecipeProposalIDs.insert(proposal.id)
            case .processOnly:
                coachingMessages[idx].appliedProcessProposalIDs.insert(proposal.id)
            }
        }

        let scopeNote: String = {
            switch scope {
            case .all: return proposal.kindLabel
            case .recipeOnly: return "Recipe"
            case .processOnly: return "Process"
            }
        }()
        lastAppliedCoachingAction = (messageId: messageId, proposalId: proposal.id, scope: scope)
        coachingLastAppliedDescription = "Previewing \"\(proposal.title)\" (\(scopeNote)) in calculator"
        coachingCommitConfirmation = nil
        persistActiveCoachingRecord(to: bakeLogVM)
    }

    public func undoLastCoachingProposal(recipeVM: RecipeViewModel, bakeLogVM: BakeLogViewModel) {
        guard let snap = coachingLastStepUndoSnapshot else { return }
        recipeVM.restore(from: snap)
        if let action = lastAppliedCoachingAction,
           let idx = coachingMessages.firstIndex(where: { $0.id == action.messageId }) {
            switch action.scope {
            case .all:
                coachingMessages[idx].appliedRecipeProposalIDs.remove(action.proposalId)
                coachingMessages[idx].appliedProcessProposalIDs.remove(action.proposalId)
            case .recipeOnly:
                coachingMessages[idx].appliedRecipeProposalIDs.remove(action.proposalId)
            case .processOnly:
                coachingMessages[idx].appliedProcessProposalIDs.remove(action.proposalId)
            }
        }
        coachingLastStepUndoSnapshot = nil
        coachingLastAppliedDescription = nil
        lastAppliedCoachingAction = nil
        persistActiveCoachingRecord(to: bakeLogVM)
    }

    /// Reverts all staged workspace adjustments back to the pre-coaching recipe snapshot.
    public func resetStagedCoachingChanges(recipeVM: RecipeViewModel, bakeLogVM: BakeLogViewModel) {
        guard let baseline = coachingBaselineSnapshot else { return }
        recipeVM.restoreActiveRecipeIdentity(
            name: coachingBaselineRecipeName,
            activeID: coachingBaselineRecipeID,
            snapshot: baseline
        )
        for idx in coachingMessages.indices {
            coachingMessages[idx].appliedRecipeProposalIDs.removeAll()
            coachingMessages[idx].appliedProcessProposalIDs.removeAll()
        }
        coachingLastStepUndoSnapshot = nil
        coachingLastAppliedDescription = nil
        lastAppliedCoachingAction = nil
        persistActiveCoachingRecord(to: bakeLogVM)
    }

    /// Computes crisp, human-readable summary lines describing all staged recipe & process adjustments
    /// relative to the pre-coaching baseline.
    public func stagedCoachingSummaryLines(recipeVM: RecipeViewModel) -> [String] {
        guard let baseSnap = coachingBaselineSnapshot else { return [] }
        let baseInput = Self.makeInput(from: baseSnap)
        let baseSolved = BakerMathSolver.solve(baseInput)
        let baseLoaves: Int? = {
            let t = baseSnap.loafCountText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let n = Int(t), n > 0 else { return nil }
            return n
        }()

        let oldDiff = BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: coachingBaselineRecipeName,
            bakerNotes: baseSnap.bakerNotes,
            loafCount: baseLoaves,
            input: baseInput,
            solved: baseSolved,
            context: baseSnap.bakingContext
        )
        let newDiff = makeDiffSnapshot(from: recipeVM)
        guard let rawDiff = BakerChatPromptBuilder.buildRecipeDiff(from: oldDiff, to: newDiff) else {
            return []
        }

        var lines: [String] = []
        let rawLines = rawDiff.components(separatedBy: .newlines)
        var skipNotesBody = false
        for line in rawLines {
            if line.hasPrefix("- Baker's Notes updated:") {
                lines.append("Updated Baker's Process / Notes")
                skipNotesBody = true
                continue
            }
            if skipNotesBody {
                if line.hasPrefix("- ") {
                    skipNotesBody = false
                } else {
                    continue
                }
            }
            if line.hasPrefix("- ") {
                lines.append(String(line.dropFirst(2)))
            }
        }
        return lines
    }

    public func hasStagedCoachingChanges(recipeVM: RecipeViewModel) -> Bool {
        !stagedCoachingSummaryLines(recipeVM: recipeVM).isEmpty
    }

    /// Commits staged coaching adjustments directly into the tied saved recipe in-place and records the
    /// agreed Next-Bake Action Plan on the `BakeLogEntry` (plus persistent AI memory when enabled).
    public func commitCoachingToExistingRecipe(
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        let summaryLines = stagedCoachingSummaryLines(recipeVM: recipeVM)
        guard !summaryLines.isEmpty else { return }

        let savedOk: Bool
        if recipeVM.activeSavedRecipe != nil {
            savedOk = recipeVM.updateActiveSavedRecipe()
        } else {
            let fallbackName = recipeVM.recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
            savedOk = recipeVM.saveCurrentRecipe(name: fallbackName.isEmpty ? "Coached Bread Formula" : fallbackName)
        }
        guard savedOk, let saved = recipeVM.activeSavedRecipe else { return }

        let outcome = CoachingCommitOutcome(
            kind: .updatedRecipeInPlace,
            targetRecipeID: saved.id,
            targetRecipeName: saved.name,
            summaryLines: summaryLines
        )
        finalizeCoachingCommit(
            outcome: outcome,
            recipeVM: recipeVM,
            bakeLogVM: bakeLogVM
        )
    }

    /// Opens BakerCalc's native `SaveRecipeSheet` pre-filled with a clean iteration name so the baker can
    /// save the agreed coaching tweaks as a new recipe version while preserving the previous version untouched.
    public func beginSaveCoachingAsNewIteration(
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        guard hasStagedCoachingChanges(recipeVM: recipeVM) else { return }
        isPendingCoachingIterationSave = true

        let baseName = recipeVM.recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextNum: Int = {
            if let logID = activeCoachingLogID,
               let log = bakeLogVM.logs.first(where: { $0.id == logID }) {
                return log.bakeNumber + 1
            }
            return 2
        }()
        recipeVM.saveSheetDraftName = baseName.isEmpty
            ? "Coached Formula (Bake #\(nextNum))"
            : "\(baseName) (Bake #\(nextNum))"
        recipeVM.saveSheetDraftSubtitle = ""
        recipeVM.recipeStoreError = nil
        recipeVM.isSaveRecipeSheetPresented = true
    }

    public func completePendingCoachingIterationSave(
        savedRecipe: RecipePreset,
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        guard isPendingCoachingIterationSave else { return }
        isPendingCoachingIterationSave = false

        var summaryLines = stagedCoachingSummaryLines(recipeVM: recipeVM)
        if summaryLines.isEmpty {
            summaryLines = ["Saved new iteration \"\(savedRecipe.name)\" (\(savedRecipe.subtitle))"]
        }
        let outcome = CoachingCommitOutcome(
            kind: .savedNewIteration,
            targetRecipeID: savedRecipe.id,
            targetRecipeName: savedRecipe.name,
            summaryLines: summaryLines
        )
        finalizeCoachingCommit(
            outcome: outcome,
            recipeVM: recipeVM,
            bakeLogVM: bakeLogVM
        )
    }

    public func cancelPendingCoachingIterationSave() {
        isPendingCoachingIterationSave = false
    }

    // MARK: - Private Coaching Helpers

    private func finalizeCoachingCommit(
        outcome: CoachingCommitOutcome,
        recipeVM: RecipeViewModel,
        bakeLogVM: BakeLogViewModel
    ) {
        captureCoachingBaseline(from: recipeVM)
        coachingLastStepUndoSnapshot = nil
        coachingLastAppliedDescription = nil
        lastAppliedCoachingAction = nil
        coachingCommitConfirmation = "Saved Next-Bake Plan (\(outcome.badgeLabel))"

        if let logID = activeCoachingLogID {
            persistActiveCoachingRecord(to: bakeLogVM, overridingCommitOutcome: outcome)

            // Also record a durable recipe-linked learning in Persistent AI Memory when enabled
            if isMemoryEnabled, let log = bakeLogVM.logs.first(where: { $0.id == logID }) {
                let evalNote = log.evaluation.conciseTagSummary.isEmpty ? "" : " (\(log.evaluation.conciseTagSummary))"
                let memoryItem = AgentMemoryItem(
                    category: .recipeLearning,
                    title: "\(outcome.targetRecipeName) — \(log.displayTitle) Coaching Tweaks",
                    content: "After \(log.displayTitle)\(evalNote), agreed next-bake adjustments: \(outcome.summaryLines.joined(separator: "; ")).",
                    tags: ["bake-coaching", "next-bake-plan", "style:\(log.recipeSnapshot.breadStyle.rawValue)"],
                    linkedRecipeIDs: Array(Set([log.recipeID, outcome.targetRecipeID])),
                    linkedFlourIDs: recipeVM.bakingContext.flourBlend.map(\.flourID),
                    importance: 4,
                    confidence: 0.95,
                    source: .bakeOutcome
                )
                saveMemoryFromUI(memoryItem)
            }
        }
    }

    private func captureCoachingBaseline(from recipeVM: RecipeViewModel) {
        coachingBaselineSnapshot = recipeVM.takeSnapshot()
        coachingBaselineRecipeName = recipeVM.recipeName
        coachingBaselineRecipeID = recipeVM.activeRecipeID
    }

    private func makeDiffSnapshot(from recipeVM: RecipeViewModel) -> BakerChatPromptBuilder.RecipeStateDiffSnapshot {
        BakerChatPromptBuilder.RecipeStateDiffSnapshot(
            recipeName: recipeVM.recipeName,
            bakerNotes: recipeVM.bakerNotes,
            loafCount: recipeVM.loafCount,
            input: recipeVM.currentInput,
            solved: recipeVM.solved,
            context: recipeVM.bakingContext
        )
    }

    private static func makeInput(from snap: RecipeViewModel.FormulaSnapshot) -> RecipeInput {
        RecipeInput(
            inputBasis: snap.inputBasis,
            flourGrams: RecipeViewModel.parseNumber(snap.flourGramsText),
            waterGrams: RecipeViewModel.parseNumber(snap.waterGramsText),
            waterPercent: RecipeViewModel.parseNumber(snap.waterPercentText),
            yeastGrams: RecipeViewModel.parseNumber(snap.yeastGramsText),
            yeastPercent: RecipeViewModel.parseNumber(snap.yeastPercentText),
            yeastType: snap.yeastType,
            levainGrams: snap.prefermentType == .straightDough ? nil : RecipeViewModel.parseNumber(snap.levainGramsText),
            levainPercent: snap.prefermentType == .straightDough ? nil : RecipeViewModel.parseNumber(snap.levainPercentText),
            levainHydration: RecipeViewModel.parseNumber(snap.levainHydrationText) ?? snap.prefermentType.defaultHydration,
            saltGrams: RecipeViewModel.parseNumber(snap.saltGramsText),
            saltPercent: RecipeViewModel.parseNumber(snap.saltPercentText),
            targetDoughWeight: RecipeViewModel.parseNumber(snap.targetDoughWeightText),
            breadStyle: snap.breadStyle,
            prefermentType: snap.prefermentType,
            prefermentYeastPercent: RecipeViewModel.parseNumber(snap.prefermentYeastPercentText),
            fatGrams: RecipeViewModel.parseNumber(snap.fatGramsText),
            fatPercent: RecipeViewModel.parseNumber(snap.fatPercentText),
            fatKind: snap.fatKind,
            sweetenerGrams: RecipeViewModel.parseNumber(snap.sweetenerGramsText),
            sweetenerPercent: RecipeViewModel.parseNumber(snap.sweetenerPercentText),
            sweetenerKind: snap.sweetenerKind,
            eggGrams: RecipeViewModel.parseNumber(snap.eggGramsText),
            eggPercent: RecipeViewModel.parseNumber(snap.eggPercentText),
            eggKind: snap.eggKind,
            dairyGrams: RecipeViewModel.parseNumber(snap.dairyGramsText),
            dairyPercent: RecipeViewModel.parseNumber(snap.dairyPercentText),
            dairyKind: snap.dairyKind,
            scaldOrSoaker: snap.scaldOrSoaker,
            inclusions: snap.inclusions,
            finishingItems: snap.finishingItems,
            geometrySpec: snap.geometrySpec
        )
    }

    private func hydrateCoachingState(from record: BakeCoachingRecord) {
        coachingInteractionId = record.lastInteractionId
        lastCoachingModel = record.lastModelUsed
        coachingMessages = record.turns.map { turn in
            BakerChatMessage(
                id: turn.id,
                role: turn.role == .user ? .user : .assistant,
                model: turn.model,
                rawText: turn.text,
                displayText: turn.text,
                thoughtSummary: turn.thoughtSummary,
                proposals: turn.proposals,
                appliedRecipeProposalIDs: Set(turn.appliedRecipeProposalIDs),
                appliedProcessProposalIDs: Set(turn.appliedProcessProposalIDs)
            )
        }
        coachingQuickReplies = record.turns.last(where: { $0.role == .assistant })?.suggestedReplies ?? []
        let totalChars = record.turns.reduce(0) { $0 + $1.text.count }
        estimatedCoachingHistoryTokens = max(1_200, totalChars / 4)
    }

    private func persistActiveCoachingRecord(
        to bakeLogVM: BakeLogViewModel,
        overridingCommitOutcome: CoachingCommitOutcome? = nil
    ) {
        guard let logID = activeCoachingLogID else { return }
        let existingOutcome = bakeLogVM.logs.first(where: { $0.id == logID })?.coaching?.commitOutcome

        let nonEmptyMessages = coachingMessages.filter {
            !$0.isStreaming && !$0.displayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let lastAssistantID = nonEmptyMessages.last(where: { $0.role == .assistant })?.id

        var agreed: [BakerConsultantProposal] = []
        let turns: [CoachingTranscriptTurn] = nonEmptyMessages.map { msg in
            for p in msg.proposals where msg.isProposalRecipeApplied(p) || msg.isProposalProcessApplied(p) {
                if !agreed.contains(where: { $0.id == p.id }) {
                    agreed.append(p)
                }
            }
            return CoachingTranscriptTurn(
                id: msg.id,
                role: msg.role == .user ? .user : .assistant,
                text: msg.displayText,
                thoughtSummary: msg.thoughtSummary,
                proposals: msg.proposals,
                suggestedReplies: (msg.id == lastAssistantID) ? coachingQuickReplies : [],
                appliedRecipeProposalIDs: Array(msg.appliedRecipeProposalIDs).sorted(),
                appliedProcessProposalIDs: Array(msg.appliedProcessProposalIDs).sorted(),
                model: msg.model
            )
        }

        let record = BakeCoachingRecord(
            lastInteractionId: coachingInteractionId,
            lastModelUsed: lastCoachingModel,
            turns: turns,
            agreedProposals: agreed,
            commitOutcome: overridingCommitOutcome ?? existingOutcome,
            updatedAt: Date()
        )
        bakeLogVM.saveCoachingRecord(record, forLogID: logID)
    }
}
