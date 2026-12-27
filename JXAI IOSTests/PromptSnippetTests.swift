import Foundation
import Testing
@testable import JXAI_IOS

struct PromptSnippetTests {
    @Test func insertsAfterSpaceWhenComposerHasText() {
        #expect(PromptDraftComposer.inserting("Hello", into: "") == "Hello")
        #expect(PromptDraftComposer.inserting("Hello", into: "Draft") == "Draft Hello")
        #expect(PromptDraftComposer.inserting("Hello", into: "Draft\n") == "Draft\nHello")
        #expect(PromptDraftComposer.inserting("Hello", into: "Draft ") == "Draft Hello")
    }

    @Test func snippetsRoundTripThroughCodable() throws {
        let snippets = [
            PromptSnippet(name: "Summarize", prompt: "Summarize the key points."),
            PromptSnippet(name: "Translate", prompt: "Translate this into French.")
        ]
        let data = try JSONEncoder().encode(snippets)
        let decoded = try JSONDecoder().decode([PromptSnippet].self, from: data)
        #expect(decoded == snippets)
    }
}
