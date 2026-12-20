import AVFoundation
import Observation

@Observable
@MainActor
final class SpeechPlaybackController: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var speakingMessageID: UUID?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var activeUtteranceID: ObjectIdentifier?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(messageID: UUID, text: String, voiceIdentifier: String?, rate: Double) {
        if speakingMessageID == messageID {
            stop()
            return
        }

        stop()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let utterance = AVSpeechUtterance(string: text)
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
        speakingMessageID = messageID
        activateAudioSession()
        synthesizer.speak(utterance)
    }

    func stop() {
        let wasSpeaking = speakingMessageID != nil || synthesizer.isSpeaking
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        activeUtteranceID = nil
        speakingMessageID = nil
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
            // Spoken playback still runs on the current audio route.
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
        speakingMessageID = nil
        deactivateAudioSession()
    }
}
