#if canImport(SwiftUI)
import SwiftUI
import GameEngine
import CardDB

@available(iOS 17, macOS 14, *)
public struct PlayView: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSetup = false
    @State private var showRules = false
    @State private var stashedCustom = GameConfig.customDefault   // remember Custom config across mode toggles
    @State private var stashedFilters = CustomFilters()
    /// Mana values that have fewer than `minEligible` cards under the active filters (dimmed on the ruler).
    @State private var emptyMVs: Set<Int> = []

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                VStack(spacing: 12) {
                    modeRow

                    if model.config.mode == .classic {
                        Spacer(minLength: 4)
                    }

                    ManaValueInstrument(
                        value: $model.selection.manaValue,
                        range: 0...model.maxCMC,
                        eligibleCount: model.eligibleCount,
                        canGenerate: model.canGetCard,
                        isClassic: model.config.mode == .classic,
                        landEnabled: model.landChipVisible,
                        landCost: model.config.landCost,
                        landSelectedOnly: isLandOnlySelected,
                        formatLabel: model.config.format?.format.capitalized,
                        emptyMVs: emptyMVs
                    )

                    if model.config.mode == .classic {
                        classicContextStrip
                        Spacer(minLength: 4)
                    } else {
                        inlineCustomTray
                    }

                    if let notice = model.notice {
                        Text(notice)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.amber)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                            .background(Theme.amberSoft, in: RoundedRectangle(cornerRadius: 10))
                    }

                    actionDock
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showSetup) { CustomSetupView(model: model) }
        .sheet(isPresented: $showRules) { RulesReferenceView(model: model) }
        .onAppear {
            recomputeEmptyMVs()
            #if DEBUG
            DebugHooks.once("-customSetupOnLaunch") {
                modeBinding.wrappedValue = 1
                showSetup = true
            }
            #endif
        }
        .onChange(of: rulerFilterKey) { _, _ in recomputeEmptyMVs() }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Theme.accentSoft)
                    CatPrinterMark(color: Theme.accent, lineWidth: 1.8)
                        .frame(width: 18, height: 18)
                }
                .frame(width: 28, height: 28)

                Text("Meowmir")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Meowmir")
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            Button { showRules = true } label: {
                Text("?")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("How to play")

            PrinterStatusChip(model: model)
        }
    }

    // MARK: - Mode Switcher Row

    private var modeRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                modeSegment(title: "Classic", selected: model.config.mode == .classic) {
                    withAnimation(.snappy(duration: 0.2)) { modeBinding.wrappedValue = 0 }
                }
                modeSegment(title: "Custom", selected: model.config.mode == .custom) {
                    withAnimation(.snappy(duration: 0.2)) { modeBinding.wrappedValue = 1 }
                }
            }
            .padding(3)
            .background(Theme.recessed, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border, lineWidth: 1))

            if model.config.mode == .custom {
                Button { showSetup = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("Rules")
                            .font(.system(size: 12.5, weight: .semibold))
                        if activeCustomRuleCount > 0 {
                            Text("\(activeCustomRuleCount)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Theme.accent, in: Capsule())
                        }
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Custom rules and presets")
            }
        }
    }

    private func modeSegment(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Theme.ink : Theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 9)
                            .fill(Theme.surface)
                            .shadow(color: Theme.cardShadowColor, radius: 2, y: 1)
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border, lineWidth: 0.5))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Classic Context Strip

    private var classicContextStrip: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Momir Basic · Raw Pool")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("Uniform 1-per-oracle · No auto-bans")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.inkSecondary)
            }
            Spacer(minLength: 6)
            if let last = model.lastRevealed {
                Button { model.presentHistory(last) } label: {
                    Text("Last: \(model.cardName(last.oracleID))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 145, alignment: .trailing)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
    }

    // MARK: - Inline Custom Filter Tray

    private var inlineCustomTray: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("CARD TYPES")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(Theme.inkTertiary)
                Spacer()
                Text(typeSummaryText)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    inlineTypePill("All", active: model.selection.typeSelection == .all) {
                        model.selectAllTypes()
                    }
                    ForEach(model.config.allowedTypes.sorted(), id: \.self) { type in
                        let selected = selectedTypeSet.contains(type)
                        let available = model.isTypeAvailable(type)
                        inlineTypePill(type.capitalized, active: selected, dimmed: !available && !selected) {
                            model.toggleType(type)
                        }
                    }
                    if model.landChipVisible {
                        landInlinePill
                    }
                }
            }

            HStack {
                Text("MANA POOL")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(Theme.inkTertiary)
                Spacer()
                Text(colorSummaryText)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .padding(.top, 2)

            ColorPips(model: model, pipSize: 34)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.border, lineWidth: 1))
        .shadow(color: Theme.cardShadowColor, radius: 10, y: 4)
    }

    private func inlineTypePill(_ title: String, active: Bool, dimmed: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? .white : Theme.ink)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? Theme.accent : Theme.recessed, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? Color.clear : Theme.border, lineWidth: 1))
                .opacity(dimmed ? 0.45 : 1)
        }
        .buttonStyle(.plain)
    }

    private var landInlinePill: some View {
        let unlocked = model.landChipAvailable
        let active = unlocked && model.selection.landSelected
        return Button {
            if unlocked {
                model.toggleLand()
            } else {
                // One-tap shortcut: jump straight to landCost and enable Land!
                model.selection.manaValue = model.config.landCost
                if !model.selection.landSelected { model.toggleLand() }
            }
        } label: {
            Text(unlocked ? "✦ Land" : "Land (X=\(model.config.landCost))")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? .white : (unlocked ? Theme.printerGreen : Theme.inkTertiary))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    active ? Theme.printerGreen : (unlocked ? Theme.printerGreenSoft : Color.clear),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        unlocked ? Theme.printerGreen.opacity(active ? 0 : 0.4) : Theme.borderStrong,
                        style: StrokeStyle(lineWidth: 1, dash: unlocked ? [] : [3, 2])
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Action Dock

    private var actionDock: some View {
        VStack(spacing: 9) {
            if model.printerState.isConnected {
                HStack(spacing: 8) {
                    Image(systemName: "printer")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(model.printerState.printIntent ? Theme.printerGreen : Theme.inkSecondary)
                    Text(model.printerState.printIntent ? "Auto-print thermal slip" : "Screen only (save paper)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Toggle("", isOn: $model.printerState.printIntent)
                        .labelsHidden()
                        .tint(Theme.printerGreen)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Theme.border, lineWidth: 1))
            }

            Button {
                model.reduceMotion = reduceMotion
                model.getCard()
            } label: {
                HStack {
                    Text(ctaTitle)
                        .font(.system(size: 16, weight: .bold))
                        .tracking(-0.2)
                    Spacer()
                    HStack(spacing: 6) {
                        Text("\(model.selection.manaValue)")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 22, height: 22)
                            .background(Color.white, in: Circle())
                        Text(ctaTargetNoun)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.22), in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 54)
                .frame(maxWidth: .infinity)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: model.canGetCard ? Theme.accent.opacity(0.32) : .clear, radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .disabled(!model.canGetCard)
            .opacity(model.canGetCard ? 1 : 0.42)
        }
    }

    // MARK: - Helpers & Derived Labels

    private var willPrintCurrent: Bool {
        model.printerState.isConnected && model.printerState.printIntent
    }

    private var ctaTitle: String {
        guard model.canGetCard else { return "No Eligible Cards" }
        return willPrintCurrent ? "Generate & Print" : "Generate Card"
    }

    private var ctaTargetNoun: String {
        if model.config.mode == .classic { return "Creature" }
        if isLandOnlySelected { return "Land" }
        if case .types(let set) = model.selection.typeSelection, set.count == 1, !model.selection.landSelected,
           let only = set.first {
            return only.capitalized
        }
        return "Card"
    }

    private var isLandOnlySelected: Bool {
        if case .types(let set) = model.selection.typeSelection, set.isEmpty,
           model.selection.landSelected, model.landChipAvailable {
            return true
        }
        return false
    }

    private var selectedTypeSet: Set<String> {
        if case .types(let s) = model.selection.typeSelection { return s }
        return []
    }

    private var typeSummaryText: String {
        if isLandOnlySelected { return "Nonbasic lands" }
        switch model.selection.typeSelection {
        case .all: return "All nonland"
        case .types(let s):
            var parts = s.map(\.capitalized).sorted()
            if model.selection.landSelected && model.landChipAvailable { parts.append("Land") }
            return parts.isEmpty ? "—" : parts.joined(separator: ", ")
        }
    }

    private var colorSummaryText: String {
        guard let pool = model.selection.colors else { return "Any color" }
        var letters = CardDB.Color.allCases.filter { pool.colors.contains($0) }.map(\.letter)
        if pool.colorlessMode != .exclude { letters.append("C") }
        return letters.isEmpty ? "None" : letters.joined(separator: " ")
    }

    private var activeCustomRuleCount: Int {
        var n = 0
        if model.config.format != nil { n += 1 }
        if !model.config.rarities.isEmpty { n += 1 }
        if !model.config.banlist.isEmpty { n += 1 }
        if model.config.noRepeats { n += 1 }
        if model.config.mvCap != GameConfig.customDefault.mvCap { n += 1 }
        if model.config.minEligible != 1 { n += 1 }
        return n
    }

    /// Hash key representing everything that shapes bucket emptiness across MVs (excluding `manaValue` itself).
    private var rulerFilterKey: String {
        let tKey: String
        switch model.selection.typeSelection {
        case .all: tKey = "all"
        case .types(let s): tKey = s.sorted().joined(separator: ",")
        }
        return "\(model.config.mode)|\(model.config.mvCap)|\(model.config.minEligible)|\(model.config.format?.format ?? "")|\(model.config.rarities.sorted().joined())|\(model.config.banlist.count)|\(model.config.landBucketEnabled)|\(model.config.landCost)|\(tKey)|\(model.selection.landSelected)|\(colorSummaryText)"
    }

    private func recomputeEmptyMVs() {
        var empty: Set<Int> = []
        for mv in 0...model.maxCMC {
            if !model.hasEligibleCards(atManaValue: mv) { empty.insert(mv) }
        }
        emptyMVs = empty
    }

    private var modeBinding: Binding<Int> {
        Binding(
            get: { model.config.mode == .classic ? 0 : 1 },
            set: { sel in
                if sel == 0 {
                    if model.config.mode == .custom {
                        stashedCustom = model.config
                        stashedFilters = CustomFilters(types: model.selection.typeSelection,
                                                       land: model.selection.landSelected,
                                                       colors: model.selection.colors)
                    }
                    model.config = .classic
                    model.selection = Selection(manaValue: model.selection.manaValue, typeSelection: .all)
                } else {
                    model.config = stashedCustom
                    model.selection = Selection(manaValue: model.selection.manaValue,
                                                typeSelection: stashedFilters.types,
                                                colors: stashedFilters.colors,
                                                landSelected: stashedFilters.land)
                }
            }
        )
    }

    private struct CustomFilters {
        var types: TypeSelection = .all
        var land: Bool = false
        var colors: ColorPool? = nil
    }
}

