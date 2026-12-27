import AVFoundation
import SwiftUI

struct SpeechVoicePickerView: View {
    @Binding var selectedVoiceIdentifier: String?
    let speechRate: Double

    @State private var voices: [SpeechVoiceOption] = []
    @State private var previewer = SpeechVoicePreviewer()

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
                    rowID: "default",
                    title: "System default",
                    detail: "Uses the device’s current language voice",
                    voiceIdentifier: nil,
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
                                rowID: voice.id,
                                title: voice.name,
                                detail: voice.qualityLabel,
                                voiceIdentifier: voice.id,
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
        .onDisappear {
            previewer.stop()
        }
    }

    private func selectionRow(
        rowID: String,
        title: String,
        detail: String?,
        voiceIdentifier: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Button {
                previewer.stop()
                action()
            } label: {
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

            Button {
                previewer.toggle(rowID: rowID, voiceIdentifier: voiceIdentifier, rate: speechRate)
            } label: {
                Image(systemName: previewer.previewingRowID == rowID ? "stop.fill" : "speaker.wave.2")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(previewer.previewingRowID == rowID ? Color.accentColor : Color.secondary)
                    .frame(width: 34, height: 34)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                previewer.previewingRowID == rowID ? "Stop preview of \(title)" : "Preview \(title)"
            )
        }
    }
}

@Observable
@MainActor
private final class SpeechVoicePreviewer: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var previewingRowID: String?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var activeUtteranceID: ObjectIdentifier?

    private static let samplePhrase = "This is a preview of how replies will sound."

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(rowID: String, voiceIdentifier: String?, rate: Double) {
        if previewingRowID == rowID {
            stop()
            return
        }
        stop()

        let utterance = AVSpeechUtterance(string: Self.samplePhrase)
        if let voiceIdentifier, let voice = AVSpeechSynthesisVoice(identifier: voiceIdentifier) {
            utterance.voice = voice
        }
        utterance.rate = Float(
            min(
                Double(AVSpeechUtteranceMaximumSpeechRate),
                max(Double(AVSpeechUtteranceMinimumSpeechRate), rate)
            )
        )
        activeUtteranceID = ObjectIdentifier(utterance)
        previewingRowID = rowID
        activateAudioSession()
        synthesizer.speak(utterance)
    }

    func stop() {
        let wasSpeaking = previewingRowID != nil || synthesizer.isSpeaking
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        activeUtteranceID = nil
        previewingRowID = nil
        if wasSpeaking {
            deactivateAudioSession()
        }
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            // Preview still runs on the current audio route.
        }
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.finish(utteranceID: utteranceID)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.finish(utteranceID: utteranceID)
        }
    }

    private func finish(utteranceID: ObjectIdentifier) {
        guard activeUtteranceID == utteranceID else { return }
        activeUtteranceID = nil
        previewingRowID = nil
        deactivateAudioSession()
    }
}
