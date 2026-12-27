import Darwin
import Foundation
import Observation
import UIKit

nonisolated enum ModelFileStorage {
    static let directoryURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Models", isDirectory: true)
    }()

    static let downloadStateURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("Downloads", isDirectory: true)
            .appendingPathComponent("active-download.json", isDirectory: false)
    }()

    static func localURL(for model: GGUFModel) -> URL {
        localURL(fileName: model.fileName)
    }

    static func localURL(fileName: String) -> URL {
        directoryURL.appendingPathComponent(fileName, isDirectory: false)
    }

    static func stagingURL(for model: GGUFModel, taskIdentifier: Int) -> URL {
        let safeID = model.id.replacingOccurrences(of: ":", with: "-")
        return directoryURL.appendingPathComponent(".\(safeID)-\(taskIdentifier).download", isDirectory: false)
    }

    static func backupURL(for model: GGUFModel) -> URL {
        directoryURL.appendingPathComponent(".\(model.fileName).backup", isDirectory: false)
    }

    static func fileSizeBytes(at url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return nil
        }
        return size.int64Value
    }

    static func expectedResponseSize(from response: URLResponse?) -> Int64? {
        guard let response else { return nil }
        if let httpResponse = response as? HTTPURLResponse,
           httpResponse.statusCode == 206 {
            guard let contentRange = httpResponse.value(forHTTPHeaderField: "Content-Range"),
                  let totalText = contentRange.split(separator: "/", omittingEmptySubsequences: false).last,
                  totalText != "*",
                  let totalBytes = Int64(String(totalText)),
                  totalBytes > 0 else {
                return nil
            }
            return totalBytes
        }
        return response.expectedContentLength > 0 ? response.expectedContentLength : nil
    }

    static func isValidGGUF(at url: URL) -> Bool {
        guard let size = fileSizeBytes(at: url), size >= 24,
              let fileHandle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? fileHandle.close() }
        guard let header = try? fileHandle.read(upToCount: 24),
              header.count == 24,
              header.prefix(4) == Data("GGUF".utf8) else {
            return false
        }

        let version = littleEndianUInt32(header[4..<8])
        let tensorCount = littleEndianUInt64(header[8..<16])
        let metadataCount = littleEndianUInt64(header[16..<24])
        return (1...3).contains(version) && tensorCount > 0 && metadataCount > 0
    }

    private static func littleEndianUInt32(_ bytes: Data.SubSequence) -> UInt32 {
        bytes.enumerated().reduce(UInt32.zero) { value, byte in
            value | (UInt32(byte.element) << (UInt32(byte.offset) * 8))
        }
    }

    private static func littleEndianUInt64(_ bytes: Data.SubSequence) -> UInt64 {
        bytes.enumerated().reduce(UInt64.zero) { value, byte in
            value | (UInt64(byte.element) << (UInt64(byte.offset) * 8))
        }
    }

    static func availableCapacityBytes() -> Int64 {
        let volumeURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        if let values = try? volumeURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let available = values.volumeAvailableCapacityForImportantUsage {
            return available
        }
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    static func uniqueImportURL(for originalName: String) -> URL {
        let original = URL(fileURLWithPath: originalName).lastPathComponent
        let baseName = URL(fileURLWithPath: original).deletingPathExtension().lastPathComponent
        let fileExtension = URL(fileURLWithPath: original).pathExtension
        var candidate = directoryURL.appendingPathComponent(original)
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directoryURL.appendingPathComponent("\(baseName) (\(suffix)).\(fileExtension)")
            suffix += 1
        }
        return candidate
    }
}

private struct PersistedDownloadState: Codable {
    var modelID: String
    var expectedBytes: Int64
    var expectedBytesAreExact: Bool
    var bytesReceived: Int64
    var resumeData: Data?
}

private enum DownloadControlAction: Equatable {
    case pause
    case cancel
}

@Observable
@MainActor
final class ModelDownloadManager: NSObject, URLSessionDownloadDelegate {
    private(set) var downloadedModelIDs: Set<String> = []
    private(set) var importedModels: [GGUFModel] = []
    private(set) var downloadingModelID: String?
    private(set) var checkingDownloadModelID: String?
    private(set) var pausedDownloadModelID: String?
    private(set) var resumableDownloadModelID: String?
    private(set) var queuedModelIDs: [String] = []
    private(set) var progress: Double?
    private(set) var downloadedBytes: Int64 = 0
    private(set) var expectedDownloadBytes: Int64?
    private(set) var transferSpeedBytesPerSecond: Double?
    private(set) var estimatedSecondsRemaining: Double?
    private(set) var isPausingDownload = false
    private(set) var isCancelingDownload = false
    private(set) var isImporting = false
    private(set) var availableStorageBytes: Int64 = 0
    private(set) var localModelStorageBytes: Int64 = 0
    private(set) var errorMessage: String?

    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var downloadTask: URLSessionDownloadTask?
    @ObservationIgnored private var preparationTask: Task<Void, Never>?
    @ObservationIgnored private var preparationID: UUID?
    @ObservationIgnored private var persistedDownload: PersistedDownloadState?
    @ObservationIgnored private var pendingControlAction: DownloadControlAction?
    @ObservationIgnored private var activeDownloadTaskIdentifier: Int?
    @ObservationIgnored private var lastProgressSampleTime: TimeInterval?
    @ObservationIgnored private var lastProgressSampleBytes: Int64 = 0
    @ObservationIgnored private var lastPersistedProgressTime: TimeInterval = 0
    @ObservationIgnored private var lastStorageRefreshTime: TimeInterval = 0
    @ObservationIgnored private var completedModelStorageBytes: Int64 = 0
    @ObservationIgnored private var displayNameOverrides: [String: String] = [:]

