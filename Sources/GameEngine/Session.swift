import Foundation

/// The current game session (DESIGN.md §5, §14): a history ring buffer plus the drawn-oracle set for
/// no-repeat sampling. "Session" = since the last New game / Purge.
public final class Session {
    public private(set) var history: [HistoryEntry] = []
    public private(set) var drawnOracleIDs: Set<String> = []
    public let startedAt: Date
    /// Ring-buffer storage capacity; appends beyond this drop the oldest entries.
    public var capacity: Int

    public init(capacity: Int = 200, startedAt: Date = Date()) {
        self.capacity = max(1, capacity)
        self.startedAt = startedAt
    }

    /// Append a generated pick, capping the buffer and tracking the oracle_id for no-repeat.
    public func record(_ entry: HistoryEntry) {
        history.append(entry)
        if history.count > capacity {
            history.removeFirst(history.count - capacity)
        }
        drawnOracleIDs.insert(entry.oracleID)
    }

    /// Clear history and the no-repeat set — the "New game" / Purge action (§9).
    public func purge() {
        history.removeAll()
        drawnOracleIDs.removeAll()
    }

    /// The most recent `n` entries (newest last), for the history view's "last N" setting.
    public func recent(_ n: Int) -> [HistoryEntry] {
        Array(history.suffix(max(0, n)))
    }
}
