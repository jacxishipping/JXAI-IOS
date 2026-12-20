import AVFoundation
import Foundation

struct SpeechVoiceOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let language: String
    let qualityLabel: String?

    var languageName: String {
        Locale.current.localizedString(forIdentifier: language) ?? language
    }
}

enum SpeechVoiceCatalog {
    @MainActor
    static func voices() -> [SpeechVoiceOption] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
            .map { voice in
                SpeechVoiceOption(
                    id: voice.identifier,
                    name: voice.name,
                    language: voice.language,
                    qualityLabel: qualityLabel(for: voice.quality)
                )
            }
            .sorted { first, second in
                if first.language == second.language {
                    return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
                }
                return first.language.localizedStandardCompare(second.language) == .orderedAscending
            }
    }

    private static func qualityLabel(for quality: AVSpeechSynthesisVoiceQuality) -> String? {
        switch quality {
        case .premium: "Premium"
        case .enhanced: "Enhanced"
        default: nil
        }
    }
}
