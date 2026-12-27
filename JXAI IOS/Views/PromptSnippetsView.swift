import SwiftUI

struct PromptSnippetsView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState

    @State private var editorTarget: SnippetEditorTarget?
    @State private var snippetPendingDeletion: PromptSnippet?
    @State private var searchText = ""
    @State private var isShowingClearConfirmation = false

    private struct SnippetEditorTarget: Identifiable {
        let id = UUID()
        let snippet: PromptSnippet?
        var initialName = ""
        var initialPrompt = ""
    }

    private var activeDraft: String {
        appState.draft(for: appState.activeConversationID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestedDraftName: String {
        let words = activeDraft.split(whereSeparator: { $0.isWhitespace }).prefix(5)
        let joined = String(words.joined(separator: " ").prefix(40))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "Saved Draft" : joined
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredSnippets: [PromptSnippet] {
        let query = trimmedSearchText
        guard !query.isEmpty else { return appState.promptSnippets }
        return appState.promptSnippets.filter { snippet in
            snippet.name.localizedStandardContains(query)
                || snippet.prompt.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: beginCreatingSnippet) {
                        Label("New Snippet", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    if !activeDraft.isEmpty {
                        Button(action: beginSavingDraftAsSnippet) {
                            Label("Save Draft as Snippet", systemImage: "text.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                if appState.promptSnippets.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "No snippets yet",
                            systemImage: "text.quote",
                            description: Text("Save a prompt snippet to insert it into any conversation.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 220)
                        .listRowBackground(Color.clear)
                    }
                } else if filteredSnippets.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("No matching snippets", systemImage: "magnifyingglass")
                        } description: {
                            Text("Try a different snippet name or phrase.")
                        } actions: {
                            Button("Clear Search") {
                                searchText = ""
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 220)
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        ForEach(filteredSnippets) { snippet in
                            snippetRow(snippet)
                        }
                    } footer: {
                        Text("Tap a snippet to add it to the message field of the active conversation.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search snippets"
            )
            .navigationTitle("Prompt Snippets")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if !appState.promptSnippets.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Clear All", role: .destructive) {
                            isShowingClearConfirmation = true
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Clear all prompt snippets?", isPresented: $isShowingClearConfirmation) {
                Button("Clear All", role: .destructive) {
                    appState.clearAllPromptSnippets()
                    searchText = ""
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes every saved prompt snippet. Your conversations and drafts stay as they are.")
            }
            .sheet(item: $editorTarget) { target in
                PromptSnippetEditorView(
                    appState: appState,
                    snippet: target.snippet,
                    initialName: target.initialName,
                    initialPrompt: target.initialPrompt
                )
            }
            .confirmationDialog(
                "Delete snippet?",
                isPresented: Binding(
                    get: { snippetPendingDeletion != nil },
                    set: { isPresented in
                        if !isPresented {
                            snippetPendingDeletion = nil
                        }
                    }
                ),
                titleVisibility: .visible,
                presenting: snippetPendingDeletion
            ) { snippet in
                Button("Delete Snippet", role: .destructive) {
                    appState.deletePromptSnippet(snippet.id)
                    snippetPendingDeletion = nil
                }
                Button("Cancel", role: .cancel) {
                    snippetPendingDeletion = nil
                }
            } message: { snippet in
                Text("“\(snippet.name)” will be removed from Prompt Snippets.")
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func snippetRow(_ snippet: PromptSnippet) -> some View {
        HStack(spacing: 10) {
            Button {
                appState.insertIntoActiveDraft(snippet.prompt)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snippet.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(snippet.prompt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Inserts this snippet into the message field")

            Menu {
                Button {
                    editorTarget = SnippetEditorTarget(snippet: snippet)
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                Button {
                    appState.duplicatePromptSnippet(snippet.id)
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                Button(role: .destructive) {
                    snippetPendingDeletion = snippet
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(snippet.name)")
        }
    }

    private func beginCreatingSnippet() {
        editorTarget = SnippetEditorTarget(snippet: nil)
    }

    private func beginSavingDraftAsSnippet() {
        guard !activeDraft.isEmpty else { return }
        editorTarget = SnippetEditorTarget(
            snippet: nil,
            initialName: suggestedDraftName,
            initialPrompt: activeDraft
        )
    }
}

private struct PromptSnippetEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let snippet: PromptSnippet?

    @State private var name: String
    @State private var prompt: String
    @FocusState private var isNameFocused: Bool

    init(
        appState: AppState,
        snippet: PromptSnippet?,
        initialName: String = "",
        initialPrompt: String = ""
    ) {
        self.appState = appState
        self.snippet = snippet
        _name = State(initialValue: snippet?.name ?? initialName)
        _prompt = State(initialValue: snippet?.prompt ?? initialPrompt)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Snippet name", text: $name)
                        .focused($isNameFocused)
                }
                Section("Prompt") {
                    TextField("Prompt text", text: $prompt, axis: .vertical)
                        .lineLimit(4...10)
                }
            }
            .navigationTitle(snippet == nil ? "New Snippet" : "Edit Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .onAppear {
            if snippet == nil {
                isNameFocused = true
            }
        }
    }

    private func save() {
        guard canSave else { return }
        if let snippet {
            appState.updatePromptSnippet(snippet.id, name: name, prompt: prompt)
        } else {
            appState.addPromptSnippet(name: name, prompt: prompt)
        }
        dismiss()
    }
}
