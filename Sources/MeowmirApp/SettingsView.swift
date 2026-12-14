#if canImport(SwiftUI)
import SwiftUI
import CoreGraphics
import CardDB
import GameEngine
import Rendering

/// Settings (DESIGN.md §9/§16): game mode + Custom axes, device print options, data, support. Custom-only
/// rows are hidden in Classic.
@available(iOS 17, macOS 14, *)
struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var showRules = false

    var body: some View {
        Form {
            Section {
                Button("How to play") { showRules = true }
            } header: {
                Text("Game")
            } footer: {
                Text("Choose Classic or Custom on the Generate screen. Custom's filters (types, colors, "
                     + "format, and limits) apply to the whole game and can be saved as named presets.")
            }

            Section("Printer") { PrinterSettings(model: model) }

            Section("Print layout") {
                LivePrintLayoutPreview(model: model)
                    .listRowInsets(EdgeInsets())

                describedRow("Draw mana as card-like pips, or as plain text like {2}{R}.") {
                    Picker("Mana symbols", selection: $model.printerState.renderOptions.manaMode) {
                        Text("Symbols").tag(ManaMode.symbols); Text("Text").tag(ManaMode.text)
                    }
                }
                describedRow("Include the card’s art on the printed token.") {
                    Toggle("Card art", isOn: $model.printerState.renderOptions.artEnabled)
                }
                describedRow("Drives the oracle and type lines — bigger text means a longer ticket.") {
                    Picker("Text size", selection: $model.printerState.renderOptions.textSize) {
                        Text("Small").tag(TextSize.small)
                        Text("Medium").tag(TextSize.medium)
                        Text("Large").tag(TextSize.large)
                    }
                }
                describedRow("Drop the italic rules-reminder text in parentheses.") {
                    Toggle("Strip reminder text", isOn: $model.printerState.renderOptions.stripReminderText)
                }
                describedRow("Print both faces of a double-faced card head-to-head so you can fold the slip.") {
                    Toggle("Fold double-faced cards", isOn: $model.printerState.renderOptions.foldDFC)
                }
            }

            Section("Fairness") {
                describedRow("Commit-and-reveal seeding lets an opponent verify that a card was not chosen "
                          + "selectively.") {
                    Toggle("Provably fair", isOn: $model.provablyFairEnabled)
                }
                if model.provablyFairEnabled, let reveal = model.lastSeedReveal {
                    Text(reveal).font(.caption.monospaced()).textSelection(.enabled)
                }
            }

            Section {
                LabeledContent("Card data", value: "v\(model.dataState.dbVersion)")
                LabeledContent("Cards", value: model.dataState.cardCount.formatted())

                if let progress = model.dataState.refreshProgress {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: progress.fraction)
                        Text(progress.message).font(.caption).foregroundStyle(.secondary)
                    }
                } else if model.dataState.updateAvailable {
                    describedRow("Downloads the latest cards from Scryfall and rebuilds the database on "
                                 + "this device. Needs Wi-Fi and a minute or two.") {
                        Button("Fetch latest cards") { Task { await model.refreshCardData() } }
                    }
                } else {
                    Button("Check for new cards") { Task { await model.checkForCardUpdates() } }
                }

                if let error = model.dataState.refreshError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text("Data")
            } footer: {
                if model.dataState.updateAvailable {
                    Label("New cards are available.", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section("About") {
                NavigationLink("Printers & paper") { PrintersAndPaperView() }
                NavigationLink("Credits") { CreditsView() }
                NavigationLink("Personal-use disclosure") { DisclosureView() }
            }

            #if DEBUG
            Section("Debug") {
                Toggle("Force a transform card on Generate", isOn: $model.debugForceTransform)
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .sheet(isPresented: $showRules) { RulesReferenceView(model: model) }
        #if DEBUG
        .onAppear { DebugHooks.once("-howToPlayOnLaunch") { showRules = true } }
        #endif
    }

}

/// Live WYSIWYG 1-bit thermal slip preview inside Settings → Print layout. Re-renders the exact 384px
/// `TokenRenderer` bitmap whenever any layout toggle changes.
@available(iOS 17, macOS 14, *)
struct LivePrintLayoutPreview: View {
    @Bindable var model: AppModel
    @State private var sampleCard: Card?
    @State private var slipImage: CGImage?

    var body: some View {
        VStack(spacing: 8) {
            ThermalSlipView(image: slipImage, maxWidth: 210)
            Text("Live 384px · 203 DPI thermal preview")
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.inkTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Theme.recessed)
        .task(id: model.printerState.renderOptions) {
            let card = sampleCard ?? model.samplePreviewCard()
            sampleCard = card
            if let card {
                slipImage = (await model.renderSlipPreview(card: card))?.image
            }
        }
    }
}

/// A setting row with its description tucked directly underneath it (rather than a section-wide footer).
@available(iOS 17, macOS 14, *)
@ViewBuilder
func describedRow<Control: View>(
    _ description: String, @ViewBuilder _ control: () -> Control
) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        control()
        Text(description).font(.caption).foregroundStyle(.secondary)
    }
}

