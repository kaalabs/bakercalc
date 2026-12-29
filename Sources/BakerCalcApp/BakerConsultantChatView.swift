import AppKit
import SwiftUI
import BakerCalcCore

private extension Color {
    static let chatAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let chatTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let chatCardSurface = Color(nsColor: .controlBackgroundColor)
    static let chatBorder = Color(nsColor: .separatorColor)
}

/// Interactive AI Baker Consultant chat view inside the macOS Inspector.
/// Always aware of the live recipe & baker's process, and offers direct one-click incorporation
/// of formula, metadata, and process alterations suggested by the consultant.
struct BakerConsultantChatView: View {
    @Bindable var recipeVM: RecipeViewModel
    @Bindable var auditVM: RecipeAuditViewModel
    @FocusState private var isComposerFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            liveContextStrip
            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !auditVM.hasAPIKey {
                            missingKeyBanner
                        }

                        if let appliedText = auditVM.lastAppliedDescription {
                            undoAppliedBanner(appliedText)
                        }

                        if auditVM.chatMessages.isEmpty {
                            welcomeCard
                        } else {
                            ForEach(auditVM.chatMessages) { msg in
                                messageRow(msg)
                                    .id(msg.id)
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("chat-bottom-anchor")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .background(Color(nsColor: .windowBackgroundColor))
                .onChange(of: auditVM.chatMessages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: auditVM.chatMessages.last?.displayText) { _, _ in
                    proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                }
                .onChange(of: auditVM.chatMessages.last?.proposals.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: auditVM.chatMessages.last?.pendingPlan?.id) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: auditVM.chatMessages.last?.toolTraces.count) { _, _ in
                    proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                }
            }

