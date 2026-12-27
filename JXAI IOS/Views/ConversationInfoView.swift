import SwiftUI

struct ConversationInfoView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let conversationID: UUID

    private var conversation: ChatConversation? {
        appState.conversations.first { $0.id == conversationID }
    }

    private var statistics: ConversationStatistics? {
        guard let conversation = conversation else { return nil }
        return ConversationStatistics(conversation: conversation)
    }

    private var folderName: String {
        guard let conversation = conversation,
              let folderID = appState.folderID(forConversation: conversation.id),
              let folder = appState.conversationFolders.first(where: { $0.id == folderID }) else {
            return "Unfiled"
        }
        return folder.name
    }

    var body: some View {
        NavigationStack {
            Group {
                if let conversation = conversation, let statistics = statistics {
                    List {
                        Section {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(conversation.title)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Label(folderName, systemImage: "folder")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Section {
                            LabeledContent("Created", value: formattedDate(conversation.createdAt))
                            LabeledContent("Last updated", value: formattedDate(conversation.updatedAt))
                        }

                        Section {
                            LabeledContent(
                                "Messages",
                                value: "\(statistics.userMessageCount) user · \(statistics.assistantMessageCount) assistant"
                            )
                            LabeledContent("Characters", value: statistics.characterCount.formatted())
                            LabeledContent("Words", value: statistics.wordCount.formatted())
                            LabeledContent("Approximate tokens", value: statistics.approximateTokenCount.formatted())
                        } footer: {
                            Text("Character, word, and token counts are approximate. The token count is estimated from the character count and does not use the model’s exact tokenizer.")
                        }

                        Section {
                            LabeledContent("Model", value: modelName(for: conversation))
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    ContentUnavailableView(
                        "Conversation unavailable",
                        systemImage: "bubble.left",
                        description: Text("This conversation is no longer saved.")
                    )
                }
            }
            .navigationTitle("Conversation Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private func modelName(for conversation: ChatConversation) -> String {
        guard let modelID = conversation.modelID else { return "Not recorded" }
        if let model = appState.downloads.model(forID: modelID) {
            return model.displayName
        }
        if let catalogModel = GGUFModel.catalog.first(where: { $0.id == modelID }) {
            return catalogModel.displayName
        }
        return "Unavailable model"
    }
}