    override init() {
        super.init()
        recoverInterruptedFileReplacement()
        removeAbandonedStagingFiles()
        restoreDisplayNameOverrides()
        refreshLibrary()
        restorePersistedDownload()
        restoreQueuedDownloads()
        advanceQueueIfNeeded()
    }

    var libraryModels: [GGUFModel] {
        GGUFModel.catalog + importedModels
    }

    var formattedAvailableStorage: String {
        ByteCountFormatter.string(fromByteCount: availableStorageBytes, countStyle: .file)
    }

    var formattedLocalModelStorage: String {
        ByteCountFormatter.string(fromByteCount: localModelStorageBytes, countStyle: .file)
    }

    var formattedDownloadBytes: String {
        let expected = expectedDownloadBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—"
        let received = ByteCountFormatter.string(fromByteCount: max(0, downloadedBytes), countStyle: .file)
        return "\(received) / \(expected)"
    }

    var formattedTransferSpeed: String {
        guard let transferSpeedBytesPerSecond, transferSpeedBytesPerSecond > 0 else { return "Measuring speed…" }
        let bytes = Int64(min(transferSpeedBytesPerSecond, Double(Int64.max)))
        return "\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))/s"
    }

    var formattedTimeRemaining: String {
        guard let estimatedSecondsRemaining, estimatedSecondsRemaining.isFinite else { return "ETA —" }
        let seconds = Int(max(0, estimatedSecondsRemaining).rounded(.up))
        if seconds < 60 { return "ETA \(seconds)s" }
        return "ETA \(seconds / 60)m \(seconds % 60)s"
    }

    func model(forID id: String) -> GGUFModel? {
        libraryModels.first { $0.id == id }
    }

    func isDownloaded(_ model: GGUFModel) -> Bool {
        downloadedModelIDs.contains(model.id)
    }

    func isQueued(_ model: GGUFModel) -> Bool {
        queuedModelIDs.contains(model.id)
    }

    func removeQueuedDownload(_ model: GGUFModel) {
        guard let index = queuedModelIDs.firstIndex(of: model.id) else { return }
        queuedModelIDs.remove(at: index)
        persistQueuedDownloads()
    }

    func fileSizeBytes(for model: GGUFModel) -> Int64? {
        ModelFileStorage.fileSizeBytes(at: ModelFileStorage.localURL(for: model))
    }

    func formattedFileSize(for model: GGUFModel) -> String {
        let bytes = fileSizeBytes(for: model) ?? model.estimatedDownloadBytes
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    func refreshLibrary() {
        let catalogFileNames = Set(GGUFModel.catalog.map { $0.fileName.lowercased() })
        let files = (try? FileManager.default.contentsOfDirectory(
            at: ModelFileStorage.directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let ggufFiles = files.filter { $0.pathExtension.lowercased() == "gguf" }

        var localIDs = Set<String>()
        for model in GGUFModel.catalog where ModelFileStorage.isValidGGUF(at: ModelFileStorage.localURL(for: model)) {
            localIDs.insert(model.id)
        }

        importedModels = ggufFiles
            .filter {
                !catalogFileNames.contains($0.lastPathComponent.lowercased())
                    && ModelFileStorage.isValidGGUF(at: $0)
            }
            .compactMap { fileURL in
                guard let size = ModelFileStorage.fileSizeBytes(at: fileURL) else { return nil }
                let baseModel = GGUFModel.imported(fileName: fileURL.lastPathComponent, fileSizeBytes: size)
                let model = displayNameOverrides[baseModel.id].map { baseModel.withDisplayName($0) } ?? baseModel
                localIDs.insert(model.id)
                return model
            }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }

        downloadedModelIDs = localIDs
        completedModelStorageBytes = ggufFiles.reduce(Int64.zero) { total, fileURL in
            total + (ModelFileStorage.fileSizeBytes(at: fileURL) ?? 0)
        }
        localModelStorageBytes = completedModelStorageBytes + max(0, downloadedBytes)
        refreshAvailableStorage()
    }

    private static let displayNameOverridesKey = "importedModelDisplayNames"

    func displayNameOverride(for model: GGUFModel) -> String? {
        guard !model.isCurated else { return nil }
        return displayNameOverrides[model.id]
    }

    func renameImportedModel(_ model: GGUFModel, to newDisplayName: String) {
        guard !model.isCurated else { return }
        let trimmed = newDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = displayNameOverrides[model.id]
        let defaultName = GGUFModel.imported(fileName: model.fileName, fileSizeBytes: model.estimatedDownloadBytes).displayName
        if trimmed.isEmpty || trimmed == defaultName {
            guard previous != nil else { return }
            displayNameOverrides.removeValue(forKey: model.id)
        } else {
            guard previous != trimmed else { return }
            displayNameOverrides[model.id] = trimmed
        }
        persistDisplayNameOverrides()
        refreshLibrary()
    }

    private func persistDisplayNameOverrides() {
        if displayNameOverrides.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.displayNameOverridesKey)
            return
        }
        guard let data = try? JSONEncoder().encode(displayNameOverrides) else { return }
        UserDefaults.standard.set(data, forKey: Self.displayNameOverridesKey)
    }