// MARK: - Hero Mana Value Instrument Card

@available(iOS 17, macOS 14, *)
struct ManaValueInstrument: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let eligibleCount: Int
    let canGenerate: Bool
    let isClassic: Bool
    let landEnabled: Bool
    let landCost: Int
    let landSelectedOnly: Bool
    let formatLabel: String?
    let emptyMVs: Set<Int>

    var body: some View {
        VStack(spacing: 12) {
            // Top header: MANA VALUE + X pip + Live Odds Pill
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text("MANA VALUE")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.inkTertiary)
                    manaPip("X", size: 15)
                }

                Spacer(minLength: 4)

                oddsPill
            }

            // Center hero: Hardware − / Mana Medallion / Hardware +
            HStack(spacing: 24) {
                hardwareStepButton("minus", enabled: value > range.lowerBound) { value -= 1 }

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Theme.manaDiscTop, Theme.manaDiscBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(Circle().strokeBorder(Theme.borderStrong, lineWidth: 1.5))
                        .shadow(color: Theme.cardShadowColor, radius: 10, y: 4)

                    Circle()
                        .strokeBorder(Theme.borderStrong.opacity(0.6),
                                      style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .padding(6)

                    Text("\(value)")
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: Double(value)))
                }
                .frame(width: 108, height: 108)

                hardwareStepButton("plus", enabled: value < range.upperBound) { value += 1 }
            }
            .padding(.vertical, 4)
            .animation(.snappy(duration: 0.18), value: value)

            // Quick-Jump Mana Ruler (0...cap)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Array(range), id: \.self) { mv in
                            let isSelected = mv == value
                            let isLandTick = !isClassic && landEnabled && mv == landCost
                            let isEmpty = emptyMVs.contains(mv)
                            Button { value = mv } label: {
                                ZStack(alignment: .bottom) {
                                    Text("\(mv)")
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .strikethrough(isEmpty && !isSelected)
                                        .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                                        .frame(minWidth: 30, minHeight: 28)
                                        .padding(.horizontal, 3)
                                        .background(isSelected ? Theme.accent : Theme.pillFill,
                                                    in: RoundedRectangle(cornerRadius: 8))
                                        .opacity(isEmpty && !isSelected ? 0.42 : 1)

                                    if isLandTick {
                                        Circle()
                                            .fill(isSelected ? Color.white : Theme.printerGreen)
                                            .frame(width: 4, height: 4)
                                            .padding(.bottom, 2)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .id(mv)
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .onChange(of: value) { _, newVal in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(newVal, anchor: .center)
                    }
                }
            }

            // Subtle dashed footer reminder
            HStack {
                HStack(spacing: 5) {
                    Text("Discard a card, pay")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.inkSecondary)
                    manaPip("\(value)", size: 18)
                }
                Spacer()
                if !isClassic && landEnabled && value == landCost {
                    HStack(spacing: 4) {
                        Circle().fill(Theme.printerGreen).frame(width: 6, height: 6)
                        Text("Nonbasic Land available")
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.printerGreen)
                } else if !isClassic {
                    Text(landEnabled ? "Lands at X = \(landCost)" : (formatLabel ?? "All cards"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.inkSecondary)
                } else {
                    Text("Creatures only")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            .padding(.top, 6)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.clear)
                    .frame(height: 1)
                    .overlay(
                        LineShape()
                            .stroke(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22).fill(Theme.surface)
                DotGridBackground(spacing: 13, dotRadius: 0.85, color: Theme.border.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 22))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.border, lineWidth: 1))
        .shadow(color: Theme.cardShadowColor, radius: 14, y: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mana value")
        .accessibilityValue("\(value), \(eligibleCount) eligible")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if value < range.upperBound { value += 1 }
            case .decrement: if value > range.lowerBound { value -= 1 }
            @unknown default: break
            }
        }
    }

    private func manaPip(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size * 0.62, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [Theme.manaDiscTop, Theme.manaDiscBottom],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: Circle()
            )
            .overlay(Circle().strokeBorder(Theme.borderStrong, lineWidth: 0.8))
    }

    private var oddsPill: some View {
        let noun = isClassic ? "creature" : (landSelectedOnly ? "nonbasic land" : "card")
        let label: String = !canGenerate
            ? "\(eligibleCount) match · Empty bucket"
            : "\(eligibleCount.formatted()) \(noun)\(eligibleCount == 1 ? "" : "s") · 1 in \(eligibleCount.formatted())"

        return Text(label)
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(canGenerate ? Theme.inkSecondary : Theme.amber)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(canGenerate ? Theme.pillFill : Theme.amberSoft, in: Capsule())
    }

    private func hardwareStepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 54, height: 54)
                .background(Theme.hardwareKey, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.borderStrong, lineWidth: 1))
                .shadow(color: Theme.cardShadowColor, radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.32)
    }
}

