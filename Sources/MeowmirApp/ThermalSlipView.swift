#if canImport(SwiftUI)
import SwiftUI
import CoreGraphics
import CardDB
import Rendering
#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
#endif

/// Displays the exact 384px 1-bit Atkinson-dithered thermal bitmap on serrated warm receipt paper.
/// Shared by `CardStageView` (Slip toggle) and `SettingsView` (live Print Layout preview).
@available(iOS 17, macOS 14, *)
struct ThermalSlipView: View {
    let image: CGImage?
    var maxWidth: CGFloat = 224

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 14)
                    .frame(maxWidth: maxWidth)
                    .background(Theme.thermalPaper)
                    .clipShape(SerratedSlipShape(toothWidth: 10, toothHeight: 4.5))
                    .shadow(color: .black.opacity(0.24), radius: 12, y: 6)
            } else {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Rendering 384px slip…")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .frame(width: maxWidth, height: 180)
                .background(Theme.thermalPaper)
                .clipShape(SerratedSlipShape(toothWidth: 10, toothHeight: 4.5))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            }
        }
    }
}

// MARK: - Rulings Sheet (DESIGN.md §8)

@available(iOS 17, macOS 14, *)
struct CardRulingsSheet: View {
    let model: AppModel
    let card: Card
    @Environment(\.dismiss) private var dismiss
    @State private var rulings: [AppModel.CardRuling] = []
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Fetching Scryfall rulings…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if rulings.isEmpty {
                    ContentUnavailableView(
                        "No rulings",
                        systemImage: "text.book.closed",
                        description: Text("No Scryfall rulings were returned for \(card.name), or you’re offline.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(rulings) { ruling in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(ruling.publishedAt)
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(Theme.inkTertiary)
                                    Text(ruling.comment)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(13)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border, lineWidth: 1))
                            }
                            Text("Fetched on demand from Scryfall and cached for this session.")
                                .font(.caption)
                                .foregroundStyle(Theme.inkSecondary)
                                .padding(.top, 4)
                        }
                        .padding(16)
                    }
                }
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Rulings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task {
                rulings = await model.rulings(for: card)
                isLoading = false
            }
        }
    }
}

// MARK: - Table-Scan Scryfall QR & Slip Share Sheet (DESIGN.md §8)

@available(iOS 17, macOS 14, *)
struct CardQRSheet: View {
    let model: AppModel
    let card: Card
    let slipImage: CGImage?
    @Environment(\.dismiss) private var dismiss

    private var url: URL? { model.scryfallURL(for: card) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if let url, let qr = Self.makeQR(from: url.absoluteString) {
                    Image(decorative: qr, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 180, height: 180)
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.border, lineWidth: 1))
                        .shadow(color: Theme.cardShadowColor, radius: 12, y: 4)
                }

                VStack(spacing: 6) {
                    Text(card.name)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Scan at the table to open this card and its rulings on Scryfall. On-screen only — never printed on the slip.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)

                VStack(spacing: 10) {
                    if let slipImage {
                        let sharePreview = Image(decorative: slipImage, scale: 1)
                        ShareLink(item: sharePreview, preview: SharePreview("\(card.name) Token Slip", image: sharePreview)) {
                            Label("Share thermal slip image", systemImage: "square.and.arrow.up")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }

                    if let url {
                        Link(destination: url) {
                            Label("Open on Scryfall", systemImage: "safari")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Theme.border, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 18)

                Spacer()
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Share at table")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private static func makeQR(from string: String) -> CGImage? {
        #if canImport(CoreImage)
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let context = CIContext()
        return context.createCGImage(output, from: output.extent)
        #else
        return nil
        #endif
    }
}
#endif
