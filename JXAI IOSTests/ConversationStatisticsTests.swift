import Foundation
import Testing
@testable import JXAI_IOS

struct ConversationStatisticsTests {
    @Test func summarizesMessagesCharactersAndWordsWithoutChangingConversation() throws {
        let earlier = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        let updated = Date(timeIntervalSince1970: 3_000)
        let conversation = ChatConversation(
            title: "Notes",
            messages: [
                ChatMessage(role: .user, content: "How do I free space?", createdAt: earlier),
                ChatMessage(role: .assistant, content: "Delete an unused model.", createdAt: later),
                ChatMessage(role: .assistant, content: "   \n ", createdAt: later)
            ],
            updatedAt: updated
        )

        let statistics = ConversationStatistics(conversation: conversation)

        let expectedCharacters = "How do I free space?".count
            + "Delete an unused model.".count
            + "   \n ".count
        #expect(statistics.userMessageCount == 1)
        #expect(statistics.assistantMessageCount == 2)
        #expect(statistics.characterCount == expectedCharacters)
        #expect(statistics.wordCount == 9)
        #expect(statistics.approximateTokenCount == (expectedCharacters + 3) / 4)
        #expect(conversation.createdAt == earlier)
        #expect(conversation.updatedAt == updated)
        #expect(conversation.messages.count == 3)
    }

    @Test func emptyConversationUsesUpdatedDateAsCreation() {
        let updated = Date(timeIntervalSince1970: 5_000)
        let conversation = ChatConversation(title: "Blank", updatedAt: updated)
        let statistics = ConversationStatistics(conversation: conversation)

        #expect(statistics.userMessageCount == 0)
        #expect(statistics.assistantMessageCount == 0)
        #expect(statistics.characterCount == 0)
        #expect(statistics.wordCount == 0)
        #expect(statistics.approximateTokenCount == 0)
        #expect(conversation.createdAt == updated)
    }
}
