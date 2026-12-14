import Foundation

/// Cost/inline symbols as card-like glyphs or plain text (DESIGN.md §8).
public enum ManaMode: Sendable, Equatable { case symbols, text }

/// Oracle/type-line text size (DESIGN.md §8). Bigger text ⇒ longer ticket (length grows to fit).
public enum TextSize: Sendable, Equatable, CaseIterable { case small, medium, large }

/// Proxy length mode (DESIGN.md §8).
public enum LengthMode: Sendable, Equatable {
    case condensed     // tightest legible layout, minimal whitespace (default)
    case cardHeight    // pad to ~a real card's height (~700px @ 203 DPI on a 384px strip)
    case fitToText     // run as long as needed; never truncate
}

/// All print-layout toggles (DESIGN.md §8/§9, Settings → Device).
public struct RenderOptions: Sendable, Equatable {
    public var artEnabled: Bool
    public var manaMode: ManaMode
    public var textSize: TextSize
    public var lengthMode: LengthMode
    public var stripReminderText: Bool
    public var foldDFC: Bool

    public init(
        artEnabled: Bool = true, manaMode: ManaMode = .symbols, textSize: TextSize = .medium,
        lengthMode: LengthMode = .condensed, stripReminderText: Bool = true, foldDFC: Bool = true
    ) {
        self.artEnabled = artEnabled; self.manaMode = manaMode; self.textSize = textSize
        self.lengthMode = lengthMode; self.stripReminderText = stripReminderText; self.foldDFC = foldDFC
    }

    public static let `default` = RenderOptions()
}
