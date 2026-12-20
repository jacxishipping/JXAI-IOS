import Foundation
import Testing
@testable import JXAI_IOS

struct GenerationPresetTests {
    @Test func matchesCurrentSettingsWithinRounding() {
        let preset = GenerationPreset(name: "Precise", temperature: 0.2, topP: 0.9, maxTokens: 256)

        #expect(preset.matches(temperature: 0.2, topP: 0.9, maxTokens: 256))
        #expect(preset.matches(temperature: 0.2000001, topP: 0.9000001, maxTokens: 256))
        #expect(!preset.matches(temperature: 0.25, topP: 0.9, maxTokens: 256))
        #expect(!preset.matches(temperature: 0.2, topP: 0.8, maxTokens: 256))
        #expect(!preset.matches(temperature: 0.2, topP: 0.9, maxTokens: 512))
    }

    @Test func roundTripsPresetsInSavedSettings() throws {
        var settings = InferenceSettings()
        settings.generationPresets = [
            GenerationPreset(name: "Precise", temperature: 0.2, topP: 0.85, maxTokens: 256),
            GenerationPreset(name: "Creative", temperature: 1.1, topP: 0.95, maxTokens: 1024)
        ]

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(InferenceSettings.self, from: data)

        #expect(decoded == settings)
        #expect(decoded.generationPresets.map(\.name) == ["Precise", "Creative"])
        #expect(decoded.generationPresets[0].maxTokens == 256)
    }

    @Test func legacySettingsStartWithoutPresets() throws {
        let legacy = Data(#"{"temperature":0.4}"#.utf8)
        let settings = try JSONDecoder().decode(InferenceSettings.self, from: legacy)

        #expect(settings.temperature == 0.4)
        #expect(settings.generationPresets.isEmpty)
    }
}