    private func restoreDisplayNameOverrides() {
        guard let data = UserDefaults.standard.data(forKey: Self.displayNameOverridesKey),
              let saved = try? JSONDecoder().decode([String: String].self, from: data) else {
            displayNameOverrides = [:]
            return
        }
        displayNameOverrides = saved.filter { key, value in
            key.hasPrefix("imported:") && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func refreshAvailableStorage() {
        availableStorageBytes = ModelFileStorage.availableCapacityBytes()
    }

    private func updateLocalModelStorageUsage() {
        localModelStorageBytes = completedModelStorageBytes + max(0, downloadedBytes)
    }

    func startDownload(_ model: GGUFModel) {
        if pausedDownloadModelID == model.id {
            resumeDownload(model)
            return
        }
        guard model.isCurated,
              !isDownloaded(model),
              let downloadURL = model.downloadURL else {
            return
        }
        if downloadingModelID != nil
            || checkingDownloadModelID != nil
            || resumableDownloadModelID != nil
            || isImporting {
            queueDownload(model)
            return
        }
        guard model.id != downloadingModelID,
              model.id != checkingDownloadModelID else {
            return
        }

        checkingDownloadModelID = model.id
        errorMessage = nil
        let preparationID = UUID()
        self.preparationID = preparationID
        preparationTask = Task { @MainActor [weak self] in
            let confirmedSize = await Self.remoteFileSize(at: downloadURL)
            guard let self,
                  self.preparationID == preparationID,
                  self.checkingDownloadModelID == model.id else {
                return
            }
            self.preparationTask = nil
            self.preparationID = nil
            self.checkingDownloadModelID = nil
            guard !Task.isCancelled else { return }
            let expectedBytes = confirmedSize ?? model.estimatedDownloadBytes
            do {
                try self.requireDownloadSpace(for: expectedBytes)
                self.beginDownload(
                    model,
                    from: downloadURL,
                    expectedBytes: expectedBytes,
                    expectedBytesAreExact: confirmedSize != nil,
                    resumeData: nil,
                    bytesAlreadyReceived: 0
                )
            } catch {
                self.errorMessage = error.localizedDescription
                self.refreshLibrary()
                self.advanceQueueIfNeeded()
            }
        }
    }

    private static let queuedDownloadsKey = "queuedModelIDs"

    private func queueDownload(_ model: GGUFModel) {
        guard model.isCurated, model.downloadURL != nil, !isDownloaded(model) else { return }
        guard !queuedModelIDs.contains(model.id) else { return }
        guard model.id != downloadingModelID,
              model.id != checkingDownloadModelID,
              model.id != pausedDownloadModelID,
              model.id != resumableDownloadModelID else {
            return
        }
        queuedModelIDs.append(model.id)
        persistQueuedDownloads()
    }

    private func persistQueuedDownloads() {
        UserDefaults.standard.set(queuedModelIDs, forKey: Self.queuedDownloadsKey)
    }

    private func restoreQueuedDownloads() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.queuedDownloadsKey) ?? []
        let catalogIDs = Set(GGUFModel.catalog.map(\.id))
        var seen = Set<String>()
        queuedModelIDs = saved.filter { id in
            catalogIDs.contains(id)
                && !downloadedModelIDs.contains(id)
                && seen.insert(id).inserted
        }
        persistQueuedDownloads()
    }

    private func advanceQueueIfNeeded() {
        guard downloadingModelID == nil,
              checkingDownloadModelID == nil,
              resumableDownloadModelID == nil,
              pausedDownloadModelID == nil,
              !isImporting else {
            return
        }
        let downloaded = downloadedModelIDs
        let pruned = queuedModelIDs.filter { id in
            guard !downloaded.contains(id) else { return false }
            return GGUFModel.catalog.first(where: { $0.id == id })?.downloadURL != nil
        }
        if pruned != queuedModelIDs {
            queuedModelIDs = pruned
            persistQueuedDownloads()
        }
        guard let nextID = queuedModelIDs.first,
              let model = GGUFModel.catalog.first(where: { $0.id == nextID }) else {
            return
        }
        queuedModelIDs.removeFirst()
        persistQueuedDownloads()
        startDownload(model)
    }

