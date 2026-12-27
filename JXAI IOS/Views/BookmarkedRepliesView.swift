import SwiftUI

struct BookmarkedRepliesView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let onSelectReply: (UUID) -> Void

    @State private var searchText = ""
    @State private var isShowingClearConfirmation = false

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredReplies: [BookmarkedReply] {
        let query = trimmedSearchText
        guard !query.isEmpty else { return appState.bookmarkedReplies }
        return appState.bookmarkedReplies.filter { reply in
            reply.conversationTitle.localizedStandardContains(query)
                || reply.content.localizedStandardContains(query)
        }
    }

    private var bookmarksMarkdown: String {
        let entries = appState.bookmarkedReplies.map { reply in
            "## \(reply.conversationTitle)\n\nAssistant:\n\(reply.content)"
        }
        return (["# Bookmarked Replies"] + entries).joined(separator: "\n\n") + "\n"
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
                } else if filteredReplies.isEmpty {
                    ContentUnavailableView {
                        Label("No matching bookmarks", systemImage: "magnifyingglass")
                    } description: {
                        Text("Try a different conversation title or phrase.")
                    } actions: {
                        Button("Clear Search") {
                            searchText = ""
                        }
                    }
                } else {
                    List(filteredReplies) { reply in
                        replyRow(reply)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search bookmarks"
            )
            .navigationTitle("Bookmarked Replies")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if !appState.bookmarkedReplies.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Clear All", role: .destructive) {
                            isShowingClearConfirmation = true
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !appState.bookmarkedReplies.isEmpty {
                        ShareLink(
                            item: MarkdownTranscriptFile(contents: bookmarksMarkdown),
                            subject: Text("Bookmarked Replies"),
                            preview: SharePreview("Bookmarked Replies")
                        ) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Done") { dismiss() }
                }
            }
            .alert("Clear all bookmarks?", isPresented: $isShowingClearConfirmation) {
                Button("Clear All", role: .destructive) {
                    appState.clearAllBookmarks()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes every saved bookmark. Your messages and conversations stay as they are.")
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
