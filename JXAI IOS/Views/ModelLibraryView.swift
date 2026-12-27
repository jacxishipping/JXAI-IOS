import SwiftUI
import UniformTypeIdentifiers

private enum ModelLibraryFilter: String, CaseIterable, Identifiable {
    case all
    case onDevice
    case fitsDevice

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .onDevice: "On Device"
        case .fitsDevice: "Fits Device"
        }
    }
}

private enum ModelLibrarySort: String, CaseIterable, Identifiable {
    case nameAscending
    case nameDescending
    case sizeAscending
    case sizeDescending

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: "Name A–Z"
        case .nameDescending: "Name Z–A"
        case .sizeAscending: "Size smallest first"
        case .sizeDescending: "Size largest first"
        }
    }
}

struct ModelLibraryView: View {
    let appState: AppState

    @Environment(\.dismiss) private var dismiss
    @State private var isShowingError = false
    @State private var isImporterPresented = false
    @State private var modelForDetails: GGUFModel?
    @State private var modelPendingDeletion: GGUFModel?
    @State private var isDeleteConfirmationPresented = false
    @State private var searchText = ""
    @State private var filter = ModelLibraryFilter.all
    @State private var sort: ModelLibrarySort = ModelLibraryView.restoredSort()
    @State private var isShowingStorage = false
    @State private var renameTarget: GGUFModel?
    @State private var renameDraft = ""

