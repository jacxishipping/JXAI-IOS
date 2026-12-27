import Foundation

enum PromptFormat: String, Codable, Sendable {
    case qwen3
    case llama3
}

enum ModelRAMSuitability: String, Sendable {
    case goodFit = "Good fit"
    case tight = "May be tight"
    case notRecommended = "Not recommended"

    static func estimate(modelBytes: Int64, deviceMemoryBytes: UInt64) -> ModelRAMSuitability {
        let estimatedRuntimeBytes = Double(max(0, modelBytes)) * 1.35 + 512 * 1_024 * 1_024
        let ratio = estimatedRuntimeBytes / Double(max(1, deviceMemoryBytes))
        if ratio <= 0.58 { return .goodFit }
        if ratio <= 0.85 { return .tight }
        return .notRecommended
    }
}

struct GGUFModel: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let repositoryID: String?
    let fileName: String
    let parameterCount: String
    let quantization: String
    let promptFormat: PromptFormat
    let summary: String
    let estimatedDownloadBytes: Int64

    var isCurated: Bool { repositoryID != nil }

    var downloadURL: URL? {
        guard let repositoryID else { return nil }
        return URL(string: "https://huggingface.co/\(repositoryID)/resolve/main/\(fileName)?download=true")
    }

    func ramSuitability(fileSizeBytes: Int64? = nil) -> ModelRAMSuitability {
        ModelRAMSuitability.estimate(
            modelBytes: fileSizeBytes ?? estimatedDownloadBytes,
            deviceMemoryBytes: ProcessInfo.processInfo.physicalMemory
        )
    }

    func withDisplayName(_ displayName: String) -> GGUFModel {
        GGUFModel(
            id: id,
            displayName: displayName,
            repositoryID: repositoryID,
            fileName: fileName,
            parameterCount: parameterCount,
            quantization: quantization,
            promptFormat: promptFormat,
            summary: summary,
            estimatedDownloadBytes: estimatedDownloadBytes
        )
    }

    static func imported(fileName: String, fileSizeBytes: Int64) -> GGUFModel {
        let baseName = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let upperName = baseName.uppercased()
        let quantization = upperName
            .components(separatedBy: "-")
            .first(where: { $0.first == "Q" && $0.dropFirst().first?.isNumber == true }) ?? "Unknown"

        return GGUFModel(
            id: "imported:\(fileName.lowercased())",
            displayName: baseName,
            repositoryID: nil,
            fileName: fileName,
            parameterCount: "Imported GGUF",
            quantization: quantization,
            promptFormat: upperName.contains("QWEN") ? .qwen3 : .llama3,
            summary: "Imported from Files and stored locally on this device.",
            estimatedDownloadBytes: fileSizeBytes
        )
    }

    static let catalog: [GGUFModel] = [
        GGUFModel(
            id: "qwen3-0.6b",
            displayName: "Qwen 3 0.6B",
            repositoryID: "bartowski/Qwen_Qwen3-0.6B-GGUF",
            fileName: "Qwen_Qwen3-0.6B-Q4_K_M.gguf",
            parameterCount: "0.6B parameters",
            quantization: "Q4_K_M",
            promptFormat: .qwen3,
            summary: "A compact model for quick, private on-device conversations.",
            estimatedDownloadBytes: 500 * 1_000_000
        ),
        GGUFModel(
            id: "llama-3.2-1b",
            displayName: "Llama 3.2 1B Instruct",
            repositoryID: "bartowski/Llama-3.2-1B-Instruct-GGUF",
            fileName: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
            parameterCount: "1B parameters",
            quantization: "Q4_K_M",
            promptFormat: .llama3,
            summary: "A lightweight instruction-tuned model from Meta.",
            estimatedDownloadBytes: 850 * 1_000_000
        ),
        GGUFModel(
            id: "llama-3.2-3b",
            displayName: "Llama 3.2 3B Instruct",
            repositoryID: "bartowski/Llama-3.2-3B-Instruct-GGUF",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            parameterCount: "3B parameters",
            quantization: "Q4_K_M",
            promptFormat: .llama3,
            summary: "A more capable instruction model for supported devices.",
            estimatedDownloadBytes: 2_200 * 1_000_000
        ),
        GGUFModel(
            id: "qwen3-4b",
            displayName: "Qwen 3 4B",
            repositoryID: "bartowski/Qwen_Qwen3-4B-GGUF",
            fileName: "Qwen_Qwen3-4B-Q4_K_M.gguf",
            parameterCount: "4B parameters",
            quantization: "Q4_K_M",
            promptFormat: .qwen3,
            summary: "A larger Qwen model for devices with ample memory.",
            estimatedDownloadBytes: 2_900 * 1_000_000
        )
    ]
}
