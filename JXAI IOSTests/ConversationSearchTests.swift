import Foundation
import Testing
@testable import JXAI_IOS

struct ConversationSearchTests {
    @Test func findsMatchesAcrossUserAndAssistantMessages() {
        let userMessage = ChatMessage(role: .user, content: "Tell me about Swift concurrency")
        let assistantMessage = ChatMessage(role: .assistant, content: "Swift concurrency uses tasks and actors.")
        let matches = ConversationSearch.matches(
            in: [userMessage, assistantMessage],
            query: "swift"
        )

        #expect(matches.count == 2)
        #expect(matches[0].messageID == userMessage.id)
        #expect(matches[1].messageID == assistantMessage.id)
        #expect(matches[1].matchedText == "Swift")
    }

    @Test func countsEveryOccurrenceInsideOneMessage() {
        let message = ChatMessage(role: .assistant, content: "cache, cache, and cache")
        let matches = ConversationSearch.matches(in: [message], query: "cache")

        #expect(matches.count == 3)
        #expect(matches.map(\.id) == [0, 1, 2])
    }

    @Test func ignoresBlankQueriesAndMissingText() {
        let message = ChatMessage(role: .user, content: "Hello")

        #expect(ConversationSearch.matches(in: [message], query: "   ").isEmpty)
        #expect(ConversationSearch.matches(in: [message], query: "goodbye").isEmpty)
        #expect(ConversationSearch.matches(in: [], query: "hello").isEmpty)
    }
}

struct MarkdownTranscriptParserTests {
    @Test func parsesTranscriptsExportedByTheApp() {
        let markdown = """
        # Offline notes

        ## User

        How do I free space?

        ## Assistant

        Delete an unused model.

        Second line.
        """
        let parsed = MarkdownTranscriptParser.parse(markdown)

        #expect(parsed?.title == "Offline notes")
        #expect(parsed?.messages.count == 2)
        #expect(parsed?.messages[0].role == .user)
        #expect(parsed?.messages[0].content == "How do I free space?")
        #expect(parsed?.messages[1].role == .assistant)
        #expect(parsed?.messages[1].content == "Delete an unused model.\n\nSecond line.")
    }

    @Test func normalizesWindowsLineEndings() {
        let markdown = "# Title\r\n\r\n## User\r\n\r\nHi\r\n"
        let parsed = MarkdownTranscriptParser.parse(markdown)

        #expect(parsed?.title == "Title")
        #expect(parsed?.messages.count == 1)
        #expect(parsed?.messages[0].content == "Hi")
    }

    @Test func rejectsMarkdownWithoutATitle() {
        #expect(MarkdownTranscriptParser.parse("## User\n\nHi") == nil)
    }
}

struct InferenceSettingsDecodingTests {
    @Test func fillsDefaultsForMissingKeys() throws {
        let legacyJSON = Data(#"{"contextLength":2048,"temperature":0.3}"#.utf8)
        let settings = try JSONDecoder().decode(InferenceSettings.self, from: legacyJSON)

        #expect(settings.contextLength == 2048)
        #expect(settings.temperature == 0.3)
        #expect(settings.topP == 0.9)
        #expect(settings.maxTokens == 512)
        #expect(settings.flashAttentionEnabled)
        #expect(settings.speechRate == 0.5)
        #expect(settings.speechVoiceIdentifier == nil)
    }

    @Test func roundTripsSpeechSettings() throws {
        var settings = InferenceSettings()
        settings.speechRate = 0.35
        settings.speechVoiceIdentifier = "com.apple.voice.premium.en-US.Ava"

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(InferenceSettings.self, from: data)

        #expect(decoded == settings)
    }
}
