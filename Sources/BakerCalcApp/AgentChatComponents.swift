import SwiftUI
import BakerCalcCore

private extension Color {
    static let agentAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let agentTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let agentSurface = Color(nsColor: .textBackgroundColor)
    static let agentBorder = Color(nsColor: .separatorColor)
}

// MARK: - Single End-to-End Plan Confirmation Card

/// Rendered inline inside the assistant chat bubble once per mutating turn so the baker
/// confirms the complete end-to-end plan in one click (never individual per-task dialogs).
struct AgentPlanConfirmationCard: View {
    let plan: AgentActionPlan
    @Bindable var auditVM: RecipeAuditViewModel
    let onApprove: () -> Void
    let onRevise: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Label("END-TO-END ACTION PLAN", systemImage: "checklist.checked")
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2.5)
                    .background(Color.agentAmber.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.agentAmber)

                if plan.hasDestructiveSteps {
                    Label("Includes Delete/Merge", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(Color.red.opacity(0.12), in: Capsule())
                        .foregroundStyle(.red)
                }

                Spacer()

                Text("\(plan.steps.count) step\(plan.steps.count == 1 ? "" : "s")")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(plan.title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if !plan.summary.isEmpty {
                    Text(plan.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(plan.steps.enumerated()), id: \.element.id) { idx, step in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(idx + 1)")
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(Color.agentAmber)
                            .frame(width: 17, height: 17)
                            .background(Color.agentAmber.opacity(0.14), in: Circle())
                            .padding(.top, 1)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Label(step.category.displayLabel, systemImage: step.category.systemImage)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                Text(step.operation.displayLabel.uppercased())
                                    .font(.system(size: 8.5, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(operationColor(step.operation).opacity(0.14), in: Capsule())
                                    .foregroundStyle(operationColor(step.operation))

                                Text(step.target)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }

                            if !step.detail.isEmpty {
                                Text(step.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if idx < plan.steps.count - 1 {
                        Divider().opacity(0.4)
                    }
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.agentSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.agentBorder.opacity(0.6), lineWidth: 1))

            if auditVM.isShowingPlanRevisionInput {
                HStack(spacing: 6) {
                    TextField("Tell the consultant how to adjust this plan…", text: $auditVM.planRevisionDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                        .onSubmit {
                            let trimmed = auditVM.planRevisionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                onRevise(trimmed)
                            }
                        }

                    Button("Send Revision") {
                        let trimmed = auditVM.planRevisionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            onRevise(trimmed)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.agentTeal)
                    .controlSize(.small)
                    .disabled(auditVM.planRevisionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            HStack(spacing: 8) {
                Button {
                    onApprove()
                } label: {
                    Label("Approve & Run Plan", systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.agentAmber)
                .controlSize(.small)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        auditVM.isShowingPlanRevisionInput.toggle()
                    }
                } label: {
                    Text(auditVM.isShowingPlanRevisionInput ? "Hide Revise" : "Revise…")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Cancel", role: .destructive) {
                    onCancel()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.agentAmber.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.agentAmber.opacity(0.45), lineWidth: 1.2)
        )
    }

    private func operationColor(_ op: AgentPlanOperation) -> Color {
        switch op {
        case .create: return .agentTeal
        case .update, .load, .restore: return .agentAmber
        case .delete, .merge: return .red
        }
    }
}

// MARK: - Collapsible Agent Activity Timeline

/// Compact live & post-turn timeline of every tool invoked by the agent, with inline 1-click Undo.
struct AgentActivityTimelineView: View {
    let messageID: UUID
    let traces: [AgentToolCallTrace]
    let turnUndoGroupID: String?
    @Bindable var auditVM: RecipeAuditViewModel

    private var isExpanded: Bool {
        auditVM.expandedAgentActivityMessageIDs.contains(messageID)
    }

    private var activeRunningTrace: AgentToolCallTrace? {
        traces.last(where: { $0.status == .running || $0.status == .awaitingApproval })
    }

    private var undoableMutationCount: Int {
        traces.filter { trace in
            guard let tok = trace.undoToken, trace.status == .succeeded else { return false }
            return auditVM.undoJournal.canUndo(token: tok)
        }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        if isExpanded {
                            auditVM.expandedAgentActivityMessageIDs.remove(messageID)
                        } else {
                            auditVM.expandedAgentActivityMessageIDs.insert(messageID)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)

                        if let running = activeRunningTrace {
                            ProgressView()
                                .controlSize(.mini)
                            Text(running.displayTitle)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.agentAmber)
                                .lineLimit(1)
                        } else {
                            Image(systemName: "wrench.and.screwdriver.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.agentTeal)
                            Text("\(traces.count) agent action\(traces.count == 1 ? "" : "s")")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                if undoableMutationCount > 1, let groupID = turnUndoGroupID {
                    Button("Undo All (\(undoableMutationCount))") {
                        auditVM.undoAgentTurn(groupID: groupID, in: messageID)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(traces) { trace in
                        HStack(alignment: .center, spacing: 6) {
                            statusIcon(for: trace.status)
                                .font(.system(size: 10))
                                .frame(width: 13)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(trace.displayTitle)
                                    .font(.caption2.weight(.medium))
                                    .strikethrough(trace.status == .undone)
                                    .foregroundStyle(trace.status == .undone ? .tertiary : .primary)
                                if !trace.detail.isEmpty {
                                    Text(trace.detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }

                            Spacer(minLength: 4)

                            if let ms = trace.durationMs, trace.status != .running {
                                Text(ms >= 1000 ? String(format: "%.1fs", Double(ms) / 1000.0) : "\(ms)ms")
                                    .font(.system(size: 9.5).monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }

                            if let tok = trace.undoToken, trace.status == .succeeded, auditVM.undoJournal.canUndo(token: tok) {
                                Button("Undo") {
                                    auditVM.undoAgentAction(token: tok, in: messageID)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            } else if trace.status == .undone {
                                Text("Undone")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.agentSurface, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func statusIcon(for status: AgentToolCallTrace.Status) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.mini)
        case .awaitingApproval:
            Image(systemName: "hand.raised.fill").foregroundStyle(Color.agentAmber)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.agentTeal)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        case .undone:
            Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Inline Feedback Bar for Persistent Learning

struct MessageFeedbackBar: View {
    let messageID: UUID
    let currentRating: Int?
    @Bindable var auditVM: RecipeAuditViewModel
    let onRate: (Bool, String?) -> Void

    private var isPopoverOpen: Binding<Bool> {
        Binding(
            get: { auditVM.feedbackPopoverMessageID == messageID },
            set: { open in
                if !open && auditVM.feedbackPopoverMessageID == messageID {
                    auditVM.feedbackPopoverMessageID = nil
                }
            }
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                onRate(true, nil)
            } label: {
                Image(systemName: currentRating == 1 ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.system(size: 11))
                    .foregroundStyle(currentRating == 1 ? Color.agentTeal : Color.secondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help("Helpful response")

            Button {
                auditVM.feedbackDraftIsPositive = false
                auditVM.feedbackDraftNote = ""
                auditVM.feedbackPopoverMessageID = messageID
            } label: {
                Image(systemName: currentRating == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    .font(.system(size: 11))
                    .foregroundStyle(currentRating == -1 ? Color.red : Color.secondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help("Give corrective feedback for the consultant to remember")

            Button {
                auditVM.feedbackDraftIsPositive = true
                auditVM.feedbackDraftNote = ""
                auditVM.feedbackPopoverMessageID = messageID
            } label: {
                Image(systemName: "brain")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Save a preference or bake learning to memory")
            .popover(isPresented: isPopoverOpen, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(auditVM.feedbackDraftIsPositive ? "Save Preference or Bake Learning" : "What should the consultant do differently?")
                        .font(.caption.weight(.semibold))
                    TextField("e.g., My oven runs 15°C hot, or keep replies under 5 bullets…", text: $auditVM.feedbackDraftNote, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                        .lineLimit(2...4)
                        .frame(width: 280)
                    HStack {
                        Button("Cancel") {
                            auditVM.feedbackDraftNote = ""
                            auditVM.feedbackPopoverMessageID = nil
                        }
                        .controlSize(.small)
                        Spacer()
                        Button("Save to Memory") {
                            let note = auditVM.feedbackDraftNote
                            let pos = auditVM.feedbackDraftIsPositive
                            auditVM.feedbackDraftNote = ""
                            auditVM.feedbackPopoverMessageID = nil
                            onRate(pos, note)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.agentAmber)
                        .controlSize(.small)
                        .disabled(auditVM.feedbackDraftNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(12)
            }

            Spacer()
        }
        .padding(.top, 2)
    }
}

// MARK: - Clean Multi-Paragraph Markdown Rendering

struct MarkdownMessageText: View {
    let text: String

    var body: some View {
        let blocks = text
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                let lines = block.components(separatedBy: .newlines)
                if lines.count > 1 {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(LocalizedStringKey(line))
                                .font(.body)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                } else {
                    Text(LocalizedStringKey(block))
                        .font(.body)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

// MARK: - Shared Interactive Proposal Diff Card (Used by Baker Chat & Bake Coach)

struct ConsultantProposalCard: View {
    let proposal: BakerConsultantProposal
    let recipeVM: RecipeViewModel
    @Bindable var auditVM: RecipeAuditViewModel
    let isRecipeApplied: Bool
    let isProcessApplied: Bool
    let isFullyApplied: Bool
    let onApply: (ProposalApplyScope) -> Void

    private var isProcessExpanded: Bool {
        !auditVM.collapsedChatProcessProposalIDs.contains(proposal.id)
    }

    var body: some View {
        let recipeDiffs = buildRecipeDiffs()

        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label(proposal.kindLabel.uppercased(), systemImage: kindIcon)
                    .font(.system(size: 9.5, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(kindColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(kindColor)

                Spacer()

                if isFullyApplied {
                    Label("Staged in Workspace", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.agentTeal)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(proposal.title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)

                if !proposal.rationale.isEmpty {
                    Text(proposal.rationale)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !recipeDiffs.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("RECIPE ALTERATIONS")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.agentAmber)

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(recipeDiffs) { diff in
                            HStack(spacing: 6) {
                                Text(diff.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 6)
                                if let before = diff.before, !before.isEmpty, before != diff.after {
                                    Text(before)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                        .strikethrough()
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(Color.agentAmber)
                                }
                                Text(diff.after)
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }

            if let process = proposal.process, process.hasChanges {
                VStack(alignment: .leading, spacing: 5) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            if isProcessExpanded {
                                auditVM.collapsedChatProcessProposalIDs.insert(proposal.id)
                            } else {
                                auditVM.collapsedChatProcessProposalIDs.remove(proposal.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isProcessExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text("PROCESS UPDATE")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.agentTeal)
                            Text("· \(process.modeSummaryLabel)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isProcessExpanded {
                        processPreviewBox(process)
                    }
                }
            }

            Divider()

            actionBar
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isFullyApplied ? Color.agentTeal.opacity(0.06) : Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 11)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(
                    isFullyApplied ? Color.agentTeal.opacity(0.45) : kindColor.opacity(0.40),
                    lineWidth: 1.1
                )
        )
    }

    @ViewBuilder
    private func processPreviewBox(_ process: RecipeProcessChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let steps = process.steps, !steps.isEmpty {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                    HStack(alignment: .top, spacing: 6) {
                        if process.mode == .replaceSteps {
                            Text("\(idx + 1)")
                                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(Color.agentTeal)
                                .frame(width: 16, height: 16)
                                .background(Color.agentTeal.opacity(0.14), in: Circle())
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.agentTeal)
                                .padding(.top, 2)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            if !step.phase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(step.phase.uppercased())
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(Color.agentTeal)
                            }
                            Text(step.instruction)
                                .font(.caption2)
                                .lineSpacing(1.2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }

                    if idx < steps.count - 1 {
                        Divider().opacity(0.4)
                    }
                }
            } else if let noteText = process.noteText {
                Text(noteText)
                    .font(.caption2)
                    .lineSpacing(1.3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.agentBorder.opacity(0.55), lineWidth: 1))
    }

    @ViewBuilder
    private var actionBar: some View {
        if proposal.hasRecipeChanges && proposal.hasProcessChanges {
            HStack(spacing: 7) {
                Button {
                    onApply(.all)
                } label: {
                    Label(isFullyApplied ? "Re-apply All" : "Apply All", systemImage: isFullyApplied ? "checkmark" : "wand.and.stars")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(isFullyApplied ? .agentTeal : .agentAmber)
                .controlSize(.small)

                Button {
                    onApply(.recipeOnly)
                } label: {
                    Label(isRecipeApplied ? "Recipe ✓" : "Recipe Only", systemImage: "slider.horizontal.3")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    onApply(.processOnly)
                } label: {
                    Label(isProcessApplied ? "Process ✓" : "Process Only", systemImage: "list.bullet.clipboard")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()
            }
        } else if proposal.hasRecipeChanges {
            HStack {
                Spacer()
                Button {
                    onApply(.recipeOnly)
                } label: {
                    Label(
                        isRecipeApplied ? "Incorporated in Recipe" : "Incorporate into Recipe",
                        systemImage: isRecipeApplied ? "checkmark.circle.fill" : "wand.and.stars"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(isRecipeApplied ? .agentTeal : .agentAmber)
                .controlSize(.small)
            }
        } else if proposal.hasProcessChanges {
            HStack {
                Spacer()
                Button {
                    onApply(.processOnly)
                } label: {
                    Label(
                        isProcessApplied ? "Incorporated in Process" : "Incorporate into Process",
                        systemImage: isProcessApplied ? "checkmark.circle.fill" : "square.and.pencil"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.agentTeal)
                .controlSize(.small)
            }
        }
    }

    private func buildRecipeDiffs() -> [ChangeDiffItem] {
        var diffs: [ChangeDiffItem] = []
        if let formula = proposal.formula {
            diffs.append(contentsOf: formula.diffItems(
                currentInput: recipeVM.currentInput,
                currentSolved: recipeVM.solved,
                currentLoafCount: recipeVM.loafCount
            ))
        }
        if let metadata = proposal.metadata {
            diffs.append(contentsOf: metadata.diffItems(currentContext: recipeVM.bakingContext))
        }
        return diffs
    }

    private var kindIcon: String {
        switch (proposal.hasRecipeChanges, proposal.hasProcessChanges) {
        case (true, true): return "wand.and.stars"
        case (true, false): return "slider.horizontal.3"
        case (false, true): return "list.bullet.clipboard"
        case (false, false): return "sparkles"
        }
    }

    private var kindColor: Color {
        switch (proposal.hasRecipeChanges, proposal.hasProcessChanges) {
        case (true, true): return .agentAmber
        case (true, false): return .agentAmber
        case (false, true): return .agentTeal
        case (false, false): return .secondary
        }
    }
}
