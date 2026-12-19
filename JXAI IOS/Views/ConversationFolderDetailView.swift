import SwiftUI

struct ConversationFolderDetailView: View {
    let appState: AppState
    let folderID: UUID
    let onSelectConversation: (UUID) -> Void

    var body: some View {
        Group {
            if let folder = appState.conversationFolders.first(where: { $0.id == folderID }) {
                let conversations = appState.conversations(inFolder: folder.id)
                if conversations.isEmpty {
                    ContentUnavailableView(
                        "No conversations in this folder",
                        systemImage: "bubble.left",
                        description: Text("Move conversations here from history.")
                    )
                } else {
                    List(conversations) { conversation in
                        Button {
                            onSelectConversation(conversation.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(conversation.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Text(preview(for: conversation))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.insetGrouped)
                }
            } else {
                ContentUnavailableView(
                    "Folder unavailable",
                    systemImage: "folder",
                    description: Text("This folder no longer exists.")
                )
            }
        }
        .navigationTitle(appState.conversationFolders.first(where: { $0.id == folderID })?.name ?? "Folder")
        .toolbarTitleDisplayMode(.inline)
    }

    private func preview(for conversation: ChatConversation) -> String {
        conversation.messages.last(where: {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })?.content ?? "No messages yet"
    }
}
