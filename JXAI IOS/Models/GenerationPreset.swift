import Foundation

struct GenerationPreset: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var temperature: Double
    var topP: Double
    var maxTokens: Int

    init(
        id: UUID = UUID(),
        name: String,
        temperature: Double,
        topP: Double,
        maxTokens: Int
    ) {
        self.id = id
        self.name = name
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
    }

    func matches(temperature: Double, topP: Double, maxTokens: Int) -> Bool {
        abs(self.temperature - temperature) < 0.001
            && abs(self.topP - topP) < 0.001
            && self.maxTokens == maxTokens
    }
}