            Divider()
            composerArea
        }
        .onAppear {
            requestComposerFocus()
        }
        .onChange(of: auditVM.activeTab) { _, tab in
            if tab == .chat {
                requestComposerFocus()
            }
        }
    }

    private var shouldAutoFocusComposer: Bool {
        auditVM.activeTab == .chat
            && !auditVM.isSettingsSheetPresented
            && !auditVM.isMemorySheetPresented
            && !recipeVM.isSaveRecipeSheetPresented
            && !recipeVM.isManageRecipesSheetPresented
            && !recipeVM.isFlourDatabaseSheetPresented
    }

    @MainActor
    private func requestComposerFocus() {
        guard shouldAutoFocusComposer else { return }
        auditVM.composerFocusTrigger += 1
    }

    @MainActor
    private func submitComposerMessage() {
        auditVM.sendChatMessage(for: recipeVM)
        isComposerFocused = true
        requestComposerFocus()
    }

    // MARK: - Live Recipe Context Strip

    private var liveContextStrip: some View {
        let solved = recipeVM.solved
        let isUpdated = auditVM.hasRecipeChangedSinceLastChatTurn(recipeVM: recipeVM)
        let title = recipeVM.recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = title.isEmpty ? "Untitled Formula" : title
        let formulaSummary = compactFormulaSummary(solved: solved)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if auditVM.excludeActiveRecipeInChat {
                    Text("Clean-Slate Chat")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("Active recipe is not attached. General baking, Flour DB, Saved Recipes & Web tools remain available.")
                } else {
                    HStack(spacing: 6) {
                        if isUpdated {
                            Circle()
                                .fill(Color.chatAmber)
                                .frame(width: 6, height: 6)
                                .help("Recipe updated — syncs on next message")
                        } else if !auditVM.chatMessages.isEmpty {
                            Circle()
                                .fill(Color.chatTeal)
                                .frame(width: 6, height: 6)
                                .help("Synced with active recipe")
                        }

                        Text(displayTitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .help(formulaSummary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 10) {
                    Button {
                        auditVM.isWebAccessEnabled.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: auditVM.isWebAccessEnabled ? "globe" : "globe.slash")
                                .font(.system(size: 11, weight: .medium))
                            Text("Web")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(auditVM.isWebAccessEnabled ? Color.chatTeal : Color.secondary.opacity(0.55))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(auditVM.isWebAccessEnabled
                          ? "Web access enabled (Search, URL & Crawling). Click to disable."
                          : "Web access disabled. Click to enable.")

                    if auditVM.isMemoryEnabled {
                        Button {
                            auditVM.openMemoryManager()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "brain")
                                    .font(.system(size: 11, weight: .medium))
                                Text(auditVM.excludeMemoryInChat ? "Off" : "\(auditVM.activeMemoryCount)")
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                            }
                            .foregroundStyle(auditVM.excludeMemoryInChat ? Color.secondary.opacity(0.55) : Color.secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(auditVM.excludeMemoryInChat
                              ? "Persistent AI Memory is ignored for this chat. Click to view stored memories."
                              : "Manage Persistent AI Memory (\(auditVM.activeMemoryCount) active) (⇧⌘M)")
                    }
                }
            }

            if auditVM.hasActiveChatContextExclusions {
                HStack(spacing: 6) {
                    Text("Excluded:")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)

                    if auditVM.excludeActiveRecipeInChat {
                        contextExclusionChip("Active Recipe") {
                            auditVM.reincludeActiveRecipeInChat()
                        }
                    }
                    if auditVM.excludeAuditContextInChat {
                        contextExclusionChip("Audit Report") {
                            auditVM.reincludeAuditContextInChat()
                        }
                    }
                    if auditVM.excludeMemoryInChat {
                        contextExclusionChip("Memory") {
                            auditVM.reincludeMemoryInChat()
                        }
                    }

                    Spacer()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func contextExclusionChip(_ title: String, onReinclude: @escaping () -> Void) -> some View {
        Button(action: onReinclude) {
            HStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(0.13), in: Capsule())
            .foregroundStyle(Color.chatAmber)
        }
        .buttonStyle(.plain)
        .help("\(title) is excluded from this chat. Click to re-include it.")
    }

    private func compactFormulaSummary(solved: SolvedRecipe) -> String {
        guard solved.status == .solved else {
            return "Live formula in progress · Baker's Notes \(recipeVM.bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "empty" : "loaded")"
        }
        var parts: [String] = []
        if let tf = solved.totalFlour?.value {
            parts.append("\(WeightRoundingMode.wholeGrams.formatGrams(tf)) flour")
        }
        if let hydr = solved.trueHydrationPercent?.value {
            parts.append("\(WeightRoundingMode.formatPercent(hydr)) hydr")
        }
        if let lev = solved.levainPercent?.value, lev > 0.0001 {
            parts.append("\(WeightRoundingMode.formatPercent(lev)) levain")
        }
        if let yeast = solved.yeastPercent?.value, yeast > 0.0001 {
            parts.append("\(WeightRoundingMode.formatPercent(yeast, isMicroIngredient: true)) yeast")
        }
        if let salt = solved.saltPercent?.value, salt > 0.0001 {
            parts.append("\(WeightRoundingMode.formatPercent(salt, isMicroIngredient: true)) salt")
        }
        let flourSpecs = recipeVM.bakingContext.flourBlendMetrics.compositeSpecsSummary
        if !flourSpecs.isEmpty {
            parts.append(flourSpecs)
        }
        let room = BakingContext.formatTemperatureDisplay(recipeVM.bakingContext.ambientTempC)
        if !room.isEmpty {
            parts.append("Room \(room)")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Banners

    private var missingKeyBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.radiowaves.forward.fill")
                .foregroundStyle(Color.chatAmber)
                .font(.body)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("Connect Your Gemini API Key")
                    .font(.subheadline.weight(.semibold))
                Text("Configure your Gemini API key once in macOS Keychain (or GEMINI_API_KEY) to chat with the AI Baker Consultant.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button("Configure") {
                auditVM.isSettingsSheetPresented = true
            }
            .buttonStyle(.borderedProminent)
            .tint(.chatAmber)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.chatAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.chatAmber.opacity(0.35), lineWidth: 1))
    }

    private func undoAppliedBanner(_ description: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.chatTeal)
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
        .background(Color.chatTeal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.chatTeal.opacity(0.35), lineWidth: 1))
    }

    // MARK: - Welcome & Context-Aware Starter Prompts

    private var welcomeCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Baker Consultant")
                    .font(.headline)
                Text("Ask about your formula, flours, saved recipes, or fermentation.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(contextualStarterPrompts.prefix(3), id: \.self) { prompt in
                    Button {
                        auditVM.sendChatMessage(question: prompt, for: recipeVM)
                    } label: {
                        HStack(spacing: 8) {
                            Text(prompt)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.quaternary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .disabled(auditVM.isSendingChat)
                }
            }
        }
    }

    private var contextualStarterPrompts: [String] {
        let solved = recipeVM.solved
        if solved.hasLevain && !solved.hasYeast {
            return [
                "Search my Flour DB for a stronger blend and adapt this recipe for a 19°C kitchen",
                "Look up Molino Quaglia Petra 3 specs online and add it to my Flour DB",
                "Log my latest bake result so you remember what to adjust next time",
                "Compare this formula with my other saved recipes and suggest improvements"
            ]
        } else if solved.hasLevain && solved.hasYeast {
            return [
                "Convert this hybrid formula into a 100% sourdough and save it as a new recipe",
                "What water temperature and target FDT should I use for this mix?",
                "Check my Flour DB for high-W bread flours that fit an overnight cold retard",
                "Log my latest bake result and oven notes into persistent memory"
            ]
        } else if solved.hasYeast {
            return [
                "Adapt this straight dough for an overnight cold retard and save it as a new recipe",
                "Search the web for a traditional French T65 flour and add it to my Flour DB",
                "Refine my Baker's Notes into crisp step-by-step bench phases",
                "Log my latest bake feedback so you remember for future bakes"
            ]
        } else {
            return [
                "Build a 75% hydration country sourdough using flours from my Flour DB and save it",
                "Search my Flour DB for strong artisan bread flours (W 280+) and compare them",
                "Crawl a mill's webpage to import its bread flours into my Flour DB",
                "Remember my kitchen setup and baking preferences for future sessions"
            ]
        }
    }

    // MARK: - Chat Message Rows

    @ViewBuilder
    private func messageRow(_ msg: BakerChatMessage) -> some View {
        if msg.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(msg.displayText)
                    .font(.body)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(Color.chatAmber.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                // Clean, borderless assistant turn
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("Consultant")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        let badgeText = !msg.modelTrace.compactSummary.isEmpty
                            ? msg.modelTrace.compactSummary
                            : msg.model?.displayName
                        if let badgeText {
                            let hoverDetails: String = {
                                if !msg.isStreaming, let usage = msg.usage {
                                    let cost = msg.modelTrace.estimatedCostUSD.map { " · \(AuditUsageStats.formatCostUSD($0))" } ?? ""
                                    return "\(usage.detailedBreakdown)\(cost)\n\(msg.modelTrace.detailedBreakdown)"
                                }
                                return msg.modelTrace.detailedBreakdown
                            }()
                            Text("· \(badgeText)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .help(hoverDetails)
                        }

                        if msg.isStreaming {
                            ProgressView()
                                .controlSize(.mini)
                        }

                        Spacer()

                        if !msg.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let isExpanded = auditVM.expandedChatThoughtMessageIDs.contains(msg.id)
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    if isExpanded {
                                        auditVM.expandedChatThoughtMessageIDs.remove(msg.id)
                                    } else {
                                        auditVM.expandedChatThoughtMessageIDs.insert(msg.id)
                                    }
                                }
                            } label: {
                                Text(isExpanded ? "Hide reasoning" : "Reasoning")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if auditVM.expandedChatThoughtMessageIDs.contains(msg.id),
                       !msg.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(LocalizedStringKey(msg.thoughtSummary))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !msg.toolTraces.isEmpty {
                        AgentActivityTimelineView(
                            messageID: msg.id,
                            traces: msg.toolTraces,
                            turnUndoGroupID: msg.turnUndoGroupID,
                            auditVM: auditVM
                        )
                    }

                    if let pendingPlan = msg.pendingPlan {
                        AgentPlanConfirmationCard(
                            plan: pendingPlan,
                            auditVM: auditVM,
                            onApprove: { auditVM.approvePendingPlan() },
                            onRevise: { feedback in auditVM.revisePendingPlan(feedback: feedback) },
                            onCancel: { auditVM.cancelPendingPlan() }
                        )
                    }

                    if msg.displayText.isEmpty && msg.isStreaming && msg.pendingPlan == nil {
                        HStack(spacing: 6) {
                            let statusLabel: String = {
                                if !msg.liveStatusText.isEmpty {
                                    return msg.liveStatusText
                                }
                                return msg.thoughtSummary.isEmpty
                                    ? "Analyzing your recipe…"
                                    : "Reasoning through baker's math…"
                            }()
                            Text(statusLabel)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .italic()
                        }
                    } else if !msg.displayText.isEmpty {
                        MarkdownMessageText(text: msg.displayText)
                    }

                    if !msg.memoryEvents.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(msg.memoryEvents) { ev in
                                    Button {
                                        auditVM.openMemoryManager(selecting: ev.kind == .deleted ? nil : ev.memoryID)
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "brain")
                                                .font(.system(size: 9))
                                            Text("\(ev.kind == .saved ? "Remembered" : (ev.kind == .updated ? "Updated memory" : "Forgot")): \(ev.title)")
                                                .font(.system(size: 10, weight: .medium))
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.chatAmber.opacity(0.11), in: Capsule())
                                        .foregroundStyle(Color.chatAmber)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }

                    if !msg.citations.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(msg.citations) { cite in
                                    if let url = URL(string: cite.url) {
                                        Link(destination: url) {
                                            HStack(spacing: 3) {
                                                Image(systemName: "globe")
                                                    .font(.system(size: 9))
                                                Text(cite.title)
                                                    .font(.system(size: 10, weight: .medium))
                                                    .lineLimit(1)
                                            }
                                            .padding(.horizontal, 6.5)
                                            .padding(.vertical, 2.5)
                                            .background(Color.chatTeal.opacity(0.10), in: Capsule())
                                            .foregroundStyle(Color.chatTeal)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.top, 2)
                    }

                    if !msg.isStreaming && !msg.displayText.isEmpty && auditVM.isMemoryEnabled {
                        MessageFeedbackBar(
                            messageID: msg.id,
                            currentRating: msg.feedbackRating,
                            auditVM: auditVM,
                            onRate: { positive, note in
                                auditVM.submitMessageFeedback(messageID: msg.id, isPositive: positive, note: note, for: recipeVM)
                            }
                        )
                    }

                    if msg.isStreaming && msg.isReceivingProposals {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Preparing direct recipe & process tweaks…")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.chatAmber)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.chatAmber.opacity(0.10), in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Direct Incorporation Proposal Cards
                if !msg.proposals.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(msg.proposals) { proposal in
                            ConsultantProposalCard(
                                proposal: proposal,
                                recipeVM: recipeVM,
                                auditVM: auditVM,
                                isRecipeApplied: msg.isProposalRecipeApplied(proposal),
                                isProcessApplied: msg.isProposalProcessApplied(proposal),
                                isFullyApplied: msg.isProposalFullyApplied(proposal),
                                onApply: { scope in
                                    auditVM.applyChatProposal(
                                        proposal,
                                        scope: scope,
                                        in: msg.id,
                                        to: recipeVM
                                    )
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Pinned Composer Area

    private var composerArea: some View {
        let isInputEmpty = auditVM.chatInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            if let error = auditVM.chatError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if error.localizedCaseInsensitiveContains("key") || error.localizedCaseInsensitiveContains("unauthorized") {
                        Button("API Settings") {
                            auditVM.isSettingsSheetPresented = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(8)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField(
                    "Ask about your recipe…",
                    text: $auditVM.chatInput,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(1...5)
                .focused($isComposerFocused)
                .background(
                    ComposerFocusAnchor(
                        focusTrigger: auditVM.composerFocusTrigger,
                        canFocus: shouldAutoFocusComposer,
                        onSyncFocusState: {
                            if !isComposerFocused {
                                isComposerFocused = true
                            }
                        },
                        onResetFocusState: {
                            isComposerFocused = false
                            Task { @MainActor in
                                guard shouldAutoFocusComposer else { return }
                                isComposerFocused = true
                            }
                        }
                    )
                )
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .frame(minHeight: 42)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(
                            isComposerFocused ? Color.chatAmber : Color.primary.opacity(0.28),
                            lineWidth: isComposerFocused ? 2.5 : 2
                        )
                )
                .onSubmit {
                    submitComposerMessage()
                }

                if auditVM.isSendingChat {
                    Button {
                        auditVM.cancelChatMessage()
                        isComposerFocused = true
                        requestComposerFocus()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text("Stop")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minWidth: 84, minHeight: 42)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                    .help("Stop generating response")
                } else {
                    Button {
                        submitComposerMessage()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Send")
                                .font(.system(size: 14, weight: .semibold))
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(isInputEmpty ? Color.secondary : Color.white)
                        .padding(.horizontal, 16)
                        .frame(minWidth: 84, minHeight: 42)
                        .background(
                            isInputEmpty ? Color.secondary.opacity(0.18) : Color.chatAmber,
                            in: RoundedRectangle(cornerRadius: 11)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isInputEmpty)
                    .help("Send message (Return)")
                }
            }
            .animation(.easeInOut(duration: 0.14), value: isComposerFocused)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

// MARK: - Deterministic AppKit Composer Focus Bridge

/// Bridges SwiftUI's `@FocusState` with AppKit's `NSWindow.firstResponder` so the chat
/// composer reliably receives keyboard focus and a blinking cursor on app launch and
/// when switching to Baker Chat, without requiring an initial click inside the window.
private struct ComposerFocusAnchor: NSViewRepresentable {
    let focusTrigger: Int
    let canFocus: Bool
    let onSyncFocusState: () -> Void
    let onResetFocusState: () -> Void

    final class AnchorNSView: NSView {
        var onWindowChanged: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChanged?(window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }

    @MainActor
    final class Coordinator {
        weak var anchorView: AnchorNSView?
        private weak var observedWindow: NSWindow?
        private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
        private var pendingTriggerID: Int = 0
        private var lastFulfilledTriggerID: Int = 0
        private var canFocus: Bool = false
        private var hasActivatedInitialWindow: Bool = false
        private var retryTask: Task<Void, Never>?
        private var settleCheckTask: Task<Void, Never>?
        private var onSyncFocusState: () -> Void
        private var onResetFocusState: () -> Void

        init(
            onSyncFocusState: @escaping () -> Void,
            onResetFocusState: @escaping () -> Void
        ) {
            self.onSyncFocusState = onSyncFocusState
            self.onResetFocusState = onResetFocusState
        }

        deinit {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func update(
            focusTrigger: Int,
            canFocus: Bool,
            onSyncFocusState: @escaping () -> Void,
            onResetFocusState: @escaping () -> Void
        ) {
            self.canFocus = canFocus
            self.onSyncFocusState = onSyncFocusState
            self.onResetFocusState = onResetFocusState

            if !canFocus {
                retryTask?.cancel()
                settleCheckTask?.cancel()
            }

            if focusTrigger != pendingTriggerID {
                pendingTriggerID = focusTrigger
                requestFocusIfNeeded()
            }
        }

        func handleWindowChanged(_ window: NSWindow?) {
            if observedWindow !== window {
                removeObservers()
                observedWindow = window
                if let window {
                    let keyObserver = NotificationCenter.default.addObserver(
                        forName: NSWindow.didBecomeKeyNotification,
                        object: window,
                        queue: .main
                    ) { [weak self] _ in
                        Task { @MainActor [weak self] in
                            self?.requestFocusIfNeeded()
                        }
                    }
                    let activeObserver = NotificationCenter.default.addObserver(
                        forName: NSApplication.didBecomeActiveNotification,
                        object: NSApp,
                        queue: .main
                    ) { [weak self] _ in
                        Task { @MainActor [weak self] in
                            self?.requestFocusIfNeeded()
                        }
                    }
                    observers = [keyObserver, activeObserver]
                }
            }

            if window != nil {
                requestFocusIfNeeded()
            }
        }

        private func removeObservers() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers.removeAll()
        }

        private func requestFocusIfNeeded() {
            guard canFocus,
                  pendingTriggerID > lastFulfilledTriggerID,
                  anchorView?.window != nil else {
                return
            }

            let triggerToFulfill = pendingTriggerID
            retryTask?.cancel()
            retryTask = Task { @MainActor [weak self] in
                let delaysMs = [0, 40, 120, 260, 480]
                for (index, delayMs) in delaysMs.enumerated() {
                    if delayMs > 0 {
                        try? await Task.sleep(for: .milliseconds(delayMs))
                    }
                    guard !Task.isCancelled, let self else { return }
                    guard self.canFocus,
                          self.pendingTriggerID == triggerToFulfill,
                          self.lastFulfilledTriggerID < triggerToFulfill,
                          let anchorView = self.anchorView,
                          let window = anchorView.window,
                          !anchorView.isHiddenOrHasHiddenAncestor else {
                        return
                    }

                    if !self.hasActivatedInitialWindow && window.canBecomeKey {
                        self.hasActivatedInitialWindow = true
                        if !NSApp.isActive || !window.isKeyWindow {
                            NSApp.activate(ignoringOtherApps: true)
                            window.makeKeyAndOrderFront(nil)
                        }
                    }

                    guard NSApp.isActive, window.isKeyWindow else {
                        continue
                    }

                    if let target = Self.findComposerTextControl(in: window, matching: anchorView) {
                        if !Self.isTargetCurrentlyFirstResponder(target, in: window) {
                            _ = window.makeFirstResponder(target)
                        }
                        if let activeTextView = window.firstResponder as? NSTextView {
                            activeTextView.updateInsertionPointStateAndRestartTimer(true)
                        }

                        if Self.isTargetCurrentlyFirstResponder(target, in: window) {
                            self.lastFulfilledTriggerID = triggerToFulfill
                            self.onSyncFocusState()
                            self.schedulePostSettleVerification(
                                triggerID: triggerToFulfill,
                                target: target
                            )
                            return
                        }
                    }

                    if index == delaysMs.count - 1 {
                        self.lastFulfilledTriggerID = triggerToFulfill
                        self.onResetFocusState()
                    }
                }
            }
        }

        private func schedulePostSettleVerification(triggerID: Int, target: NSView) {
            settleCheckTask?.cancel()
            settleCheckTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled,
                      let self,
                      self.canFocus,
                      self.pendingTriggerID == triggerID,
                      let anchorView = self.anchorView,
                      let window = anchorView.window,
                      NSApp.isActive,
                      window.isKeyWindow else {
                    return
                }

                // Only restore focus if AppKit/SwiftUI dropped firstResponder back to the window
                // or a non-text container during initial layout; never steal from another text field.
                let responder = window.firstResponder
                let isAnotherTextInputFocused =
                    (responder is NSTextView)
                    || (responder is NSTextField)
                    || (responder is NSTextInputClient)

                if !isAnotherTextInputFocused {
                    let resolvedTarget = target.window === window
                        ? target
                        : Self.findComposerTextControl(in: window, matching: anchorView)
                    if let resolvedTarget {
                        _ = window.makeFirstResponder(resolvedTarget)
                        if let activeTextView = window.firstResponder as? NSTextView {
                            activeTextView.updateInsertionPointStateAndRestartTimer(true)
                        }
                        self.onSyncFocusState()
                    }
                } else if Self.isTargetCurrentlyFirstResponder(target, in: window),
                          let activeTextView = responder as? NSTextView {
                    activeTextView.updateInsertionPointStateAndRestartTimer(true)
                }
            }
        }

        private static func isTargetCurrentlyFirstResponder(_ target: NSView, in window: NSWindow) -> Bool {
            guard let responder = window.firstResponder else { return false }
            if responder === target {
                return true
            }
            if let textField = target as? NSTextField,
               let fieldEditor = responder as? NSTextView,
               (fieldEditor.delegate as AnyObject?) === textField {
                return true
            }
            if let responderView = responder as? NSView, responderView.isDescendant(of: target) {
                return true
            }
            return false
        }

        private static func findComposerTextControl(in window: NSWindow, matching anchorView: NSView) -> NSView? {
            guard let contentView = window.contentView else { return nil }
            let anchorRect = anchorView.convert(anchorView.bounds, to: nil)
            guard anchorRect.width > 1, anchorRect.height > 1 else { return nil }
            let searchRect = anchorRect.insetBy(dx: -4, dy: -4)

            var bestCandidate: (view: NSView, priority: Int, overlapArea: CGFloat)?

            func visit(_ view: NSView) {
                if view === anchorView || view.isHidden {
                    return
                }

                let priority: Int?
                if let textView = view as? NSTextView, textView.isEditable, textView.isSelectable {
                    priority = 0
                } else if let textField = view as? NSTextField, textField.isEditable, textField.isSelectable {
                    priority = 1
                } else if (view is NSTextInputClient) && view.acceptsFirstResponder {
                    priority = 2
                } else {
                    priority = nil
                }

                if let priority {
                    let rect = view.convert(view.bounds, to: nil)
                    if rect.width > 1, rect.height > 1 {
                        let overlap = rect.intersection(searchRect)
                        if !overlap.isNull, overlap.width > 1, overlap.height > 1 {
                            let area = overlap.width * overlap.height
                            if let current = bestCandidate {
                                if priority < current.priority
                                    || (priority == current.priority && area > current.overlapArea) {
                                    bestCandidate = (view, priority, area)
                                }
                            } else {
                                bestCandidate = (view, priority, area)
                            }
                        }
                    }
                }

                for subview in view.subviews {
                    visit(subview)
                }
            }

            visit(contentView)
            return bestCandidate?.view
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSyncFocusState: onSyncFocusState,
            onResetFocusState: onResetFocusState
        )
    }

    func makeNSView(context: Context) -> AnchorNSView {
        let view = AnchorNSView(frame: .zero)
        context.coordinator.anchorView = view
        let coordinator = context.coordinator
        view.onWindowChanged = { window in
            coordinator.handleWindowChanged(window)
        }
        return view
    }

    func updateNSView(_ nsView: AnchorNSView, context: Context) {
        context.coordinator.anchorView = nsView
        context.coordinator.update(
            focusTrigger: focusTrigger,
            canFocus: canFocus,
            onSyncFocusState: onSyncFocusState,
            onResetFocusState: onResetFocusState
        )
    }
}