    func pauseDownload() {
        guard let downloadTask, downloadingModelID != nil, pendingControlAction == nil else { return }
        pendingControlAction = .pause
        isPausingDownload = true
        downloadTask.cancel(byProducingResumeData: { [weak self] resumeData in
            Task { @MainActor in
                self?.finishPause(resumeData: resumeData)
            }
        })
    }

    func resumeDownload(_ model: GGUFModel) {
        guard pausedDownloadModelID == model.id,
              let saved = persistedDownload,
              saved.modelID == model.id,
              downloadingModelID == nil,
              checkingDownloadModelID == nil,
              !isImporting,
              let downloadURL = model.downloadURL else {
            return
        }

        checkingDownloadModelID = model.id
        errorMessage = nil
        let resumeData = saved.resumeData
        let bytesToFetch = resumeData == nil ? saved.expectedBytes : max(1, saved.expectedBytes - saved.bytesReceived)
        let preparationID = UUID()
        self.preparationID = preparationID
        preparationTask = Task { @MainActor [weak self] in
            guard let self,
                  self.preparationID == preparationID,
                  !Task.isCancelled,
                  self.checkingDownloadModelID == model.id else { return }
            self.preparationTask = nil
            self.preparationID = nil
            do {
                try self.requireDownloadSpace(for: bytesToFetch)
                let bytesAlreadyReceived = resumeData == nil ? 0 : saved.bytesReceived
                self.beginDownload(
                    model,
                    from: downloadURL,
                    expectedBytes: saved.expectedBytes,
                    expectedBytesAreExact: saved.expectedBytesAreExact,
                    resumeData: resumeData,
                    bytesAlreadyReceived: bytesAlreadyReceived
                )
            } catch {
                self.checkingDownloadModelID = nil
                self.errorMessage = error.localizedDescription
                self.refreshAvailableStorage()
            }
        }
    }

    func cancelDownload() {
        if checkingDownloadModelID != nil {
            preparationTask?.cancel()
            preparationTask = nil
            preparationID = nil
            checkingDownloadModelID = nil
            advanceQueueIfNeeded()
            return
        }
        guard resumableDownloadModelID != nil else { return }
        if let downloadTask {
            guard pendingControlAction == nil else { return }
            pendingControlAction = .cancel
            isPausingDownload = false
            isCancelingDownload = true
            downloadTask.cancel()
        } else {
            discardDownloadState()
            advanceQueueIfNeeded()
        }
    }

    func deleteModel(_ model: GGUFModel) throws {
        guard isDownloaded(model) else {
            refreshLibrary()
            return
        }
        do {
            try FileManager.default.removeItem(at: ModelFileStorage.localURL(for: model))
            if displayNameOverrides.removeValue(forKey: model.id) != nil {
                persistDisplayNameOverrides()
            }
            refreshLibrary()
        } catch {
            refreshLibrary()
            throw error
        }
    }

