import SwiftUI
import UIKit

struct MessageBubble: View {
    let message: ChatMessage
    let isLastAssistant: Bool
    let isGenerating: Bool
    let onRegenerate: () -> Void

    @State private var copyConfirmationID: UUID?
    @State private var copyFeedbackCount = 0

    private var markdownContent: AttributedString {
        (try? AttributedString(markdown: message.content)) ?? AttributedString(message.content)
    }

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 44)
                Text(message.content)
                    .font(.body)
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.primary.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You: \(message.content)")
        } else {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "cpu")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    if message.content.isEmpty && isGenerating {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Generating locally")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        Text(markdownContent)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !message.content.isEmpty {
                        HStack(spacing: 16) {
                            Button(action: copyResponse) {
                                Label(
                                    copyConfirmationID == nil ? "Copy" : "Copied",
                                    systemImage: copyConfirmationID == nil ? "doc.on.doc" : "checkmark"
                                )
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(copyConfirmationID == nil ? "Copy response" : "Response copied")
                            .accessibilityHint("Copies the response's Markdown source to the clipboard")
                            .sensoryFeedback(.success, trigger: copyFeedbackCount)
                            .task(id: copyConfirmationID) {
                                guard let confirmationID = copyConfirmationID else { return }
                                try? await Task.sleep(for: .seconds(1.5))
                                guard !Task.isCancelled, copyConfirmationID == confirmationID else { return }
                                copyConfirmationID = nil
                            }

                            if isLastAssistant && !isGenerating {
                                Button(action: onRegenerate) {
                                    Label("Regenerate", systemImage: "arrow.clockwise")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Generate another response to the last message")
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func copyResponse() {
        UIPasteboard.general.string = message.content
        copyConfirmationID = UUID()
        copyFeedbackCount += 1
    }
}
