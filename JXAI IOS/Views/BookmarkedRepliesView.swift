import SwiftUI

struct BookmarkedRepliesView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let onSelectReply: (UUID) -> Void

    private var conversationIDs: [UUID] {
        var seen = Set<UUID>()
        return appState.bookmarkedReplies.compactMap { reply in
            seen.insert(reply.conversationID).inserted ? reply.conversationID : nil
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if appState.bookmarkedReplies.isEmpty {
                    ContentUnavailableView(
                        "No bookmarked replies",
                        systemImage: "bookmark",
                        description: Text("Bookmark an assistant reply to find it here.")
                    )
                } else {
                    List {
                        ForEach(conversationIDs, id: \.self) { conversationID in
                            let replies = appState.bookmarkedReplies.filter {
                                $0.conversationID == conversationID
                            }
                            if let title = replies.first?.conversationTitle {
                                Section(title) {
                                    ForEach(replies) { reply in
                                        replyRow(reply)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Bookmarked Replies")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func replyRow(_ reply: BookmarkedReply) -> some View {
        Button {
            dismiss()
            Task {
                await appState.openConversation(reply.conversationID)
                await Task.yield()
                onSelectReply(reply.id)
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text(reply.content)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)

                Image(systemName: "bookmark.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the conversation at this reply")
    }
}
