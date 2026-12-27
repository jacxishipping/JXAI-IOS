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

    var createdAt: Date {
        messages.map(\.createdAt).min() ?? updatedAt
    }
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
        guard let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        do {
            let conversations = try JSONDecoder().decode([ChatConversation].self, from: data)
            return conversations.sorted { $0.updatedAt > $1.updatedAt }
        } catch {
            preserveUnreadableStore(data)
            return []
        }
    }

    private func preserveUnreadableStore(_ data: Data) {
        let backupURL = fileURL
            .deletingLastPathComponent()
            .appendingPathComponent("conversations-unreadable.json")
        try? data.write(to: backupURL, options: .atomic)
    }

    func save(_ conversations: [ChatConversation]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(conversations)
        try data.write(to: fileURL, options: .atomic)
    }

    func storageSizeBytes() -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attributes[.size] as? NSNumber else {
            return 0
        }
        return size.int64Value
    }
}
