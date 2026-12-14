import Foundation

/// Flow-control gate for the printer's `ae02` pause/resume (DESIGN.md §7). The print loop awaits
/// `waitUntilOpen()` before each row; pause/resume notifications toggle it. An actor so it's race-free.
public actor FlowGate {
    private var open = true
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public var isOpen: Bool { open }

    public func pause() { open = false }

    public func resume() {
        open = true
        let resumers = waiters
        waiters.removeAll()
        for w in resumers { w.resume() }
    }

    /// Suspends until the gate is open (returns immediately if already open).
    public func waitUntilOpen() async {
        if open { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
