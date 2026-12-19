import Foundation

struct SystemPromptPreset: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    let prompt: String

    init(id: UUID = UUID(), name: String, prompt: String) {
        self.id = id
        self.name = name
        self.prompt = prompt
    }
}