    private var isLibraryBusy: Bool {
        appState.isLoadingModel
            || appState.downloads.isImporting
            || appState.downloads.downloadingModelID != nil
            || appState.downloads.checkingDownloadModelID != nil
            || appState.downloads.resumableDownloadModelID != nil
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleCatalog: [GGUFModel] {
        sorted(GGUFModel.catalog.filter(isVisible))
    }

    private var visibleImportedModels: [GGUFModel] {
        sorted(appState.downloads.importedModels.filter(isVisible))
    }

    private func sorted(_ models: [GGUFModel]) -> [GGUFModel] {
        models.sorted { lhs, rhs in
            let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            switch sort {
            case .nameAscending:
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
            case .nameDescending:
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedDescending
            case .sizeAscending, .sizeDescending:
                let leftSize = modelSizeBytes(lhs)
                let rightSize = modelSizeBytes(rhs)
                guard leftSize != rightSize else {
                    return comparison == .orderedAscending
                }
                return sort == .sizeAscending ? leftSize < rightSize : leftSize > rightSize
            }
        }
    }

    private func modelSizeBytes(_ model: GGUFModel) -> Int64 {
        appState.downloads.fileSizeBytes(for: model) ?? model.estimatedDownloadBytes
    }

    private var hasActiveFilters: Bool {
        !trimmedSearchText.isEmpty || filter != .all
    }

    private func isVisible(_ model: GGUFModel) -> Bool {
        if appState.activeModel?.id == model.id {
            return true
        }
        let query = trimmedSearchText
        if !query.isEmpty {
            let matchesName = model.displayName.localizedStandardContains(query)
                || model.fileName.localizedStandardContains(query)
            guard matchesName else { return false }
        }
        switch filter {
        case .all:
            return true
        case .onDevice:
            return appState.downloads.isDownloaded(model)
        case .fitsDevice:
            let suitability = model.ramSuitability(
                fileSizeBytes: appState.downloads.fileSizeBytes(for: model)
            )
            return suitability != .notRecommended
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    libraryIntro
                    storageCard
                    importButton
                    filterControl

                    if visibleCatalog.isEmpty && visibleImportedModels.isEmpty {
                        emptyState
                    } else {
                        if !visibleCatalog.isEmpty {
                            sectionHeading("STARTER CATALOG", subtitle: "Curated GGUF models")
                            VStack(spacing: 12) {
                                ForEach(visibleCatalog) { model in
                                    modelRow(model)
                                }
                            }
                        }

                        if !visibleImportedModels.isEmpty {
                            sectionHeading("IMPORTED FROM FILES", subtitle: "Stored in this app’s Models folder")
                            VStack(spacing: 12) {
                                ForEach(visibleImportedModels) { model in
                                    modelRow(model)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Model library")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search models"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.medium)
                }
            }
            .sheet(item: $modelForDetails) { model in
                ModelDetailView(model: model, appState: appState)
                    .presentationDragIndicator(.visible)
            }
            .fileImporter(
                isPresented: $isImporterPresented,
                allowedContentTypes: [UTType(filenameExtension: "gguf", conformingTo: .data) ?? .data],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    appState.downloads.importModels(from: urls)
                case .failure(let error):
                    appState.downloads.presentError("Could not open the selected file: \(error.localizedDescription)")
                }
            }
            .confirmationDialog(
                "Delete model from this device?",
                isPresented: $isDeleteConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("Delete Model", role: .destructive) {
                    guard let model = modelPendingDeletion else { return }
                    modelPendingDeletion = nil
                    Task { await appState.deleteModel(model) }
                }
                Button("Cancel", role: .cancel) {
                    modelPendingDeletion = nil
                }
            } message: {
                if let model = modelPendingDeletion {
                    Text("\(model.displayName) will be removed from local storage. Your saved conversations will remain.")
                }
            }
            .onChange(of: appState.downloads.errorMessage) { _, message in
                isShowingError = message != nil
            }
            .onChange(of: appState.errorMessage) { _, message in
                isShowingError = message != nil
            }
            .alert("Model library", isPresented: $isShowingError) {
                Button("OK") {
                    appState.downloads.clearError()
                    appState.dismissError()
                }
            } message: {
                Text(appState.downloads.errorMessage ?? appState.errorMessage ?? "Please try again.")
            }
        }
        .task {
            appState.downloads.refreshLibrary()
        }
    }

    private var filterControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show models", selection: $filter) {
                ForEach(ModelLibraryFilter.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Filter models")

            HStack(spacing: 8) {
                if hasActiveFilters {
                    Text(filterSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                } else {
                    Spacer(minLength: 0)
                }

                sortMenu
            }
        }
    }

    private static let sortDefaultsKey = "modelLibrarySort"

    private static func restoredSort() -> ModelLibrarySort {
        guard let rawValue = UserDefaults.standard.string(forKey: sortDefaultsKey),
              let saved = ModelLibrarySort(rawValue: rawValue) else {
            return .nameAscending
        }
        return saved
    }

    private func selectSort(_ option: ModelLibrarySort) {
        sort = option
        UserDefaults.standard.set(option.rawValue, forKey: Self.sortDefaultsKey)
    }

    private var sortMenu: some View {
        Menu {
            ForEach(ModelLibrarySort.allCases) { option in
                Button {
                    selectSort(option)
                } label: {
                    if sort == option {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                Text(sort.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(Color.primary.opacity(0.06), in: Capsule())
        }
        .accessibilityLabel("Sort models")
        .accessibilityValue(sort.title)
    }

    private var filterSummary: String {
        let visibleCount = visibleCatalog.count + visibleImportedModels.count
        let totalCount = GGUFModel.catalog.count + appState.downloads.importedModels.count
        if visibleCount == totalCount {
            return "Showing all \(totalCount) \(totalCount == 1 ? "model" : "models")"
        }
        return "Showing \(visibleCount) of \(totalCount) \(totalCount == 1 ? "model" : "models")"
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text("No matching models")
                .font(.headline)
                .foregroundStyle(.primary)

            Text("Try another name, or show every model again.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(action: clearFilters) {
                Text("Clear Filters")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(.systemBackground))
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .accessibilityHint("Clears the search and shows every model again")
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private func clearFilters() {
        searchText = ""
        filter = .all
    }

    private var libraryIntro: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle")
                Text("DOWNLOAD ONCE · CHAT OFFLINE")
                    .tracking(1.1)
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)

            Text("Choose a model")
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)

            Text("Browse the starter catalog or import your own GGUF. Models stay in this app’s Models folder, and inference runs locally.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private var storageCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "internaldrive")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 42, height: 42)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("AVAILABLE STORAGE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text(appState.downloads.formattedAvailableStorage)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.primary)
                Text("Models use \(appState.downloads.formattedLocalModelStorage) on this device")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                isShowingStorage = true
            } label: {
                HStack(spacing: 4) {
                    Text("Manage")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Manage storage")
            Button {
                appState.downloads.refreshLibrary()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(Color.primary.opacity(0.05), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh storage")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sheet(isPresented: $isShowingStorage) {
            StorageView(appState: appState)
        }
        .alert("Rename Model", isPresented: isRenameAlertPresented) {
            TextField("Model name", text: $renameDraft)
            Button("Save") {
                saveRename()
            }
            .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let target = renameTarget,
               appState.downloads.displayNameOverride(for: target) != nil {
                Button("Use File Name") {
                    if let target = renameTarget {
                        appState.downloads.renameImportedModel(target, to: "")
                    }
                    renameTarget = nil
                }
            }
            Button("Cancel", role: .cancel) {
                renameTarget = nil
            }
        } message: {
            if let target = renameTarget {
                Text("Choose a display name for \(target.fileName). The file itself stays unchanged.")
            }
        }
    }

    private var isRenameAlertPresented: Binding<Bool> {
        Binding(
            get: { renameTarget != nil },
            set: { isPresented in
                if !isPresented { renameTarget = nil }
            }
        )
    }

    private func saveRename() {
        guard let target = renameTarget else { return }
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appState.downloads.renameImportedModel(target, to: trimmed)
        renameTarget = nil
    }

    private var importButton: some View {
        Button {
            isImporterPresented = true
        } label: {
            HStack(spacing: 10) {
                if appState.downloads.isImporting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "square.and.arrow.down")
                }
                Text(appState.downloads.isImporting ? "Importing GGUF files…" : "Import GGUF from Files")
                Spacer()
                if !appState.downloads.isImporting {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 15)
            .frame(minHeight: 50)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isLibraryBusy)
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(0.9)
                .foregroundStyle(.secondary)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.top, 2)
    }

    private func modelRow(_ model: GGUFModel) -> some View {
        ModelLibraryRow(
            model: model,
            isDownloaded: appState.downloads.isDownloaded(model),
            isActive: appState.activeModel?.id == model.id,
            isLoading: appState.loadingModelID == model.id,
            isDownloading: appState.downloads.downloadingModelID == model.id,
            isPaused: appState.downloads.pausedDownloadModelID == model.id && appState.downloads.checkingDownloadModelID != model.id,
            isPausing: appState.downloads.isPausingDownload,
            isCanceling: appState.downloads.isCancelingDownload,
            isCheckingDownload: appState.downloads.checkingDownloadModelID == model.id,
            isQueued: appState.downloads.isQueued(model),
            isDefault: appState.isDefaultModel(model),
            canRename: appState.downloads.isDownloaded(model) && !model.isCurated,
            isBusy: isLibraryBusy,
            progress: appState.downloads.progress,
            progressText: appState.downloads.formattedDownloadBytes,
            speedText: appState.downloads.formattedTransferSpeed,
            etaText: appState.downloads.formattedTimeRemaining,
            sizeText: appState.downloads.formattedFileSize(for: model),
            suitability: model.ramSuitability(fileSizeBytes: appState.downloads.fileSizeBytes(for: model)),
            onDetails: { modelForDetails = model },
            onRename: {
                renameDraft = appState.downloads.displayNameOverride(for: model) ?? model.displayName
                renameTarget = model
            },
            onDownload: { appState.downloads.startDownload(model) },
            onRemoveFromQueue: { appState.downloads.removeQueuedDownload(model) },
            onToggleDefault: {
                appState.setDefaultModel(appState.isDefaultModel(model) ? nil : model)
            },
            onPause: { appState.downloads.pauseDownload() },
            onResume: { appState.downloads.resumeDownload(model) },
            onCancelDownload: { appState.downloads.cancelDownload() },
            onSelect: {
                Task {
                    await appState.activateModel(model)
                    if appState.activeModel?.id == model.id {
                        dismiss()
                    }
                }
            },
            onDelete: {
                modelPendingDeletion = model
                isDeleteConfirmationPresented = true
            }
        )
    }
}

private struct ModelLibraryRow: View {
    let model: GGUFModel
    let isDownloaded: Bool
    let isActive: Bool
    let isLoading: Bool
    let isDownloading: Bool
    let isPaused: Bool
    let isPausing: Bool
    let isCanceling: Bool
    let isCheckingDownload: Bool
    let isQueued: Bool
    let isDefault: Bool
    let canRename: Bool
    let isBusy: Bool
    let progress: Double?
    let progressText: String
    let speedText: String
    let etaText: String
    let sizeText: String
    let suitability: ModelRAMSuitability
    let onDetails: () -> Void
    let onRename: () -> Void
    let onDownload: () -> Void
    let onRemoveFromQueue: () -> Void
    let onToggleDefault: () -> Void
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancelDownload: () -> Void
    let onSelect: () -> Void
    let onDelete: () -> Void

    private var suitabilityColor: Color {
        switch suitability {
        case .goodFit: .green
        case .tight: .orange
        case .notRecommended: .red
        }
    }

    private var progressLabel: String {
        String(Int((progress ?? 0) * 100)) + "%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: model.promptFormat == .qwen3 ? "sparkles" : "bolt.horizontal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 5) {
                    Text(model.displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(model.parameterCount)  ·  \(model.quantization)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(model.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if canRename {
                    Button(action: onRename) {
                        Image(systemName: "pencil")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Rename \(model.displayName)")
                }
                Button(action: onDetails) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Details for \(model.displayName)")
            }

            HStack(spacing: 7) {
                statusBadge
                Label(suitability.rawValue, systemImage: "memorychip")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(suitabilityColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(suitabilityColor.opacity(0.1), in: Capsule())
                Spacer(minLength: 0)
                Text(sizeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if isDownloading {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(isCanceling ? "Canceling download…" : isPausing ? "Pausing download…" : "Downloading from Hugging Face")
                            .font(.caption.weight(.medium))
                        Spacer(minLength: 4)
                        Text(progressLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button(action: onPause) {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 11, weight: .bold))
                                .frame(width: 30, height: 30)
                                .background(Color.primary.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isPausing || isCanceling)
                        .accessibilityLabel("Pause download")
                        Button(role: .destructive, action: onCancelDownload) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .frame(width: 30, height: 30)
                                .background(Color.red.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isPausing || isCanceling)
                        .accessibilityLabel("Cancel download")
                    }
                    ProgressView(value: progress ?? 0)
                        .tint(.primary)
                    HStack(spacing: 6) {
                        Text(progressText)
                        Spacer(minLength: 4)
                        Text(speedText)
                        Text("·")
                        Text(etaText)
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .contain)
            } else if isPaused {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Label("Download paused", systemImage: "pause.circle")
                            .font(.caption.weight(.medium))
                        Spacer(minLength: 4)
                        Text(progressLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button(action: onResume) {
                            Label("Resume", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy && !isPaused)
                        Button(role: .destructive, action: onCancelDownload) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .frame(width: 30, height: 30)
                                .background(Color.red.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel saved download")
                    }
                    ProgressView(value: progress ?? 0)
                        .tint(.secondary)
                    Text("\(progressText) downloaded · Resume continues where possible")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .accessibilityElement(children: .contain)
            } else if isCheckingDownload {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking available storage…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive, action: onCancelDownload) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(Color.red.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel download check")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 42)
            } else if isQueued {
                HStack(spacing: 10) {
                    Label("Queued for download", systemImage: "clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(action: onRemoveFromQueue) {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("Remove")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(model.displayName) from the download queue")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 42)
            } else {
                HStack(spacing: 10) {
                    if isDownloaded {
                        Button(action: onSelect) {
                            HStack(spacing: 8) {
                                if isLoading && !isActive {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: isActive ? "checkmark.circle.fill" : "bolt.fill")
                                }
                                Text(isActive ? "Model in use" : isLoading ? "Loading model…" : "Use this model")
                                Spacer(minLength: 0)
                                if !isActive && !isLoading {
                                    Image(systemName: "arrow.right")
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isActive ? Color.secondary : Color.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(isActive ? Color.primary.opacity(0.06) : Color.primary, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isActive || isLoading || isBusy)
                    } else {
                        Button(action: onDownload) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.down.to.line")
                                Text("Download model")
                                Spacer(minLength: 0)
                                Text(sizeText)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoading)
                    }

                    if isDownloaded {
                        Button(action: onToggleDefault) {
                            Image(systemName: isDefault ? "star.fill" : "star")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(isDefault ? Color.accentColor : Color.secondary)
                                .frame(width: 44, height: 44)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            isDefault
                                ? "Remove \(model.displayName) as default for new chats"
                                : "Set \(model.displayName) as default for new chats"
                        )

                        Button(role: .destructive, action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        .accessibilityLabel("Delete \(model.displayName) from this device")
                    }
                }
            }

            if !isDownloaded && !isDownloading && !isCheckingDownload {
                Text("Download requires at least 1.25× the model’s file size in free storage.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isActive ? Color.primary.opacity(0.22) : Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private var statusBadgeTitle: String {
        if isDownloaded {
            return isDefault ? "DEFAULT" : "ON DEVICE"
        }
        if isQueued { return "QUEUED" }
        return model.isCurated ? "CURATED" : "IMPORTED"
    }

    private var statusBadgeColor: Color {
        if isDownloaded {
            return isDefault ? Color.accentColor : .primary
        }
        return isQueued ? .orange : .secondary
    }

    private var statusBadge: some View {
        Text(statusBadgeTitle)
            .font(.system(size: 9, weight: .bold, design: .monospaced))
            .tracking(0.45)
            .foregroundStyle(statusBadgeColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: Capsule())
    }
}
