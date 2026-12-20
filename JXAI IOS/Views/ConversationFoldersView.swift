import SwiftUI

struct ConversationFoldersView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState

    @State private var folderNameDraft = ""
    @State private var folderToRenameID: UUID?
    @State private var isShowingFolderNamePrompt = false
    @State private var folderPendingDeletionID: UUID?
    @State private var folderPendingDeletionName = ""
    @State private var isShowingDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: beginCreatingFolder) {
                        Label("New Folder", systemImage: "plus")
                    }
                }

                if appState.conversationFolders.isEmpty {
                    ContentUnavailableView(
                        "No folders yet",
                        systemImage: "folder",
                        description: Text("Create a folder to organize your conversations.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 220)
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(appState.conversationFolders) { folder in
                            let count = appState.conversations(inFolder: folder.id).count
                            HStack(spacing: 10) {
                                NavigationLink(value: folder.id) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "folder.fill")
                                            .foregroundStyle(Color.accentColor)
                                            .accessibilityHidden(true)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(folder.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text("\(count) \(count == 1 ? "conversation" : "conversations")")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }

                                Menu {
                                    Button {
                                        beginRenamingFolder(folder)
                                    } label: {
                                        Label("Rename", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        folderPendingDeletionID = folder.id
                                        folderPendingDeletionName = folder.name
                                        isShowingDeleteConfirmation = true
                                    } label: {
                                        Label("Delete Folder", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 36, height: 40)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Actions for \(folder.name)")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Folders")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(for: UUID.self) { folderID in
                ConversationFolderDetailView(
                    appState: appState,
                    folderID: folderID,
                    onSelectConversation: openConversation
                )
            }
            .alert(
                folderToRenameID == nil ? "New Folder" : "Rename Folder",
                isPresented: $isShowingFolderNamePrompt
            ) {
                TextField("Folder name", text: $folderNameDraft)
                Button(folderToRenameID == nil ? "Create" : "Save", action: saveFolderName)
                    .disabled(folderNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {
                    folderToRenameID = nil
                    folderNameDraft = ""
                }
            } message: {
                Text(folderToRenameID == nil ? "Choose a name for this folder." : "Enter a new name for this folder.")
            }
            .confirmationDialog(
                "Delete folder?",
                isPresented: $isShowingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Folder", role: .destructive) {
                    guard let folderID = folderPendingDeletionID else { return }
                    appState.deleteConversationFolder(folderID)
                    folderPendingDeletionID = nil
                    folderPendingDeletionName = ""
                }
                Button("Cancel", role: .cancel) {
                    folderPendingDeletionID = nil
                    folderPendingDeletionName = ""
                }
            } message: {
                Text("“\(folderPendingDeletionName)” will be removed. Its conversations stay saved and become unfiled.")
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func beginCreatingFolder() {
        folderToRenameID = nil
        folderNameDraft = ""
        isShowingFolderNamePrompt = true
    }

    private func beginRenamingFolder(_ folder: ConversationFolder) {
        folderToRenameID = folder.id
        folderNameDraft = folder.name
        isShowingFolderNamePrompt = true
    }

    private func saveFolderName() {
        let name = folderNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        if let folderToRenameID {
            appState.renameConversationFolder(folderToRenameID, to: name)
        } else {
            appState.createConversationFolder(named: name)
        }
        isShowingFolderNamePrompt = false
        folderToRenameID = nil
        folderNameDraft = ""
    }

    private func openConversation(_ conversationID: UUID) {
        dismiss()
        Task { await appState.openConversation(conversationID) }
    }
}
