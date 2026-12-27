import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct ConversationBottomPositionKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct MessageScrollRequest: Equatable {
    let id = UUID()
    let messageID: UUID
}

private struct ConversationInfoTarget: Identifiable {
    let id: UUID
}

struct ChatView: View {
    private enum PresentedSheet: String, Identifiable {
        case modelLibrary
        case inferenceSettings
        case conversationHistory
        case conversationFolders
        case bookmarkedReplies
        case promptSnippets
        case messageOutline

        var id: String { rawValue }
    }

    let appState: AppState

    @State private var presentedSheet: PresentedSheet?
    @State private var pendingBookmarkedMessageID: UUID?
    @State private var isShowingError = false
    @State private var isImportingMarkdown = false
    @State private var isFollowingLatestMessage = true
    @State private var pendingDeletionConversationID: UUID?
    @State private var pendingDeletionTitle = ""
    @State private var isShowingDeleteConfirmation = false
    @State private var pendingRenameConversationID: UUID?
    @State private var renameDraft = ""
    @State private var isShowingRenamePrompt = false
    @FocusState private var isRenameFieldFocused: Bool
    @State private var isShowingFindBar = false
    @State private var findQuery = ""
    @State private var currentFindMatchIndex = 0
    @State private var messageScrollRequest: MessageScrollRequest?
    @FocusState private var isFindFieldFocused: Bool
    @State private var jumpHighlightedMessageID: UUID?
    @State private var outlineSelectedMessageID: UUID?
    @State private var pendingRestoreBackup: ChatBackup?
    @State private var isShowingRestoreConfirmation = false
    @State private var isImportingBackup = false
    @State private var infoTarget: ConversationInfoTarget?
    @State private var copiedTranscriptCount = 0
    @State private var isShowingTranscriptCopied = false
    @State private var isShowingNewFolderPrompt = false
    @State private var newFolderDraft = ""
    @State private var pendingNewFolderConversationID: UUID?
    @FocusState private var isNewFolderFieldFocused: Bool

    private let bottomID = "conversation-bottom"

