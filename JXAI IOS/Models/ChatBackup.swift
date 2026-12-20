import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct ChatBackup: Codable, Sendable {
    static let currentVersion = 1

    var version = ChatBackup.currentVersion
    var createdAt = Date()
    var conversations: [ChatConversation]
    var folders: [ConversationFolder]
    var folderAssignments: [UUID: UUID]
    var pinnedConversationIDs: Set<UUID>
    var bookmarkedMessageIDs: Set<UUID>
    var systemPromptPresets: [SystemPromptPreset]
    var inferenceSettings: InferenceSettings
    var selectedModelID: String?

    static func decode(from data: Data) -> ChatBackup? {
        guard let backup = try? JSONDecoder().decode(ChatBackup.self, from: data),
              backup.version >= 1,
              backup.version <= currentVersion else {
            return nil
        }
        return backup
    }
}

struct ChatBackupFile: Transferable {
    let backup: ChatBackup
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let data = try JSONEncoder().encode(file.backup)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.fileName)
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
