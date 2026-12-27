import Foundation

struct ConversationStatistics: Equatable, Sendable {
    let userMessageCount: Int
    let assistantMessageCount: Int
    let characterCount: Int
    let wordCount: Int

    var approximateTokenCount: Int {
        (characterCount + 3) / 4
    }

    init(conversation: ChatConversation) {
        var userCount = 0
        var assistantCount = 0
        var characters = 0
        var words = 0
        for message in conversation.messages {
            if message.role == .user {
                userCount += 1
            } else {
                assistantCount += 1
            }
            characters += message.content.count
            words += message.content.split(whereSeparator: \.isWhitespace).count
        }
        userMessageCount = userCount
        assistantMessageCount = assistantCount
        characterCount = characters
        wordCount = words
    }
}
