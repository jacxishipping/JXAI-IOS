import SwiftUI

struct SpeechVoicePickerView: View {
    @Binding var selectedVoiceIdentifier: String?

    @State private var voices: [SpeechVoiceOption] = []

    private var groupedVoices: [(languageName: String, voices: [SpeechVoiceOption])] {
        Dictionary(grouping: voices, by: \.languageName)
            .map { (languageName: $0.key, voices: $0.value) }
            .sorted { $0.languageName.localizedCaseInsensitiveCompare($1.languageName) == .orderedAscending }
    }

    private var isSavedVoiceUnavailable: Bool {
        guard let selectedVoiceIdentifier else { return false }
        return !voices.contains { $0.id == selectedVoiceIdentifier }
    }

    var body: some View {
        List {
            Section {
                selectionRow(
                    title: "System default",
                    detail: "Uses the device’s current language voice",
                    isSelected: selectedVoiceIdentifier == nil
                ) {
                    selectedVoiceIdentifier = nil
                }
            } footer: {
                if isSavedVoiceUnavailable {
                    Text("The saved voice is no longer available on this device, so spoken replies use the system default voice.")
                }
            }

            if voices.isEmpty {
                Section {
                    Text("No additional voices are installed on this device.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(groupedVoices, id: \.languageName) { group in
                    Section(group.languageName) {
                        ForEach(group.voices) { voice in
                            selectionRow(
                                title: voice.name,
                                detail: voice.qualityLabel,
                                isSelected: selectedVoiceIdentifier == voice.id
                            ) {
                                selectedVoiceIdentifier = voice.id
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Speech voice")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            voices = SpeechVoiceCatalog.voices()
        }
    }

    private func selectionRow(
        title: String,
        detail: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
