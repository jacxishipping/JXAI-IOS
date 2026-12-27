import Darwin
import Foundation
import LlamaSwift

actor LlamaInferenceEngine {
    private var modelHandle: OpaquePointer?
    private var contextHandle: OpaquePointer?
    private var vocabulary: OpaquePointer?
    private var backendIsInitialized = false
    private var activeValueCache = KVCacheType.q4_0

    func loadModel(at modelURL: URL, configuration: InferenceModelConfiguration) throws -> InferenceRuntimeInfo {
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw InferenceError.modelFileMissing
        }

        unloadModel()
        if !backendIsInitialized {
            llama_backend_init()
            backendIsInitialized = true
        }

        var modelParameters = llama_model_default_params()
        modelParameters.n_gpu_layers = Int32(configuration.gpuLayers)
        modelParameters.load_mode = LLAMA_LOAD_MODE_MMAP

        guard let loadedModel = modelURL.path.withCString({
            llama_model_load_from_file($0, modelParameters)
        }) else {
            throw InferenceError.modelLoadFailed
        }

        var contextParameters = llama_context_default_params()
        contextParameters.n_ctx = UInt32(configuration.contextLength)
        contextParameters.n_batch = 512
        contextParameters.n_ubatch = 512
        let threadCount = Int32(max(1, ProcessInfo.processInfo.activeProcessorCount - 2))
        contextParameters.n_threads = threadCount
        contextParameters.n_threads_batch = threadCount
        switch configuration.kvCacheType {
        case .q4_0: contextParameters.type_k = GGML_TYPE_Q4_0
        case .q8_0: contextParameters.type_k = GGML_TYPE_Q8_0
        case .f16: contextParameters.type_k = GGML_TYPE_F16
        }

        var attempts: [(valueCache: KVCacheType, flashAttention: Bool)] = [
            (configuration.kvCacheType, configuration.flashAttentionEnabled)
        ]
        if configuration.kvCacheType != .f16 {
            attempts.append((.f16, configuration.flashAttentionEnabled))
        }
        if configuration.flashAttentionEnabled {
            if configuration.kvCacheType != .f16 {
                attempts.append((configuration.kvCacheType, false))
            }
            attempts.append((.f16, false))
        }

        var loadedContext: OpaquePointer?
        var effectiveValueCache = configuration.kvCacheType
        var effectiveFlashAttentionEnabled = configuration.flashAttentionEnabled
        for attempt in attempts {
            switch attempt.valueCache {
            case .q4_0: contextParameters.type_v = GGML_TYPE_Q4_0
            case .q8_0: contextParameters.type_v = GGML_TYPE_Q8_0
            case .f16: contextParameters.type_v = GGML_TYPE_F16
            }
            contextParameters.flash_attn_type = attempt.flashAttention
                ? LLAMA_FLASH_ATTN_TYPE_ENABLED
                : LLAMA_FLASH_ATTN_TYPE_DISABLED
            if let context = llama_init_from_model(loadedModel, contextParameters) {
                loadedContext = context
                effectiveValueCache = attempt.valueCache
                effectiveFlashAttentionEnabled = attempt.flashAttention
                break
            }
        }

        guard let loadedContext else {
            llama_model_free(loadedModel)
            throw InferenceError.contextInitializationFailed
        }

        modelHandle = loadedModel
        contextHandle = loadedContext
        vocabulary = llama_model_get_vocab(loadedModel)
        activeValueCache = effectiveValueCache

        let runtimeInfo = InferenceRuntimeInfo(
            configuration: configuration,
            effectiveValueCache: effectiveValueCache,
            effectiveFlashAttentionEnabled: effectiveFlashAttentionEnabled,
            effectiveContextLength: Int(llama_n_ctx(loadedContext)),
            kvCacheEstimateBytes: estimateKVCacheBytes(
                model: loadedModel,
                contextLength: Int(llama_n_ctx(loadedContext)),
                keyCache: configuration.kvCacheType,
                valueCache: effectiveValueCache
            ),
            memoryUsageBytes: currentMemoryUsageBytes()
        )
        return runtimeInfo
    }

    func unloadModel() {
        if let contextHandle {
            llama_free(contextHandle)
            self.contextHandle = nil
        }
        if let modelHandle {
            llama_model_free(modelHandle)
            self.modelHandle = nil
        }
        vocabulary = nil
    }

    func clearKVCache() {
        guard let contextHandle, let memory = llama_get_memory(contextHandle) else { return }
        llama_memory_clear(memory, true)
    }

    func generate(
        messages: [ChatMessage],
        promptFormat: PromptFormat,
        settings: InferenceSettings
    ) -> AsyncThrowingStream<InferenceUpdate, Error> {
        AsyncThrowingStream { continuation in
            let generationTask = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    try await self.generateTokens(
                        messages: messages,
                        promptFormat: promptFormat,
                        settings: settings,
                        continuation: continuation
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in
                generationTask.cancel()
            }
        }
    }

    private func generateTokens(
        messages: [ChatMessage],
        promptFormat: PromptFormat,
        settings: InferenceSettings,
        continuation: AsyncThrowingStream<InferenceUpdate, Error>.Continuation
    ) throws {
        guard let contextHandle, let vocabulary, let modelHandle else {
            throw InferenceError.noModelLoaded
        }

        let requestStartedAt = ProcessInfo.processInfo.systemUptime
        if let memory = llama_get_memory(contextHandle) {
            llama_memory_clear(memory, true)
        }

        let contextLimit = Int(llama_n_ctx(contextHandle))
        var promptMessages = messages
        var prompt = makePrompt(
            messages: promptMessages,
            format: promptFormat,
            systemPrompt: settings.systemPrompt,
            model: modelHandle
        )
        var tokens = try tokenize(
            prompt.text,
            vocabulary: vocabulary,
            addSpecialTokens: prompt.addSpecialTokens
        )
        // Drop the oldest messages from the prompt until it fits the context window.
        // The saved conversation is never modified.
        while tokens.count >= contextLimit, promptMessages.count > 1 {
            promptMessages.removeFirst()
            prompt = makePrompt(
                messages: promptMessages,
                format: promptFormat,
                systemPrompt: settings.systemPrompt,
                model: modelHandle
            )
            tokens = try tokenize(
                prompt.text,
                vocabulary: vocabulary,
                addSpecialTokens: prompt.addSpecialTokens
            )
        }
        guard tokens.count < contextLimit else {
            throw InferenceError.promptTooLong(contextLimit)
        }
        let trimmedMessageCount = messages.count - promptMessages.count
        let generationTokenLimit = min(max(1, settings.maxTokens), contextLimit - tokens.count)

        var samplerParameters = llama_sampler_chain_default_params()
        samplerParameters.no_perf = true
        guard let sampler = llama_sampler_chain_init(samplerParameters) else {
            throw InferenceError.samplerInitializationFailed
        }
        defer { llama_sampler_free(sampler) }

        let temperature = Float(min(2, max(0, settings.temperature)))
        let topP = Float(min(1, max(0.05, settings.topP)))
        guard let topKSampler = llama_sampler_init_top_k(40),
              let topPSampler = llama_sampler_init_top_p(topP, 1),
              let temperatureSampler = llama_sampler_init_temp(temperature),
              let distributionSampler = llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)) else {
            throw InferenceError.samplerInitializationFailed
        }
        llama_sampler_chain_add(sampler, topKSampler)
        llama_sampler_chain_add(sampler, topPSampler)
        llama_sampler_chain_add(sampler, temperatureSampler)
        llama_sampler_chain_add(sampler, distributionSampler)

        guard let batch = llama_batch_ext_init(contextHandle) else {
            throw InferenceError.batchInitializationFailed
        }
        defer { llama_batch_ext_free(batch) }

        let batchCapacity = max(1, Int(llama_n_batch(contextHandle)))
        var position: Int32 = 0
        let promptEvaluationStartedAt = ProcessInfo.processInfo.systemUptime
        for start in stride(from: 0, to: tokens.count, by: batchCapacity) {
            guard !Task.isCancelled else { throw CancellationError() }
            llama_batch_ext_clear(batch)
            let end = min(start + batchCapacity, tokens.count)
            for tokenIndex in start..<end {
                let index = llama_batch_ext_add_token(batch, 0, tokens[tokenIndex])
                guard index >= 0 else { throw InferenceError.batchProcessingFailed }
                try setPosition(position, for: index, in: batch)
                let isLastPromptToken = tokenIndex == tokens.count - 1
                guard llama_batch_ext_set_output_logits(batch, index, isLastPromptToken) else {
                    throw InferenceError.batchProcessingFailed
                }
                position += 1
            }
            guard llama_process(contextHandle, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw InferenceError.promptEvaluationFailed
            }
        }

        let promptEvaluationDuration = max(ProcessInfo.processInfo.systemUptime - promptEvaluationStartedAt, 0.001)
        let generationStartedAt = ProcessInfo.processInfo.systemUptime
        var metrics = InferenceMetrics(
            promptTokensPerSecond: Double(tokens.count) / promptEvaluationDuration,
            kvCacheEstimateBytes: estimateKVCacheBytes(
                model: modelHandle,
                contextLength: contextLimit,
                keyCache: settings.modelConfiguration.kvCacheType,
                valueCache: activeValueCache
            ),
            memoryUsageBytes: currentMemoryUsageBytes(),
            promptTokenCount: tokens.count,
            trimmedMessageCount: trimmedMessageCount
        )
        continuation.yield(.metrics(metrics))

        var generatedBytes: [UInt8] = []
        var emittedText = ""
        var reachedEndOfSequence = false
        for _ in 0..<generationTokenLimit {
            guard !Task.isCancelled else { throw CancellationError() }
            let token = llama_sampler_sample(sampler, contextHandle, -1)
            if llama_vocab_is_eog(vocabulary, token) {
                reachedEndOfSequence = true
                break
            }

            let sampledAt = ProcessInfo.processInfo.systemUptime
            if metrics.timeToFirstToken == nil {
                metrics.timeToFirstToken = sampledAt - requestStartedAt
            }
            metrics.generatedTokenCount += 1

            let piece = try tokenPiece(token, vocabulary: vocabulary)
            generatedBytes.append(contentsOf: piece)
            if let decoded = String(bytes: generatedBytes, encoding: .utf8), decoded.hasPrefix(emittedText) {
                let fragment = String(decoded.dropFirst(emittedText.count))
                if !fragment.isEmpty {
                    continuation.yield(.text(fragment))
                }
                emittedText = decoded
            }

            llama_batch_ext_clear(batch)
            let index = llama_batch_ext_add_token(batch, 0, token)
            guard index >= 0 else { throw InferenceError.batchProcessingFailed }
            try setPosition(position, for: index, in: batch)
            guard llama_batch_ext_set_output_logits(batch, index, true) else {
                throw InferenceError.batchProcessingFailed
            }
            guard llama_process(contextHandle, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
                throw InferenceError.generationFailed
            }
            position += 1

            let elapsedGeneration = max(ProcessInfo.processInfo.systemUptime - generationStartedAt, 0.001)
            metrics.generatedTokensPerSecond = Double(metrics.generatedTokenCount) / elapsedGeneration
            metrics.memoryUsageBytes = currentMemoryUsageBytes()
            continuation.yield(.metrics(metrics))
        }
        continuation.yield(.complete(reachedEndOfSequence ? .endOfSequence : .tokenLimit))
    }

    private func tokenize(
        _ text: String,
        vocabulary: OpaquePointer,
        addSpecialTokens: Bool
    ) throws -> [llama_token] {
        let textLength = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: max(16, Int(textLength) + 16))
        var tokenCount = text.withCString { stringPointer in
            llama_tokenize(
                vocabulary,
                stringPointer,
                textLength,
                &tokens,
                Int32(tokens.count),
                addSpecialTokens,
                true
            )
        }

        if tokenCount == Int32.min {
            throw InferenceError.tokenizationFailed
        }
        if tokenCount < 0 {
            tokens = [llama_token](repeating: 0, count: Int(-tokenCount))
            tokenCount = text.withCString { stringPointer in
                llama_tokenize(
                    vocabulary,
                    stringPointer,
                    textLength,
                    &tokens,
                    Int32(tokens.count),
                    addSpecialTokens,
                    true
                )
            }
        }
        guard tokenCount > 0 else { throw InferenceError.tokenizationFailed }
        return Array(tokens.prefix(Int(tokenCount)))
    }

    private func tokenPiece(_ token: llama_token, vocabulary: OpaquePointer) throws -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var length = llama_token_to_piece(vocabulary, token, &buffer, Int32(buffer.count), 0, false)
        if length == Int32.min {
            throw InferenceError.tokenDecodingFailed
        }
        if length < 0 {
            buffer = [CChar](repeating: 0, count: Int(-length))
            length = llama_token_to_piece(vocabulary, token, &buffer, Int32(buffer.count), 0, false)
        }
        guard length >= 0 else { throw InferenceError.tokenDecodingFailed }
        return buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
    }

    private func setPosition(_ position: Int32, for index: Int32, in batch: OpaquePointer) throws {
        var position = position
        let wasSet = withUnsafePointer(to: &position) { positionPointer in
            llama_batch_ext_set_pos(batch, index, positionPointer)
        }
        guard wasSet else { throw InferenceError.batchProcessingFailed }
    }

    private func makePrompt(
        messages: [ChatMessage],
        format: PromptFormat,
        systemPrompt: String,
        model: OpaquePointer
    ) -> (text: String, addSpecialTokens: Bool) {
        let system = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if let templatePointer = llama_model_chat_template(model, nil) {
            let template = String(cString: templatePointer)
            if !template.isEmpty,
               let prompt = applyChatTemplate(template, messages: messages, systemPrompt: system),
               !prompt.isEmpty {
                return (prompt, false)
            }
        }

        switch format {
        case .qwen3:
            let systemMessage = system.isEmpty ? "" : "<|im_start|>system\n\(system)<|im_end|>\n"
            let body = messages.map { message in
                "<|im_start|>\(message.role.rawValue)\n\(message.content)<|im_end|>\n"
            }.joined()
            return (systemMessage + body + "<|im_start|>assistant\n", true)
        case .llama3:
            let systemMessage = system.isEmpty ? "" : "<|start_header_id|>system<|end_header_id|>\n\n\(system)<|eot_id|>"
            let body = messages.map { message in
                "<|start_header_id|>\(message.role.rawValue)<|end_header_id|>\n\n\(message.content)<|eot_id|>"
            }.joined()
            let prompt = "<|begin_of_text|>" + systemMessage + body + "<|start_header_id|>assistant<|end_header_id|>\n\n"
            return (prompt, false)
        }
    }

    private func applyChatTemplate(
        _ template: String,
        messages: [ChatMessage],
        systemPrompt: String
    ) -> String? {
        var sourceMessages: [(role: String, content: String)] = []
        if !systemPrompt.isEmpty {
            sourceMessages.append(("system", systemPrompt))
        }
        sourceMessages.append(contentsOf: messages.map { ($0.role.rawValue, $0.content) })

        var allocatedStrings: [UnsafeMutablePointer<CChar>] = []
        defer { allocatedStrings.forEach { free($0) } }
        var chatMessages: [llama_chat_message] = []
        for source in sourceMessages {
            guard let role = source.role.withCString({ strdup($0) }) else { return nil }
            allocatedStrings.append(role)
            guard let content = source.content.withCString({ strdup($0) }) else { return nil }
            allocatedStrings.append(content)
            chatMessages.append(llama_chat_message(role: role, content: content))
        }

        var bufferCapacity: Int32 = 4096
        for _ in 0..<2 {
            var output = [CChar](repeating: 0, count: Int(bufferCapacity))
            let written = template.withCString { templatePointer in
                chatMessages.withUnsafeBufferPointer { messagesBuffer in
                    output.withUnsafeMutableBufferPointer { outputBuffer in
                        llama_chat_apply_template(
                            templatePointer,
                            messagesBuffer.baseAddress,
                            messagesBuffer.count,
                            true,
                            outputBuffer.baseAddress,
                            bufferCapacity
                        )
                    }
                }
            }
            guard written >= 0 else { return nil }
            if written < bufferCapacity {
                let bytes = output.prefix(Int(written)).map { UInt8(bitPattern: $0) }
                return String(bytes: bytes, encoding: .utf8)
            }
            guard written < Int32.max else { return nil }
            bufferCapacity = written + 1
        }
        return nil
    }

    private func estimateKVCacheBytes(
        model: OpaquePointer,
        contextLength: Int,
        keyCache: KVCacheType,
        valueCache: KVCacheType
    ) -> UInt64 {
        let layerCount = max(1, Int(llama_model_n_layer(model)))
        let embeddingSize = max(1, Int(llama_model_n_embd(model)))
        let headCount = max(1, Int(llama_model_n_head(model)))
        let keyValueHeadCount = max(1, Int(llama_model_n_head_kv(model)))
        let headSize = max(1, embeddingSize / headCount)
        let cacheElementsPerSide = Double(max(1, contextLength))
            * Double(layerCount)
            * Double(headSize)
            * Double(keyValueHeadCount)
        let bytes = cacheElementsPerSide * (keyCache.bitsPerValue + valueCache.bitsPerValue) / 8
        return UInt64(max(0, bytes))
    }

    private func currentMemoryUsageBytes() -> UInt64? {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return UInt64(info.resident_size)
    }
}

