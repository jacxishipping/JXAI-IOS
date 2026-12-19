import Foundation

struct MarkdownTranscriptParser {
    static func parse(_ markdown: String) -> (title: String, messages: [ChatMessage])? {
        let normalizedMarkdown = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalizedMarkdown.components(separatedBy: "\n")
        if lines.first?.hasPrefix("\u{FEFF}") == true {
            lines[0] = String(lines[0].dropFirst())
        }

        guard let titleLine = lines.first, titleLine.hasPrefix("# ") else { return nil }
        let title = String(titleLine.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        var messages: [ChatMessage] = []
        var currentRole: ChatMessage.Role?
        var currentContentLines: [String] = []

        func appendCurrentMessage() {
            guard let currentRole else { return }
            var contentLines = currentContentLines
            while contentLines.first?.isEmpty == true {
                contentLines.removeFirst()
            }
            while contentLines.last?.isEmpty == true {
                contentLines.removeLast()
            }
            let content = contentLines.joined(separator: "\n")
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            messages.append(ChatMessage(role: currentRole, content: content))
        }

        for line in lines.dropFirst() {
            let role: ChatMessage.Role?
            switch line {
            case "## User":
                role = .user
            case "## Assistant":
                role = .assistant
            default:
                role = nil
            }

            if let role {
                appendCurrentMessage()
                currentRole = role
                currentContentLines = []
            } else if currentRole != nil {
                currentContentLines.append(line)
            }
        }
        appendCurrentMessage()

        return (title, messages)
    }
}
