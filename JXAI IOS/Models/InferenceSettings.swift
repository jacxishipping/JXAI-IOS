import Foundation

enum KVCacheType: String, CaseIterable, Codable, Identifiable, Sendable {
    case q4_0 = "Q4_0"
    case q8_0 = "Q8_0"
    case f16 = "F16"

    var id: Self { self }

    var bitsPerValue: Double {
        switch self {
        case .q4_0: 4.5
        case .q8_0: 8.5
        case .f16: 16
        }
    }
}

enum ChatTextSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard
    case large
    case extraLarge

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }

    var messagePointSize: Double {
        switch self {
        case .standard: 17
        case .large: 20
        case .extraLarge: 23
        }
    }
}

struct InferenceModelConfiguration: Codable, Equatable, Sendable {
    var contextLength: Int
    var gpuLayers: Int
    var kvCacheType: KVCacheType
    var flashAttentionEnabled: Bool
}

struct InferenceSettings: Codable, Equatable, Sendable {
    static let contextLengths = [2048, 4096, 8192]
    static let speechRateRange = 0.3...0.8

    var contextLength = 4096
    var gpuLayers = 99
    var kvCacheType = KVCacheType.q4_0
    var flashAttentionEnabled = true
    var temperature = 0.7
    var topP = 0.9
    var maxTokens = 512
    var systemPrompt = ""
    var speechRate = 0.5
    var speechVoiceIdentifier: String?
    var generationPresets: [GenerationPreset] = []
    var showMessageTimes = false
    var chatTextSize = ChatTextSize.standard
    var showInferenceMetrics = true

    init() {}

    private enum CodingKeys: String, CodingKey {
        case contextLength
        case gpuLayers
        case kvCacheType
        case flashAttentionEnabled
        case temperature
        case topP
        case maxTokens
        case systemPrompt
        case speechRate
        case speechVoiceIdentifier
        case generationPresets
        case showMessageTimes
        case chatTextSize
        case showInferenceMetrics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = InferenceSettings()
        contextLength = try container.decodeIfPresent(Int.self, forKey: .contextLength) ?? defaults.contextLength
        gpuLayers = try container.decodeIfPresent(Int.self, forKey: .gpuLayers) ?? defaults.gpuLayers
        kvCacheType = try container.decodeIfPresent(KVCacheType.self, forKey: .kvCacheType) ?? defaults.kvCacheType
        flashAttentionEnabled = try container.decodeIfPresent(Bool.self, forKey: .flashAttentionEnabled) ?? defaults.flashAttentionEnabled
        temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? defaults.temperature
        topP = try container.decodeIfPresent(Double.self, forKey: .topP) ?? defaults.topP
        maxTokens = try container.decodeIfPresent(Int.self, forKey: .maxTokens) ?? defaults.maxTokens
        systemPrompt = try container.decodeIfPresent(String.self, forKey: .systemPrompt) ?? defaults.systemPrompt
        speechRate = try container.decodeIfPresent(Double.self, forKey: .speechRate) ?? defaults.speechRate
        speechVoiceIdentifier = try container.decodeIfPresent(String.self, forKey: .speechVoiceIdentifier)
        generationPresets = try container.decodeIfPresent([GenerationPreset].self, forKey: .generationPresets) ?? []
        showMessageTimes = try container.decodeIfPresent(Bool.self, forKey: .showMessageTimes) ?? defaults.showMessageTimes
        chatTextSize = try container.decodeIfPresent(ChatTextSize.self, forKey: .chatTextSize) ?? defaults.chatTextSize
        showInferenceMetrics = try container.decodeIfPresent(Bool.self, forKey: .showInferenceMetrics) ?? defaults.showInferenceMetrics
    }

    var modelConfiguration: InferenceModelConfiguration {
        InferenceModelConfiguration(
            contextLength: Self.contextLengths.contains(contextLength) ? contextLength : 4096,
            gpuLayers: min(99, max(0, gpuLayers)),
            kvCacheType: kvCacheType,
            flashAttentionEnabled: flashAttentionEnabled
        )
    }
}

struct InferenceMetrics: Equatable, Sendable {
    var generatedTokensPerSecond: Double?
    var promptTokensPerSecond: Double?
    var timeToFirstToken: Double?
    var kvCacheEstimateBytes: UInt64
    var memoryUsageBytes: UInt64?
    var promptTokenCount: Int
    var generatedTokenCount: Int
    var trimmedMessageCount: Int

    init(
        generatedTokensPerSecond: Double? = nil,
        promptTokensPerSecond: Double? = nil,
        timeToFirstToken: Double? = nil,
        kvCacheEstimateBytes: UInt64 = 0,
        memoryUsageBytes: UInt64? = nil,
        promptTokenCount: Int = 0,
        generatedTokenCount: Int = 0,
        trimmedMessageCount: Int = 0
    ) {
        self.generatedTokensPerSecond = generatedTokensPerSecond
        self.promptTokensPerSecond = promptTokensPerSecond
        self.timeToFirstToken = timeToFirstToken
        self.kvCacheEstimateBytes = kvCacheEstimateBytes
        self.memoryUsageBytes = memoryUsageBytes
        self.promptTokenCount = promptTokenCount
        self.generatedTokenCount = generatedTokenCount
        self.trimmedMessageCount = trimmedMessageCount
    }

    func resettingGenerationRates() -> InferenceMetrics {
        InferenceMetrics(
            kvCacheEstimateBytes: kvCacheEstimateBytes,
            memoryUsageBytes: memoryUsageBytes
        )
    }
}

struct InferenceRuntimeInfo: Equatable, Sendable {
    let configuration: InferenceModelConfiguration
    let effectiveValueCache: KVCacheType
    let effectiveFlashAttentionEnabled: Bool
    let effectiveContextLength: Int
    let kvCacheEstimateBytes: UInt64
    let memoryUsageBytes: UInt64?

    var cacheDescription: String {
        configuration.kvCacheType == effectiveValueCache
            ? "\(configuration.kvCacheType.rawValue) KV"
            : "\(configuration.kvCacheType.rawValue) K · \(effectiveValueCache.rawValue) V"
    }

    var compatibilityNote: String? {
        var notes: [String] = []
        if effectiveValueCache != configuration.kvCacheType {
            notes.append("Quantized V cache was unavailable, so the model is using F16 for V.")
        }
        if effectiveFlashAttentionEnabled != configuration.flashAttentionEnabled {
            notes.append("Flash Attention was disabled to load this model with the selected cache settings.")
        }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

enum InferenceCompletion: Equatable, Sendable {
    case endOfSequence
    case tokenLimit
}

enum InferenceUpdate: Sendable {
    case text(String)
    case metrics(InferenceMetrics)
    case complete(InferenceCompletion)
}