    func importModels(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard downloadingModelID == nil,
              checkingDownloadModelID == nil,
              resumableDownloadModelID == nil,
              !isImporting else {
            errorMessage = "Wait for the current model operation to finish before importing."
            return
        }

        let ggufURLs = urls.filter { $0.pathExtension.lowercased() == "gguf" }
        guard !ggufURLs.isEmpty else {
            errorMessage = "Select a GGUF model file to import."
            return
        }

        isImporting = true
        errorMessage = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            var failures: [String] = []
            for url in ggufURLs {
                do {
                    try await self.copyImportedModel(from: url)
                } catch {
                    failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            self.isImporting = false
            self.refreshLibrary()
            if !failures.isEmpty {
                self.errorMessage = failures.joined(separator: "\n")
            }
            self.advanceQueueIfNeeded()
        }
    }

    func presentError(_ message: String) {
        errorMessage = message
    }

    func clearError() {
        errorMessage = nil
    }

    nonisolated private static func remoteFileSize(at url: URL) async -> Int64? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 30
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode),
                  response.expectedContentLength > 0 else {
                return nil
            }
            return response.expectedContentLength
        } catch {
            return nil
        }
    }

    private func requireDownloadSpace(for bytes: Int64) throws {
        refreshAvailableStorage()
        let fileBytes = max(0, bytes)
        let (multiplied, overflow) = fileBytes.multipliedReportingOverflow(by: 5)
        let requiredBytes = overflow
            ? Int64.max
            : multiplied / 4 + (multiplied.isMultiple(of: 4) ? 0 : 1)
        guard availableStorageBytes >= requiredBytes else {
            throw ModelLibraryError.insufficientStorage(required: requiredBytes, available: availableStorageBytes)
        }
    }

    private func beginDownload(
        _ model: GGUFModel,
        from url: URL,
        expectedBytes: Int64,
        expectedBytesAreExact: Bool,
        resumeData: Data?,
        bytesAlreadyReceived: Int64
    ) {
        do {
            try FileManager.default.createDirectory(
                at: ModelFileStorage.directoryURL,
                withIntermediateDirectories: true
            )
        } catch {
            checkingDownloadModelID = nil
            errorMessage = "Could not create the local Models folder: \(error.localizedDescription)"
            advanceQueueIfNeeded()
            return
        }

        let saved = PersistedDownloadState(
            modelID: model.id,
            expectedBytes: expectedBytes,
            expectedBytesAreExact: expectedBytesAreExact,
            bytesReceived: bytesAlreadyReceived,
            resumeData: nil
        )
        persistedDownload = saved
        resumableDownloadModelID = model.id
        pausedDownloadModelID = nil
        downloadedBytes = bytesAlreadyReceived
        updateLocalModelStorageUsage()
        expectedDownloadBytes = expectedBytes
        progress = expectedBytes > 0 ? min(1, Double(bytesAlreadyReceived) / Double(expectedBytes)) : 0
        transferSpeedBytesPerSecond = nil
        estimatedSecondsRemaining = nil
        lastProgressSampleTime = nil
        lastProgressSampleBytes = bytesAlreadyReceived
        lastPersistedProgressTime = 0
        pendingControlAction = nil
        isPausingDownload = false
        isCancelingDownload = false
        persistDownloadState()

        let configuration = URLSessionConfiguration.default
        let callbackQueue = OperationQueue()
        callbackQueue.name = "ModelDownloadCallbacks"
        callbackQueue.maxConcurrentOperationCount = 1
        let newSession = URLSession(configuration: configuration, delegate: self, delegateQueue: callbackQueue)
        let task: URLSessionDownloadTask
        if let resumeData {
            task = newSession.downloadTask(withResumeData: resumeData)
        } else {
            task = newSession.downloadTask(with: url)
        }
        task.taskDescription = model.id

        session = newSession
        downloadTask = task
        activeDownloadTaskIdentifier = task.taskIdentifier
        downloadingModelID = model.id
        checkingDownloadModelID = nil
        errorMessage = nil
        setIdleTimerDisabled(true)
        task.resume()
    }

    private func recoverInterruptedFileReplacement() {
        for model in GGUFModel.catalog {
            let destination = ModelFileStorage.localURL(for: model)
            let backup = ModelFileStorage.backupURL(for: model)
            guard FileManager.default.fileExists(atPath: backup.path) else { continue }
            if ModelFileStorage.isValidGGUF(at: destination) {
                try? FileManager.default.removeItem(at: backup)
                continue
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
            }
            if !FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.moveItem(at: backup, to: destination)
            }
        }
    }

    private func removeAbandonedStagingFiles() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: ModelFileStorage.directoryURL,
            includingPropertiesForKeys: nil,
            options: []
        )) ?? []
        for file in files where file.pathExtension == "download" {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func restorePersistedDownload() {
        guard let data = try? Data(contentsOf: ModelFileStorage.downloadStateURL),
              let saved = try? JSONDecoder().decode(PersistedDownloadState.self, from: data),
              let model = GGUFModel.catalog.first(where: { $0.id == saved.modelID }) else {
            if FileManager.default.fileExists(atPath: ModelFileStorage.downloadStateURL.path) {
                try? FileManager.default.removeItem(at: ModelFileStorage.downloadStateURL)
                errorMessage = "A previous download could not be resumed. Start it again."
            }
            return
        }

        guard !isDownloaded(model) else {
            try? FileManager.default.removeItem(at: ModelFileStorage.downloadStateURL)
            return
        }

        persistedDownload = saved
        resumableDownloadModelID = saved.modelID
        pausedDownloadModelID = saved.modelID
        expectedDownloadBytes = saved.expectedBytes
        downloadedBytes = saved.resumeData == nil ? 0 : saved.bytesReceived
        progress = saved.expectedBytes > 0 ? min(1, Double(downloadedBytes) / Double(saved.expectedBytes)) : 0
        refreshLibrary()
    }

    private func updateProgress(totalBytesWritten: Int64) {
        guard var saved = persistedDownload,
              saved.modelID == downloadingModelID else {
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        downloadedBytes = max(downloadedBytes, max(0, totalBytesWritten))
        updateLocalModelStorageUsage()
        saved.bytesReceived = downloadedBytes
        persistedDownload = saved
        if let expectedDownloadBytes, expectedDownloadBytes > 0 {
            progress = min(1, Double(downloadedBytes) / Double(expectedDownloadBytes))
            if let sampleTime = lastProgressSampleTime {
                let interval = now - sampleTime
                if interval >= 0.5 {
                    let delta = max(0, downloadedBytes - lastProgressSampleBytes)
                    if delta > 0 {
                        let speed = Double(delta) / interval
                        transferSpeedBytesPerSecond = speed
                        let remaining = max(0, expectedDownloadBytes - downloadedBytes)
                        estimatedSecondsRemaining = Double(remaining) / speed
                    }
                    lastProgressSampleTime = now
                    lastProgressSampleBytes = downloadedBytes
                }
            } else {
                lastProgressSampleTime = now
                lastProgressSampleBytes = downloadedBytes
            }
        }

        if now - lastPersistedProgressTime >= 1 {
            lastPersistedProgressTime = now
            persistDownloadState()
        }
        if now - lastStorageRefreshTime >= 1 {
            lastStorageRefreshTime = now
            refreshAvailableStorage()
        }
    }

    private func finishPause(resumeData: Data?) {
        guard pendingControlAction == .pause else { return }
        pendingControlAction = nil
        persistAsPaused(resumeData: resumeData, error: nil)
    }

    private func persistAsPaused(resumeData: Data?, error message: String?) {
        if let modelID = persistedDownload?.modelID,
           let model = GGUFModel.catalog.first(where: { $0.id == modelID }),
           let activeDownloadTaskIdentifier {
            try? FileManager.default.removeItem(at: ModelFileStorage.stagingURL(for: model, taskIdentifier: activeDownloadTaskIdentifier))
        }
        guard var saved = persistedDownload else {
            discardDownloadState()
            return
        }
        saved.resumeData = resumeData
        if resumeData == nil {
            saved.bytesReceived = 0
            downloadedBytes = 0
        }
        updateLocalModelStorageUsage()
        persistedDownload = saved
        pausedDownloadModelID = saved.modelID
        resumableDownloadModelID = saved.modelID
        downloadingModelID = nil
        downloadTask = nil
        activeDownloadTaskIdentifier = nil
        isPausingDownload = false
        isCancelingDownload = false
        pendingControlAction = nil
        transferSpeedBytesPerSecond = nil
        estimatedSecondsRemaining = nil
        if let expectedDownloadBytes, expectedDownloadBytes > 0 {
            progress = min(1, Double(downloadedBytes) / Double(expectedDownloadBytes))
        }
        if let message { errorMessage = message }
        persistDownloadState()
        finishDownloadSession()
        setIdleTimerDisabled(false)
        refreshAvailableStorage()
    }

    private func finishInterruptedDownload(error: Error, resumeData: Data?) {
        let message: String
        if isInsufficientStorage(error) {
            message = "Not enough free storage to finish this download. Free space, then resume."
        } else {
            message = "Download paused: \(error.localizedDescription). Resume to continue."
        }
        // Without fresh resume data the saved blob can be stale, so resuming restarts from zero.
        persistAsPaused(resumeData: resumeData, error: message)
    }

    private func finishCompletedDownload(taskDescription: String, taskIdentifier: Int) {
        guard taskDescription.hasPrefix("staged:") else {
            failDownload("The completed model could not be matched to its download state.", taskIdentifier: taskIdentifier)
            return
        }
        let stagedPayload = taskDescription.dropFirst("staged:".count)
        let stagedComponents = stagedPayload.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard let modelIDComponent = stagedComponents.first else {
            failDownload("The completed model could not be matched to its download state.", taskIdentifier: taskIdentifier)
            return
        }
        let modelID = String(modelIDComponent)
        let responseExpectedBytes = stagedComponents.count > 1 ? Int64(String(stagedComponents[1])) : nil
        guard let model = GGUFModel.catalog.first(where: { $0.id == modelID }),
              let saved = persistedDownload,
              saved.modelID == modelID else {
            failDownload("The completed model could not be matched to its download state.", taskIdentifier: taskIdentifier)
            return
        }

        let staging = ModelFileStorage.stagingURL(for: model, taskIdentifier: taskIdentifier)
        let destination = ModelFileStorage.localURL(for: model)
        guard ModelFileStorage.isValidGGUF(at: staging),
              let actualBytes = ModelFileStorage.fileSizeBytes(at: staging),
              actualBytes > 0 else {
            failDownload("The download was incomplete or was not a valid GGUF file. Download it again.", taskIdentifier: taskIdentifier)
            return
        }
        let expectedFileBytes = saved.expectedBytesAreExact ? saved.expectedBytes : responseExpectedBytes
        if let expectedFileBytes, actualBytes != expectedFileBytes {
            failDownload("The downloaded file size did not match the server. The incomplete file was removed.", taskIdentifier: taskIdentifier)
            return
        }

        do {
            try installDownloadedFile(from: staging, at: destination, for: model)
            clearDownloadState(taskIdentifier: taskIdentifier)
            errorMessage = nil
            refreshLibrary()
            advanceQueueIfNeeded()
        } catch {
            failDownload("The verified model could not be saved: \(error.localizedDescription)", taskIdentifier: taskIdentifier)
        }
    }

    private func installDownloadedFile(from staging: URL, at destination: URL, for model: GGUFModel) throws {
        let backup = ModelFileStorage.backupURL(for: model)
        try? FileManager.default.removeItem(at: backup)
        let hadExistingFile = FileManager.default.fileExists(atPath: destination.path)
        if hadExistingFile {
            try FileManager.default.moveItem(at: destination, to: backup)
        }
        do {
            try FileManager.default.moveItem(at: staging, to: destination)
        } catch {
            if hadExistingFile, FileManager.default.fileExists(atPath: backup.path) {
                try? FileManager.default.moveItem(at: backup, to: destination)
            }
            throw error
        }
        try? FileManager.default.removeItem(at: backup)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableDestination = destination
        try? mutableDestination.setResourceValues(values)
    }

    private func failDownload(_ message: String, taskIdentifier: Int) {
        errorMessage = message
        clearDownloadState(taskIdentifier: taskIdentifier)
        recoverInterruptedFileReplacement()
        refreshLibrary()
        advanceQueueIfNeeded()
    }

    private func discardDownloadState() {
        let model = persistedDownload.flatMap { saved in GGUFModel.catalog.first { $0.id == saved.modelID } }
        if let model, let activeDownloadTaskIdentifier {
            try? FileManager.default.removeItem(at: ModelFileStorage.stagingURL(for: model, taskIdentifier: activeDownloadTaskIdentifier))
        }
        try? FileManager.default.removeItem(at: ModelFileStorage.downloadStateURL)
        persistedDownload = nil
        resumableDownloadModelID = nil
        pausedDownloadModelID = nil
        downloadingModelID = nil
        downloadTask = nil
        activeDownloadTaskIdentifier = nil
        progress = nil
        downloadedBytes = 0
        updateLocalModelStorageUsage()
        expectedDownloadBytes = nil
        transferSpeedBytesPerSecond = nil
        estimatedSecondsRemaining = nil
        pendingControlAction = nil
        isPausingDownload = false
        isCancelingDownload = false
        errorMessage = nil
        finishDownloadSession()
        setIdleTimerDisabled(false)
        refreshLibrary()
    }

    private func clearDownloadState(taskIdentifier: Int?) {
        if let modelID = persistedDownload?.modelID,
           let model = GGUFModel.catalog.first(where: { $0.id == modelID }),
           let taskIdentifier {
            try? FileManager.default.removeItem(at: ModelFileStorage.stagingURL(for: model, taskIdentifier: taskIdentifier))
        }
        try? FileManager.default.removeItem(at: ModelFileStorage.downloadStateURL)
        persistedDownload = nil
        resumableDownloadModelID = nil
        pausedDownloadModelID = nil
        downloadingModelID = nil
        downloadTask = nil
        activeDownloadTaskIdentifier = nil
        progress = nil
        downloadedBytes = 0
        updateLocalModelStorageUsage()
        expectedDownloadBytes = nil
        transferSpeedBytesPerSecond = nil
        estimatedSecondsRemaining = nil
        pendingControlAction = nil
        isPausingDownload = false
        isCancelingDownload = false
        finishDownloadSession()
        setIdleTimerDisabled(false)
        refreshAvailableStorage()
    }

    private func persistDownloadState() {
        guard let persistedDownload,
              let data = try? JSONEncoder().encode(persistedDownload) else {
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: ModelFileStorage.downloadStateURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: ModelFileStorage.downloadStateURL, options: .atomic)
        } catch {
            errorMessage = "Download progress could not be saved: \(error.localizedDescription)"
        }
    }

    private func finishDownloadSession() {
        session?.finishTasksAndInvalidate()
        session = nil
        downloadTask = nil
        activeDownloadTaskIdentifier = nil
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        IdleTimerCoordinator.shared.setActive(disabled, for: "downloads")
    }

    private func isInsufficientStorage(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteOutOfSpaceError {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOSPC) {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return isInsufficientStorage(underlying)
        }
        return false
    }

    private func copyImportedModel(from sourceURL: URL) async throws {
        guard sourceURL.pathExtension.lowercased() == "gguf" else {
            throw ModelLibraryError.invalidGGUF
        }
        let hasScopedAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasScopedAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let _ = try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(
                at: ModelFileStorage.directoryURL,
                withIntermediateDirectories: true
            )
            let destination = ModelFileStorage.uniqueImportURL(for: sourceURL.lastPathComponent)
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordinationError: NSError?
            var copyError: Error?
            var copiedSize: Int64 = 0
            coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
                do {
                    let sourceAttributes = try FileManager.default.attributesOfItem(atPath: coordinatedURL.path)
                    guard let sourceSize = (sourceAttributes[.size] as? NSNumber)?.int64Value, sourceSize > 0 else {
                        throw ModelLibraryError.invalidGGUF
                    }
                    let available = ModelFileStorage.availableCapacityBytes()
                    guard available >= sourceSize else {
                        throw ModelLibraryError.insufficientStorage(required: sourceSize, available: available)
                    }
                    guard ModelFileStorage.isValidGGUF(at: coordinatedURL) else {
                        throw ModelLibraryError.invalidGGUF
                    }
                    try FileManager.default.copyItem(at: coordinatedURL, to: destination)
                    guard let destinationSize = ModelFileStorage.fileSizeBytes(at: destination),
                          destinationSize == sourceSize,
                          ModelFileStorage.isValidGGUF(at: destination) else {
                        throw ModelLibraryError.invalidGGUF
                    }
                    copiedSize = destinationSize
                } catch {
                    try? FileManager.default.removeItem(at: destination)
                    copyError = error
                }
            }
            if let coordinationError { throw coordinationError }
            if let copyError { throw copyError }

            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableDestination = destination
            try? mutableDestination.setResourceValues(values)
            return (destination.lastPathComponent, copiedSize)
        }.value
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let taskIdentifier = downloadTask.taskIdentifier
        Task { @MainActor [weak self] in
            guard let self,
                  self.activeDownloadTaskIdentifier == taskIdentifier else {
                return
            }
            self.updateProgress(totalBytesWritten: totalBytesWritten)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let response = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(response.statusCode) {
            downloadTask.taskDescription = "failure:Server returned HTTP \(response.statusCode)."
            return
        }

        guard let modelID = downloadTask.taskDescription,
              let model = GGUFModel.catalog.first(where: { $0.id == modelID }) else {
            downloadTask.taskDescription = "failure:Unknown model download"
            return
        }

        let staging = ModelFileStorage.stagingURL(for: model, taskIdentifier: downloadTask.taskIdentifier)
        do {
            try FileManager.default.createDirectory(
                at: ModelFileStorage.directoryURL,
                withIntermediateDirectories: true
            )
            try? FileManager.default.removeItem(at: staging)
            try FileManager.default.moveItem(at: location, to: staging)
            let responseSize = ModelFileStorage.expectedResponseSize(from: downloadTask.response)
            let sizeSuffix = responseSize.map { "|\($0)" } ?? ""
            downloadTask.taskDescription = "staged:\(model.id)\(sizeSuffix)"
        } catch {
            downloadTask.taskDescription = "failure:\(error.localizedDescription)"
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let taskDescription = task.taskDescription ?? ""
        let taskIdentifier = task.taskIdentifier
        let errorMessage = error?.localizedDescription
        let resumeData = error.flatMap { ($0 as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data }
        Task { @MainActor [weak self] in
            self?.completeDownload(
                taskIdentifier: taskIdentifier,
                taskDescription: taskDescription,
                error: error,
                errorMessage: errorMessage,
                resumeData: resumeData
            )
        }
    }

    private func completeDownload(
        taskIdentifier: Int,
        taskDescription: String,
        error: Error?,
        errorMessage: String?,
        resumeData: Data?
    ) {
        guard activeDownloadTaskIdentifier == taskIdentifier else { return }

        if pendingControlAction == .cancel {
            clearDownloadState(taskIdentifier: taskIdentifier)
            refreshLibrary()
            advanceQueueIfNeeded()
            return
        }
        if taskDescription.hasPrefix("failure:") {
            failDownload("Could not download or save the model: \(taskDescription.dropFirst("failure:".count))", taskIdentifier: taskIdentifier)
            return
        }
        if error == nil, taskDescription.hasPrefix("staged:") {
            finishCompletedDownload(taskDescription: taskDescription, taskIdentifier: taskIdentifier)
            return
        }
        if pendingControlAction == .pause {
            if let resumeData { finishPause(resumeData: resumeData) }
            return
        }
        if let error {
            finishInterruptedDownload(error: error, resumeData: resumeData)
            return
        }
        if let errorMessage {
            finishInterruptedDownload(error: NSError(domain: "ModelDownload", code: -1, userInfo: [NSLocalizedDescriptionKey: errorMessage]), resumeData: resumeData)
            return
        }
        failDownload("The downloaded model file was not found in local storage.", taskIdentifier: taskIdentifier)
    }
}

private enum ModelLibraryError: LocalizedError {
    case insufficientStorage(required: Int64, available: Int64)
    case invalidGGUF
    case incompleteDownload

    var errorDescription: String? {
        switch self {
        case let .insufficientStorage(required, available):
            let requiredText = ByteCountFormatter.string(fromByteCount: required, countStyle: .file)
            let availableText = ByteCountFormatter.string(fromByteCount: available, countStyle: .file)
            return "Not enough free storage. This operation needs \(requiredText); \(availableText) is available."
        case .invalidGGUF:
            return "The selected file is empty or is not a GGUF model."
        case .incompleteDownload:
            return "The downloaded model is incomplete. Resume or start the download again."
        }
    }
}
