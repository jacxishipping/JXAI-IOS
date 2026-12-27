import SwiftUI

struct ConversationHistoryView: View {
    enum Presentation {
        case sheet
        case sidebar
    }

    private enum PresentedSheet: Identifiable {
        case folders
        case info(UUID)

        var id: String {
            switch self {
            case .folders: "folders"
            case .info(let id): "info-\(id.uuidString)"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let context: Presentation
    let onShowFolders: (() -> Void)?

    @State private var searchText = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var isShowingBulkDeleteConfirmation = false
    @State private var presentedSheet: PresentedSheet?

    init(
        appState: AppState,
        context: Presentation = .sheet,
        onShowFolders: (() -> Void)? = nil
    ) {
        self.appState = appState
        self.context = context
        self.onShowFolders = onShowFolders
    }

    private var filteredConversations: [ChatConversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return appState.historyConversations }

        return appState.historyConversations.filter { conversation in
            conversation.title.localizedStandardContains(query)
                || conversation.messages.contains { $0.content.localizedStandardContains(query) }
        }
    }

    private var allVisibleSelected: Bool {
        !filteredConversations.isEmpty
            && filteredConversations.allSatisfy { selectedIDs.contains($0.id) }
    }

    private var allSelectedPinned: Bool {
        !selectedIDs.isEmpty && selectedIDs.allSatisfy { appState.isConversationPinned($0) }
    }

    var body: some View {
        if context == .sheet {
            NavigationStack {
                content
                    .navigationTitle("Conversation History")
                    .toolbarTitleDisplayMode(.inline)
            }
            .presentationDragIndicator(.visible)
            .onDisappear {
                exitSelectionMode()
            }
        } else {
            content
                .navigationTitle("Conversations")
                .onDisappear {
                    exitSelectionMode()
                }
        }
    }

    private var content: some View {
        Group {
            if filteredConversations.isEmpty {
                ContentUnavailableView(
                    "No matching conversations",
                    systemImage: "magnifyingglass",
                    description: Text("Try a different title or message.")
                )
            } else {
                List(filteredConversations) { conversation in
                    row(for: conversation)
                }
                .listStyle(.insetGrouped)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                selectionBar
            }
        }
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search titles and messages"
        )
        .toolbar {
            toolbarContent
        }
        .confirmationDialog(
            "Delete selected conversations?",
            isPresented: $isShowingBulkDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                "Delete \(selectedIDs.count) \(selectedIDs.count == 1 ? "Conversation" : "Conversations")",
                role: .destructive
            ) {
                deleteSelectedConversations()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The selected conversations and their messages will be permanently deleted.")
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .folders:
                ConversationFoldersView(appState: appState)
            case .info(let conversationID):
                ConversationInfoView(appState: appState, conversationID: conversationID)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                Button("Clear") {
                    selectedIDs.removeAll()
                }
                .disabled(selectedIDs.isEmpty)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(allVisibleSelected ? "Deselect All" : "Select All") {
                    toggleSelectAll()
                }
                .disabled(filteredConversations.isEmpty)
                Button("Done") {
                    exitSelectionMode()
                }
            }
        } else {
            if context == .sidebar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.createConversation()
                    } label: {
                        Label("New conversation", systemImage: "square.and.pencil")
                    }
                    .accessibilityLabel("New conversation")
                }
            }
            ToolbarItem(placement: context == .sheet ? .topBarLeading : .topBarTrailing) {
                Button("Select") {
                    isSelecting = true
                }
                .disabled(appState.conversations.isEmpty)
            }
            if context == .sheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func row(for conversation: ChatConversation) -> some View {
        if isSelecting {
            let isSelected = selectedIDs.contains(conversation.id)
            Button {
                toggleSelection(conversation.id)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    conversationRow(conversation)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            HStack(spacing: 10) {
                Button {
                    openConversation(conversation.id)
                } label: {
                    conversationRow(conversation)
                }
                .buttonStyle(.plain)

                Menu {
                    Section("Move to Folder") {
                        if appState.conversationFolders.isEmpty {
                            Button(action: showFolders) {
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
                    Button(action: showFolders) {
                        Label("Manage Folders", systemImage: "folder")
                    }
                    Divider()
                    Button {
                        presentedSheet = .info(conversation.id)
                    } label: {
                        Label("Info", systemImage: "info.circle")
                    }
                    Button {
                        duplicateConversation(conversation.id)
                    } label: {
                        Label("Duplicate", systemImage: "doc.on.doc")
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
    }

    private var selectionBar: some View {
        VStack(spacing: 10) {
            HStack {
                Text(selectedIDs.isEmpty ? "Select conversations" : "\(selectedIDs.count) selected")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Menu {
                    Section("Move to Folder") {
                        if appState.conversationFolders.isEmpty {
                            Button(action: showFolders) {
                                Label("Create a folder", systemImage: "plus")
                            }
                        } else {
                            ForEach(appState.conversationFolders) { folder in
                                Button {
                                    moveSelectedConversations(to: folder.id)
                                } label: {
                                    Label(folder.name, systemImage: "folder")
                                }
                            }
                        }
                        Button {
                            moveSelectedConversations(to: nil)
                        } label: {
                            Label("Unfiled", systemImage: "folder")
                        }
                    }
                } label: {
                    selectionActionLabel("Move to Folder", systemImage: "folder")
                }
                .disabled(selectedIDs.isEmpty)

                Button {
                    toggleSelectedPin()
                } label: {
                    selectionActionLabel(
                        allSelectedPinned ? "Unpin" : "Pin",
                        systemImage: allSelectedPinned ? "pin.slash" : "pin"
                    )
                }
                .disabled(selectedIDs.isEmpty)

                Button(role: .destructive) {
                    isShowingBulkDeleteConfirmation = true
                } label: {
                    selectionActionLabel("Delete", systemImage: "trash", tint: .red)
                }
                .disabled(selectedIDs.isEmpty)
            }
            .buttonStyle(.plain)
            .opacity(selectedIDs.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private func selectionActionLabel(
        _ title: String,
        systemImage: String,
        tint: Color = .primary
    ) -> some View {
        VStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .contentShape(Rectangle())
    }

    private func openConversation(_ id: UUID) {
        if context == .sheet {
            dismiss()
        }
        Task {
            await appState.openConversation(id)
        }
    }

    private func duplicateConversation(_ id: UUID) {
        if context == .sheet {
            dismiss()
        }
        Task {
            await appState.duplicateConversation(id)
        }
    }

    private func showFolders() {
        if let onShowFolders {
            onShowFolders()
        } else {
            presentedSheet = .folders
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func toggleSelectAll() {
        let visibleIDs = Set(filteredConversations.map(\.id))
        if allVisibleSelected {
            selectedIDs.subtract(visibleIDs)
        } else {
            selectedIDs.formUnion(visibleIDs)
        }
    }

    private func moveSelectedConversations(to folderID: UUID?) {
        for id in selectedIDs {
            appState.moveConversation(id, toFolder: folderID)
        }
    }

    private func toggleSelectedPin() {
        let shouldPin = !allSelectedPinned
        for id in selectedIDs {
            appState.setConversationPinned(id, isPinned: shouldPin)
        }
    }

    private func deleteSelectedConversations() {
        let ids = selectedIDs
        exitSelectionMode()
        Task {
            for id in ids {
                await appState.deleteConversation(id)
            }
        }
    }

    private func exitSelectionMode() {
        isSelecting = false
        selectedIDs.removeAll()
    }

    private func conversationRow(_ conversation: ChatConversation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(conversation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if !appState.draft(for: conversation.id).isEmpty {
                    Image(systemName: "pencil")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .accessibilityLabel("Has saved draft")
                }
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