/// The Printer rows. Defined once and used both by Settings and by the sheet the status chip opens on the
/// Generate screen, so the two can't drift apart.
@available(iOS 17, macOS 14, *)
struct PrinterSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        describedRow("Pair or disconnect a Bluetooth thermal printer.") {
            NavigationLink(model.printerState.statusLabel) { PrinterPairingView(model: model) }
        }
        describedRow("Print each card as soon as it is revealed.") {
            Toggle("Print automatically", isOn: $model.printerState.printIntent)
                .disabled(!model.printerState.isConnected)
        }
        describedRow("Instants and sorceries are cast rather than turned into tokens. Print them only "
                     + "if you want a reference slip.") {
            Toggle("Include instants & sorceries",
                   isOn: $model.printerState.autoPrintInstantsSorceries)
                .disabled(!model.printerState.isConnected || !model.printerState.printIntent)
        }
    }
}

/// Printer settings as a sheet, reached by tapping the status chip on the Generate screen — so pairing and
/// the print toggles are one tap away mid-game rather than a trip through the Settings tab.
@available(iOS 17, macOS 14, *)
struct PrinterSettingsSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { PrinterSettings(model: model) }
                .navigationTitle("Printer")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

@available(iOS 17, macOS 14, *)
struct FormatPicker: View {
    @Bindable var model: AppModel
    private let formats = ["standard", "pioneer", "modern", "pauper", "legacy", "vintage", "commander"]
    var body: some View {
        Picker("Format", selection: Binding(
            get: { model.config.format?.format ?? "all" },
            set: { model.config.format = $0 == "all" ? nil : FormatLegality(format: $0) })) {
            Text("All cards").tag("all")
            ForEach(formats, id: \.self) { Text($0.capitalized).tag($0) }
        }
        if model.config.format != nil {
            Toggle("Include banned", isOn: Binding(
                get: { model.config.format?.includeBanned ?? false },
                set: { model.config.format?.includeBanned = $0 }))
        }
    }
}

@available(iOS 17, macOS 14, *)
struct RarityPicker: View {
    @Bindable var model: AppModel
    private let rarities = ["common", "uncommon", "rare", "mythic"]
    var body: some View {
        ForEach(rarities, id: \.self) { rarity in
            Toggle(rarity.capitalized, isOn: Binding(
                get: { model.config.rarities.contains(rarity) },
                set: { on in if on { model.config.rarities.insert(rarity) } else { model.config.rarities.remove(rarity) } }))
        }
    }
}

