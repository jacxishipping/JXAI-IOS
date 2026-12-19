import SwiftUI

struct BookmarkedRepliesView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let onSelectReply: (UUID) -> Void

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
                    List(appState.bookmarkedReplies) { reply in
                        replyRow(reply)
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
                VStack(alignment: .leading, spacing: 4) {
                    Text(reply.conversationTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Text(reply.content)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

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
