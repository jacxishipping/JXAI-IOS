import Foundation

struct ConversationMatch: Identifiable, Equatable, Sendable {
    let id: Int
    let messageID: UUID
    let messageIndex: Int
    let matchedText: String
}

enum ConversationSearch {
    static func matches(in messages: [ChatMessage], query: String) -> [ConversationMatch] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return [] }

        var results: [ConversationMatch] = []
        for (messageIndex, message) in messages.enumerated() {
            let content = message.content
            var searchStart = content.startIndex
            while searchStart < content.endIndex,
                  let range = content.range(
                      of: trimmedQuery,
                      options: [.caseInsensitive, .diacriticInsensitive],
                      range: searchStart..<content.endIndex,
                      locale: .current
                  ) {
                results.append(
                    ConversationMatch(
                        id: results.count,
                        messageID: message.id,
                        messageIndex: messageIndex,
                        matchedText: String(content[range])
                    )
                )
                guard range.upperBound > searchStart else { break }
                searchStart = range.upperBound
            }
        }
        return results
    }
}