@available(iOS 17, macOS 14, *)
struct BanlistEditor: View {
    @Bindable var model: AppModel
    var body: some View {
        List {
            if model.config.banlist.isEmpty { Text("No banned cards").foregroundStyle(.secondary) }
            ForEach(model.config.banlist.sorted(), id: \.self) { id in
                Text(model.cardName(id))
                    .swipeActions { Button("Unban", role: .destructive) { model.unban(id) } }
            }
        }
        .navigationTitle("Banlist")
    }
}

/// How to play (DESIGN.md §1, §5, §8; ADR 0002). Leads with the real Momir Vig Vanguard card — the avatar
/// this app stands in for — and quotes its oracle text rather than paraphrasing it, then covers the format,
/// the turn loop, and this app's departures from classic Momir Basic.
@available(iOS 17, macOS 14, *)
struct RulesReferenceView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var avatar: CGImage?

    private var config: GameConfig { model.config }

    var body: some View {
        NavigationStack {
            List {
                Section { avatarCard.listRowBackground(Color.clear) }

                Section("The format") {
                    Text("In Momir Basic, each player's deck is 60 basic lands. No other cards are used, and "
                         + "the game is played under the normal rules of Magic.")
                    Text("All players share the avatar shown above. It increases your starting life total by "
                         + "4, so each player begins at 24.")
                    Text("Meowmir performs the avatar's ability for you.")
                }

                Section("Each turn") {
                    step(1, "Play a land as normal.")
                    step(2, "Once each turn, at sorcery speed, you may activate the avatar by discarding a "
                            + "card and paying {X}.")
                    step(3, "Enter that value of X as the mana value, then tap Generate.")
                    step(4, "The card stays face down until you tap to reveal it.")
                    step(5, "If a printer is connected, the token prints while the card is face down.")
                }

                Section("What you get") {
                    Text("Permanents enter the battlefield as a token copy. The printed slip represents that "
                         + "token. Discard the slip when the token leaves the battlefield.")
                    if config.mode == .custom {
                        Text("Instants and sorceries cannot be tokens. Meowmir treats them as a single copy "
                             + "that is cast immediately. This is a house rule and is still experimental.")
                    }
                }

                Section("Modes") {
                    // Explicit .bold() rather than "**Classic**": markdown is only parsed when the string is
                    // a single literal, so the moment a line is wrapped with `+` it resolves to the verbatim
                    // Text(String) initializer and the asterisks render as themselves.
                    Text("Classic").bold() + Text(" follows Momir Basic: creature cards only.")
                    Text("Custom").bold()
                        + Text(" allows any nonland card type. It can also include lands, which are "
                               + "restricted to a single mana value because lands have no mana value of "
                               + "their own.")
                    if config.mode == .custom, config.landBucketEnabled {
                        Text("Lands are currently available at X = \(config.landCost).")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Notes") {
                    Text("X = 0 is a normal activation. You still discard a card.")
                    Text("Cards are not filtered for power level or playability. Some results will not do "
                         + "anything useful, such as an Aura with no legal target. Resolve these at the "
                         + "table.")
                    Text("To let an opponent verify that a card was not chosen selectively, enable Provably "
                         + "fair in Settings.")
                }
            }
            .navigationTitle("How to play")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { avatar = (await model.momirAvatarImage())?.image }
        }
    }

    /// The avatar card image with its oracle text underneath. No fixed aspect ratio — Vanguard cards aren't
    /// shaped like normal cards, so the intrinsic size decides.
    @ViewBuilder private var avatarCard: some View {
        VStack(spacing: 12) {
            Group {
                if let avatar {
                    Image(decorative: avatar, scale: 1)
                        .resizable()
                        .scaledToFit()
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.quaternary)
                        .frame(height: 180)
                        .overlay(ProgressView())
                }
            }
            .frame(maxWidth: 260)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Only as a fallback: when the image is up, the ability is already legible on the card itself,
            // and repeating it underneath is just noise.
            if avatar == nil, let text = model.momirAvatar?.oracleText, !text.isEmpty {
                Text(text)
                    .font(.callout.italic())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .trailing)
            Text(text)
        }
    }
}
#endif
