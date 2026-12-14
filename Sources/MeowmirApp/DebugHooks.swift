#if DEBUG
import Foundation

/// Launch-argument hooks for screenshots and inspection, e.g.
/// `xcrun simctl launch <device> com.pargee.meowmir -tab=3 -howToPlayOnLaunch`.
///
/// Supported: `-generateOnLaunch`, `-revealOnLaunch`, `-customSetupOnLaunch`, `-howToPlayOnLaunch`,
/// `-printerSettingsOnLaunch`, `-tab=N`. Several screens — the card moment, the Custom filters sheet, the
/// rules sheet — are otherwise only reachable by tapping, which makes them awkward to capture or verify.
///
/// Each hook fires **once per process**. They're driven from `.onAppear`, which runs again every time a view
/// is revisited: navigating back from a pushed screen, or switching tabs. Without the latch, returning to
/// Settings from the disclosure page re-presented the rules sheet you had just dismissed.
@MainActor
enum DebugHooks {
    private static var fired: Set<String> = []

    /// Run `action` if `flag` was passed and hasn't fired yet.
    static func once(_ flag: String, _ action: () -> Void) {
        guard ProcessInfo.processInfo.arguments.contains(flag), fired.insert(flag).inserted else { return }
        action()
    }

    /// Read `-tab=2` as `2`, once.
    static func intValue(forPrefix prefix: String) -> Int? {
        guard let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }),
              fired.insert(prefix).inserted else { return nil }
        return Int(argument.dropFirst(prefix.count))
    }
}
#endif
