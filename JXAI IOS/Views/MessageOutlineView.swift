import SwiftUI

struct MessageOutlineView: View {
    @Environment(\.dismiss) private var dismiss

    let appState: AppState
    let selectedMessageID: UUID?
    let onSelectMessage: (UUID) -> Void

    private var promptMessages: [ChatMessage] {
        appState.currentConversation?.messages.filter { $0.role == .user } ?? []
    }

    var body: some View {
        NavigationStack {
            Group {
                if promptMessages.isEmpty {
                    ContentUnavailableView(
                        "No messages yet",
                        systemImage: "text.bubble",
                        description: Text("Send a message to jump between your prompts.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(Array(promptMessages.enumerated()), id: \.element.id) { index, message in
                                promptRow(index: index, message: message)
                            }
                        } header: {
                            Text("Your messages")
                        } footer: {
                            Text("Select a prompt to scroll to it in the conversation.")
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Jump to Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func promptRow(index: Int, message: ChatMessage) -> some View {
        Button {
            dismiss()
            Task { @MainActor in
                await Task.yield()
                onSelectMessage(message.id)
            }
        } label: {
            HStack(spacing: 12) {
                Text("\(index + 1)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 20, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    Text(message.content)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(message.createdAt, format: .dateTime.hour().minute())
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 8)

                if selectedMessageID == message.id {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Message \(index + 1)")
        .accessibilityValue(message.content)
        .accessibilityAddTraits(selectedMessageID == message.id ? .isSelected : [])
    }
}
