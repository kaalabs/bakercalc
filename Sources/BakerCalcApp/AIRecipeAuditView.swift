import SwiftUI
import BakerCalcCore

private extension Color {
    static let auditAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let auditWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let auditTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let auditCardSurface = Color(nsColor: .controlBackgroundColor)
    static let auditBorder = Color(nsColor: .separatorColor)
}

/// Native macOS Inspector panel for AI Recipe Auditing, Optimization Suggestions,
/// One-Click Formula Adjustments, and Stateful Follow-Up Q&A powered by Gemini 4.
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
                    VStack(alignment: .leading, spacing: 14) {
                        if !auditVM.hasAPIKey {
                            missingKeyBanner
                        }

                        if let appliedText = auditVM.lastAppliedDescription {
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
                            benchmarksCard(benchmarks: auditResult.report.benchmarks)

                            if auditVM.canApplyCombinedFormulaAndNotes(for: recipeVM) {
                                synchronizedApplyBanner
                            }

                            if auditResult.report.sortedRecommendations.isEmpty {
                                convergedBenchReadyCard(report: auditResult.report)
                            } else {
                                recommendationsSection(recommendations: auditResult.report.sortedRecommendations)
                            }

                            if !auditResult.report.missingVariables.isEmpty {
                                missingVariablesCard(items: auditResult.report.missingVariables)
                            }

                            if let formattedNotes = auditResult.report.formattedRevisedBakersNotes {
                                revisedNotesCard(
                                    steps: auditResult.report.effectiveBakingSteps,
                                    formattedNotes: formattedNotes
                                )
                            }

                            metadataFooter(auditResult: auditResult)

                            discussInChatCallout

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

    private var discussInChatCallout: some View {
        HStack(spacing: 10) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.subheadline)
                .foregroundStyle(Color.auditAmber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Want tailored tweaks you can apply in one click?")
                    .font(.caption.weight(.semibold))
                Text("Switch to Baker Chat to ask specific questions and incorporate suggested formula or process changes directly.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Open Baker Chat") {
                withAnimation(.easeInOut(duration: 0.15)) {
                    auditVM.activeTab = .chat
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.auditAmber)
            .controlSize(.small)
        }
        .padding(11)
        .background(Color.auditAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditAmber.opacity(0.30), lineWidth: 1))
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

    // MARK: - Pre-Flight Context Readiness Bar

    @ViewBuilder
    private var preFlightReadinessBar: some View {
        let ctx = recipeVM.bakingContext
        let missing = ctx.missingCriticalFields

        if missing.isEmpty {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(Color.auditTeal)
                Text("High-precision audit ready · Room \(BakingContext.formatTemperatureDisplay(ctx.ambientTempC)) · Retard \(BakingContext.formatTemperatureDisplay(ctx.coldRetardTempC))")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.auditTeal)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.auditTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        } else {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: ctx.hasCoreTemperatures ? "info.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(ctx.hasCoreTemperatures ? Color.auditAmber : Color.orange)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(ctx.hasCoreTemperatures
                         ? "Optional details missing (\(ctx.envAndGoalsFilledCount)/\(BakingContext.envAndGoalsTotalCount) env & goals set)"
                         : "Missing key temperatures for accurate fermentation math")
                        .font(.caption2.weight(.semibold))
                    Text("Missing: \(missing.joined(separator: ", ")).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                if !auditVM.isContextExpanded {
                    Button("Set Now") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            auditVM.isContextExpanded = true
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(10)
            .background((ctx.hasCoreTemperatures ? Color.auditAmber : Color.orange).opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke((ctx.hasCoreTemperatures ? Color.auditAmber : Color.orange).opacity(0.30), lineWidth: 1)
            )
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
                return "Re-run AI Check (Recipe or Env Updated)"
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
                        return " · filtered \(c) ping-pong/micro tweak\(c == 1 ? "" : "s")"
                    }()
                    Text("Convergence guard · \(traj.completedRunCount) check\(traj.completedRunCount == 1 ? "" : "s") tracked\(persistedSuffix)\(guardSuffix)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset Baseline") {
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
            case 1: return "Auditing math, fermentation & benchmarks…"
            default: return "Formatting optimization report & baking phases…"
            }
        }()

        let percentText = "\(Int((auditVM.auditProgress * 100).rounded()))%"
        let elapsedText = String(format: "%.1fs", auditVM.auditElapsedSeconds)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 1) {
                    Text(stageHeadline)
                        .font(.subheadline.weight(.semibold))
                    Text("Checking baker's math, fermentation kinetics, thermal mass & benchmarks")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(percentText)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.auditAmber)
                    Text(elapsedText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            ProgressView(value: auditVM.auditProgress, total: 1.0)
                .progressViewStyle(.linear)
                .tint(.auditAmber)
                .animation(.easeOut(duration: 0.2), value: auditVM.auditProgress)

            HStack(spacing: 12) {
                progressStagePill(title: "Send", index: 0, activeIndex: stageIndex)
                progressStagePill(title: "Analyze", index: 1, activeIndex: stageIndex)
                progressStagePill(title: "Report", index: 2, activeIndex: stageIndex)
                Spacer()
            }
        }
        .padding(14)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditAmber.opacity(0.4), lineWidth: 1))
    }

    private func progressStagePill(title: String, index: Int, activeIndex: Int) -> some View {
        let isDone = index < activeIndex
        let isCurrent = index == activeIndex

        return HStack(spacing: 4) {
            if isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.auditTeal)
            } else {
                Circle()
                    .fill(isCurrent ? Color.auditAmber : Color.secondary.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
            Text(title)
                .font(.caption2.weight(isCurrent ? .semibold : .medium))
                .foregroundStyle(isDone ? Color.auditTeal : (isCurrent ? .primary : .secondary))
        }
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("WHAT THE AI CHECK ANALYZES")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach([
                ("function", "Baker's Math Verification", "Independently recalculates Total Flour, True/Mix Hydration, PFF %, and Salt %."),
                ("thermometer.medium", "Fermentation Kinetics & Thermal Mass", "Cross-checks inoculation against temps, bulk time, and loaf scale."),
                ("chart.bar.doc.horizontal", "Professional Benchmarks", "Compares against Tartine, Hamelman, SFBI & The Perfect Loaf."),
                ("wand.and.stars", "One-Click Formula Optimizations", "Actionable adjustments you can apply directly into BakerCalc or Baker's Notes.")
            ], id: \.1) { icon, title, desc in
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: icon)
                        .font(.caption)
                        .foregroundStyle(Color.auditAmber)
                        .frame(width: 16)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.caption.weight(.semibold))
                        Text(desc)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.auditCardSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditBorder.opacity(0.5), lineWidth: 1))
    }

    // MARK: - 1. Verdict Card

    private func verdictCard(report: RecipeAuditReport) -> some View {
        let v = report.verdict
        let ratingColor = color(for: v.viability)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(v.viability.displayLabel, systemImage: icon(for: v.viability))
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(ratingColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(ratingColor)

                Label(v.mathChecksOut ? "Math Verified" : "Math Issue", systemImage: v.mathChecksOut ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((v.mathChecksOut ? Color.auditTeal : Color.red).opacity(0.14), in: Capsule())
                    .foregroundStyle(v.mathChecksOut ? Color.auditTeal : Color.red)

                Spacer()
            }

            Text(v.summary)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            // Biggest Risk Highlight
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "flame.fill")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 1) {
                    Text("KEY RISK / OUTLIER")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                    Text(v.biggestRisk)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

            // Math Verification detail
            VStack(alignment: .leading, spacing: 2) {
                Text("INDEPENDENT MATH CHECK")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(v.mathVerificationNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(14)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(ratingColor.opacity(0.4), lineWidth: 1.2))
    }

    // MARK: - 2. Benchmark Comparison Table

    private func benchmarksCard(benchmarks: [BenchmarkComparison]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BENCHMARK COMPARISON")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Text("Metric")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Yours")
                    .frame(width: 82, alignment: .trailing)
                Text("Benchmark")
                    .frame(width: 112, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)

            Divider()

            ForEach(benchmarks) { row in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(color(for: row.status))
                                .frame(width: 7, height: 7)
                            Text(row.metric)
                                .font(.caption.weight(.semibold))
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(row.submittedValue)
                            .font(.caption.monospacedDigit().weight(.medium))
                            .frame(width: 82, alignment: .trailing)

                        VStack(alignment: .trailing, spacing: 0) {
                            Text(row.benchmarkRange)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text(row.referenceSource)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(width: 112, alignment: .trailing)
                    }

                    if !row.note.isEmpty {
                        Text(row.note)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 12)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 3)

                if row.id != benchmarks.last?.id {
                    Divider().opacity(0.5)
                }
            }
        }
        .padding(14)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
    }

    // MARK: - 3. Synchronized Apply, Converged State & Prioritized Recommendations

    private var synchronizedApplyBanner: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.auditAmber)

            VStack(alignment: .leading, spacing: 2) {
                Text("Keep Formula & Baker's Notes Synchronized")
                    .font(.caption.weight(.semibold))
                Text("Apply recommended formula percentages and updated phased steps together so gram weights stay aligned.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                auditVM.applyAllFormulaPatchesAndRevisedNotes(to: recipeVM)
            } label: {
                Label("Apply Formula & Notes", systemImage: "wand.and.stars")
            }
            .buttonStyle(.borderedProminent)
            .tint(.auditAmber)
            .controlSize(.small)
        }
        .padding(11)
        .background(Color.auditAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditAmber.opacity(0.35), lineWidth: 1))
    }

    private func convergedBenchReadyCard(report: RecipeAuditReport) -> some View {
        let isOptimal = report.verdict.viability == .optimal
        let accent: Color = isOptimal ? .green : .auditTeal

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(accent)
                    .font(.subheadline)
                Text("Formula Converged & Bench-Ready")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("0 pre-bake tweaks needed")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(accent)
            }

            Text("Baker's math, flour rheology, and fermentation kinetics sit within healthy style deadbands without conflicting trade-offs. Bake this baseline and record actual bench observations in Baker's Log before making further adjustments.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
                } label: {
                    Label("Log a Bake in Baker's Log", systemImage: "list.clipboard")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()
            }
        }
        .padding(13)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(accent.opacity(0.35), lineWidth: 1))
    }

    private func recommendationsSection(recommendations: [AuditRecommendation]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PRIORITIZED OPTIMIZATIONS")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(recommendations.count) suggestion\(recommendations.count == 1 ? "" : "s")")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            ForEach(recommendations) { rec in
                recommendationCard(rec)
            }
        }
    }

    private func recommendationCard(_ rec: AuditRecommendation) -> some View {
        let priorityColor = color(for: rec.priority)
        let isApplied = auditVM.appliedRecommendationIDs.contains(rec.id)
        let isSameRecipe = !auditVM.isDifferentRecipeSinceAudit(recipeVM: recipeVM)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(rec.priority.displayLabel)
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(priorityColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(priorityColor)

                Text(rec.category)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                if isApplied && isSameRecipe {
                    Label("Applied", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.auditTeal.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.auditTeal)
                }
            }

            Text(rec.title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 2) {
                Text("WHY IT MATTERS")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(rec.whyItMatters)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("ACTIONABLE ADJUSTMENT")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.auditTeal)
                Text(rec.actionableAlternative)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            if let patch = rec.formulaPatch, patch.hasChanges {
                Divider()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("FORMULA UPDATE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.auditAmber)
                        Text(patch.autoSummary)
                            .font(.caption.monospacedDigit().weight(.medium))
                    }
                    Spacer()
                    if isApplied && isSameRecipe {
                        Label("Applied", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.auditTeal)
                    } else {
                        Button {
                            auditVM.applyRecommendationPatch(
                                patch,
                                recommendationID: rec.id,
                                title: rec.title,
                                to: recipeVM
                            )
                        } label: {
                            Label("Apply", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.auditAmber)
                        .controlSize(.small)
                        .disabled(!isSameRecipe)
                    }
                }
            }
        }
        .padding(13)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(rec.priority == .high ? priorityColor.opacity(0.35) : Color.auditBorder.opacity(0.6), lineWidth: 1)
        )
    }

    // MARK: - 4. Missing Variables & Assumptions

    private func missingVariablesCard(items: [MissingVariableAssumption]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    auditVM.showMissingVariables.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: auditVM.showMissingVariables ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                    Text("MISSING VARIABLES & ASSUMPTIONS (\(items.count))")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if auditVM.showMissingVariables {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.variable)
                                    .font(.caption.weight(.semibold))
                                Text("Assumed: \(item.assumedValue)")
                                    .font(.caption2)
                                    .foregroundStyle(Color.auditAmber)
                            }
                            Text(item.impactIfDifferent)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if item.id != items.last?.id {
                            Divider().opacity(0.5)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
    }

    // MARK: - 5. Revised Baker's Notes

    private func revisedNotesCard(steps: [BakingProcessStep]?, formattedNotes: String) -> some View {
        let isSameRecipe = !auditVM.isDifferentRecipeSinceAudit(recipeVM: recipeVM)
        let notesAlreadyActive = isSameRecipe && (
            auditVM.isRevisedNotesApplied
                || recipeVM.bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines) == formattedNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("REVISED BAKER'S NOTES")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.auditAmber)
                Spacer()
                if notesAlreadyActive {
                    Label("Active in Baker's Notes", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.auditTeal)
                } else {
                    Button {
                        auditVM.applyRevisedBakersNotes(formattedNotes, to: recipeVM)
                    } label: {
                        Label("Use as Baker's Notes", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!isSameRecipe)
                    .help("Replaces Baker's Notes on the left so the revised phased process prints on your A5 bench sheet")
                }
            }

            if let steps, !steps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(Color.auditAmber)
                                .frame(width: 18, height: 18)
                                .background(Color.auditAmber.opacity(0.14), in: Circle())
                                .padding(.top, 1)

                            VStack(alignment: .leading, spacing: 2) {
                                if !step.phase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(step.phase.uppercased())
                                        .font(.system(size: 10, weight: .bold))
                                        .tracking(0.3)
                                        .foregroundStyle(Color.auditTeal)
                                }
                                Text(step.instruction)
                                    .font(.caption)
                                    .lineSpacing(1.5)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if index < steps.count - 1 {
                            Divider().opacity(0.45)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
            } else {
                Text(formattedNotes)
                    .font(.caption)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
            }
        }
        .padding(13)
        .background(Color.auditCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.auditAmber.opacity(0.3), lineWidth: 1))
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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("ASK A FOLLOW-UP", systemImage: "bubble.left.and.bubble.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Stateful context")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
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
                            .padding(.vertical, 5)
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
                .padding(10)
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
                    "Ask a follow-up…",
                    text: $auditVM.followUpInput,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...4)
                .focused($isFollowUpFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(minHeight: 38)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            isFollowUpFocused ? Color.auditAmber : Color.primary.opacity(0.28),
                            lineWidth: isFollowUpFocused ? 2.5 : 2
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
                        HStack(spacing: 5) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("Stop")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minWidth: 78, minHeight: 38)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        auditVM.sendFollowUp()
                    } label: {
                        HStack(spacing: 5) {
                            Text("Send")
                                .font(.system(size: 13.5, weight: .semibold))
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(isFollowUpEmpty ? Color.secondary : Color.white)
                        .padding(.horizontal, 14)
                        .frame(minWidth: 78, minHeight: 38)
                        .background(
                            isFollowUpEmpty ? Color.secondary.opacity(0.18) : Color.auditAmber,
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isFollowUpEmpty)
                }
            }
            .animation(.easeInOut(duration: 0.14), value: isFollowUpFocused)
        }
        .padding(13)
        .background(Color.auditCardSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.auditBorder.opacity(0.6), lineWidth: 1))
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
}
