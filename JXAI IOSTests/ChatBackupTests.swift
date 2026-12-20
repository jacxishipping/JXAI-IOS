import Foundation
import Testing
@testable import JXAI_IOS

struct ChatBackupTests {
    @Test func roundTripsSavedState() throws {
        let conversation = ChatConversation(
            title: "Notes",
            messages: [ChatMessage(role: .user, content: "Hello")]
        )
        let folder = ConversationFolder(name: "Work")
        var settings = InferenceSettings()
        settings.temperature = 0.2
        let backup = ChatBackup(
            conversations: [conversation],
            folders: [folder],
            folderAssignments: [conversation.id: folder.id],
            pinnedConversationIDs: [conversation.id],
            bookmarkedMessageIDs: [],
            systemPromptPresets: [SystemPromptPreset(name: "Short", prompt: "Be brief.")],
            inferenceSettings: settings,
            selectedModelID: "qwen3-0.6b"
        )

        let data = try JSONEncoder().encode(backup)
        let decoded = try #require(ChatBackup.decode(from: data))

        #expect(decoded.version == ChatBackup.currentVersion)
        #expect(decoded.conversations.map(\.title) == ["Notes"])
        #expect(decoded.conversations.first?.messages.first?.content == "Hello")
        #expect(decoded.folders.map(\.id) == [folder.id])
        #expect(decoded.folderAssignments[conversation.id] == folder.id)
        #expect(decoded.pinnedConversationIDs == [conversation.id])
        #expect(decoded.systemPromptPresets.map(\.name) == ["Short"])
        #expect(decoded.inferenceSettings == settings)
        #expect(decoded.selectedModelID == "qwen3-0.6b")
    }

    @Test func rejectsUnreadableAndNewerBackups() throws {
        #expect(ChatBackup.decode(from: Data("not a backup".utf8)) == nil)

        let backup = ChatBackup(
            conversations: [],
            folders: [],
            folderAssignments: [:],
            pinnedConversationIDs: [],
            bookmarkedMessageIDs: [],
            systemPromptPresets: [],
            inferenceSettings: InferenceSettings(),
            selectedModelID: nil
        )
        var newer = backup
        newer.version = ChatBackup.currentVersion + 1
        let newerData = try JSONEncoder().encode(newer)
        #expect(ChatBackup.decode(from: newerData) == nil)
    }
}
