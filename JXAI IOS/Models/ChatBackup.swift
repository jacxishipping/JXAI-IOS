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

struct BackupExport: Identifiable, Sendable {
    let id: URL
    let url: URL
    let sizeBytes: Int64

    var fileName: String { url.lastPathComponent }
}

nonisolated enum BackupExportStorage {
    private static let filePrefix = "JXAI Backup"

    static func exports() -> [BackupExport] {
        let directory = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix(filePrefix) && $0.pathExtension.lowercased() == "json" }
            .compactMap { url in
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
                    return nil
                }
                return BackupExport(id: url, url: url, sizeBytes: Int64(size))
            }
            .sorted { $0.fileName > $1.fileName }
    }

    static func clear() {
        for export in exports() {
            try? FileManager.default.removeItem(at: export.url)
        }
    }
}
