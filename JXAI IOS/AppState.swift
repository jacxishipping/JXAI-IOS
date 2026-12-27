import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class AppState {
    let downloads = ModelDownloadManager()
    let appLock = AppLockController()
    @ObservationIgnored private let speechPlayback = SpeechPlaybackController()

    private(set) var conversations: [ChatConversation]
    private(set) var conversationFolders: [ConversationFolder] = []
    private(set) var conversationFolderAssignments: [UUID: UUID] = [:]
    private(set) var conversationDrafts: [UUID: String] = [:]
    private(set) var pinnedConversationIDs: Set<UUID> = []
    private(set) var bookmarkedMessageIDs: Set<UUID> = []
    private(set) var continuableMessageIDs: Set<UUID> = []
    private(set) var systemPromptPresets: [SystemPromptPreset] = []
    private(set) var promptSnippets: [PromptSnippet] = []
    private(set) var activeConversationID: UUID
    private(set) var selectedModelID: String?
    private(set) var defaultModelID: String?
    private(set) var loadedModelID: String?
    private(set) var isLoadingModel = false
    private(set) var loadingModelID: String?
    private(set) var isGenerating = false
    private(set) var errorMessage: String?
    private(set) var activeRuntimeInfo: InferenceRuntimeInfo?
    private(set) var inferenceMetrics: InferenceMetrics?

    var inferenceSettings: InferenceSettings {
        didSet {
            guard oldValue != inferenceSettings,
                  let data = try? JSONEncoder().encode(inferenceSettings) else {
                return
            }
            UserDefaults.standard.set(data, forKey: "inferenceSettings")
        }
    }

    private var loadedModelConfiguration: InferenceModelConfiguration?
    @ObservationIgnored private let inference = LlamaInferenceEngine()
    @ObservationIgnored private let conversationStore = ConversationStore()
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var activeGenerationID: UUID?
    @ObservationIgnored private var activeGenerationConversationID: UUID?
    @ObservationIgnored private var memoryWarningObserver: NSObjectProtocol?
    @ObservationIgnored private var lastPersistedAt = Date.distantPast

    init() {
        var restoredConversations = ConversationStore().load()
        var removedIncompleteResponse = false
        for index in restoredConversations.indices {
            guard let lastMessage = restoredConversations[index].messages.last,
                  lastMessage.role == .assistant,
                  lastMessage.content.isEmpty else {
                continue
            }
            restoredConversations[index].messages.removeLast()
            removedIncompleteResponse = true
        }

        let restoredConversationIDs = Set(restoredConversations.map(\.id))
        let savedPinnedConversationIDs = (UserDefaults.standard.stringArray(forKey: "pinnedConversationIDs") ?? [])
            .compactMap { UUID(uuidString: $0) }
        let restoredPinnedConversationIDs = Set(savedPinnedConversationIDs).intersection(restoredConversationIDs)

        let restoredAssistantMessageIDs = Set(
            restoredConversations.flatMap(\.messages)
                .filter { $0.role == .assistant && !$0.content.isEmpty }
                .map(\.id)
        )
        let savedBookmarkedMessageIDs = (UserDefaults.standard.stringArray(forKey: "bookmarkedMessageIDs") ?? [])
            .compactMap { UUID(uuidString: $0) }
        let restoredBookmarkedMessageIDs = Set(savedBookmarkedMessageIDs)
            .intersection(restoredAssistantMessageIDs)

        let savedContinuableMessageIDs = (UserDefaults.standard.stringArray(forKey: "continuableMessageIDs") ?? [])
            .compactMap { UUID(uuidString: $0) }
        let restoredContinuableMessageIDs = Set(savedContinuableMessageIDs)
            .intersection(restoredAssistantMessageIDs)

        let restoredActiveConversationID: UUID
        if let savedID = UserDefaults.standard.string(forKey: "activeConversationID"),
           let id = UUID(uuidString: savedID),
           restoredConversations.contains(where: { $0.id == id }) {
            restoredActiveConversationID = id
        } else if let first = restoredConversations.first {
            restoredActiveConversationID = first.id
        } else {
            restoredActiveConversationID = UUID()
            restoredConversations = [ChatConversation(id: restoredActiveConversationID)]
        }

        var restoredFolders: [ConversationFolder] = []
        if let data = UserDefaults.standard.data(forKey: "conversationFolders"),
           let savedFolders = try? JSONDecoder().decode([ConversationFolder].self, from: data) {
            restoredFolders = savedFolders
        }
        let validConversationIDs = Set(restoredConversations.map(\.id))
        let validFolderIDs = Set(restoredFolders.map(\.id))
        var restoredFolderAssignments: [UUID: UUID] = [:]
        if let data = UserDefaults.standard.data(forKey: "conversationFolderAssignments"),
           let savedAssignments = try? JSONDecoder().decode([String: String].self, from: data) {
            for (conversationIDString, folderIDString) in savedAssignments {
                guard let conversationID = UUID(uuidString: conversationIDString),
                      let folderID = UUID(uuidString: folderIDString),
                      validConversationIDs.contains(conversationID),
                      validFolderIDs.contains(folderID) else {
                    continue
                }
                restoredFolderAssignments[conversationID] = folderID
            }
        }

        var restoredDrafts: [UUID: String] = [:]
        if let data = UserDefaults.standard.data(forKey: "conversationDrafts"),
           let savedDrafts = try? JSONDecoder().decode([String: String].self, from: data) {
            for (conversationIDString, draftText) in savedDrafts {
                guard !draftText.isEmpty,
                      let conversationID = UUID(uuidString: conversationIDString),
                      validConversationIDs.contains(conversationID) else {
                    continue
                }
                restoredDrafts[conversationID] = draftText
            }
        }

        let restoredSettings: InferenceSettings
        if let data = UserDefaults.standard.data(forKey: "inferenceSettings"),
           let savedSettings = try? JSONDecoder().decode(InferenceSettings.self, from: data) {
            restoredSettings = savedSettings
        } else {
            restoredSettings = InferenceSettings()
        }

        let restoredPresets: [SystemPromptPreset]
        if let data = UserDefaults.standard.data(forKey: "systemPromptPresets"),
           let savedPresets = try? JSONDecoder().decode([SystemPromptPreset].self, from: data) {
            restoredPresets = savedPresets
        } else {
            restoredPresets = []
        }

        let restoredSnippets: [PromptSnippet]
        if let data = UserDefaults.standard.data(forKey: "promptSnippets"),
           let savedSnippets = try? JSONDecoder().decode([PromptSnippet].self, from: data) {
            restoredSnippets = savedSnippets
        } else {
            restoredSnippets = []
        }

        let restoredModelID = UserDefaults.standard.string(forKey: "selectedModelID")
        let restoredDefaultModelID = UserDefaults.standard.string(forKey: "defaultModelID")

        conversations = restoredConversations
        activeConversationID = restoredActiveConversationID
        inferenceSettings = restoredSettings
        conversationFolders = restoredFolders
        conversationFolderAssignments = restoredFolderAssignments
        conversationDrafts = restoredDrafts
        pinnedConversationIDs = restoredPinnedConversationIDs
        bookmarkedMessageIDs = restoredBookmarkedMessageIDs
        continuableMessageIDs = restoredContinuableMessageIDs
        systemPromptPresets = restoredPresets
        promptSnippets = restoredSnippets
        selectedModelID = restoredModelID
        defaultModelID = restoredDefaultModelID

        if removedIncompleteResponse {
            persistConversations()
        }
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMemoryWarning()
            }
        }
    }

    func saveSystemPromptPreset(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        systemPromptPresets.append(
            SystemPromptPreset(name: name, prompt: inferenceSettings.systemPrompt)
        )
        persistSystemPromptPresets()
    }

    func renameSystemPromptPreset(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = systemPromptPresets.firstIndex(where: { $0.id == id }) else {
            return
        }
        systemPromptPresets[index].name = name
        persistSystemPromptPresets()
    }

    func selectSystemPromptPreset(_ id: UUID) {
        guard let preset = systemPromptPresets.first(where: { $0.id == id }) else { return }
        inferenceSettings.systemPrompt = preset.prompt
    }

    func addPromptSnippet(name: String, prompt: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedPrompt.isEmpty else { return }
        promptSnippets.append(PromptSnippet(name: trimmedName, prompt: trimmedPrompt))
        persistPromptSnippets()
    }

    func updatePromptSnippet(_ id: UUID, name: String, prompt: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedPrompt.isEmpty,
              let index = promptSnippets.firstIndex(where: { $0.id == id }) else {
            return
        }
        promptSnippets[index].name = trimmedName
        promptSnippets[index].prompt = trimmedPrompt
        persistPromptSnippets()
    }

    func deletePromptSnippet(_ id: UUID) {
        guard let index = promptSnippets.firstIndex(where: { $0.id == id }) else { return }
        promptSnippets.remove(at: index)
        persistPromptSnippets()
    }

    func clearAllPromptSnippets() {
        guard !promptSnippets.isEmpty else { return }
        promptSnippets.removeAll()
        persistPromptSnippets()
    }

    func duplicatePromptSnippet(_ id: UUID) {
        guard let index = promptSnippets.firstIndex(where: { $0.id == id }) else { return }
        let original = promptSnippets[index]
        let copy = PromptSnippet(name: "\(original.name) (Copy)", prompt: original.prompt)
        promptSnippets.insert(copy, at: index + 1)
        persistPromptSnippets()
    }

    func insertIntoActiveDraft(_ snippetText: String) {
        guard !snippetText.isEmpty else { return }
        setDraft(
            PromptDraftComposer.inserting(snippetText, into: draft(for: activeConversationID)),
            for: activeConversationID
        )
    }

    func saveGenerationPreset(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        inferenceSettings.generationPresets.append(
            GenerationPreset(
                name: name,
                temperature: inferenceSettings.temperature,
                topP: inferenceSettings.topP,
                maxTokens: inferenceSettings.maxTokens
            )
        )
    }

    func renameGenerationPreset(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = inferenceSettings.generationPresets.firstIndex(where: { $0.id == id }) else {
            return
        }
        inferenceSettings.generationPresets[index].name = name
    }

    func applyGenerationPreset(_ id: UUID) {
        guard let preset = inferenceSettings.generationPresets.first(where: { $0.id == id }) else { return }
        inferenceSettings.temperature = preset.temperature
        inferenceSettings.topP = preset.topP
        inferenceSettings.maxTokens = preset.maxTokens
    }

    func deleteGenerationPreset(_ id: UUID) {
        inferenceSettings.generationPresets.removeAll { $0.id == id }
    }

    var currentConversation: ChatConversation? {
        conversations.first { $0.id == activeConversationID }
    }

    var historyConversations: [ChatConversation] {
        let pinned = conversations.filter { pinnedConversationIDs.contains($0.id) }
        let unpinned = conversations.filter { !pinnedConversationIDs.contains($0.id) }
        return pinned + unpinned
    }

    func isConversationPinned(_ id: UUID) -> Bool {
        pinnedConversationIDs.contains(id)
    }

    var bookmarkedReplies: [BookmarkedReply] {
        conversations.flatMap { conversation in
            conversation.messages.compactMap { message in
                guard message.role == .assistant,
                      !message.content.isEmpty,
                      bookmarkedMessageIDs.contains(message.id) else {
                    return nil
                }
                return BookmarkedReply(
                    id: message.id,
                    conversationID: conversation.id,
                    conversationTitle: conversation.title,
                    content: message.content
                )
            }
        }
    }

    func isMessageBookmarked(_ id: UUID) -> Bool {
        bookmarkedMessageIDs.contains(id)
    }

    func toggleBookmark(for messageID: UUID) {
        guard conversations.contains(where: { conversation in
            conversation.messages.contains(where: {
                $0.id == messageID && $0.role == .assistant && !$0.content.isEmpty
            })
        }) else {
            return
        }

        if bookmarkedMessageIDs.contains(messageID) {
            bookmarkedMessageIDs.remove(messageID)
        } else {
            bookmarkedMessageIDs.insert(messageID)
        }
        persistBookmarkedMessageIDs()
    }

    func clearAllBookmarks() {
        guard !bookmarkedMessageIDs.isEmpty else { return }
        bookmarkedMessageIDs.removeAll()
        persistBookmarkedMessageIDs()
    }

    var activeModel: GGUFModel? {
        guard let loadedModelID else { return nil }
        return downloads.model(forID: loadedModelID)
    }

    var defaultModel: GGUFModel? {
        guard let defaultModelID,
              let model = downloads.model(forID: defaultModelID),
              downloads.isDownloaded(model) else {
            return nil
        }
        return model
    }

    func isDefaultModel(_ model: GGUFModel) -> Bool {
        defaultModel?.id == model.id
    }

    func setDefaultModel(_ model: GGUFModel?) {
        if let model {
            guard downloads.isDownloaded(model) else { return }
            defaultModelID = model.id
            UserDefaults.standard.set(model.id, forKey: "defaultModelID")
        } else {
            defaultModelID = nil
            UserDefaults.standard.removeObject(forKey: "defaultModelID")
        }
    }

    var needsModelReload: Bool {
        guard loadedModelID != nil, let loadedModelConfiguration else { return false }
        return inferenceSettings.modelConfiguration != loadedModelConfiguration
    }

    var latestMessageContent: String {
        currentConversation?.messages.last?.content ?? ""
    }

    var speakingMessageID: UUID? {
        speechPlayback.speakingMessageID
    }

    func toggleSpeech(for messageID: UUID) {
        for conversation in conversations {
            guard let message = conversation.messages.first(where: {
                $0.id == messageID && $0.role == .assistant && !$0.content.isEmpty
            }) else {
                continue
            }
            speechPlayback.toggle(
                messageID: message.id,
                text: message.content,
                voiceIdentifier: inferenceSettings.speechVoiceIdentifier,
                rate: inferenceSettings.speechRate
            )
            return
        }
    }

    func restore() async {
        downloads.refreshLibrary()
        guard let selectedModelID,
              let model = downloads.model(forID: selectedModelID),
              downloads.isDownloaded(model) else {
            return
        }
        await activateModel(model)
    }

    func activateModel(_ model: GGUFModel) async {
        guard downloads.isDownloaded(model), !isLoadingModel else { return }
        stopGeneration()
        isLoadingModel = true
        loadingModelID = model.id
        errorMessage = nil
        defer {
            isLoadingModel = false
            loadingModelID = nil
        }

        let configuration = inferenceSettings.modelConfiguration
        do {
            let runtimeInfo = try await inference.loadModel(
                at: ModelFileStorage.localURL(for: model),
                configuration: configuration
            )
            loadedModelID = model.id
            loadedModelConfiguration = configuration
            activeRuntimeInfo = runtimeInfo
            inferenceMetrics = InferenceMetrics(
                kvCacheEstimateBytes: runtimeInfo.kvCacheEstimateBytes,
                memoryUsageBytes: runtimeInfo.memoryUsageBytes
            )
            selectedModelID = model.id
            UserDefaults.standard.set(model.id, forKey: "selectedModelID")
            if var conversation = currentConversation {
                conversation.modelID = model.id
                conversation.updatedAt = Date()
                update(conversation)
                persistConversations()
            }
        } catch {
            loadedModelID = nil
            loadedModelConfiguration = nil
            activeRuntimeInfo = nil
            inferenceMetrics = nil
            errorMessage = error.localizedDescription
        }
    }

    func applyInferenceSettings() async {
        guard let loadedModelID,
              let model = downloads.model(forID: loadedModelID),
              needsModelReload,
              !isLoadingModel,
              !isGenerating else {
            return
        }
        await activateModel(model)
    }

    func switchModel(_ model: GGUFModel) async {
        guard downloads.isDownloaded(model), loadedModelID != model.id else { return }
        stopGeneration()
        await activateModel(model)
    }

    func deleteModel(_ model: GGUFModel) async {
        guard !isLoadingModel else { return }
        stopGeneration()
        if loadedModelID == model.id {
            await inference.unloadModel()
            loadedModelID = nil
            loadedModelConfiguration = nil
            activeRuntimeInfo = nil
            inferenceMetrics = nil
        }

        do {
            try downloads.deleteModel(model)
            if selectedModelID == model.id {
                selectedModelID = nil
                UserDefaults.standard.removeObject(forKey: "selectedModelID")
            }
            if defaultModelID == model.id {
                defaultModelID = nil
                UserDefaults.standard.removeObject(forKey: "defaultModelID")
            }
        } catch {
            errorMessage = "Could not delete \(model.displayName): \(error.localizedDescription)"
        }
    }

    @discardableResult
    func createConversation() -> UUID {
        stopGeneration()
        speechPlayback.stop()
        let targetDefaultModel = defaultModel
        let conversation = ChatConversation(modelID: targetDefaultModel?.id ?? loadedModelID)
        conversations.insert(conversation, at: 0)
        activeConversationID = conversation.id
        UserDefaults.standard.set(conversation.id.uuidString, forKey: "activeConversationID")
        persistConversations()
        if let targetDefaultModel, loadedModelID != targetDefaultModel.id {
            Task { await activateModel(targetDefaultModel) }
        }
        return conversation.id
    }

    func importMarkdownTranscript(from url: URL) {
        let hasSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let markdown = try String(contentsOf: url, encoding: .utf8)
            guard let parsed = MarkdownTranscriptParser.parse(markdown) else {
                errorMessage = "The selected file isn't a transcript exported by this app."
                return
            }
            conversations.insert(
                ChatConversation(title: parsed.title, messages: parsed.messages),
                at: 0
            )
            persistConversations()
        } catch {
            reportImportError(error)
        }
    }

    func reportImportError(_ error: Error) {
        errorMessage = "Could not import transcript: \(error.localizedDescription)"
    }

    func deleteConversation(_ id: UUID) async {
        guard let deletedConversation = conversations.first(where: { $0.id == id }) else { return }
        let wasActive = activeConversationID == id
        if wasActive {
            stopGeneration()
            speechPlayback.stop()
        }

        let deletedAssistantMessageIDs = Set(
            deletedConversation.messages
                .filter { $0.role == .assistant }
                .map(\.id)
        )
        if !bookmarkedMessageIDs.isDisjoint(with: deletedAssistantMessageIDs) {
            bookmarkedMessageIDs.subtract(deletedAssistantMessageIDs)
            persistBookmarkedMessageIDs()
        }
        if !continuableMessageIDs.isDisjoint(with: deletedAssistantMessageIDs) {
            continuableMessageIDs.subtract(deletedAssistantMessageIDs)
            persistContinuableMessageIDs()
        }
        conversations.removeAll { $0.id == id }
        if conversationFolderAssignments.removeValue(forKey: id) != nil {
            persistConversationFolderAssignments()
        }
        if pinnedConversationIDs.remove(id) != nil {
            persistPinnedConversationIDs()
        }
        clearDraft(for: id)
        var replacementConversationID: UUID?
        if wasActive {
            if let replacement = conversations.first {
                replacementConversationID = replacement.id
                activeConversationID = replacement.id
            } else {
                let replacement = ChatConversation(modelID: loadedModelID)
                conversations.insert(replacement, at: 0)
                activeConversationID = replacement.id
            }
            UserDefaults.standard.set(activeConversationID.uuidString, forKey: "activeConversationID")
        }
        persistConversations()

        if let replacementConversationID {
            await openConversation(replacementConversationID)
        }
    }

    func setConversationPinned(_ id: UUID, isPinned: Bool) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        if isPinned {
            guard pinnedConversationIDs.insert(id).inserted else { return }
        } else {
            guard pinnedConversationIDs.remove(id) != nil else { return }
        }
        persistPinnedConversationIDs()
    }

    func conversations(inFolder folderID: UUID) -> [ChatConversation] {
        guard conversationFolders.contains(where: { $0.id == folderID }) else { return [] }
        return conversations.filter { conversationFolderAssignments[$0.id] == folderID }
    }

    func folderID(forConversation conversationID: UUID) -> UUID? {
        conversationFolderAssignments[conversationID]
    }

    @discardableResult
    func createConversationFolder(named name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let folder = ConversationFolder(name: name)
        conversationFolders.append(folder)
        persistConversationFolders()
        return folder.id
    }

    func renameConversationFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = conversationFolders.firstIndex(where: { $0.id == id }) else {
            return
        }
        conversationFolders[index].name = name
        persistConversationFolders()
    }

    func deleteConversationFolder(_ id: UUID) {
        guard let index = conversationFolders.firstIndex(where: { $0.id == id }) else { return }
        conversationFolders.remove(at: index)
        persistConversationFolders()
        let assignedConversationIDs = conversationFolderAssignments
            .filter { $0.value == id }
            .map(\.key)
        guard !assignedConversationIDs.isEmpty else { return }
        for conversationID in assignedConversationIDs {
            conversationFolderAssignments.removeValue(forKey: conversationID)
        }
        persistConversationFolderAssignments()
    }

    func moveConversation(_ conversationID: UUID, toFolder folderID: UUID?) {
        guard conversations.contains(where: { $0.id == conversationID }) else { return }
        if let folderID, !conversationFolders.contains(where: { $0.id == folderID }) {
            return
        }
        guard conversationFolderAssignments[conversationID] != folderID else { return }

        if let folderID {
            conversationFolderAssignments[conversationID] = folderID
        } else {
            conversationFolderAssignments.removeValue(forKey: conversationID)
        }
        persistConversationFolderAssignments()
    }

    func renameConversation(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty,
              let index = conversations.firstIndex(where: { $0.id == id }) else {
            return
        }

        conversations[index].title = title
        persistConversations()
    }

    func openConversation(_ id: UUID) async {
        guard conversations.contains(where: { $0.id == id }) else { return }
        stopGeneration()
        speechPlayback.stop()
        activeConversationID = id
        UserDefaults.standard.set(id.uuidString, forKey: "activeConversationID")

        guard let modelID = currentConversation?.modelID,
              modelID != loadedModelID,
              let model = downloads.model(forID: modelID),
              downloads.isDownloaded(model) else {
            return
        }
        await activateModel(model)
    }

    func sendMessage(_ text: String) {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !isGenerating else { return }
        guard !needsModelReload else {
            errorMessage = "Apply the pending inference settings before starting a new response."
            return
        }
        guard let model = activeModel else {
            errorMessage = "Choose and load a downloaded model before sending a message."
            return
        }
        guard var conversation = currentConversation else { return }

        clearDraft(for: conversation.id)
        if let previousAssistantID = conversation.messages.last(where: { $0.role == .assistant })?.id,
           continuableMessageIDs.remove(previousAssistantID) != nil {
            persistContinuableMessageIDs()
        }
        conversation.modelID = model.id
        conversation.messages.append(ChatMessage(role: .user, content: content))
        conversation.messages.append(ChatMessage(role: .assistant, content: ""))
        if conversation.messages.filter({ $0.role == .user }).count == 1,
           conversation.title == "New conversation" {
            conversation.title = String(content.prefix(54))
        }
        conversation.updatedAt = Date()
        update(conversation)
        UserDefaults.standard.set(conversation.id.uuidString, forKey: "activeConversationID")
        persistConversations()
        beginGeneration(for: conversation, using: model)
    }

    func stopGeneration() {
        guard isGenerating || generationTask != nil else { return }
        let conversationID = activeGenerationConversationID
        activeGenerationID = nil
        activeGenerationConversationID = nil
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
        IdleTimerCoordinator.shared.setActive(false, for: "generation")
        if let conversationID {
            removeEmptyAssistantPlaceholder(in: conversationID)
            markLastAssistantMessageContinuable(in: conversationID)
        }
        persistConversations()
    }

    func editAndResendUserMessage(_ messageID: UUID, with replacementText: String) {
        guard !isGenerating, !isLoadingModel else { return }
        let content = replacementText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        guard !needsModelReload else {
            errorMessage = "Apply the pending inference settings before starting a new response."
            return
        }
        guard let model = activeModel else {
            errorMessage = "Choose and load a downloaded model before sending a message."
            return
        }
        guard var conversation = currentConversation,
              let messageIndex = conversation.messages.firstIndex(where: {
                  $0.id == messageID && $0.role == .user
              }) else {
            return
        }

        let discardedAssistantMessageIDs = Set(
            conversation.messages
                .dropFirst(messageIndex + 1)
                .filter { $0.role == .assistant }
                .map(\.id)
        )
        if !bookmarkedMessageIDs.isDisjoint(with: discardedAssistantMessageIDs) {
            bookmarkedMessageIDs.subtract(discardedAssistantMessageIDs)
            persistBookmarkedMessageIDs()
        }
        if !continuableMessageIDs.isDisjoint(with: discardedAssistantMessageIDs) {
            continuableMessageIDs.subtract(discardedAssistantMessageIDs)
            persistContinuableMessageIDs()
        }
        conversation.messages[messageIndex].content = content
        conversation.messages = Array(conversation.messages.prefix(messageIndex + 1))
        conversation.messages.append(ChatMessage(role: .assistant, content: ""))
        conversation.modelID = model.id
        conversation.updatedAt = Date()
        update(conversation)
        UserDefaults.standard.set(conversation.id.uuidString, forKey: "activeConversationID")
        persistConversations()
        beginGeneration(for: conversation, using: model)
    }

    func regenerateLastResponse() {
        guard !isGenerating, !needsModelReload,
              let model = activeModel,
              var conversation = currentConversation,
              let lastMessage = conversation.messages.last,
              lastMessage.role == .assistant,
              conversation.messages.dropLast().last?.role == .user else {
            return
        }
        if bookmarkedMessageIDs.remove(lastMessage.id) != nil {
            persistBookmarkedMessageIDs()
        }
        if continuableMessageIDs.remove(lastMessage.id) != nil {
            persistContinuableMessageIDs()
        }
        conversation.messages.removeLast()
        conversation.messages.append(ChatMessage(role: .assistant, content: ""))
        conversation.modelID = model.id
        conversation.updatedAt = Date()
        update(conversation)
        persistConversations()
        beginGeneration(for: conversation, using: model)
    }

    func dismissError() {
        errorMessage = nil
    }

    func reportError(_ message: String) {
        errorMessage = message
    }

    func draft(for conversationID: UUID) -> String {
        conversationDrafts[conversationID] ?? ""
    }

    func lockNow() {
        guard appLock.isLockEnabled else { return }
        stopGeneration()
        speechPlayback.stop()
        persistStateForBackground()
        appLock.lockNow()
    }

    func setDraft(_ text: String, for conversationID: UUID) {
        guard conversations.contains(where: { $0.id == conversationID }) else { return }
        if text.isEmpty {
            guard conversationDrafts.removeValue(forKey: conversationID) != nil else { return }
        } else {
            guard conversationDrafts[conversationID] != text else { return }
            conversationDrafts[conversationID] = text
        }
        persistConversationDrafts()
    }

    private func clearDraft(for conversationID: UUID) {
        guard conversationDrafts.removeValue(forKey: conversationID) != nil else { return }
        persistConversationDrafts()
    }

    var conversationsStorageSizeBytes: Int64 {
        conversationStore.storageSizeBytes()
    }

    func clearAllConversations() {
        stopGeneration()
        speechPlayback.stop()
        let clearedConversation = ChatConversation(modelID: loadedModelID)
        conversations = [clearedConversation]
        activeConversationID = clearedConversation.id
        conversationFolderAssignments = [:]
        conversationDrafts = [:]
        pinnedConversationIDs = []
        bookmarkedMessageIDs = []
        continuableMessageIDs = []
        UserDefaults.standard.set(clearedConversation.id.uuidString, forKey: "activeConversationID")
        persistConversations()
        persistConversationFolderAssignments()
        persistConversationDrafts()
        persistPinnedConversationIDs()
        persistBookmarkedMessageIDs()
        persistContinuableMessageIDs()
    }

    func canContinueResponse(for messageID: UUID) -> Bool {
        guard !isGenerating, !isLoadingModel, !needsModelReload, activeModel != nil else { return false }
        guard currentConversation?.messages.last?.id == messageID else { return false }
        return continuableMessageIDs.contains(messageID)
    }

    func continueLastResponse() {
        guard !isGenerating, !isLoadingModel else { return }
        guard !needsModelReload else {
            errorMessage = "Apply the pending inference settings before continuing a response."
            return
        }
        guard let model = activeModel else {
            errorMessage = "Choose and load a downloaded model before continuing a response."
            return
        }
        guard var conversation = currentConversation,
              let lastMessage = conversation.messages.last,
              lastMessage.role == .assistant,
              !lastMessage.content.isEmpty,
              continuableMessageIDs.contains(lastMessage.id) else {
            return
        }
        conversation.modelID = model.id
        conversation.updatedAt = Date()
        update(conversation)
        persistConversations()
        beginContinuation(for: conversation, using: model)
    }

    func branchConversation(from conversationID: UUID, through messageID: UUID) async {
        guard let source = conversations.first(where: { $0.id == conversationID }),
              let messageIndex = source.messages.firstIndex(where: { $0.id == messageID }),
              source.messages[messageIndex].role == .assistant,
              !source.messages[messageIndex].content.isEmpty else {
            return
        }

        let branchMessages = source.messages.prefix(through: messageIndex).map { message in
            ChatMessage(role: message.role, content: message.content, createdAt: message.createdAt)
        }
        let branch = ChatConversation(
            title: source.title,
            modelID: source.modelID,
            messages: Array(branchMessages)
        )
        conversations.insert(branch, at: 0)
        if let folderID = conversationFolderAssignments[source.id],
           conversationFolders.contains(where: { $0.id == folderID }) {
            conversationFolderAssignments[branch.id] = folderID
            persistConversationFolderAssignments()
        }
        persistConversations()
        await openConversation(branch.id)
    }

    func duplicateConversation(_ conversationID: UUID) async {
        guard let source = conversations.first(where: { $0.id == conversationID }) else { return }
        let copiedMessages = source.messages.map { message in
            ChatMessage(role: message.role, content: message.content, createdAt: message.createdAt)
        }
        let copy = ChatConversation(
            title: "\(source.title) (Copy)",
            modelID: source.modelID,
            messages: copiedMessages
        )
        conversations.insert(copy, at: 0)
        if let folderID = conversationFolderAssignments[source.id],
           conversationFolders.contains(where: { $0.id == folderID }) {
            conversationFolderAssignments[copy.id] = folderID
            persistConversationFolderAssignments()
        }
        persistConversations()
        await openConversation(copy.id)
    }

    func makeBackupFile() -> ChatBackupFile {
        let backup = ChatBackup(
            conversations: conversations,
            folders: conversationFolders,
            folderAssignments: conversationFolderAssignments,
            pinnedConversationIDs: pinnedConversationIDs,
            bookmarkedMessageIDs: bookmarkedMessageIDs,
            systemPromptPresets: systemPromptPresets,
            inferenceSettings: inferenceSettings,
            selectedModelID: selectedModelID
        )
        let now = Date()
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let stamp = String(
            format: "%04d-%02d-%02d %02d.%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0,
            components.hour ?? 0,
            components.minute ?? 0
        )
        return ChatBackupFile(backup: backup, fileName: "JXAI Backup \(stamp).json")
    }

    func decodeBackup(from data: Data) -> ChatBackup? {
        guard let backup = ChatBackup.decode(from: data) else {
            errorMessage = "The selected file isn't a valid JXAI backup."
            return nil
        }
        return backup
    }

    func restoreBackup(_ backup: ChatBackup) {
        stopGeneration()
        speechPlayback.stop()
        errorMessage = nil

        var restoredConversations = backup.conversations.sorted { $0.updatedAt > $1.updatedAt }
        let restoredActiveID: UUID
        if restoredConversations.contains(where: { $0.id == activeConversationID }) {
            restoredActiveID = activeConversationID
        } else if let first = restoredConversations.first {
            restoredActiveID = first.id
        } else {
            restoredActiveID = UUID()
            restoredConversations = [ChatConversation(id: restoredActiveID, modelID: loadedModelID)]
        }
        conversations = restoredConversations
        activeConversationID = restoredActiveID
        UserDefaults.standard.set(restoredActiveID.uuidString, forKey: "activeConversationID")

        conversationFolders = backup.folders
        let validConversationIDs = Set(restoredConversations.map(\.id))
        let validFolderIDs = Set(conversationFolders.map(\.id))
        conversationFolderAssignments = backup.folderAssignments.filter { conversationID, folderID in
            validConversationIDs.contains(conversationID) && validFolderIDs.contains(folderID)
        }
        pinnedConversationIDs = backup.pinnedConversationIDs.intersection(validConversationIDs)

        let restoredAssistantMessageIDs = Set(
            restoredConversations.flatMap(\.messages)
                .filter { $0.role == .assistant && !$0.content.isEmpty }
                .map(\.id)
        )
        bookmarkedMessageIDs = backup.bookmarkedMessageIDs.intersection(restoredAssistantMessageIDs)
        continuableMessageIDs = []
        conversationDrafts = conversationDrafts.filter { validConversationIDs.contains($0.key) }
        systemPromptPresets = backup.systemPromptPresets
        inferenceSettings = backup.inferenceSettings
        if let backupModelID = backup.selectedModelID,
           downloads.model(forID: backupModelID) != nil {
            selectedModelID = backupModelID
            UserDefaults.standard.set(backupModelID, forKey: "selectedModelID")
        } else {
            selectedModelID = nil
            UserDefaults.standard.removeObject(forKey: "selectedModelID")
        }

        persistConversations()
        persistConversationFolders()
        persistConversationFolderAssignments()
        persistConversationDrafts()
        persistPinnedConversationIDs()
        persistBookmarkedMessageIDs()
        persistContinuableMessageIDs()
        persistSystemPromptPresets()
    }

    func persistStateForBackground() {
        speechPlayback.stop()
        persistConversations()
        persistConversationFolders()
        persistConversationFolderAssignments()
        persistConversationDrafts()
        persistPinnedConversationIDs()
        persistBookmarkedMessageIDs()
        persistContinuableMessageIDs()
        persistSystemPromptPresets()
        persistPromptSnippets()
    }

    private func handleMemoryWarning() {
        guard loadedModelID != nil else { return }
        stopGeneration()
        inferenceMetrics = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.inference.clearKVCache()
        }
    }

    private func beginGeneration(for conversation: ChatConversation, using model: GGUFModel) {
        startGeneration(
            for: conversation,
            using: model,
            promptMessages: Array(conversation.messages.dropLast())
        )
    }

    private func beginContinuation(for conversation: ChatConversation, using model: GGUFModel) {
        startGeneration(
            for: conversation,
            using: model,
            promptMessages: conversation.messages
        )
    }

    private func startGeneration(
        for conversation: ChatConversation,
        using model: GGUFModel,
        promptMessages: [ChatMessage]
    ) {
        speechPlayback.stop()
        let generationID = UUID()
        activeGenerationID = generationID
        activeGenerationConversationID = conversation.id
        isGenerating = true
        IdleTimerCoordinator.shared.setActive(true, for: "generation")
        inferenceMetrics = inferenceMetrics?.resettingGenerationRates()
        let conversationID = conversation.id
        let settings = inferenceSettings

        generationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var completion: InferenceCompletion?
            do {
                let stream = await self.inference.generate(
                    messages: promptMessages,
                    promptFormat: model.promptFormat,
                    settings: settings
                )
                for try await update in stream {
                    guard !Task.isCancelled, self.activeGenerationID == generationID else { break }
                    switch update {
                    case .text(let fragment):
                        self.append(fragment, to: conversationID)
                    case .metrics(let metrics):
                        self.inferenceMetrics = metrics
                    case .complete(let finishReason):
                        completion = finishReason
                    }
                }
            } catch is CancellationError {
                // Stopping a response preserves the generated portion of the conversation.
            } catch {
                if self.activeGenerationID == generationID {
                    self.errorMessage = error.localizedDescription
                }
            }
            self.finishGeneration(generationID: generationID, completion: completion)
        }
    }

    private func append(_ fragment: String, to conversationID: UUID) {
        guard var conversation = conversations.first(where: { $0.id == conversationID }),
              let lastIndex = conversation.messages.indices.last,
              conversation.messages[lastIndex].role == .assistant else {
            return
        }
        conversation.messages[lastIndex].content.append(fragment)
        conversation.updatedAt = Date()
        update(conversation)

        if Date().timeIntervalSince(lastPersistedAt) >= 1 {
            persistConversations()
        }
    }

    private func finishGeneration(generationID: UUID, completion: InferenceCompletion?) {
        guard activeGenerationID == generationID else { return }
        let conversationID = activeGenerationConversationID
        activeGenerationID = nil
        activeGenerationConversationID = nil
        generationTask = nil
        isGenerating = false
        IdleTimerCoordinator.shared.setActive(false, for: "generation")
        if let conversationID {
            removeEmptyAssistantPlaceholder(in: conversationID)
            updateContinuability(in: conversationID, completion: completion)
        }
        persistConversations()
    }

    private func updateContinuability(in conversationID: UUID, completion: InferenceCompletion?) {
        guard completion != .endOfSequence else {
            guard let lastMessage = conversations.first(where: { $0.id == conversationID })?.messages.last,
                  continuableMessageIDs.remove(lastMessage.id) != nil else {
                return
            }
            persistContinuableMessageIDs()
            return
        }
        markLastAssistantMessageContinuable(in: conversationID)
    }

    private func markLastAssistantMessageContinuable(in conversationID: UUID) {
        guard let lastMessage = conversations.first(where: { $0.id == conversationID })?.messages.last,
              lastMessage.role == .assistant,
              !lastMessage.content.isEmpty else {
            return
        }
        if continuableMessageIDs.insert(lastMessage.id).inserted {
            persistContinuableMessageIDs()
        }
    }

    private func removeEmptyAssistantPlaceholder(in conversationID: UUID) {
        guard var conversation = conversations.first(where: { $0.id == conversationID }),
              let lastMessage = conversation.messages.last,
              lastMessage.role == .assistant,
              lastMessage.content.isEmpty else {
            return
        }
        conversation.messages.removeLast()
        conversation.updatedAt = Date()
        update(conversation)
    }

    private func update(_ conversation: ChatConversation) {
        guard let index = conversations.firstIndex(where: { $0.id == conversation.id }) else { return }
        conversations[index] = conversation
        conversations.sort { $0.updatedAt > $1.updatedAt }
    }

    private func persistSystemPromptPresets() {
        guard let data = try? JSONEncoder().encode(systemPromptPresets) else { return }
        UserDefaults.standard.set(data, forKey: "systemPromptPresets")
    }

    private func persistPromptSnippets() {
        guard let data = try? JSONEncoder().encode(promptSnippets) else { return }
        UserDefaults.standard.set(data, forKey: "promptSnippets")
    }

    private func persistConversationFolders() {
        guard let data = try? JSONEncoder().encode(conversationFolders) else { return }
        UserDefaults.standard.set(data, forKey: "conversationFolders")
    }

    private func persistConversationFolderAssignments() {
        let assignments = conversationFolderAssignments.reduce(into: [String: String]()) { result, pair in
            result[pair.key.uuidString] = pair.value.uuidString
        }
        guard let data = try? JSONEncoder().encode(assignments) else { return }
        UserDefaults.standard.set(data, forKey: "conversationFolderAssignments")
    }

    private func persistConversationDrafts() {
        let drafts = conversationDrafts.reduce(into: [String: String]()) { result, pair in
            result[pair.key.uuidString] = pair.value
        }
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: "conversationDrafts")
    }

    private func persistBookmarkedMessageIDs() {
        UserDefaults.standard.set(
            bookmarkedMessageIDs.map { $0.uuidString },
            forKey: "bookmarkedMessageIDs"
        )
    }

    private func persistContinuableMessageIDs() {
        UserDefaults.standard.set(
            continuableMessageIDs.map { $0.uuidString },
            forKey: "continuableMessageIDs"
        )
    }

    private func persistPinnedConversationIDs() {
        UserDefaults.standard.set(
            pinnedConversationIDs.map { $0.uuidString },
            forKey: "pinnedConversationIDs"
        )
    }

    private func persistConversations() {
        do {
            try conversationStore.save(conversations)
            lastPersistedAt = Date()
        } catch {
            errorMessage = "Could not save conversations locally: \(error.localizedDescription)"
        }
    }
}
