import SwiftUI

struct ModelDetailView: View {
    let model: GGUFModel
    let appState: AppState

    @Environment(\.dismiss) private var dismiss

    private var isDownloaded: Bool {
        appState.downloads.isDownloaded(model)
    }

    private var localFileSize: Int64? {
        appState.downloads.fileSizeBytes(for: model)
    }

    private var modelFileSize: Int64 {
        localFileSize ?? model.estimatedDownloadBytes
    }

    private var suitability: ModelRAMSuitability {
        model.ramSuitability(fileSizeBytes: modelFileSize)
    }

    private var suitabilityColor: Color {
        switch suitability {
        case .goodFit: .green
        case .tight: .orange
        case .notRecommended: .red
        }
    }

    private var estimatedRuntimeMemory: String {
        let estimate = Int64(Double(modelFileSize) * 1.35 + 512 * 1_024 * 1_024)
        return ByteCountFormatter.string(fromByteCount: estimate, countStyle: .memory)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    modelHeader

                    VStack(spacing: 0) {
                        detailRow("Status", value: statusText, symbol: isDownloaded ? "checkmark.circle.fill" : "icloud.and.arrow.down")
                        Divider().padding(.leading, 44)
                        detailRow("File size", value: fileSizeText, symbol: "doc")
                        Divider().padding(.leading, 44)
                        detailRow("Quantization", value: model.quantization, symbol: "square.stack.3d.up")
                        Divider().padding(.leading, 44)
                        detailRow("Model", value: model.parameterCount, symbol: "cpu")
                        Divider().padding(.leading, 44)
                        detailRow("Estimated runtime RAM", value: estimatedRuntimeMemory, symbol: "memorychip")
                    }
                    .padding(.horizontal, 14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    VStack(alignment: .leading, spacing: 9) {
                        Text("LOCAL STORAGE")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Text(isDownloaded
                             ? "Application Support/Models/\(model.fileName)"
                             : "Downloaded models are saved to Application Support/Models.")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if let repositoryID = model.repositoryID {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("SOURCE")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)
                            Text("Hugging Face · \(repositoryID)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    } else {
                        Text("Imported from Files. The original stays in its source location; this copy is stored in the app’s local Models folder.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Model details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.medium)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var modelHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "memorychip")
                    .foregroundStyle(.primary)
                Text(suitability.rawValue.uppercased())
                    .tracking(0.8)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(suitabilityColor)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(suitabilityColor.opacity(0.1), in: Capsule())

            Text(model.displayName)
                .font(.system(size: 27, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Text(model.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("RAM suitability is an estimate based on this device’s physical memory, the GGUF file size, and a small context-cache allowance.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusText: String {
        if appState.isDefaultModel(model) {
            return appState.activeModel?.id == model.id ? "Default · In use" : "Default for new chats"
        }
        if appState.activeModel?.id == model.id { return "In use" }
        if isDownloaded { return "On this device" }
        return "Available to download"
    }

    private var fileSizeText: String {
        let size = ByteCountFormatter.string(fromByteCount: modelFileSize, countStyle: .file)
        return isDownloaded ? size : "About \(size)"
    }

    private func detailRow(_ title: String, value: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 13)
    }
}
