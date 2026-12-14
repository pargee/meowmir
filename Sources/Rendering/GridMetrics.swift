import Foundation

/// Fixed monospace grid metrics shared by the deterministic measurer and the renderer, so the rasterized
/// output lands on the same grid the layout measured. Tuned for ~28–40 chars across a 384px strip (§8).
/// (The production condensed print font is a later asset swap — ADR-0011.)
public struct GridMetrics: Sendable, Equatable {
    public let char: Int    // monospace advance width
    public let line: Int    // baseline-to-baseline line height
    public let symbol: Int  // square pip size in symbol mode

    public static func of(_ size: TextSize) -> GridMetrics {
        switch size {
        case .small: return GridMetrics(char: 10, line: 22, symbol: 22)
        case .medium: return GridMetrics(char: 12, line: 26, symbol: 26)
        case .large: return GridMetrics(char: 16, line: 34, symbol: 34)
        }
    }
}