private struct LineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// MARK: - Type control (wrapping chips — used in CustomSetupView)

@available(iOS 17, macOS 14, *)
struct TypeControl: View {
    @Bindable var model: AppModel
    private var types: [String] { model.config.allowedTypes.sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8) {
                Chip(label: "All", isOn: model.selection.typeSelection == .all) { model.selectAllTypes() }
                ForEach(types, id: \.self) { type in
                    Chip(label: type.capitalized, isOn: selectedSet().contains(type)) { model.toggleType(type) }
                }
                if model.landChipVisible {
                    Chip(label: "Land", isOn: model.selection.landSelected) { model.toggleLand() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func selectedSet() -> Set<String> {
        if case .types(let s) = model.selection.typeSelection { return s }
        return []
    }
}

@available(iOS 17, macOS 14, *)
struct Chip: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(.medium)).lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.recessed), in: Capsule())
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.ink))
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "selected" : "off")
    }
}

// MARK: - Hardware Printer Status Pill

/// Live BLE printer hardware pill in the Generate top bar: LED dot + model name or "Screen only".
/// Tapping opens PrinterSettingsSheet directly without detouring through Settings.
@available(iOS 17, macOS 14, *)
struct PrinterStatusChip: View {
    @Bindable var model: AppModel
    @State private var showPrinterSettings = false

