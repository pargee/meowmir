#if canImport(SwiftUI)
import SwiftUI

/// Printers & Paper (DESIGN.md §8/§10): compatible hardware + consumables with affiliate links. Gates no
/// functionality. Affiliate URLs are placeholders to fill in at launch.
@available(iOS 17, macOS 14, *)
struct PrintersAndPaperView: View {
    var body: some View {
        List {
            Section("Compatible printers") {
                Link("HUIJUTCHEN MX06 (recommended)", destination: URL(string: "https://amzn.to/3ROxcym")!)
                Text("Also works with the GB01 / GB02 / GB03 / GT01 family.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Thermal paper") {
                Link("57mm thermal rolls", destination: URL(string: "https://amzn.to/4b6Mg0N")!)
            }
            Section {
                Text("These are affiliate links. They cost you nothing extra and support development. "
                     + "Nothing in the app is gated behind them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Printers & paper")
    }
}

/// Required attribution (DESIGN.md §14): Scryfall, the OFL mana font, and OSS licenses.
@available(iOS 17, macOS 14, *)
struct CreditsView: View {
    var body: some View {
        List {
            Section("Data & images") {
                Text("Card data and images powered by Scryfall.")
                Link("scryfall.com", destination: URL(string: "https://scryfall.com")!)
            }
            Section("Fonts & code") {
                Text("Mana symbols: Andrew Gioia’s “Mana” font (SIL OFL 1.1).")
                Text("GRDB.swift (MIT). Printer protocol ported from rbaron/catprinter & NaitLee/Cat-Printer.")
            }
            Section {
                Text("Unofficial Fan Content permitted under the Wizards of the Coast Fan Content Policy. "
                     + "Not approved/endorsed by Wizards. Card text, symbols, and art are © Wizards of the "
                     + "Coast LLC.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Credits")
    }
}

/// Personal-use disclosure (DESIGN.md §10) — shown as a sheet on first launch, and readable any time from
/// Settings. `onAcknowledge` is non-nil **only** for the first-run sheet, and that's what puts the "Got it"
/// button on screen; reached from Settings there is nothing to acknowledge, so no button is drawn.
@available(iOS 17, macOS 14, *)
struct DisclosureView: View {
    var onAcknowledge: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Prints are personal novelty copies for cards you own. Thermal slips are not reproductions "
                 + "or reprints, are not for sale, and are not for sanctioned tournament play.")
            Spacer()
            if let onAcknowledge {
                // maxWidth on the label, not the Button — on the Button it just centres a label-sized pill.
                Button(action: onAcknowledge) { Text("Got it").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .padding()
        .navigationTitle("Personal copies only")
    }
}

/// Printer pairing sheet (DESIGN.md §16): scan → connect → status; manual Reconnect.
@available(iOS 17, macOS 14, *)
struct PrinterPairingView: View {
    @Bindable var model: AppModel
    var body: some View {
        List {
            Section {
                Text(model.printerState.statusLabel)
                if let error = model.printerState.lastPrintError {
                    Text(error).foregroundStyle(.orange)
                }
                if model.printerState.isConnected {
                    Button("Disconnect", role: .destructive) { Task { await model.disconnectPrinter() } }
                }
            }

            Section("Nearby Bluetooth devices") {
                if model.discoveredPrinters.isEmpty {
                    HStack(spacing: 10) {
                        if model.isScanningPrinter { ProgressView() }
                        Text(model.isScanningPrinter ? "Scanning…" : "No printers found yet")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(model.discoveredPrinters) { device in
                    Button { Task { await model.connectPrinter(to: device) } } label: {
                        HStack {
                            Image(systemName: "printer")
                            Text(device.name.isEmpty ? "Unnamed device" : device.name)
                            Spacer()
                            if model.printerState.isConnected, model.printerState.modelName == device.name {
                                Image(systemName: "checkmark").foregroundStyle(.green)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }

            Button(model.isScanningPrinter ? "Stop scanning" : "Scan for printers") {
                if model.isScanningPrinter { model.stopPrinterScan() } else { model.startPrinterScan() }
            }

            Text("Works with MX06 / GB0x / GT01 and MXW01-family Bluetooth thermal printers. Power the printer "
                 + "on and load paper, then tap it above. These printers allow only one connection at a time — "
                 + "if it doesn’t appear, disconnect it from any other app first.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .navigationTitle("Printer")
        .onAppear { model.startPrinterScan() }
        .onDisappear { model.stopPrinterScan() }
    }
}
#endif
