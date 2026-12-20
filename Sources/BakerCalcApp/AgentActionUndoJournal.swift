import Foundation
import BakerCalcCore

/// Records reversible pre-mutation snapshots for every agentic tool call so any single action
/// or an entire approved end-to-end plan turn can be undone in one click.
@MainActor
public final class AgentActionUndoJournal {
    public struct Entry {
        public let token: String
        public let turnGroupID: String
        public let label: String
        public var isUndone: Bool
        let undoBlock: @MainActor () throws -> Void
    }

    private var entries: [Entry] = []
    private let maxEntries = 100

    public init() {}

    @discardableResult
    public func record(
        turnGroupID: String,
        label: String,
        undoBlock: @escaping @MainActor () throws -> Void
    ) -> String {
        let token = UUID().uuidString
        entries.append(Entry(
            token: token,
            turnGroupID: turnGroupID,
            label: label,
            isUndone: false,
            undoBlock: undoBlock
        ))
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        return token
    }

    public func canUndo(token: String) -> Bool {
        entries.first(where: { $0.token == token })?.isUndone == false
    }

    public func canUndoTurn(groupID: String) -> Bool {
        entries.contains { $0.turnGroupID == groupID && !$0.isUndone }
    }

    /// Reverts a single recorded agent mutation by `token`.
    @discardableResult
    public func undo(token: String) throws -> String? {
        guard let idx = entries.firstIndex(where: { $0.token == token }), !entries[idx].isUndone else {
            return nil
        }
        try entries[idx].undoBlock()
        entries[idx].isUndone = true
        return entries[idx].label
    }

    /// Reverts every un-undone mutation in `turnGroupID` in reverse execution order.
    @discardableResult
    public func undoTurn(groupID: String) throws -> [String] {
        var undoneTokens: [String] = []
        for idx in entries.indices.reversed() where entries[idx].turnGroupID == groupID && !entries[idx].isUndone {
            try entries[idx].undoBlock()
            entries[idx].isUndone = true
            undoneTokens.append(entries[idx].token)
        }
        return undoneTokens
    }

    public func clear() {
        entries.removeAll()
    }
}
