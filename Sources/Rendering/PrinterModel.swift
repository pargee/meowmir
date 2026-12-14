import Foundation

/// A printer profile (DESIGN.md §7/§8, ADR-0005). The renderer is **parameterized by width** so a future
/// 576px/80mm model "just works"; MX06 is the only tested v1 profile.
public struct PrinterModel: Sendable, Equatable {
    public let name: String
    public let widthPixels: Int
    public let dpi: Int

    public init(name: String, widthPixels: Int, dpi: Int) {
        self.name = name; self.widthPixels = widthPixels; self.dpi = dpi
    }

    /// 58mm paper → fixed 384px printable width at ~203 DPI.
    public static let mx06 = PrinterModel(name: "MX06", widthPixels: 384, dpi: 203)

    /// MXW01 / V5X-family (newer protocol, separate data characteristic). Same 58mm / 384px geometry.
    public static let mxw01 = PrinterModel(name: "MXW01", widthPixels: 384, dpi: 203)

    /// "Card height" target in pixels (~88mm) for this model's DPI/width.
    public var cardHeightPixels: Int {
        // 384px ≈ 48mm; a real card is ~88mm tall → ~704px on the strip.
        Int((Double(widthPixels) * 88.0 / 48.0).rounded())
    }
}
