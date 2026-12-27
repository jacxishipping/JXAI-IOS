import SwiftUI

struct ConversationFolderDetailView: View {
    let appState: AppState
    let folderID: UUID
    let onSelectConversation: (UUID) -> Void

    @State private var searchText = ""

    private var folder: ConversationFolder? {
        appState.conversationFolders.first(where: { $0.id == folderID })
    }

    private var allConversations: [ChatConversation] {
        guard let folder = folder else { return [] }
        return appState.conversations(inFolder: folder.id)
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredConversations: [ChatConversation] {
        let query = trimmedSearchText
        guard !query.isEmpty else { return allConversations }
        return allConversations.filter { conversation in
            conversation.title.localizedStandardContains(query)
                || conversation.messages.contains { $0.content.localizedStandardContains(query) }
        }
    }

    var body: some View {
        Group {
            if let folder = folder {
                if allConversations.isEmpty {
                    ContentUnavailableView(
                        "No conversations in this folder",
                        systemImage: "bubble.left",
                        description: Text("Move conversations here from history.")
                    )
                } else if filteredConversations.isEmpty {
                    ContentUnavailableView {
                        Label("No matching conversations", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try a different title or message.")
                    } actions: {
                        Button("Clear Search") {
                            searchText = ""
                        }
                    }
                } else {
                    List(filteredConversations) { conversation in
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
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search this folder"
        )
        .navigationTitle(folder?.name ?? "Folder")
        .toolbarTitleDisplayMode(.inline)
    }

    private func preview(for conversation: ChatConversation) -> String {
        conversation.messages.last(where: {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })?.content ?? "No messages yet"
    }
}
