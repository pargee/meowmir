#if canImport(SwiftUI)
import SwiftUI
import GameEngine
import CardDB

/// History tab (DESIGN.md §16): session timeline of generated picks; tap to inspect/flip/reprint;
/// New game resets the session and no-repeat pool.
@available(iOS 17, macOS 14, *)
struct HistoryView: View {
    @Bindable var model: AppModel
    @State private var confirmNewGame = false

    var body: some View {
        let entries = Array(model.history.reversed())
        ZStack {
            Theme.canvas.ignoresSafeArea()

            if entries.isEmpty {
                ContentUnavailableView(
                    "No cards yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Cards you generate appear here until you start a new game.")
                )
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        sessionSummaryBar(count: entries.count)

                        LazyVStack(spacing: 8) {
                            ForEach(Array(entries.enumerated()), id: \.element.timestamp) { _, entry in
                                Button { model.presentHistory(entry) } label: {
                                    HistoryRow(
                                        model: model,
                                        entry: entry,
                                        name: model.cardName(entry.oracleID),
                                        canReprint: model.printerState.isConnected
                                    ) {
                                        model.reprint(entry)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 22)
                }
            }
        }
        .toolbar {
            Button(role: .destructive) { confirmNewGame = true } label: {
                Text("New game").foregroundStyle(entries.isEmpty ? Theme.inkTertiary : Color.red)
            }
            .disabled(entries.isEmpty)
        }
        .confirmationDialog("Start a new game? This clears history.", isPresented: $confirmNewGame) {
            Button("New game", role: .destructive) { model.newGame() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func sessionSummaryBar(count: Int) -> some View {
        HStack {
            HStack(spacing: 4) {
                Text("Current session ·")
                    .foregroundStyle(Theme.inkSecondary)
                Text("\(count) card\(count == 1 ? "" : "s")")
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.ink)
            }
            Spacer()
            Text("Tap to inspect")
                .foregroundStyle(Theme.inkSecondary)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
    }
}

@available(iOS 17, macOS 14, *)
struct HistoryRow: View {
    let model: AppModel
    let entry: HistoryEntry
    let name: String
    var canReprint: Bool = false
    var onReprint: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 11) {
            CardThumbnail(model: model, oracleID: entry.oracleID, width: 48, height: 36)
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.border, lineWidth: 1))

            Text("\(entry.manaValue)")
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .frame(width: 28, height: 28)
                .background(
                    LinearGradient(
                        colors: [Theme.manaDiscTop, Theme.manaDiscBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Circle()
                )
                .overlay(Circle().strokeBorder(Theme.borderStrong, lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("\(entry.annotation == .castCopy ? "Cast a copy" : "Token copy") · \(entry.timestamp.formatted(.relative(presentation: .named)))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if canReprint, let onReprint {
                Button(action: onReprint) {
                    Image(systemName: "printer")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(width: 32, height: 32)
                        .background(Theme.recessed, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reprint \(name)")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
    }
}
#endif
