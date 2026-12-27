import SwiftUI
import UIKit

struct MessageBubble: View {
    let message: ChatMessage
    let conversationTitle: String
    let isLastAssistant: Bool
    let isGenerating: Bool
    let isBookmarked: Bool
    let isSpeaking: Bool
    let isFindHighlighted: Bool
    let showsTimestamp: Bool
    let textSize: ChatTextSize
    let canEditUserMessage: Bool
    let canContinue: Bool
    let onRegenerate: () -> Void
    let onContinue: () -> Void
    let onEditAndResend: (UUID, String) -> Void
    let onToggleBookmark: (UUID) -> Void
    let onToggleSpeech: (UUID) -> Void
    let onBranch: (UUID) -> Void

    @State private var copyConfirmationID: UUID?
    @State private var copyFeedbackCount = 0
    @State private var isEditingUserMessage = false
    @State private var editDraft = ""
    @FocusState private var isUserMessageEditorFocused: Bool

    private var userMessageBubble: some View {
        HStack {
            Spacer(minLength: 44)
            VStack(alignment: .trailing, spacing: 8) {
                if isEditingUserMessage {
                    TextField("Edit message", text: $editDraft, axis: .vertical)
                        .font(.body)
                        .foregroundStyle(.white)
                        .tint(.white)
                        .lineLimit(1...8)
                        .textFieldStyle(.plain)
                        .submitLabel(.send)
                        .focused($isUserMessageEditorFocused)
                        .onSubmit(resendEditedUserMessage)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color.primary.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .accessibilityLabel("Edit your message")

                    HStack(spacing: 14) {
                        Button("Cancel", action: cancelEditingUserMessage)
                            .foregroundStyle(.secondary)

                        Button(action: resendEditedUserMessage) {
                            Label("Resend", systemImage: "arrow.up")
                                .font(.caption.weight(.semibold))
                        }
                        .disabled(editDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 4)
                } else {
                    Text(message.content)
                        .font(.system(size: CGFloat(textSize.messagePointSize)))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color.primary.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay {
                            if isFindHighlighted {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(Color.accentColor, lineWidth: 2)
                            }
                        }
                        .accessibilityLabel("You: \(message.content)")

                    if showsTimestamp {
                        timestampCaption
                    }

                    if canEditUserMessage {
                        Button(action: beginEditingUserMessage) {
                            Label("Edit", systemImage: "pencil")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit this message and regenerate the response")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var markdownContent: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: message.content, options: options))
            ?? AttributedString(message.content)
    }

    private var timestampText: String {
        MessageTimestampFormatter.string(for: message.createdAt)
    }

    private var timestampCaption: some View {
        Text(timestampText)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Sent at \(timestampText)")
    }

    var body: some View {
        if message.role == .user {
            userMessageBubble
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
                            .font(.system(size: CGFloat(textSize.messagePointSize)))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if showsTimestamp, !(message.content.isEmpty && isGenerating) {
                        timestampCaption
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

                            Button {
                                onToggleSpeech(message.id)
                            } label: {
                                Label(
                                    isSpeaking ? "Stop" : "Speak",
                                    systemImage: isSpeaking ? "stop.fill" : "speaker.wave.2"
                                )
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isSpeaking ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isSpeaking ? "Stop reading response aloud" : "Read response aloud")
                            .accessibilityHint(isSpeaking ? "Stops speech playback" : "Uses the system voice to read this response")

                            Button {
                                onToggleBookmark(message.id)
                            } label: {
                                Label(
                                    isBookmarked ? "Bookmarked" : "Bookmark",
                                    systemImage: isBookmarked ? "bookmark.fill" : "bookmark"
                                )
                                .font(.caption.weight(.medium))
                                .foregroundStyle(isBookmarked ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isBookmarked ? "Remove bookmark from response" : "Bookmark response")
                            .accessibilityHint("Adds or removes this reply from Bookmarked Replies")

                            Menu {
                                if isLastAssistant && !isGenerating {
                                    Button(action: onRegenerate) {
                                        Label("Regenerate", systemImage: "arrow.clockwise")
                                    }
                                    if canContinue {
                                        Button(action: onContinue) {
                                            Label("Continue", systemImage: "play")
                                        }
                                    }
                                }
                                Button {
                                    onBranch(message.id)
                                } label: {
                                    Label("Branch conversation", systemImage: "arrow.triangle.branch")
                                }
                                ShareLink(
                                    item: message.content,
                                    subject: Text(conversationTitle),
                                    preview: SharePreview(conversationTitle)
                                ) {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 30, height: 30)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("More actions for this response")
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .background {
                if isFindHighlighted {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.accentColor.opacity(0.07))
                        .padding(-8)
                }
            }
            .overlay {
                if isFindHighlighted {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5)
                        .padding(-8)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func beginEditingUserMessage() {
        editDraft = message.content
        isEditingUserMessage = true
        Task { @MainActor in
            await Task.yield()
            guard isEditingUserMessage else { return }
            isUserMessageEditorFocused = true
        }
    }

    private func cancelEditingUserMessage() {
        isEditingUserMessage = false
        editDraft = ""
        isUserMessageEditorFocused = false
    }

    private func resendEditedUserMessage() {
        let content = editDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        isEditingUserMessage = false
        editDraft = ""
        isUserMessageEditorFocused = false
        onEditAndResend(message.id, content)
    }

    private func copyResponse() {
        UIPasteboard.general.string = message.content
        copyConfirmationID = UUID()
        copyFeedbackCount += 1
    }
}
