import SwiftUI

struct StorageView: View {
    private enum PendingClearAction: Identifiable {
        case model(GGUFModel)
        case conversations
        case backups

        var id: String {
            switch self {
            case .model(let model): "model-\(model.id)"
            case .conversations: "conversations"
            case .backups: "backups"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    let appState: AppState

    @State private var backupExports: [BackupExport] = []
    @State private var pendingClear: PendingClearAction?

    private var downloadedModels: [GGUFModel] {
        appState.downloads.libraryModels
            .filter { appState.downloads.isDownloaded($0) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    private var conversationsWithMessages: Int {
        appState.conversations.filter { conversation in
            conversation.messages.contains { message in
                !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }.count
    }

    private var conversationsSizeBytes: Int64 {
        appState.conversationsStorageSizeBytes
    }

    private var backupsSizeBytes: Int64 {
        backupExports.reduce(Int64.zero) { $0 + $1.sizeBytes }
    }

    private var totalUsedBytes: Int64 {
        appState.downloads.localModelStorageBytes + conversationsSizeBytes + backupsSizeBytes
    }

    private var isEmpty: Bool {
        downloadedModels.isEmpty && conversationsWithMessages == 0 && backupExports.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summaryCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if isEmpty {
                    Section {
                        ContentUnavailableView(
                            "Nothing stored yet",
                            systemImage: "internaldrive",
                            description: Text("Models you download and conversations you save will appear here.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 220)
                        .listRowBackground(Color.clear)
                    }
                } else {
                    if !downloadedModels.isEmpty {
                        Section {
                            ForEach(downloadedModels) { model in
                                modelRow(model)
                            }
                        } header: {
                            Text("Downloaded Models")
                        } footer: {
                            Text("Deleting a model removes its file from this device. Saved conversations are kept.")
                        }
                    }

                    Section {
                        clearRow(
                            title: "Conversations",
                            detail: conversationsDetail,
                            actionTitle: "Clear",
                            isDisabled: conversationsWithMessages == 0
                        ) {
                            pendingClear = .conversations
                        }
                        clearRow(
                            title: "Backup Exports",
                            detail: backupsDetail,
                            actionTitle: "Clear",
                            isDisabled: backupExports.isEmpty
                        ) {
                            pendingClear = .backups
                        }
                    } header: {
                        Text("Conversations & Backups")
                    } footer: {
                        Text("Clearing conversations deletes every saved chat and its messages. Clearing backup exports removes backup files created by this app. Folders and settings stay.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Storage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                appState.downloads.refreshAvailableStorage()
                reloadBackupExports()
            }
            .confirmationDialog(
                pendingClear.map(confirmationTitle) ?? "Confirm",
                isPresented: Binding(
                    get: { pendingClear != nil },
                    set: { isPresented in
                        if !isPresented {
                            pendingClear = nil
                        }
                    }
                ),
                titleVisibility: .visible,
                presenting: pendingClear
            ) { action in
                confirmationButtons(for: action)
            } message: { action in
                Text(confirmationMessage(for: action))
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("USED BY JXAI")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    Text(formatted(totalUsedBytes))
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)
            }

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text("AVAILABLE ON DEVICE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text(appState.downloads.formattedAvailableStorage)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.primary)
            }

            Text("Models \(appState.downloads.formattedLocalModelStorage) · Chats \(formatted(conversationsSizeBytes)) · Backups \(formatted(backupsSizeBytes))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private func modelRow(_ model: GGUFModel) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(appState.activeModel?.id == model.id ? "In use" : "On this device")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(formatted(appState.downloads.fileSizeBytes(for: model) ?? model.estimatedDownloadBytes))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Button {
                pendingClear = .model(model)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.red)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(appState.isLoadingModel)
            .accessibilityLabel("Delete \(model.displayName) from this device")
        }
        .padding(.vertical, 2)
    }

    private var conversationsDetail: String {
        let count = conversationsWithMessages
        guard count > 0 else { return "No saved conversations" }
        return "\(count) saved \(count == 1 ? "conversation" : "conversations") · \(formatted(conversationsSizeBytes))"
    }

    private var backupsDetail: String {
        let count = backupExports.count
        guard count > 0 else { return "No backup exports" }
        return "\(count) \(count == 1 ? "backup" : "backups") · \(formatted(backupsSizeBytes))"
    }

    private func clearRow(
        title: String,
        detail: String,
        actionTitle: String,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(actionTitle, role: .destructive, action: action)
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
                .disabled(isDisabled)
        }
        .padding(.vertical, 2)
    }

    private func confirmationTitle(for action: PendingClearAction) -> String {
        switch action {
        case .model: "Delete model?"
        case .conversations: "Clear all conversations?"
        case .backups: "Clear backup exports?"
        }
    }

    private func confirmationMessage(for action: PendingClearAction) -> String {
        switch action {
        case .model(let model):
            return "\(model.displayName) will be removed from local storage. Saved conversations stay on this device."
        case .conversations:
            let count = conversationsWithMessages
            return "This permanently deletes \(count) saved \(count == 1 ? "conversation" : "conversations") and their messages. Folders stay, and their conversation assignments are cleared."
        case .backups:
            let count = backupExports.count
            return "This removes \(count) exported backup \(count == 1 ? "file" : "files") from temporary storage. Chats and settings on this device are not affected."
        }
    }

    @ViewBuilder
    private func confirmationButtons(for action: PendingClearAction) -> some View {
        switch action {
        case .model(let model):
            Button("Delete Model", role: .destructive) {
                pendingClear = nil
                Task {
                    await appState.deleteModel(model)
                    appState.downloads.refreshAvailableStorage()
                }
            }
        case .conversations:
            Button("Clear Conversations", role: .destructive) {
                pendingClear = nil
                appState.clearAllConversations()
                appState.downloads.refreshAvailableStorage()
            }
        case .backups:
            Button("Clear Backups", role: .destructive) {
                pendingClear = nil
                clearBackupExports()
            }
        }
        Button("Cancel", role: .cancel) {
            pendingClear = nil
        }
    }

    private func reloadBackupExports() {
        backupExports = BackupExportStorage.exports()
    }

    private func clearBackupExports() {
        BackupExportStorage.clear()
        reloadBackupExports()
        appState.downloads.refreshAvailableStorage()
    }

    private func formatted(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}
