import SwiftUI

struct InferenceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var appState: AppState

    var body: some View {
        NavigationStack {
            Form {
                Section("Model runtime") {
                    Picker("Context length", selection: $appState.inferenceSettings.contextLength) {
                        ForEach(InferenceSettings.contextLengths, id: \.self) { length in
                            Text("\(length.formatted()) tokens").tag(length)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("GPU layers")
                            Spacer()
                            Text(appState.inferenceSettings.gpuLayers == 99 ? "All (99)" : "\(appState.inferenceSettings.gpuLayers)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(appState.inferenceSettings.gpuLayers) },
                                set: { appState.inferenceSettings.gpuLayers = Int($0.rounded()) }
                            ),
                            in: 0...99,
                            step: 1
                        )
                        Text("0 uses the CPU; 99 offloads all available layers to Metal.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Picker("K/V cache", selection: $appState.inferenceSettings.kvCacheType) {
                        ForEach(KVCacheType.allCases) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }

                    Toggle("Flash Attention", isOn: $appState.inferenceSettings.flashAttentionEnabled)
                    Text("If a cache and Flash Attention combination is unsupported, loading retries with a compatible cache configuration.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let runtimeInfo = appState.activeRuntimeInfo {
                        LabeledContent("Loaded cache", value: runtimeInfo.cacheDescription)
                        if let compatibilityNote = runtimeInfo.compatibilityNote {
                            Text(compatibilityNote)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }

                    if appState.needsModelReload {
                        Button {
                            Task { await appState.applyInferenceSettings() }
                        } label: {
                            if appState.isLoadingModel {
                                Label("Reloading model…", systemImage: "arrow.clockwise")
                            } else {
                                Label("Apply and reload model", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(appState.isLoadingModel || appState.isGenerating)
                    } else if appState.activeModel != nil {
                        Label("Runtime settings are active", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("Context length, GPU layers, cache type and Flash Attention take effect after the model reloads.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Generation") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(appState.inferenceSettings.temperature, format: .number.precision(.fractionLength(2)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $appState.inferenceSettings.temperature, in: 0...2, step: 0.05)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Top-p")
                            Spacer()
                            Text(appState.inferenceSettings.topP, format: .number.precision(.fractionLength(2)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $appState.inferenceSettings.topP, in: 0.05...1, step: 0.05)
                    }

                    Stepper(value: $appState.inferenceSettings.maxTokens, in: 64...2048, step: 64) {
                        LabeledContent("Maximum new tokens", value: "\(appState.inferenceSettings.maxTokens)")
                    }
                }

                Section("System prompt") {
                    TextField("Instructions for every conversation", text: $appState.inferenceSettings.systemPrompt, axis: .vertical)
                        .lineLimit(3...8)
                    Text("This instruction is prepended to each request and is not added to the saved conversation.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Inference settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