private enum InferenceError: LocalizedError {
    case modelFileMissing
    case modelLoadFailed
    case contextInitializationFailed
    case noModelLoaded
    case promptTooLong(Int)
    case samplerInitializationFailed
    case batchInitializationFailed
    case batchProcessingFailed
    case tokenizationFailed
    case tokenDecodingFailed
    case promptEvaluationFailed
    case generationFailed

    var errorDescription: String? {
        switch self {
        case .modelFileMissing:
            "The local GGUF model file could not be found."
        case .modelLoadFailed:
            "llama.cpp could not load this GGUF model."
        case .contextInitializationFailed:
            "Could not initialize the context with these cache and Flash Attention settings. Try a smaller context or disable Flash Attention."
        case .noModelLoaded:
            "Load a downloaded model before starting a conversation."
        case .promptTooLong(let contextLength):
            "This conversation fills the selected \(contextLength)-token context. Start a new conversation or choose a larger context."
        case .samplerInitializationFailed:
            "Could not initialize the model's token sampler."
        case .batchInitializationFailed, .batchProcessingFailed:
            "llama.cpp could not prepare the decoding batch."
        case .tokenizationFailed:
            "The conversation could not be tokenized."
        case .tokenDecodingFailed:
            "A generated token could not be decoded."
        case .promptEvaluationFailed:
            "The model failed while evaluating the prompt."
        case .generationFailed:
            "The model stopped while generating a response."
        }
    }
}