    private var shortLabel: String {
        if model.printerState.isConnected {
            return model.printerState.modelName ?? "Printer"
        }
        return "Screen only"
    }

    var body: some View {
        Button { showPrinterSettings = true } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.printerState.isConnected ? Theme.printerGreen : Theme.inkTertiary)
                    .frame(width: 7, height: 7)
                    .background {
                        if model.printerState.isConnected {
                            Circle()
                                .fill(Theme.printerGreenSoft)
                                .frame(width: 13, height: 13)
                        }
                    }
                Text(shortLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .padding(.leading, 9)
            .padding(.trailing, 11)
            .frame(height: 30)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.printerState.statusLabel)
        .accessibilityHint("Opens printer settings")
        .sheet(isPresented: $showPrinterSettings) { PrinterSettingsSheet(model: model) }
        #if DEBUG
        .onAppear { DebugHooks.once("-printerSettingsOnLaunch") { showPrinterSettings = true } }
        #endif
    }
}

// MARK: - Wrapping layout for chips

@available(iOS 17, macOS 14, *)
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, rowHeight: CGFloat = 0, totalHeight: CGFloat = 0, maxRowWidth: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                totalHeight += rowHeight + spacing
                maxRowWidth = max(maxRowWidth, x - spacing)
                x = 0; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        maxRowWidth = max(maxRowWidth, x - spacing)
        let width = maxWidth.isFinite ? maxWidth : maxRowWidth
        return CGSize(width: width, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
#endif
