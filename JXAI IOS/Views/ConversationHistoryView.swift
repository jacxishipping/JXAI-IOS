import SwiftUI

struct ConversationHistoryView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let onShowFolders: () -> Void

    @State private var searchText = ""

    private var filteredConversations: [ChatConversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return appState.historyConversations }

        return appState.historyConversations.filter { conversation in
            conversation.title.localizedStandardContains(query)
                || conversation.messages.contains { $0.content.localizedStandardContains(query) }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredConversations.isEmpty {
                    ContentUnavailableView(
                        "No matching conversations",
                        systemImage: "magnifyingglass",
                        description: Text("Try a different title or message.")
                    )
                } else {
                    List(filteredConversations) { conversation in
                        HStack(spacing: 10) {
                            Button {
                                let conversationID = conversation.id
                                dismiss()
                                Task {
                                    await appState.openConversation(conversationID)
                                }
                            } label: {
                                conversationRow(conversation)
                            }
                            .buttonStyle(.plain)

                            Menu {
                                Section("Move to Folder") {
                                    if appState.conversationFolders.isEmpty {
                                        Button(action: onShowFolders) {
                                            Label("Create a folder", systemImage: "plus")
                                        }
                                    } else {
                                        ForEach(appState.conversationFolders) { folder in
                                            Button {
                                                appState.moveConversation(conversation.id, toFolder: folder.id)
                                            } label: {
                                                Label(
                                                    folder.name,
                                                    systemImage: appState.folderID(forConversation: conversation.id) == folder.id
                                                        ? "checkmark"
                                                        : "folder"
                                                )
                                            }
                                        }
                                    }
                                    Button {
                                        appState.moveConversation(conversation.id, toFolder: nil)
                                    } label: {
                                        Label(
                                            "Unfiled",
                                            systemImage: appState.folderID(forConversation: conversation.id) == nil
                                                ? "checkmark"
                                                : "folder"
                                        )
                                    }
                                }
                                Button(action: onShowFolders) {
                                    Label("Manage Folders", systemImage: "folder")
                                }
                            } label: {
                                Image(systemName: "folder.badge.gearshape")
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, height: 40)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Move \(conversation.title) to a folder")
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search titles and messages"
            )
            .navigationTitle("Conversation History")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func conversationRow(_ conversation: ChatConversation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(conversation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if appState.isConversationPinned(conversation.id) {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Pinned")
                }
                if conversation.id == appState.activeConversationID {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Active conversation")
                }
            }

            Text(preview(for: conversation))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func preview(for conversation: ChatConversation) -> String {
        conversation.messages.last(where: {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })?.content ?? "No messages yet"
    }
}
