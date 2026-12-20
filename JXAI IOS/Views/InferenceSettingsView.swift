import AVFoundation
import SwiftUI

struct InferenceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var appState: AppState

    @State private var presetNameDraft = ""
    @State private var presetToRenameID: UUID?
    @State private var isShowingPresetNamePrompt = false

    private var selectedPromptPresetID: UUID? {
        appState.systemPromptPresets.first {
            $0.prompt == appState.inferenceSettings.systemPrompt
        }?.id
    }

    private var selectedVoiceName: String {
        guard let identifier = appState.inferenceSettings.speechVoiceIdentifier,
              let voice = AVSpeechSynthesisVoice(identifier: identifier) else {
            return "System default"
        }
        return voice.name
    }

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

                Section("Speech") {
                    NavigationLink {
                        SpeechVoicePickerView(
                            selectedVoiceIdentifier: $appState.inferenceSettings.speechVoiceIdentifier
                        )
                    } label: {
                        LabeledContent("Voice", value: selectedVoiceName)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Speech rate")
                            Spacer()
                            Text(appState.inferenceSettings.speechRate, format: .number.precision(.fractionLength(2)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: $appState.inferenceSettings.speechRate,
                            in: InferenceSettings.speechRateRange,
                            step: 0.05
                        )
                        Text("Used when reading replies aloud. 0.50 is the system default rate.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("System prompt") {
                    TextField("Instructions for every conversation", text: $appState.inferenceSettings.systemPrompt, axis: .vertical)
                        .lineLimit(3...8)
                    Text("This instruction is prepended to each request and is not added to the saved conversation.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("System prompt presets") {
                    if appState.systemPromptPresets.isEmpty {
                        Text("Save the current prompt as a preset to reuse it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.systemPromptPresets) { preset in
                            HStack(spacing: 8) {
                                Button {
                                    appState.selectSystemPromptPreset(preset.id)
                                } label: {
                                    HStack {
                                        Text(preset.name)
                                            .foregroundStyle(.primary)
                                        Spacer(minLength: 8)
                                        if selectedPromptPresetID == preset.id {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(Color.accentColor)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    Button {
                                        beginRenamingPreset(preset)
                                    } label: {
                                        Label("Rename", systemImage: "pencil")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 36, height: 40)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Actions for \(preset.name)")
                            }
                        }
                    }

                    Button {
                        beginSavingPromptPreset()
                    } label: {
                        Label("Save current prompt", systemImage: "plus")
                    }
                }

                Section {
                    Toggle(
                        appState.appLock.toggleTitle,
                        isOn: Binding(
                            get: { appState.appLock.isLockEnabled },
                            set: { appState.appLock.setLockEnabled($0) }
                        )
                    )
                    if appState.appLock.isLockEnabled {
                        Picker(
                            "Lock after leaving",
                            selection: Binding(
                                get: { appState.appLock.gracePeriod },
                                set: { appState.appLock.setGracePeriod($0) }
                            )
                        ) {
                            ForEach(LockGracePeriod.allCases) { period in
                                Text(period.title).tag(period)
                            }
                        }
                    }
                    if let message = appState.appLock.errorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("When on, JXAI asks for Face ID or your device passcode when it opens, and after it has been in the background longer than the chosen timing. Inference and speech stop while it is locked.")
                }
            }
            .navigationTitle("Inference settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert(
                presetToRenameID == nil ? "Save system prompt preset" : "Rename system prompt preset",
                isPresented: $isShowingPresetNamePrompt
            ) {
                TextField("Preset name", text: $presetNameDraft)
                Button(presetToRenameID == nil ? "Save" : "Rename", action: savePromptPresetName)
                    .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {
                    presetToRenameID = nil
                    presetNameDraft = ""
                }
            } message: {
                Text(presetToRenameID == nil ? "Give this prompt a name." : "Choose a new name for this preset.")
            }
        }
    }

    private func beginSavingPromptPreset() {
        presetToRenameID = nil
        presetNameDraft = ""
        isShowingPresetNamePrompt = true
    }

    private func beginRenamingPreset(_ preset: SystemPromptPreset) {
        presetToRenameID = preset.id
        presetNameDraft = preset.name
        isShowingPresetNamePrompt = true
    }

    private func savePromptPresetName() {
        let name = presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        if let presetToRenameID {
            appState.renameSystemPromptPreset(presetToRenameID, to: name)
        } else {
            appState.saveSystemPromptPreset(named: name)
        }
        isShowingPresetNamePrompt = false
        presetToRenameID = nil
        presetNameDraft = ""
    }
}
