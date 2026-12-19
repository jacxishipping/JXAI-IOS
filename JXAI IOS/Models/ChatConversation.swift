import Foundation

struct ChatMessage: Codable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    var id: UUID = UUID()
    var role: Role
    var content: String
    var createdAt: Date = Date()
}

struct ChatConversation: Codable, Identifiable, Sendable {
    var id: UUID = UUID()
    var title: String = "New conversation"
    var modelID: String?
    var messages: [ChatMessage] = []
    var updatedAt: Date = Date()
}

struct ConversationStore {
    private var fileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("Conversations", isDirectory: true)
            .appendingPathComponent("conversations.json")
    }

    func load() -> [ChatConversation] {
        guard let data = try? Data(contentsOf: fileURL),
              let conversations = try? JSONDecoder().decode([ChatConversation].self, from: data) else {
            return []
        }
        return conversations.sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ conversations: [ChatConversation]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(conversations)
        try data.write(to: fileURL, options: .atomic)
    }
}
