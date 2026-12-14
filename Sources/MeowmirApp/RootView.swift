#if canImport(SwiftUI)
import SwiftUI
import CardDB

/// Root TabView (DESIGN.md §16): Generate · Search · History · Settings. Onboarding lands on Generate,
/// screen-only, with no blocking hardware wall.
@available(iOS 17, macOS 14, *)
public struct RootView: View {
    @Bindable var model: AppModel
    @State private var selectedTab = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("meowmir.hasSeenDisclosure") private var hasSeenDisclosure = false
    @State private var showDisclosure = false

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                NavigationStack { PlayView(model: model) }
                    .tabItem { Label("Generate", systemImage: "rectangle.stack") }.tag(0)
                NavigationStack { SearchView(model: model).navigationTitle("Search") }
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
                NavigationStack { HistoryView(model: model).navigationTitle("History") }
                    .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }.tag(2)
                NavigationStack { SettingsView(model: model).navigationTitle("Settings") }
                    .tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
                    .badge(model.dataState.updateAvailable ? "!" : nil)
            }
            .onAppear {
                model.reduceMotion = reduceMotion
                #if DEBUG
                DebugHooks.once("-refreshCardDataOnLaunch") { Task { await model.refreshCardData() } }
                DebugHooks.once("-generateOnLaunch") { model.getCard() }
                DebugHooks.once("-revealOnLaunch") { model.getCard(); model.revealAfterPrint() }
                if let tab = DebugHooks.intValue(forPrefix: "-tab="), (0...3).contains(tab) {
                    selectedTab = tab
                }
                #endif
            }
            .task { await model.prefetchReelArt() }
            .task { await model.autoConnectPrinter() }
            .task { await model.checkForCardUpdates() }
            .onAppear { showDisclosure = !hasSeenDisclosure }
            .sheet(isPresented: $showDisclosure) {
                NavigationStack {
                    DisclosureView { hasSeenDisclosure = true; showDisclosure = false }
                }
                .interactiveDismissDisabled()
            }

            if let stage = model.stage {
                CardStageView(model: model, stage: stage)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .tint(Theme.accent)
        .animation(.easeInOut(duration: 0.25), value: model.stage != nil)
    }
}

/// Search & Print (DESIGN.md §8): ranked typeahead suggestions + quick category filters (including tokens
/// and emblems); tap any result to inspect, preview its thermal slip, or print.
@available(iOS 17, macOS 14, *)
struct SearchView: View {
    @Bindable var model: AppModel
    @State private var query = ""
    @State private var filter: AppModel.SearchQuickFilter = .all
    @State private var browseResults: [Card] = []
    @State private var debounce: Task<Void, Never>?

    private var displayedCards: [Card] {
        let base = query.trimmingCharacters(in: .whitespaces).isEmpty ? browseResults : model.searchResults
        switch filter {
        case .all: return base
        case .tokens: return base.filter { $0.isToken }
        case .creatures: return base.filter { $0.typeSet.contains("creature") }
        case .doubleFaced: return base.filter { $0.layout == "transform" || $0.layout == "modal_dfc" }
        case .lands: return base.filter { $0.isLand }
        }
    }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                // Quick-filter pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(AppModel.SearchQuickFilter.allCases) { f in
                            let active = filter == f
                            Button {
                                filter = f
                                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                                    browseResults = model.browseCards(filter: f)
                                }
                            } label: {
                                Text(f.rawValue)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(active ? .white : Theme.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6.5)
                                    .background(active ? Theme.accent : Theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(active ? Color.clear : Theme.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                }

                if displayedCards.isEmpty {
                    Spacer()
                    if query.trimmingCharacters(in: .whitespaces).isEmpty && filter == .all {
                        ContentUnavailableView(
                            "Search cards",
                            systemImage: "magnifyingglass",
                            description: Text("Find any card by name, or tap a filter above to browse tokens, lands, and double-faced cards.")
                        )
                    } else {
                        ContentUnavailableView.search(text: query.isEmpty ? filter.rawValue : query)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(displayedCards, id: \.oracleID) { card in
                                Button { model.present(card: card) } label: {
                                    SearchCardRow(model: model, card: card)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 4)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Find any card, token, or emblem")
        .autocorrectionDisabled()
        .onChange(of: query) { _, new in
            debounce?.cancel()
            debounce = Task {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if !Task.isCancelled { model.search(new) }
            }
        }
    }
}

@available(iOS 17, macOS 14, *)
private struct SearchCardRow: View {
    let model: AppModel
    let card: Card

    var body: some View {
        HStack(spacing: 11) {
            CardThumbnail(model: model, oracleID: card.oracleID, width: 50, height: 38)
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(card.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if card.isToken {
                        rowTag("TOKEN")
                    } else if card.layout == "transform" || card.layout == "modal_dfc" {
                        rowTag("DFC")
                    }
                }
                Text(card.typeLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if !card.manaCost.isEmpty {
                Text(card.manaCost)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Theme.pillFill, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
    }

    private func rowTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 5))
    }
}
#endif
