#if canImport(SwiftUI)
import SwiftUI
import GameEngine

/// The Custom-mode setup (DESIGN.md §5/§9): the per-game filters — types, colors, format, rarity, banlist —
/// configured once and saved as a named preset, separate from the per-pull mana value. Reached from the
/// Generate screen's filter summary.
@available(iOS 17, macOS 14, *)
struct CustomSetupView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var presetName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Types") { TypeControl(model: model) }
                Section("Colors") { ColorPips(model: model) }

                Section("Filters") {
                    FormatPicker(model: model)
                    RarityPicker(model: model)
                    Toggle("Include lands", isOn: $model.config.landBucketEnabled)
                    if model.config.landBucketEnabled {
                        Stepper("Land mana value: \(model.config.landCost)",
                                value: $model.config.landCost, in: 0...16)
                    }
                    Toggle("No repeats", isOn: $model.config.noRepeats)
                    NavigationLink("Banned cards (\(model.config.banlist.count))") { BanlistEditor(model: model) }
                }

                Section("Limits") {
                    Stepper("Highest mana value: \(model.config.mvCap)", value: $model.config.mvCap, in: 0...30)
                    Stepper("Minimum matching cards: \(model.config.minEligible)",
                            value: $model.config.minEligible, in: 1...50)
                }

                Section("Saved presets") {
                    HStack {
                        TextField("Preset name", text: $presetName)
                        Button("Save") { model.savePreset(named: presetName); presetName = "" }
                            .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
                            .buttonStyle(.borderless)
                    }
                    ForEach(model.presets) { preset in
                        Button { model.applyPreset(preset) } label: {
                            HStack {
                                Text(preset.name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.down.circle")
                            }
                        }
                        .swipeActions { Button("Delete", role: .destructive) { model.deletePreset(named: preset.name) } }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .navigationTitle("Custom Rules")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
#endif