    var body: some View {
        VStack(spacing: 0) {
            chatHeader
            modelStatus
            Divider().overlay(Color.primary.opacity(0.04))

            if appState.activeModel == nil {
                FirstLaunchEmptyState {
                    presentedSheet = .modelLibrary
                }
            } else {
                if isShowingFindBar {
                    findBar
                }
                conversationView
            }
        }
        .background(Color(.systemGroupedBackground))
        .sensoryFeedback(.success, trigger: copiedTranscriptCount)
        .overlay(alignment: .bottom) {
            if isShowingTranscriptCopied {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityHidden(true)
                    Text("Transcript copied")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(.systemBackground))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.88), in: Capsule())
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .accessibilityLabel("Transcript copied")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MessageComposer(
                draft: draftBinding,
                placeholder: appState.needsModelReload
                    ? "Apply settings to continue"
                    : (appState.isLoadingModel
                        ? "Loading model…"
                        : (appState.activeModel == nil ? "Load a model to start chatting" : "Message your model…")),
                canSend: appState.activeModel != nil && !appState.isLoadingModel && !appState.needsModelReload,
                isGenerating: appState.isGenerating,
                onSend: sendDraft,
                onOpenPromptSnippets: { presentedSheet = .promptSnippets },
                onStop: appState.stopGeneration
            )
            .id(appState.activeConversationID)
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .modelLibrary:
                ModelLibraryView(appState: appState)
                    .presentationDragIndicator(.visible)
            case .inferenceSettings:
                InferenceSettingsView(appState: appState)
                    .presentationDragIndicator(.visible)
            case .conversationHistory:
                ConversationHistoryView(appState: appState, context: .sheet) {
                    presentedSheet = .conversationFolders
                }
            case .conversationFolders:
                ConversationFoldersView(appState: appState)
            case .bookmarkedReplies:
                BookmarkedRepliesView(appState: appState) { messageID in
                    pendingBookmarkedMessageID = messageID
                }
            case .promptSnippets:
                PromptSnippetsView(appState: appState)
            case .messageOutline:
                MessageOutlineView(
                    appState: appState,
                    selectedMessageID: outlineSelectedMessageID
                ) { messageID in
                    jumpToMessage(messageID)
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingMarkdown,
            allowedContentTypes: [UTType(filenameExtension: "md", conformingTo: .text) ?? .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                appState.importMarkdownTranscript(from: url)
            case .failure(let error):
                guard (error as? CocoaError)?.code != .userCancelled else { return }
                appState.reportImportError(error)
            }
        }
        .confirmationDialog(
            "Delete conversation?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let conversationID = pendingDeletionConversationID else { return }
                pendingDeletionConversationID = nil
                Task { await appState.deleteConversation(conversationID) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletionConversationID = nil
            }
        } message: {
            Text("\(pendingDeletionTitle) and its messages will be permanently deleted.")
        }
        .onChange(of: isShowingDeleteConfirmation) { _, isPresented in
            if !isPresented {
                pendingDeletionConversationID = nil
                pendingDeletionTitle = ""
            }
        }
        .onChange(of: appState.errorMessage) { _, message in
            isShowingError = message != nil
        }
        .alert("Local inference", isPresented: $isShowingError) {
            Button("OK") { appState.dismissError() }
        } message: {
            Text(appState.errorMessage ?? "Please try again.")
        }
        .onChange(of: appState.activeConversationID) { _, _ in
            if isShowingFindBar {
                dismissFind()
            }
            jumpHighlightedMessageID = nil
            outlineSelectedMessageID = nil
        }
        .onChange(of: findQuery) { _, query in
            currentFindMatchIndex = 0
            scrollToFirstMatch(for: query)
        }
    }

    private func transcript(for conversation: ChatConversation) -> String? {
        let messages = conversation.messages.compactMap { message -> String? in
            guard !message.content.isEmpty else { return nil }
            let speaker = message.role == .user ? "User" : "Assistant"
            return "\(speaker):\n\(message.content)"
        }
        guard !messages.isEmpty else { return nil }
        return ([conversation.title] + messages).joined(separator: "\n\n")
    }

    private func copyTranscript(_ transcript: String) {
        UIPasteboard.general.string = transcript
        copiedTranscriptCount += 1
        let copyCount = copiedTranscriptCount
        withAnimation(.easeInOut(duration: 0.2)) {
            isShowingTranscriptCopied = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard copiedTranscriptCount == copyCount else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                isShowingTranscriptCopied = false
            }
        }
    }

    private func markdownTranscript(for conversation: ChatConversation) -> String {
        let messages = conversation.messages.compactMap { message -> String? in
            guard !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            let speaker = message.role == .user ? "User" : "Assistant"
            return "## \(speaker)\n\n\(message.content)"
        }
        return (["# \(conversation.title)"] + messages).joined(separator: "\n\n") + "\n"
    }

    private var chatHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(.systemBackground))
                .frame(width: 38, height: 38)
                .background(Color.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("LOCAL")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(.primary)
                Text("PRIVATE INFERENCE")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button {
                presentedSheet = .modelLibrary
            } label: {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open model library")

            Button {
                presentedSheet = .inferenceSettings
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Inference settings")

            Menu {
                if let conversation = appState.currentConversation {
                    if let transcript = transcript(for: conversation) {
                        ShareLink(
                            item: transcript,
                            subject: Text(conversation.title),
                            preview: SharePreview(conversation.title)
                        ) {
                            Label("Share transcript", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            copyTranscript(transcript)
                        } label: {
                            Label("Copy transcript", systemImage: "doc.on.clipboard")
                        }
                    }
                    ShareLink(
                        item: MarkdownTranscriptFile(contents: markdownTranscript(for: conversation)),
                        subject: Text(conversation.title),
                        preview: SharePreview(conversation.title)
                    ) {
                        Label("Export Markdown", systemImage: "doc.text")
                    }
                    ShareLink(
                        item: PDFTranscriptFile(
                            title: conversation.title,
                            messages: conversation.messages
                        ),
                        subject: Text(conversation.title),
                        preview: SharePreview(conversation.title)
                    ) {
                        Label("Export PDF", systemImage: "doc.richtext")
                    }
                    Divider()
                }

                Button {
                    appState.createConversation()
                } label: {
                    Label("New conversation", systemImage: "square.and.pencil")
                }

                Button {
                    presentedSheet = .conversationHistory
                } label: {
                    Label("Search conversations", systemImage: "magnifyingglass")
                }

                Button {
                    beginFinding()
                } label: {
                    Label("Find in conversation", systemImage: "text.magnifyingglass")
                }
                .disabled(appState.currentConversation?.messages.isEmpty ?? true)

                Button {
                    presentedSheet = .messageOutline
                } label: {
                    Label("Jump to Message", systemImage: "list.number")
                }

                Button {
                    presentedSheet = .conversationFolders
                } label: {
                    Label("Folders", systemImage: "folder")
                }

                if let conversation = appState.currentConversation {
                    Menu {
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
                        if !appState.conversationFolders.isEmpty {
                            Divider()
                        }
                        Button {
                            appState.moveConversation(conversation.id, toFolder: nil)
                        } label: {
                            Label(
                                "None",
                                systemImage: appState.folderID(forConversation: conversation.id) == nil
                                    ? "checkmark"
                                    : "tray"
                            )
                        }
                        Divider()
                        Button {
                            pendingNewFolderConversationID = conversation.id
                            newFolderDraft = ""
                            isShowingNewFolderPrompt = true
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Label("Move to Folder", systemImage: "folder.badge.plus")
                    }
                }

                Button {
                    presentedSheet = .bookmarkedReplies
                } label: {
                    Label("Bookmarked Replies", systemImage: "bookmark")
                }

                Button {
                    presentedSheet = .promptSnippets
                } label: {
                    Label("Prompt Snippets", systemImage: "text.quote")
                }

                Button {
                    isImportingMarkdown = true
                } label: {
                    Label("Import Markdown", systemImage: "square.and.arrow.down")
                }

                Divider()

                ShareLink(
                    item: appState.makeBackupFile(),
                    subject: Text("JXAI Backup"),
                    preview: SharePreview("JXAI Backup")
                ) {
                    Label("Back Up All Chats", systemImage: "archivebox")
                }

                Button {
                    isImportingBackup = true
                } label: {
                    Label("Restore Backup", systemImage: "arrow.down.doc")
                }

                if appState.appLock.isLockEnabled {
                    Divider()
                    Button {
                        appState.lockNow()
                    } label: {
                        Label("Lock Now", systemImage: "lock")
                    }
                }

                if !appState.conversations.isEmpty {
                    Divider()
                    ForEach(appState.historyConversations) { conversation in
                        Menu {
                            Section("Move to Folder") {
                                if appState.conversationFolders.isEmpty {
                                    Button {
                                        presentedSheet = .conversationFolders
                                    } label: {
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
                            Button {
                                appState.setConversationPinned(
                                    conversation.id,
                                    isPinned: !appState.isConversationPinned(conversation.id)
                                )
                            } label: {
                                if appState.isConversationPinned(conversation.id) {
                                    Label("Unpin conversation", systemImage: "pin.slash")
                                } else {
                                    Label("Pin conversation", systemImage: "pin")
                                }
                            }
                            Button {
                                Task { await appState.openConversation(conversation.id) }
                            } label: {
                                Label("Open conversation", systemImage: "bubble.left")
                            }
                            Button {
                                infoTarget = ConversationInfoTarget(id: conversation.id)
                            } label: {
                                Label("Info", systemImage: "info.circle")
                            }
                            Button {
                                Task { await appState.duplicateConversation(conversation.id) }
                            } label: {
                                Label("Duplicate conversation", systemImage: "doc.on.doc")
                            }
                            Button {
                                pendingRenameConversationID = conversation.id
                                renameDraft = conversation.title
                                isShowingRenamePrompt = true
                            } label: {
                                Label("Rename conversation", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                pendingDeletionConversationID = conversation.id
                                pendingDeletionTitle = conversation.title
                                isShowingDeleteConfirmation = true
                            } label: {
                                Label("Delete conversation", systemImage: "trash")
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if conversation.id == appState.activeConversationID {
                                    Image(systemName: "checkmark")
                                }
                                if appState.isConversationPinned(conversation.id) {
                                    Image(systemName: "pin.fill")
                                        .foregroundStyle(.secondary)
                                }
                                Text(conversation.title)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .accessibilityLabel("Conversation history")
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Color(.systemBackground))
        .alert("Rename conversation", isPresented: $isShowingRenamePrompt) {
            TextField("Conversation name", text: $renameDraft)
                .focused($isRenameFieldFocused)
                .onSubmit(saveRename)
            Button("Save", action: saveRename)
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel, action: cancelRename)
        } message: {
            Text("Enter a name for this conversation.")
        }
        .onChange(of: isShowingRenamePrompt) { _, isPresented in
            if isPresented {
                Task { @MainActor in
                    await Task.yield()
                    guard isShowingRenamePrompt else { return }
                    isRenameFieldFocused = true
                }
            } else {
                isRenameFieldFocused = false
                pendingRenameConversationID = nil
                renameDraft = ""
            }
        }
        .fileImporter(
            isPresented: $isImportingBackup,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                handleBackupFile(at: url)
            case .failure(let error):
                guard (error as? CocoaError)?.code != .userCancelled else { return }
                appState.reportError("Could not open the backup file: \(error.localizedDescription)")
            }
        }
        .confirmationDialog(
            "Restore backup?",
            isPresented: $isShowingRestoreConfirmation,
            titleVisibility: .visible
        ) {
            Button("Replace & Restore", role: .destructive) {
                guard let backup = pendingRestoreBackup else { return }
                pendingRestoreBackup = nil
                appState.restoreBackup(backup)
            }
            Button("Cancel", role: .cancel) {
                pendingRestoreBackup = nil
            }
        } message: {
            if let backup = pendingRestoreBackup {
                let count = backup.conversations.count
                Text("This replaces the \(count) \(count == 1 ? "conversation" : "conversations"), folders, pins, bookmarks, prompt presets and settings saved on this device.")
            }
        }
        .onChange(of: isShowingRestoreConfirmation) { _, isPresented in
            if !isPresented {
                pendingRestoreBackup = nil
            }
        }
        .sheet(item: $infoTarget) { target in
            ConversationInfoView(appState: appState, conversationID: target.id)
        }
    }

    private var modelStatus: some View {
        Menu {
            modelSwitcherMenu
        } label: {
            modelStatusLabel
        }
        .disabled(appState.isLoadingModel)
        .accessibilityHint("Choose a downloaded model to switch to")
        .alert("New Folder", isPresented: $isShowingNewFolderPrompt) {
            TextField("Folder name", text: $newFolderDraft)
                .focused($isNewFolderFieldFocused)
            Button("Create", action: createFolderAndMoveConversation)
                .disabled(newFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {
                pendingNewFolderConversationID = nil
                newFolderDraft = ""
            }
        } message: {
            Text("Name a new folder for this conversation.")
        }
        .onChange(of: isShowingNewFolderPrompt) { _, isPresented in
            if isPresented {
                Task { @MainActor in
                    await Task.yield()
                    guard isShowingNewFolderPrompt else { return }
                    isNewFolderFieldFocused = true
                }
            } else {
                isNewFolderFieldFocused = false
                pendingNewFolderConversationID = nil
                newFolderDraft = ""
            }
        }
    }

    private func createFolderAndMoveConversation() {
        let name = newFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let conversationID = pendingNewFolderConversationID,
              let folderID = appState.createConversationFolder(named: name) else {
            return
        }
        appState.moveConversation(conversationID, toFolder: folderID)
        pendingNewFolderConversationID = nil
        newFolderDraft = ""
        isShowingNewFolderPrompt = false
    }

    @ViewBuilder
    private var modelSwitcherMenu: some View {
        let downloadedModels = appState.downloads.libraryModels.filter { appState.downloads.isDownloaded($0) }
        if downloadedModels.isEmpty {
            Text("No downloaded models")
        } else {
            Section("Models") {
                ForEach(downloadedModels) { model in
                    Button {
                        Task { await appState.switchModel(model) }
                    } label: {
                        let title = appState.isDefaultModel(model)
                            ? "\(model.displayName) · Default"
                            : model.displayName
                        if appState.activeModel?.id == model.id {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
            if let activeModel = appState.activeModel, appState.downloads.isDownloaded(activeModel) {
                Section {
                    Button {
                        appState.setDefaultModel(appState.isDefaultModel(activeModel) ? nil : activeModel)
                    } label: {
                        if appState.isDefaultModel(activeModel) {
                            Label("Remove as Default", systemImage: "star.slash")
                        } else {
                            Label("Use as Default for New Chats", systemImage: "star")
                        }
                    }
                }
            }
        }
        Divider()
        Button {
            presentedSheet = .modelLibrary
        } label: {
            Label("Manage Models", systemImage: "square.stack.3d.up")
        }
    }

    private var modelStatusLabel: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(appState.activeModel == nil ? Color.secondary.opacity(0.4) : Color.green)
                .frame(width: 7, height: 7)

            if appState.isLoadingModel {
                ProgressView().controlSize(.mini)
                Text("Loading model into memory")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else if let model = appState.activeModel {
                Text(model.displayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(appState.needsModelReload ? "APPLY" : (appState.activeRuntimeInfo?.cacheDescription ?? "\(appState.inferenceSettings.kvCacheType.rawValue) KV"))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(appState.needsModelReload ? Color.orange : Color.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                Text(appState.activeRuntimeInfo?.configuration.gpuLayers == 0 ? "CPU" : "METAL")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
            } else {
                Text("No model loaded")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("ON-DEVICE")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)
            }

            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .background(Color(.systemBackground))
    }

    private var conversationView: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if let conversation = appState.currentConversation {
                            let highlightedMessageID = jumpHighlightedMessageID ?? currentFindMatchMessageID
                            if conversation.messages.isEmpty {
                                ReadyConversationState(modelName: appState.activeModel?.displayName ?? "")
                                    .frame(maxWidth: .infinity, minHeight: 300, alignment: .center)
                            }
                            ForEach(conversation.messages) { message in
                                MessageBubble(
                                    message: message,
                                    conversationTitle: conversation.title,
                                    isLastAssistant: conversation.messages.last?.id == message.id,
                                    isGenerating: appState.isGenerating,
                                    isBookmarked: appState.isMessageBookmarked(message.id),
                                    isSpeaking: appState.speakingMessageID == message.id,
                                    isFindHighlighted: highlightedMessageID == message.id,
                                    showsTimestamp: appState.inferenceSettings.showMessageTimes,
                                    textSize: appState.inferenceSettings.chatTextSize,
                                    canEditUserMessage: !appState.isGenerating
                                        && !appState.isLoadingModel
                                        && appState.activeModel != nil
                                        && !appState.needsModelReload,
                                    canContinue: appState.canContinueResponse(for: message.id),
                                    onRegenerate: appState.regenerateLastResponse,
                                    onContinue: appState.continueLastResponse,
                                    onEditAndResend: { messageID, replacementText in
                                        appState.editAndResendUserMessage(messageID, with: replacementText)
                                    },
                                    onToggleBookmark: { messageID in
                                        appState.toggleBookmark(for: messageID)
                                    },
                                    onToggleSpeech: { messageID in
                                        appState.toggleSpeech(for: messageID)
                                    },
                                    onBranch: { messageID in
                                        let conversationID = appState.activeConversationID
                                        Task {
                                            await appState.branchConversation(
                                                from: conversationID,
                                                through: messageID
                                            )
                                        }
                                    }
                                )
                                .id(message.id)
                            }
                        }
                        if appState.inferenceSettings.showInferenceMetrics,
                           let metrics = appState.inferenceMetrics {
                            InferenceMetricsCard(
                                metrics: metrics,
                                contextLength: appState.inferenceSettings.contextLength
                            )
                            .padding(.top, 8)
                        }
                        GeometryReader { marker in
                            Color.clear.preference(
                                key: ConversationBottomPositionKey.self,
                                value: marker.frame(in: .named("conversationScroll")).maxY
                            )
                        }
                        .frame(height: 2)
                        .id(bottomID)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 24)
                    .padding(.bottom, 18)
                }
                .coordinateSpace(name: "conversationScroll")
                .scrollDismissesKeyboard(.interactively)
                .onPreferenceChange(ConversationBottomPositionKey.self) { bottomPosition in
                    let shouldFollow = bottomPosition <= viewport.size.height + 48
                    if shouldFollow != isFollowingLatestMessage {
                        isFollowingLatestMessage = shouldFollow
                    }
                }
                .onChange(of: appState.latestMessageContent) { _, _ in
                    scrollToLatestIfFollowing(proxy)
                }
                .onChange(of: appState.currentConversation?.messages.count ?? 0) { _, _ in
                    scrollToLatestIfFollowing(proxy)
                }
                .onChange(of: appState.activeConversationID) { _, _ in
                    isFollowingLatestMessage = true
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
                .onChange(of: pendingBookmarkedMessageID) { _, messageID in
                    guard let messageID else { return }
                    isFollowingLatestMessage = false
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(messageID, anchor: .center)
                    }
                    pendingBookmarkedMessageID = nil
                }
                .onChange(of: messageScrollRequest) { _, request in
                    guard let request else { return }
                    isFollowingLatestMessage = false
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(request.messageID, anchor: .center)
                    }
                }
                .onAppear {
                    isFollowingLatestMessage = true
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
                .overlay(alignment: .bottomTrailing) {
                    if !isFollowingLatestMessage {
                        Button {
                            isFollowingLatestMessage = true
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(bottomID, anchor: .bottom)
                            }
                        } label: {
                            Label("Latest", systemImage: "arrow.down")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Scroll to latest message")
                        .padding(.trailing, 18)
                        .padding(.bottom, 14)
                    }
                }
            }
        }
    }

    private func scrollToLatestIfFollowing(_ proxy: ScrollViewProxy) {
        guard isFollowingLatestMessage else { return }
        proxy.scrollTo(bottomID, anchor: .bottom)
    }

    private var trimmedFindQuery: String {
        findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var findMatches: [ConversationMatch] {
        guard isShowingFindBar, !trimmedFindQuery.isEmpty else { return [] }
        return ConversationSearch.matches(
            in: appState.currentConversation?.messages ?? [],
            query: trimmedFindQuery
        )
    }

    private var currentFindMatch: ConversationMatch? {
        let matches = findMatches
        guard !matches.isEmpty else { return nil }
        return matches[min(max(0, currentFindMatchIndex), matches.count - 1)]
    }

    private var currentFindMatchMessageID: UUID? {
        guard isShowingFindBar, !trimmedFindQuery.isEmpty else { return nil }
        return currentFindMatch?.messageID
    }

    private var findCountText: String {
        guard !trimmedFindQuery.isEmpty else { return "" }
        let matches = findMatches
        guard !matches.isEmpty else { return "No matches" }
        let current = min(max(0, currentFindMatchIndex), matches.count - 1)
        return "\(current + 1) of \(matches.count)"
    }

    private var findBar: some View {
        let hasMatches = !findMatches.isEmpty
        return HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                TextField("Find in conversation", text: $findQuery)
                    .font(.subheadline)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .focused($isFindFieldFocused)
                    .onSubmit(goToNextMatch)
                    .accessibilityLabel("Find in conversation")
            }
            .padding(.horizontal, 11)
            .frame(height: 38)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }

            if !trimmedFindQuery.isEmpty {
                Text(findCountText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .fixedSize()
                    .accessibilityLabel(findCountText)
            }

            HStack(spacing: 0) {
                Button(action: goToPreviousMatch) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 38)
                        .contentShape(Rectangle())
                }
                .disabled(!hasMatches)
                .accessibilityLabel("Previous match")

                Button(action: goToNextMatch) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 38)
                        .contentShape(Rectangle())
                }
                .disabled(!hasMatches)
                .accessibilityLabel("Next match")
            }
            .buttonStyle(.plain)
            .foregroundStyle(hasMatches ? Color.primary : Color.secondary.opacity(0.45))

            Button(action: dismissFind) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close find")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private func beginFinding() {
        isShowingFindBar = true
        Task { @MainActor in
            await Task.yield()
            guard isShowingFindBar else { return }
            isFindFieldFocused = true
        }
    }

    private func dismissFind() {
        isShowingFindBar = false
        isFindFieldFocused = false
        findQuery = ""
        currentFindMatchIndex = 0
        messageScrollRequest = nil
    }

    private func goToNextMatch() {
        stepFindMatch(by: 1)
    }

    private func goToPreviousMatch() {
        stepFindMatch(by: -1)
    }

    private func stepFindMatch(by offset: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        let current = min(max(0, currentFindMatchIndex), matches.count - 1)
        let next = (current + offset + matches.count) % matches.count
        currentFindMatchIndex = next
        messageScrollRequest = MessageScrollRequest(messageID: matches[next].messageID)
    }

    private func scrollToFirstMatch(for query: String) {
        let matches = ConversationSearch.matches(
            in: appState.currentConversation?.messages ?? [],
            query: query
        )
        guard let first = matches.first else {
            messageScrollRequest = nil
            return
        }
        messageScrollRequest = MessageScrollRequest(messageID: first.messageID)
    }

    private func jumpToMessage(_ messageID: UUID) {
        outlineSelectedMessageID = messageID
        jumpHighlightedMessageID = messageID
        messageScrollRequest = MessageScrollRequest(messageID: messageID)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard jumpHighlightedMessageID == messageID else { return }
            jumpHighlightedMessageID = nil
        }
    }

    private func handleBackupFile(at url: URL) {
        let hasSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let data = try Data(contentsOf: url)
            guard let backup = appState.decodeBackup(from: data) else { return }
            pendingRestoreBackup = backup
            isShowingRestoreConfirmation = true
        } catch {
            appState.reportError("Could not read the backup file: \(error.localizedDescription)")
        }
    }

    private func saveRename() {
        guard let conversationID = pendingRenameConversationID,
              !renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        appState.renameConversation(conversationID, to: renameDraft)
        isShowingRenamePrompt = false
        isRenameFieldFocused = false
    }

    private func cancelRename() {
        isShowingRenamePrompt = false
        isRenameFieldFocused = false
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { appState.draft(for: appState.activeConversationID) },
            set: { appState.setDraft($0, for: appState.activeConversationID) }
        )
    }

    private func sendDraft() {
        let message = draftBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        appState.setDraft("", for: appState.activeConversationID)
        appState.sendMessage(message)
    }
}

private struct FirstLaunchEmptyState: View {
    let onBrowseModels: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Spacer(minLength: 28)

                HStack(spacing: 8) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text("ON-DEVICE · OFFLINE AFTER DOWNLOAD")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 13) {
                    Text("Your model.\nYour device.")
                        .font(.system(size: 38, weight: .semibold, design: .rounded))
                        .tracking(-1.3)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Download a compact GGUF model to get started. Once it’s saved locally, your conversations run on your iPhone and stay there.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: onBrowseModels) {
                    HStack(spacing: 10) {
                        Text("Explore models")
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(.systemBackground))
                    .padding(.horizontal, 18)
                    .frame(height: 50)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the curated GGUF model catalog")

                VStack(alignment: .leading, spacing: 14) {
                    Label("A good place to start", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Image(systemName: "cpu")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 40, height: 40)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Qwen 3 0.6B")
                                .font(.subheadline.weight(.semibold))
                            Text("Compact · Q4_K_M · Hugging Face")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                }

                HStack(spacing: 9) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(.secondary)
                    Text("No account · No cloud inference · No prompt uploads")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 2)

                Spacer(minLength: 24)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }
}

private struct ReadyConversationState: View {
    let modelName: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform")
                .font(.system(size: 27, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 64)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            Text("Ready when you are")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Text("\(modelName) is loaded locally. Send a message to begin.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .padding(.horizontal, 24)
    }
}

private struct MessageComposer: View {
    @Binding var draft: String
    let placeholder: String
    let canSend: Bool
    let isGenerating: Bool
    let onSend: () -> Void
    let onOpenPromptSnippets: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if canSend && !isGenerating {
                Button(action: onOpenPromptSnippets) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Prompt snippets")
            }

            TextField(placeholder, text: $draft, axis: .vertical)
                .font(.body)
                .lineLimit(1...5)
                .submitLabel(.send)
                .onSubmit(onSend)
                .disabled(!canSend || isGenerating)
                .padding(.leading, canSend && !isGenerating ? 0 : 14)
                .padding(.vertical, 12)
                .accessibilityLabel("Message your model")

            if !draft.isEmpty && canSend && !isGenerating {
                Button {
                    draft = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear draft")
            }

            if isGenerating {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 38, height: 38)
                        .background(Color.primary, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop response")
            } else {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 38, height: 38)
                        .background(canSend && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.primary : Color.secondary.opacity(0.35), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canSend || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send message")
            }
        }
        .padding(8)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Color(.systemBackground))
    }
}



private struct InferenceMetricsCard: View {
    let metrics: InferenceMetrics
    let contextLength: Int

    private let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]

    private var trimmedCaption: String {
        let count = metrics.trimmedMessageCount
        let wording = count == 1 ? "older message was" : "older messages were"
        return "\(count) \(wording) left out of this prompt to fit the context window."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("INFERENCE METRICS", systemImage: "waveform.path")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(0.7)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                metric("GENERATED", speed(metrics.generatedTokensPerSecond))
                metric("PROMPT EVAL", speed(metrics.promptTokensPerSecond))
                metric("TIME TO FIRST TOKEN", duration(metrics.timeToFirstToken))
                metric("EST. K/V CACHE", memory(metrics.kvCacheEstimateBytes))
                metric("APP MEMORY", metrics.memoryUsageBytes.map(memory) ?? "—")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("CONTEXT")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(0.3)
                    .foregroundStyle(.tertiary)
                Text("\(metrics.promptTokenCount.formatted()) / \(contextLength.formatted()) tokens")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if metrics.trimmedMessageCount > 0 {
                Text(trimmedCaption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .tracking(0.3)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func speed(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f tok/s", value)
    }

    private func duration(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.2f s", value)
    }

    private func memory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }
}
