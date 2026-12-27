import Foundation

struct PromptSnippet: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var prompt: String

    init(id: UUID = UUID(), name: String, prompt: String) {
        self.id = id
        self.name = name
        self.prompt = prompt
    }
}

enum PromptDraftComposer {
    static func inserting(_ snippetText: String, into existingDraft: String) -> String {
        guard !existingDraft.isEmpty else { return snippetText }
        if existingDraft.last?.isWhitespace == true {
            return existingDraft + snippetText
        }
        return existingDraft + " " + snippetText
    }
}
