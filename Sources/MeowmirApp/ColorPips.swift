#if canImport(SwiftUI)
import SwiftUI
import CardDB

/// Mana glyph codepoints in the bundled OFL "Mana" font (Andrew Gioia). The base glyphs are the symbol
/// shapes (sun, drop, skull, flame, tree, ◇) — we set the circle ourselves.
enum ManaGlyphs {
    static func color(_ c: CardDB.Color) -> String {
        switch c {
        case .white: return "\u{e600}"; case .blue: return "\u{e601}"; case .black: return "\u{e602}"
        case .red:   return "\u{e603}"; case .green: return "\u{e604}"
        }
    }
    static let colorless = "\u{e904}"
    static let tap = "\u{e61a}"
}

/// The Custom color-pool selector (DESIGN.md §5): the five mana symbols as colored pips, plus a colorless
/// ({C}) pip that toggles whether colorless cards come along. Distinct glyph shapes keep it colorblind-safe.
/// `CardDB.Color` is qualified to avoid clashing with `SwiftUI.Color`.
@available(iOS 17, macOS 14, *)
struct ColorPips: View {
    @Bindable var model: AppModel
    var pipSize: CGFloat = 38

    var body: some View {
        // No heading of its own — the enclosing Form Section or tray supplies it.
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: pipSize < 36 ? 8 : 10) {
                ForEach(CardDB.Color.allCases, id: \.self) { color in
                    pip(ManaGlyphs.color(color), on: selectedColors.contains(color),
                        palette: Self.palette(color), label: name(color)) { toggleColor(color) }
                }
                pip(ManaGlyphs.colorless, on: colorlessOn,
                    palette: (SwiftUI.Color(white: 0.64), .black), label: "Colorless") { toggleColorless() }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func pip(_ glyph: String, on: Bool, palette: (bg: SwiftUI.Color, fg: SwiftUI.Color),
                     label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(.custom("Mana", size: pipSize * 0.62))
                .frame(width: pipSize, height: pipSize)
                .background(on ? AnyShapeStyle(palette.bg) : AnyShapeStyle(Theme.recessed), in: Circle())
                .foregroundStyle(on ? AnyShapeStyle(palette.fg) : AnyShapeStyle(Theme.inkSecondary))
                .opacity(on ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "selected" : "off")
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }

    // MARK: - Pool state (derived from the selection)

    private var pool: ColorPool? { model.selection.colors }
    private var selectedColors: Set<CardDB.Color> { pool?.colors ?? Set(CardDB.Color.allCases) }
    private var colorlessOn: Bool { pool.map { $0.colorlessMode != .exclude } ?? true }

    private func toggleColor(_ c: CardDB.Color) {
        var cols = selectedColors
        if cols.contains(c) { cols.remove(c) } else { cols.insert(c) }
        apply(colors: cols, colorless: colorlessOn)
    }
    private func toggleColorless() { apply(colors: selectedColors, colorless: !colorlessOn) }

    private func apply(colors: Set<CardDB.Color>, colorless: Bool) {
        if colors.count == CardDB.Color.allCases.count, colorless {
            model.selection.colors = nil                                          // no restriction
        } else if colors.isEmpty, colorless {
            model.selection.colors = ColorPool(colors: [], colorlessMode: .only)  // colorless only
        } else {
            model.selection.colors = ColorPool(colors: colors,
                                               colorlessMode: colorless ? .include : .exclude)
        }
    }

    private func name(_ c: CardDB.Color) -> String {
        switch c {
        case .white: return "White"; case .blue: return "Blue"; case .black: return "Black"
        case .red: return "Red"; case .green: return "Green"
        }
    }

    /// Mana-pip background + glyph color. White's cream is deepened from the usual near-white so the disc
    /// holds its edge against a light Form row without needing a stroke around it.
    static func palette(_ c: CardDB.Color) -> (bg: SwiftUI.Color, fg: SwiftUI.Color) {
        switch c {
        case .white: return (SwiftUI.Color(red: 0.925, green: 0.867, blue: 0.678), .black)
        case .blue:  return (SwiftUI.Color(red: 0.16, green: 0.45, blue: 0.72), .white)
        case .black: return (SwiftUI.Color(red: 0.20, green: 0.18, blue: 0.17), .white)
        case .red:   return (SwiftUI.Color(red: 0.78, green: 0.25, blue: 0.18), .white)
        case .green: return (SwiftUI.Color(red: 0.28, green: 0.55, blue: 0.24), .white)
        }
    }
}
#endif
