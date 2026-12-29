import AppKit
import SwiftUI
import BakerCalcCore

private extension Color {
    static let coachAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let coachWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let coachTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let coachSurface = Color(nsColor: .controlBackgroundColor)
    static let coachBorder = Color(nsColor: .separatorColor)
}

/// Interactive AI Bake Coach view inside the right-hand AI Inspector.
/// Pairs a recent `BakeLogEntry` (and optional loaf/crumb photos) with the live calculator workspace
/// so the baker and Gemini 4 co-design targeted formula & process adjustments for the next bake.
struct BakeCoachingView: View {
    @Bindable var recipeVM: RecipeViewModel
    @Bindable var auditVM: RecipeAuditViewModel
    @Bindable var bakeLogVM: BakeLogViewModel
    @FocusState private var isComposerFocused: Bool

    /// Candidate logs available to coach: prioritizes logs tied to the active recipe, falling back to all logs.
    private var availableLogsForPicker: [BakeLogEntry] {
        if let activeRecipeID = recipeVM.activeRecipeID {
            let matching = bakeLogVM.logs(forRecipeID: activeRecipeID)
            if !matching.isEmpty {
                return matching
            }
        }
        return bakeLogVM.logs
    }

    private var activeLog: BakeLogEntry? {
        if let id = auditVM.activeCoachingLogID,
           let match = bakeLogVM.logs.first(where: { $0.id == id }) {
            return match
        }
        return availableLogsForPicker.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if let log = activeLog {
                pinnedBakeLogContextBar(log: log)
                Divider()
                coachingConversationArea(log: log)
                Divider()
                bottomCommitAndComposerStack(log: log)
            } else {
                noBakeLogsOnboardingState
            }
        }
        .onAppear {
            autoBindLatestLogIfNeeded()
        }
        .onChange(of: recipeVM.activeRecipeID) { _, newRecipeID in
            guard let newRecipeID else { return }
            let recipeLogs = bakeLogVM.logs(forRecipeID: newRecipeID)
            if let latest = recipeLogs.first,
               auditVM.activeCoachingLogID == nil || (activeLog?.recipeID != newRecipeID && !auditVM.isSendingCoaching) {
                auditVM.startOrResumeBakeCoaching(
                    for: latest,
                    recipeVM: recipeVM,
                    bakeLogVM: bakeLogVM,
                    autoKickoff: false
                )
            }
        }
    }

    private func autoBindLatestLogIfNeeded() {
        guard auditVM.activeCoachingLogID == nil, let first = availableLogsForPicker.first else {
            return
        }
        auditVM.startOrResumeBakeCoaching(
            for: first,
            recipeVM: recipeVM,
            bakeLogVM: bakeLogVM,
            autoKickoff: false
        )
    }

    // MARK: - 1. Pinned Bake Log Selector & Planned-vs-Actual Summary Strip

    private func pinnedBakeLogContextBar(log: BakeLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Menu {
                    let candidates = bakeLogVM.logs
                    let activeRecipeLogs = recipeVM.activeRecipeID.map { bakeLogVM.logs(forRecipeID: $0) } ?? []
                    if !activeRecipeLogs.isEmpty {
                        Section("Current Recipe Logs") {
                            ForEach(activeRecipeLogs) { entry in
                                Button {
                                    auditVM.startOrResumeBakeCoaching(
                                        for: entry,
                                        recipeVM: recipeVM,
                                        bakeLogVM: bakeLogVM,
                                        autoKickoff: false
                                    )
                                } label: {
                                    Text(entry.id == log.id ? "✓ \(entry.displayTitle)" : entry.displayTitle)
                                }
                            }
                        }
                    }

                    let otherLogs = candidates.filter { entry in
                        !activeRecipeLogs.contains(where: { $0.id == entry.id })
                    }
                    if !otherLogs.isEmpty {
                        Section("Other Saved Recipes") {
                            ForEach(otherLogs) { entry in
                                Button {
                                    auditVM.startOrResumeBakeCoaching(
                                        for: entry,
                                        recipeVM: recipeVM,
                                        bakeLogVM: bakeLogVM,
                                        autoKickoff: false
                                    )
                                } label: {
                                    Text("\(entry.recipeSnapshot.recipeName) — \(entry.displayTitle)")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "list.clipboard.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.coachAmber)
                        Text("\(log.recipeSnapshot.recipeName) · \(log.displayTitle)")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Button {
                    bakeLogVM.openBrowser(forRecipeID: log.recipeID, selectingLogID: log.id)
                } label: {
                    Text("Edit Log")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Open this Baker's Log to edit temperatures, phases, ratings, or photos")

                Button {
                    bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
                } label: {
                    Image(systemName: "plus")
                        .font(.caption2.weight(.bold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Create a new Baker's Log entry")
            }

            // Scannable Planned-vs-Actual snapshot pill + expandable details
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    auditVM.isCoachingLogDetailsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: auditVM.isCoachingLogDetailsExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)

                    Text(compactLogSummaryLine(for: log))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer()

                    if !log.photos.isEmpty {
                        Label("\(log.photos.count) photo\(log.photos.count == 1 ? "" : "s")", systemImage: "camera.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.coachTeal)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if auditVM.isCoachingLogDetailsExpanded {
                expandedLogSnapshotDrawer(log: log)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func compactLogSummaryLine(for log: BakeLogEntry) -> String {
        var parts: [String] = []
        parts.append(log.bakedAt.formatted(date: .abbreviated, time: .omitted))
        if !log.temperatures.finalDoughTempC.isEmpty {
            parts.append("FDT \(BakingContext.formatTemperatureDisplay(log.temperatures.finalDoughTempC))")
        }
        if !log.evaluation.conciseTagSummary.isEmpty {
            parts.append(log.evaluation.conciseTagSummary)
        } else {
            parts.append("\(log.populatedObservationCount) observations")
        }
        return parts.joined(separator: " · ")
    }

    private func expandedLogSnapshotDrawer(log: BakeLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("As-Baked: \(log.recipeSnapshot.subtitle)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.coachTeal)

            let t = log.temperatures
            if t.hasAnyValue {
                let tempSummary = [
                    t.ambientTempC.isEmpty ? nil : "Room \(BakingContext.formatTemperatureDisplay(t.ambientTempC))",
                    t.waterTempC.isEmpty ? nil : "Water \(BakingContext.formatTemperatureDisplay(t.waterTempC))",
                    t.finalDoughTempC.isEmpty ? nil : "FDT \(BakingContext.formatTemperatureDisplay(t.finalDoughTempC))",
                    t.coldRetardTempC.isEmpty ? nil : "Retard \(BakingContext.formatTemperatureDisplay(t.coldRetardTempC))"
                ].compactMap { $0 }.joined(separator: " · ")
                Text("Temps: \(tempSummary)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if !log.evaluation.whatToImprove.isEmpty {
                Text("Goal: \(log.evaluation.whatToImprove)")
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }

            if !log.photos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(log.photos) { photo in
                            if let nsImg = bakeLogVM.nsImage(for: photo) {
                                HStack(spacing: 5) {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 32, height: 32)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                    Text(photo.kind.shortLabel)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.trailing, 6)
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 2. Interactive Coaching Stream

    private func coachingConversationArea(log: BakeLogEntry) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !auditVM.hasAPIKey {
                        missingKeyBanner
                    }

                    if let stepUndoText = auditVM.coachingLastAppliedDescription {
                        stepUndoBanner(stepUndoText)
                    }

                    if let commitConfirm = auditVM.coachingCommitConfirmation {
                        committedConfirmationBanner(commitConfirm)
                    }

                    if auditVM.coachingMessages.isEmpty {
                        kickoffCoachingCard(log: log)
                    } else {
                        ForEach(auditVM.coachingMessages) { msg in
                            coachingMessageRow(msg)
                                .id(msg.id)
                        }

                        if !auditVM.isSendingCoaching && !auditVM.coachingQuickReplies.isEmpty {
                            quickReplyChipsSection
                        }
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("coach-bottom-anchor")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .onChange(of: auditVM.coachingMessages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("coach-bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: auditVM.coachingMessages.last?.displayText) { _, _ in
                proxy.scrollTo("coach-bottom-anchor", anchor: .bottom)
            }
            .onChange(of: auditVM.coachingMessages.last?.proposals.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("coach-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private func kickoffCoachingCard(log: BakeLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "wand.and.stars")
                    .font(.title3)
                    .foregroundStyle(Color.coachAmber)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ready to Coach \(log.displayTitle)")
                        .font(.headline)
                    Text(log.hasObservationsForCoaching
                         ? "Your coach will compare your logged temperatures, timeline actuals, sensory ratings\(log.photos.isEmpty ? "" : ", and \(log.photos.count) attached photo\(log.photos.count == 1 ? "" : "s")") against your planned recipe baseline—then collaborate with you on 1–2 high-impact tweaks."
                         : "You haven't entered temperatures, timeline notes, ratings, or photos on \(log.displayTitle) yet. Add a few bench observations first so your AI Coach has real data to diagnose.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !log.hasObservationsForCoaching {
                Button {
                    bakeLogVM.openBrowser(forRecipeID: log.recipeID, selectingLogID: log.id)
                } label: {
                    Label("Fill In Baker's Log Observations…", systemImage: "pencil.and.list.clipboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.coachAmber)
                .controlSize(.regular)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text("OPTIONAL COACHING FOCUS")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "e.g. Improve oven spring without changing my morning bake schedule…",
                        text: $auditVM.coachingKickoffFocusDraft
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit {
                        auditVM.sendCoachingTurn(
                            isKickoff: true,
                            recipeVM: recipeVM,
                            bakeLogVM: bakeLogVM
                        )
                    }
                }

                Button {
                    auditVM.sendCoachingTurn(
                        isKickoff: true,
                        recipeVM: recipeVM,
                        bakeLogVM: bakeLogVM
                    )
                } label: {
                    Label("Start Interactive AI Coaching", systemImage: "sparkles")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.coachAmber)
                .controlSize(.large)
                .disabled(auditVM.isSendingCoaching)
            }
        }
        .padding(14)
        .background(Color.coachSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.coachAmber.opacity(0.35), lineWidth: 1))
    }

    @ViewBuilder
    private func coachingMessageRow(_ msg: BakerChatMessage) -> some View {
        if msg.role == .user {
            HStack {
                Spacer(minLength: 36)
                Text(msg.displayText)
                    .font(.body)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(Color.coachAmber.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("Bake Coach")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.coachTeal)

                        let badgeText = !msg.modelTrace.compactSummary.isEmpty
                            ? msg.modelTrace.compactSummary
                            : msg.model?.displayName
                        if let badgeText {
                            Text("· \(badgeText)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .help(msg.modelTrace.detailedBreakdown)
                        }

                        if msg.isStreaming {
                            ProgressView()
                                .controlSize(.mini)
                        }

                        Spacer()

                        if !msg.thoughtSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let isExpanded = auditVM.expandedCoachingThoughtMessageIDs.contains(msg.id)
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    if isExpanded {
                                        auditVM.expandedCoachingThoughtMessageIDs.remove(msg.id)
                                    } else {
                                        auditVM.expandedCoachingThoughtMessageIDs.insert(msg.id)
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

                    if auditVM.expandedCoachingThoughtMessageIDs.contains(msg.id),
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

                    if msg.displayText.isEmpty && msg.isStreaming {
                        Text(msg.liveStatusText.isEmpty ? "Diagnosing your bake log…" : msg.liveStatusText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .italic()
                    } else if !msg.displayText.isEmpty {
                        MarkdownMessageText(text: msg.displayText)
                    }

                    if msg.isStreaming && msg.isReceivingProposals {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Preparing interactive adjustment cards…")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.coachAmber)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.coachAmber.opacity(0.10), in: Capsule())
                    }
                }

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
                                    auditVM.applyCoachingProposal(
                                        proposal,
                                        scope: scope,
                                        in: msg.id,
                                        recipeVM: recipeVM,
                                        bakeLogVM: bakeLogVM
                                    )
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private var quickReplyChipsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("QUICK REPLIES")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.tertiary)

            ForEach(auditVM.coachingQuickReplies, id: \.self) { reply in
                Button {
                    auditVM.sendCoachingTurn(
                        customText: reply,
                        isKickoff: false,
                        recipeVM: recipeVM,
                        bakeLogVM: bakeLogVM
                    )
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.coachAmber)
                        Text(reply)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.coachAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.coachAmber.opacity(0.28), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 3. Staged Next-Bake Action Plan Commit Bar & Composer

    private func bottomCommitAndComposerStack(log: BakeLogEntry) -> some View {
        let stagedLines = auditVM.stagedCoachingSummaryLines(recipeVM: recipeVM)
        let isInputEmpty = auditVM.coachingInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 9) {
            if !stagedLines.isEmpty {
                stagedNextBakeCommitCard(stagedLines: stagedLines, log: log)
            }

            if let error = auditVM.coachingError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(8)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            if !auditVM.coachingMessages.isEmpty {
                HStack(alignment: .bottom, spacing: 9) {
                    TextField(
                        "Discuss trade-offs or refine tweaks with your coach…",
                        text: $auditVM.coachingInput,
                        axis: .vertical
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .lineLimit(1...5)
                    .focused($isComposerFocused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(minHeight: 38)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                isComposerFocused ? Color.coachAmber : Color.primary.opacity(0.24),
                                lineWidth: isComposerFocused ? 2.2 : 1.5
                            )
                    )
                    .onSubmit {
                        auditVM.sendCoachingTurn(isKickoff: false, recipeVM: recipeVM, bakeLogVM: bakeLogVM)
                    }

                    if auditVM.isSendingCoaching {
                        Button {
                            auditVM.cancelCoachingTurn()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text("Stop")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 38)
                            .background(Color.red, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            auditVM.sendCoachingTurn(isKickoff: false, recipeVM: recipeVM, bakeLogVM: bakeLogVM)
                        } label: {
                            HStack(spacing: 5) {
                                Text("Send")
                                    .font(.system(size: 13, weight: .semibold))
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .foregroundStyle(isInputEmpty ? Color.secondary : Color.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 38)
                            .background(
                                isInputEmpty ? Color.secondary.opacity(0.18) : Color.coachAmber,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isInputEmpty)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func stagedNextBakeCommitCard(stagedLines: [String], log: BakeLogEntry) -> some View {
        let recipeLabel = recipeVM.activeSavedRecipe?.name
            ?? (recipeVM.recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Recipe" : recipeVM.recipeName)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.badge.questionmark.fill")
                    .font(.caption)
                    .foregroundStyle(Color.coachTeal)
                Text("STAGED NEXT-BAKE ADJUSTMENTS (\(stagedLines.count))")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.coachTeal)
                Spacer()
                Button("Reset") {
                    auditVM.resetStagedCoachingChanges(recipeVM: recipeVM, bakeLogVM: bakeLogVM)
                }
                .buttonStyle(.link)
                .font(.caption2)
                .help("Revert calculator workspace to pre-coaching baseline")
            }

            VStack(alignment: .leading, spacing: 2) {
                ForEach(stagedLines.prefix(4), id: \.self) { line in
                    Text("• \(line)")
                        .font(.caption2)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                if stagedLines.count > 4 {
                    Text("+ \(stagedLines.count - 4) more adjustment\(stagedLines.count - 4 == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 7) {
                Button {
                    auditVM.commitCoachingToExistingRecipe(recipeVM: recipeVM, bakeLogVM: bakeLogVM)
                } label: {
                    Label("Update \"\(recipeLabel)\"", systemImage: "square.and.arrow.down.fill")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint(.coachTeal)
                .controlSize(.small)
                .help("Save these agreed adjustments into \(recipeLabel) and record your Next-Bake Plan on \(log.displayTitle)")

                Button {
                    auditVM.beginSaveCoachingAsNewIteration(recipeVM: recipeVM, bakeLogVM: bakeLogVM)
                } label: {
                    Label("Save New Iteration…", systemImage: "plus.square.on.square")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Save as a new versioned recipe while keeping the original recipe untouched")
            }
        }
        .padding(10)
        .background(Color.coachTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.coachTeal.opacity(0.38), lineWidth: 1))
    }

    // MARK: - Banners & Empty State

    private var missingKeyBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.radiowaves.forward.fill")
                .foregroundStyle(Color.coachAmber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect Your Gemini API Key")
                    .font(.subheadline.weight(.semibold))
                Text("Add your key in AI Settings to collaborate with the AI Bake Coach.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Configure") {
                auditVM.isSettingsSheetPresented = true
            }
            .buttonStyle(.borderedProminent)
            .tint(.coachAmber)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.coachAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.coachAmber.opacity(0.35), lineWidth: 1))
    }

    private func stepUndoBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(Color.coachTeal)
            Text(text)
                .font(.caption.weight(.medium))
                .lineLimit(2)
            Spacer()
            Button("Undo") {
                auditVM.undoLastCoachingProposal(recipeVM: recipeVM, bakeLogVM: bakeLogVM)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(9)
        .background(Color.coachTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.coachTeal.opacity(0.32), lineWidth: 1))
    }

    private func committedConfirmationBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(Color.coachTeal)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.coachTeal)
            Spacer()
        }
        .padding(9)
        .background(Color.coachTeal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.coachTeal.opacity(0.35), lineWidth: 1))
    }

    private var noBakeLogsOnboardingState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "list.clipboard.fill")
                .font(.system(size: 32))
                .foregroundStyle(Color.coachAmber.opacity(0.8))

            Text("Interactive Post-Bake AI Coaching")
                .font(.headline)

            Text("Log temperatures, fermentation phases, crumb/crust ratings, and optional loaf photos from a recent bake—then work side-by-side with Gemini 4 to refine your recipe and process.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 7) {
                onboardingBullet("thermometer.medium", "Planned vs. Actual Diagnosis", "Spots FDT, ambient temp, and bulk rise overshoots automatically.")
                onboardingBullet("camera.viewfinder", "Multimodal Crumb & Crust Reading", "Inspects alveoli distribution, ear opening, and blistering from your photos.")
                onboardingBullet("wand.and.stars", "Co-Design & Commit Next-Bake Plan", "Preview tweaks live in the calculator, then update your recipe or save a new iteration.")
            }
            .padding(12)
            .background(Color.coachSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.coachBorder.opacity(0.6), lineWidth: 1))
            .padding(.horizontal, 16)

            Button {
                bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
            } label: {
                Label("Log a Recent Bake…", systemImage: "plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .tint(.coachAmber)
            .controlSize(.large)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func onboardingBullet(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(Color.coachAmber)
                .frame(width: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
