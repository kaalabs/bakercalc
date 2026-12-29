import SwiftUI
import BakerCalcCore

private extension Color {
    static let auditAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let auditWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let auditTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let auditCardSurface = Color(nsColor: .controlBackgroundColor)
    static let auditBorder = Color(nsColor: .separatorColor)
}

/// Native macOS Inspector panel for AI Recipe Check, Baker Consultant Chat, and Multimodal Bake Coach.
struct AIRecipeAuditView: View {
    @Bindable var recipeVM: RecipeViewModel
    @Bindable var auditVM: RecipeAuditViewModel
    @Bindable var bakeLogVM: BakeLogViewModel
    @FocusState private var isFollowUpFocused: Bool

    private var quickFollowUps: [String] {
        BreadStyleAIProfileRegistry.profile(for: recipeVM.breadStyle).auditQuickFollowUps
    }

    var body: some View {
        let solved = recipeVM.solved
        let isStale = auditVM.isFormulaModifiedSinceAudit(recipeVM: recipeVM)
        let approvalItems = auditVM.approvalItems(for: recipeVM)
        let showsInlineApprovalUndo = auditVM.hasActiveAuditUndoContext && auditVM.result != nil && !approvalItems.isEmpty

        VStack(spacing: 0) {
            headerBar
            modeTabBar
            Divider()

            if auditVM.activeTab == .chat {
                BakerConsultantChatView(recipeVM: recipeVM, auditVM: auditVM)
            } else if auditVM.activeTab == .coach {
                BakeCoachingView(recipeVM: recipeVM, auditVM: auditVM, bakeLogVM: bakeLogVM)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !auditVM.hasAPIKey {
                            missingKeyBanner
                        }

                        if let appliedText = auditVM.lastAppliedDescription, !showsInlineApprovalUndo {
                            undoAppliedBanner(appliedText)
                        }

                        RecipeMetadataCard(
                            viewModel: recipeVM,
                            isExpanded: $auditVM.isContextExpanded,
                            includeSpecificQuestion: true
                        )

                        preFlightReadinessBar

                        runActionBar(solved: solved, isStale: isStale)

                        if auditVM.isRunningAudit {
                            liveProgressCard
                        }

                        if case .failed(let message) = auditVM.phase {
                            errorBanner(message: message)
                        }

                        if let auditResult = auditVM.result {
                            verdictCard(report: auditResult.report)

                            if !auditResult.report.benchmarks.isEmpty {
                                benchmarksCard(benchmarks: auditResult.report.benchmarks)
                            }

                            if !auditResult.report.sortedRecommendations.isEmpty {
                                conclusionsSection(recommendations: auditResult.report.sortedRecommendations)
                            }

                            if !approvalItems.isEmpty {
                                modificationApprovalCard(items: approvalItems)
                            }

                            metadataFooter(auditResult: auditResult)

                            followUpSection
                        } else if !auditVM.isRunningAudit && auditVM.phase == .idle {
                            emptyStateCard
                        }
                    }
                    .padding(16)
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .sheet(isPresented: $auditVM.isSettingsSheetPresented) {
            AISettingsView(auditViewModel: auditVM) {
                auditVM.isSettingsSheetPresented = false
            }
        }
        .sheet(isPresented: $auditVM.isMemorySheetPresented) {
            AgentMemoryView(auditVM: auditVM)
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        let headerIcon: String = {
            switch auditVM.activeTab {
            case .chat: return "bubble.left.and.bubble.right.fill"
            case .coach: return "list.clipboard.fill"
            case .audit: return "sparkles"
            }
        }()
        let headerTitle: String = {
            switch auditVM.activeTab {
            case .chat: return "AI Baker Consultant"
            case .coach: return "AI Bake Coach"
            case .audit: return "AI Recipe Check"
            }
        }()

        return HStack(spacing: 8) {
            Image(systemName: headerIcon)
                .foregroundStyle(Color.auditAmber)
                .font(.headline)

            Text(headerTitle)
                .font(.headline)
                .lineLimit(1)

            Spacer()

            if auditVM.activeTab == .chat {
                newChatHeaderControl
            } else if auditVM.activeTab == .coach, !auditVM.coachingMessages.isEmpty {
                Button {
                    auditVM.restartActiveCoaching(recipeVM: recipeVM, bakeLogVM: bakeLogVM)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("Re-analyze")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .disabled(auditVM.isSendingCoaching)
                .help("Re-run fresh AI diagnosis after editing your bake log or photos")
            } else if auditVM.activeTab == .audit,
                      let traj = auditVM.currentTrajectory(for: recipeVM),
                      traj.hasPriorCheckpoints {
                Menu {
                    Button {
                        auditVM.runFreshBaselineAudit(for: recipeVM, bakeLogs: bakeLogVM.logs)
                    } label: {
                        Label("Run Fresh Unanchored Check", systemImage: "sparkles")
                    }
                    .disabled(recipeVM.solved.status != .solved || auditVM.isRunningAudit)

                    Button(role: .destructive) {
                        auditVM.resetAuditBaseline(for: recipeVM)
                    } label: {
                        Label("Reset Convergence Baseline", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(auditVM.isRunningAudit)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.auditTeal)
                        Text("Check #\(traj.completedRunCount)")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.auditTeal.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Anti-ping-pong convergence tracking active — click to reset baseline or run an unanchored check")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var newChatHeaderControl: some View {
        HStack(spacing: 0) {
            Button {
                auditVM.clearChat()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .semibold))
                    Text("New Chat")
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Clear chat & start a fresh conversation (⇧⌘N)")

            Divider()
                .frame(height: 14)

            Button {
                auditVM.openNewChatOptions()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose which previous context to discard for the new chat")
            .popover(isPresented: $auditVM.isNewChatOptionsPresented, arrowEdge: .bottom) {
                newChatOptionsPopover
            }
        }
        .foregroundStyle(auditVM.chatMessages.isEmpty && !auditVM.hasActiveChatContextExclusions ? Color.secondary : Color.primary)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
    }

    private var newChatOptionsPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Start New Chat")
                    .font(.headline)
                Text("Clears the current transcript and disconnects the previous AI conversation thread.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.auditTeal)
                    .font(.caption)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Previous chat messages & AI thread")
                        .font(.caption.weight(.medium))
                    Text("Always discarded on New Chat")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.auditTeal.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

            Divider()

            VStack(alignment: .leading, spacing: 9) {
                Text("ALSO DISCARD SPECIFIC CONTEXT")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                Toggle(isOn: $auditVM.newChatDiscardAuditDraft) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Previous Recipe Check report")
                            .font(.caption.weight(.medium))
                        Text(
                            auditVM.result != nil
                                ? "Excludes the latest AI audit summary from chat context"
                                : "No completed Recipe Check yet (will also skip future audit summary)"
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: $auditVM.newChatDiscardRecipeDraft) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Current active recipe on screen")
                            .font(.caption.weight(.medium))
                        Text("Starts a general baking/database chat without attaching the open formula")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: $auditVM.newChatDiscardMemoryDraft) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Persistent AI memory (this chat only)")
                            .font(.caption.weight(.medium))
                        Text("Ignores your \(auditVM.activeMemoryCount) saved memor\(auditVM.activeMemoryCount == 1 ? "y" : "ies") for this chat without deleting them")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)
            }

            Divider()

            HStack(spacing: 8) {
                Button("Discard All") {
                    auditVM.startNewChat(
                        discardAuditContext: true,
                        discardActiveRecipe: true,
                        discardMemoryForSession: true
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Start a completely blank-slate chat with no recipe, audit, or memory context")

                Spacer()

                Button("Start New Chat") {
                    auditVM.startNewChat(
                        discardAuditContext: auditVM.newChatDiscardAuditDraft,
                        discardActiveRecipe: auditVM.newChatDiscardRecipeDraft,
                        discardMemoryForSession: auditVM.newChatDiscardMemoryDraft
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.auditAmber)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 316)
    }

    private var modeTabBar: some View {
        HStack(spacing: 6) {
            ForEach(AIInspectorTab.allCases) { tab in
                let isSelected = (auditVM.activeTab == tab)
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        auditVM.activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tabIcon(for: tab))
                            .font(.caption2)
                        Text(tab.rawValue)
                            .font(.caption.weight(isSelected ? .semibold : .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        isSelected ? Color.auditAmber.opacity(0.16) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .foregroundStyle(isSelected ? Color.auditAmber : .secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func tabIcon(for tab: AIInspectorTab) -> String {
        switch tab {
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .coach: return "list.clipboard.fill"
        case .audit: return "sparkles"
        }
    }

    // MARK: - Banners

    private var missingKeyBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.radiowaves.forward.fill")
                .foregroundStyle(Color.auditAmber)
                .font(.body)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("Connect Your Gemini API Key")
                    .font(.subheadline.weight(.semibold))
                Text("Add your key once in macOS Keychain (or set GEMINI_API_KEY) to audit formulas with Gemini 4.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button("Configure") {
                auditVM.isSettingsSheetPresented = true
            }
            .buttonStyle(.borderedProminent)
            .tint(.auditAmber)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.auditAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditAmber.opacity(0.35), lineWidth: 1))
    }

    private func undoAppliedBanner(_ description: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.auditTeal)
            Text(description)
                .font(.caption.weight(.medium))
                .lineLimit(2)
            Spacer()
            Button("Undo") {
                auditVM.undoLastAppliedChange(on: recipeVM)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(10)
        .background(Color.auditTeal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.auditTeal.opacity(0.35), lineWidth: 1))
    }

    private func errorBanner(message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI Check Failed")
                        .font(.subheadline.weight(.semibold))
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Button("Retry") {
                    auditVM.runAudit(for: recipeVM, bakeLogs: bakeLogVM.logs)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if message.localizedCaseInsensitiveContains("key") || message.localizedCaseInsensitiveContains("unauthorized") {
                    Button("API Settings") {
                        auditVM.isSettingsSheetPresented = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.auditAmber)
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.30), lineWidth: 1))
    }

    // MARK: - Quiet Pre-Flight Temperature Pill

    @ViewBuilder
    private var preFlightReadinessBar: some View {
        if !recipeVM.bakingContext.hasCoreTemperatures {
            HStack(spacing: 7) {
                Image(systemName: "thermometer.medium")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Room & fridge °C unset — standard bench temps assumed")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if !auditVM.isContextExpanded {
                    Button("Set") {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            auditVM.isContextExpanded = true
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Run / Cancel CTA

    private func runActionBar(solved: SolvedRecipe, isStale: Bool) -> some View {
        let isDifferentRecipe = auditVM.isDifferentRecipeSinceAudit(recipeVM: recipeVM)
        let onlyAppliedAIChanges = auditVM.hasOnlyAppliedAIChangesSinceAudit(recipeVM: recipeVM)
        let ctaTitle: String = {
            if auditVM.result == nil || isDifferentRecipe {
                return "Run AI Recipe Check"
            }
            if onlyAppliedAIChanges {
                return "Verify Applied Tweaks"
            }
            if isStale {
                return "Re-run Check (Formula Updated)"
            }
            return "Re-run AI Check"
        }()
        let ctaIcon = onlyAppliedAIChanges ? "checkmark.shield.fill" : "sparkles"

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if auditVM.isRunningAudit {
                    Button(role: .destructive) {
                        auditVM.cancelAudit()
                    } label: {
                        Label("Cancel Check", systemImage: "stop.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button {
                        auditVM.runAudit(for: recipeVM, bakeLogs: bakeLogVM.logs)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: ctaIcon)
                            Text(ctaTitle)
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(onlyAppliedAIChanges ? .auditTeal : .auditAmber)
                    .controlSize(.large)
                    .disabled(solved.status != .solved)
                }
            }

            if let traj = auditVM.currentTrajectory(for: recipeVM), traj.hasPriorCheckpoints {
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.auditTeal)
                    let persistedSuffix = AuditTrajectoryStore.isPersistedScope(traj.scopeKey) ? " · saved" : ""
                    let guardSuffix: String = {
                        guard !isDifferentRecipe,
                              let outcome = auditVM.result?.convergenceOutcome,
                              !outcome.suppressedRecommendationTitles.isEmpty else {
                            return ""
                        }
                        let c = outcome.suppressedRecommendationTitles.count
                        return " · filtered \(c) micro/cyclic tweak\(c == 1 ? "" : "s")"
                    }()
                    Text("Convergence guard · #\(traj.completedRunCount)\(persistedSuffix)\(guardSuffix)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") {
                        auditVM.resetAuditBaseline(for: recipeVM)
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                    .disabled(auditVM.isRunningAudit)
                }
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Live Progress

    private var liveProgressCard: some View {
        let stageIndex: Int = {
            if auditVM.phase == .generatingReport { return 2 }
            return auditVM.hasReceivedThoughtSignal ? 1 : 0
        }()

        let stageHeadline: String = {
            if !auditVM.liveAuditStageText.isEmpty && (stageIndex == 0 || auditVM.liveAuditStageText.contains("Python") || auditVM.liveAuditStageText.contains("Decision") || auditVM.liveAuditStageText.contains("Refining")) {
                return auditVM.liveAuditStageText
            }
            let auditModel = ModelRoutingPlan.recipeAudit(mode: auditVM.routingMode).model
            switch stageIndex {
            case 0: return "Sending formula to \(auditModel.displayName)…"
            case 1: return "Evaluating kinetics, rheology & benchmarks…"
            default: return "Synthesizing conclusions…"
            }
        }()

        let percentText = "\(Int((auditVM.auditProgress * 100).rounded()))%"
        let elapsedText = String(format: "%.1fs", auditVM.auditElapsedSeconds)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(stageHeadline)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(percentText) · \(elapsedText)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color.auditAmber)
            }

            ProgressView(value: auditVM.auditProgress, total: 1.0)
                .progressViewStyle(.linear)
                .tint(.auditAmber)
                .animation(.easeOut(duration: 0.2), value: auditVM.auditProgress)
        }
        .padding(12)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditAmber.opacity(0.4), lineWidth: 1))
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal")
                .font(.subheadline)
                .foregroundStyle(Color.auditAmber)
                .padding(.top, 1)
            Text("Run a check for an authoritative viability call, benchmark flags, dense technical conclusions, and a final modification sign-off.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.auditCardSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditBorder.opacity(0.5), lineWidth: 1))
    }

    // MARK: - 1. Authoritative Verdict Card

    private func verdictCard(report: RecipeAuditReport) -> some View {
        let v = report.verdict
        let ratingColor = color(for: v.viability)
        let isConverged = report.sortedRecommendations.isEmpty
        let riskText = v.biggestRisk.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldShowRisk = !riskText.isEmpty && riskText.lowercased() != "none" && v.viability != .optimal

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Label(v.viability.displayLabel, systemImage: icon(for: v.viability))
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(ratingColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(ratingColor)

                if !v.mathChecksOut {
                    Label("Math Mismatch", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.14), in: Capsule())
                        .foregroundStyle(.red)
                }

                Spacer()

                if isConverged {
                    Button {
                        bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
                    } label: {
                        Label("Log Bake", systemImage: "list.clipboard")
                            .font(.caption2.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("Formula is bench-ready — record actual bench results in Baker's Log")
                }
            }

            Text(v.summary)
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if shouldShowRisk {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.orange)
                    Text("Watch:")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                    Text(riskText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(ratingColor.opacity(0.42), lineWidth: 1.2))
    }

    // MARK: - 2. Compact Benchmark Status Strip

    private func benchmarksCard(benchmarks: [BenchmarkComparison]) -> some View {
        let flagged = benchmarks
            .filter { $0.status != .onTarget }
            .sorted { ($0.status == .outlier ? 0 : 1) < ($1.status == .outlier ? 0 : 1) }
        let onTarget = benchmarks.filter { $0.status == .onTarget }

        return VStack(alignment: .leading, spacing: 8) {
            if !flagged.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(flagged) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Circle()
                                .fill(color(for: row.status))
                                .frame(width: 7, height: 7)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 1) {
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(row.metric)
                                        .font(.caption.weight(.semibold))
                                    Text(row.submittedValue)
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(color(for: row.status))
                                    Text("vs \(row.benchmarkRange)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                }

                                let trimmedNote = row.note.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmedNote.isEmpty {
                                    Text(trimmedNote)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .help("\(row.metric): \(row.submittedValue) · Target \(row.benchmarkRange) (\(row.referenceSource))")
                    }
                }
            }

            if !flagged.isEmpty && !onTarget.isEmpty {
                Divider().opacity(0.45)
            }

            if !onTarget.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(onTarget) { row in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 5.5, height: 5.5)
                            Text(row.metric)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(row.submittedValue)
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(Color.secondary.opacity(0.08), in: Capsule())
                        .help("\(row.metric): \(row.submittedValue) · Target \(row.benchmarkRange) (\(row.referenceSource))")
                    }
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditBorder.opacity(0.55), lineWidth: 1))
    }

    // MARK: - 3. Dense Conclusions (Pure Diagnosis — No Inline Apply Buttons)

    private func conclusionsSection(recommendations: [AuditRecommendation]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("CONCLUSIONS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(recommendations.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(recommendations.enumerated()), id: \.element.id) { index, rec in
                    conclusionRow(rec)

                    if index < recommendations.count - 1 {
                        Divider().opacity(0.45)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
    }

    private func conclusionRow(_ rec: AuditRecommendation) -> some View {
        let priorityColor = color(for: rec.priority)
        let why = rec.whyItMatters.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = rec.actionableAlternative.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(shortBadge(for: rec.priority))
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(priorityColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(priorityColor)

                Text(rec.title)
                    .font(.caption.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            if !why.isEmpty || !action.isEmpty {
                Text(denseConclusionDetail(why: why, action: action))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private func denseConclusionDetail(why: String, action: String) -> AttributedString {
        var result = AttributedString()
        if !why.isEmpty {
            var whyPart = AttributedString(why)
            whyPart.foregroundColor = .secondary
            result.append(whyPart)
        }
        if !why.isEmpty && !action.isEmpty {
            var sep = AttributedString(" ")
            sep.foregroundColor = .secondary
            result.append(sep)
        }
        if !action.isEmpty {
            var actionPart = AttributedString(action)
            actionPart.foregroundColor = .primary
            result.append(actionPart)
        }
        return result
    }

    // MARK: - 4. Final Step: Unified Modification Approval Card

    @ViewBuilder
    private func modificationApprovalCard(items: [AuditApprovalItem]) -> some View {
        let pendingItems = items.filter { !$0.isApplied }
        let selectedPendingCount = pendingItems.filter { auditVM.isApprovalItemSelected($0.id) }.count

        if pendingItems.isEmpty {
            // All proposed modifications have been approved and applied
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.auditTeal)
                Text(auditVM.lastAppliedDescription ?? "Modifications approved & applied")
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                Spacer()
                if auditVM.lastUndoSnapshot != nil {
                    Button("Undo") {
                        auditVM.undoLastAppliedChange(on: recipeVM)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(11)
            .background(Color.auditTeal.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditTeal.opacity(0.35), lineWidth: 1))
        } else if auditVM.isApprovalDismissed {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(pendingItems.count) proposed modification\(pendingItems.count == 1 ? "" : "s") skipped")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Review") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        auditVM.restoreDismissedModifications()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Label("APPROVE MODIFICATIONS", systemImage: "checklist.checked")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.auditAmber.opacity(0.16), in: Capsule())
                        .foregroundStyle(Color.auditAmber)

                    Spacer()

                    if auditVM.hasActiveAuditUndoContext {
                        Button("Undo Last") {
                            auditVM.undoLastAppliedChange(on: recipeVM)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    } else {
                        Text("\(selectedPendingCount)/\(pendingItems.count) selected")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { item in
                        approvalItemRow(item)
                    }
                }

                HStack(spacing: 8) {
                    let approveTitle = selectedPendingCount == pendingItems.count && pendingItems.count > 1
                        ? "Approve All (\(selectedPendingCount))"
                        : (selectedPendingCount > 0 ? "Approve Selected (\(selectedPendingCount))" : "Approve Selected")

                    Button {
                        auditVM.approveSelectedModifications(to: recipeVM)
                    } label: {
                        Label(approveTitle, systemImage: "checkmark")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.auditAmber)
                    .controlSize(.small)
                    .disabled(selectedPendingCount == 0)

                    Button("Dismiss") {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            auditVM.dismissModifications()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.auditAmber.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.auditAmber.opacity(0.45), lineWidth: 1.2))
        }
    }

    @ViewBuilder
    private func approvalItemRow(_ item: AuditApprovalItem) -> some View {
        let isSelected = auditVM.isApprovalItemSelected(item.id)

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    if !item.isApplied {
                        auditVM.toggleApprovalItem(item.id)
                    }
                } label: {
                    Image(systemName: item.isApplied
                          ? "checkmark.circle.fill"
                          : (isSelected ? "checkmark.square.fill" : "square"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(
                            item.isApplied
                                ? Color.auditTeal
                                : (isSelected ? Color.auditAmber : Color.secondary.opacity(0.6))
                        )
                        .padding(.top, 1)
                }
                .buttonStyle(.plain)
                .disabled(item.isApplied)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(item.isApplied ? .secondary : .primary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 4)

                        if case .process = item.kind {
                            Button(auditVM.isApprovalNotesPreviewExpanded ? "Hide steps" : "Preview steps") {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    auditVM.isApprovalNotesPreviewExpanded.toggle()
                                }
                            }
                            .buttonStyle(.link)
                            .font(.caption2)
                        }
                    }

                    ForEach(item.diffs) { diff in
                        HStack(spacing: 5) {
                            Text(diff.label)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 6)
                            if let before = diff.before, !before.isEmpty, before != diff.after {
                                Text(before)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .strikethrough()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(Color.auditAmber)
                            }
                            Text(diff.after)
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(item.isApplied ? .secondary : .primary)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !item.isApplied {
                    auditVM.toggleApprovalItem(item.id)
                }
            }

            if case .process(let formattedNotes, let steps) = item.kind,
               auditVM.isApprovalNotesPreviewExpanded {
                notesPreviewBox(steps: steps, formattedNotes: formattedNotes)
                    .padding(.leading, 21)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    item.isApplied
                        ? Color.auditTeal.opacity(0.35)
                        : (isSelected ? Color.auditAmber.opacity(0.35) : Color.auditBorder.opacity(0.5)),
                    lineWidth: 1
                )
        )
    }

    @ViewBuilder
    private func notesPreviewBox(steps: [BakingProcessStep]?, formattedNotes: String) -> some View {
        if let steps, !steps.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(index + 1).")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(Color.auditAmber)
                            .frame(width: 16, alignment: .leading)

                        VStack(alignment: .leading, spacing: 1) {
                            if !step.phase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(step.phase.uppercased())
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(Color.auditTeal)
                            }
                            Text(step.instruction)
                                .font(.caption2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    if index < steps.count - 1 {
                        Divider().opacity(0.4)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
        } else {
            Text(formattedNotes)
                .font(.caption2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    // MARK: - Metadata Footer & Thinking Summary

    private func metadataFooter(auditResult: RecipeAuditResult) -> some View {
        let modelSummary = auditResult.modelTrace.compactSummary.isEmpty
            ? auditResult.model.displayName
            : auditResult.modelTrace.compactSummary

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(modelSummary)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .help(auditResult.modelTrace.detailedBreakdown)

                if auditResult.wasRefinedForConsistency {
                    Text("Verified")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.auditTeal.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.auditTeal)
                }

                if let usage = auditResult.usage {
                    let costSuffix = auditResult.modelTrace.estimatedCostUSD.map {
                        " · \(AuditUsageStats.formatCostUSD($0))"
                    } ?? ""
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(usage.compactSummary)\(costSuffix)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("\(usage.detailedBreakdown)\n\(auditResult.modelTrace.detailedBreakdown)")
                }

                Text("·")
                    .foregroundStyle(.tertiary)
                Text(String(format: "%.1fs", auditResult.elapsedSeconds))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                Spacer()

                if auditResult.thoughtSummary != nil {
                    Button(auditVM.isThinkingExpanded ? "Hide Reasoning" : "Reasoning") {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            auditVM.isThinkingExpanded.toggle()
                        }
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }

                Button {
                    auditVM.copyReportMarkdown(recipeName: recipeVM.recipeName)
                    auditVM.copiedConfirmation = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.8))
                        auditVM.copiedConfirmation = false
                    }
                } label: {
                    Label(auditVM.copiedConfirmation ? "Copied" : "Copy MD", systemImage: auditVM.copiedConfirmation ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if auditVM.isThinkingExpanded, let thought = auditResult.thoughtSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Model Reasoning Summary", systemImage: "brain")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.auditTeal)
                    Text(LocalizedStringKey(thought))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
            }
        }
    }

    // MARK: - Stateful Follow-Up Questions

    private var followUpSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("FOLLOW-UP", systemImage: "bubble.left.and.bubble.right")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.3)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if auditVM.followUpMessages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickFollowUps, id: \.self) { suggestion in
                            Button(suggestion) {
                                auditVM.sendFollowUp(question: suggestion)
                            }
                            .buttonStyle(.plain)
                            .font(.caption2)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(Color.secondary.opacity(0.11), in: Capsule())
                            .foregroundStyle(.primary)
                            .disabled(auditVM.isSendingFollowUp)
                        }
                    }
                }
            }

            ForEach(auditVM.followUpMessages) { msg in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: msg.role == .user ? "person.fill" : "sparkles")
                            .font(.caption2)
                            .foregroundStyle(msg.role == .user ? .secondary : Color.auditAmber)
                        Text(msg.role == .user ? "You" : (msg.model?.displayName ?? ModelRoutingPlan.auditFollowUp(mode: auditVM.routingMode).model.displayName))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        if msg.isStreaming {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }

                    if msg.text.isEmpty && msg.isStreaming {
                        Text(msg.thoughtSummary.isEmpty ? "Thinking…" : "Reasoning…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .italic()
                    } else {
                        Text(LocalizedStringKey(msg.text))
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    msg.role == .user ? Color.secondary.opacity(0.08) : Color.auditCardSurface,
                    in: RoundedRectangle(cornerRadius: 9)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(msg.role == .user ? Color.clear : Color.auditBorder.opacity(0.6), lineWidth: 1)
                )
            }

            if let followUpError = auditVM.followUpError {
                Text(followUpError)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            let isFollowUpEmpty = auditVM.followUpInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    "Ask a concise follow-up…",
                    text: $auditVM.followUpInput,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .lineLimit(1...4)
                .focused($isFollowUpFocused)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .frame(minHeight: 34)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(
                            isFollowUpFocused ? Color.auditAmber : Color.primary.opacity(0.24),
                            lineWidth: isFollowUpFocused ? 2 : 1.5
                        )
                )
                .onSubmit {
                    auditVM.sendFollowUp()
                }
                .disabled(auditVM.isSendingFollowUp)

                if auditVM.isSendingFollowUp {
                    Button {
                        auditVM.cancelFollowUp()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("Stop")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 68, minHeight: 34)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        auditVM.sendFollowUp()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Send")
                                .font(.system(size: 12.5, weight: .semibold))
                            Image(systemName: "arrow.up")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(isFollowUpEmpty ? Color.secondary : Color.white)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 68, minHeight: 34)
                        .background(
                            isFollowUpEmpty ? Color.secondary.opacity(0.18) : Color.auditAmber,
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isFollowUpEmpty)
                }
            }
            .animation(.easeInOut(duration: 0.14), value: isFollowUpFocused)
        }
        .padding(11)
        .background(Color.auditCardSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditBorder.opacity(0.55), lineWidth: 1))
    }

    // MARK: - Style Helpers

    private func color(for rating: ViabilityRating) -> Color {
        switch rating {
        case .optimal: return .green
        case .viableWithTweaks: return .auditTeal
        case .needsAdjustment: return .orange
        case .highRisk: return .red
        }
    }

    private func icon(for rating: ViabilityRating) -> String {
        switch rating {
        case .optimal: return "checkmark.circle.fill"
        case .viableWithTweaks: return "slider.horizontal.3"
        case .needsAdjustment: return "exclamationmark.triangle.fill"
        case .highRisk: return "exclamationmark.octagon.fill"
        }
    }

    private func color(for status: BenchmarkStatus) -> Color {
        switch status {
        case .onTarget: return .green
        case .caution: return .orange
        case .outlier: return .red
        }
    }

    private func color(for priority: RecommendationPriority) -> Color {
        switch priority {
        case .high: return .red
        case .medium: return .auditAmber
        case .low: return .auditTeal
        }
    }

    private func shortBadge(for priority: RecommendationPriority) -> String {
        switch priority {
        case .high: return "HIGH"
        case .medium: return "MED"
        case .low: return "TUNE"
        }
    }
}
