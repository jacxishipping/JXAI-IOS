import Foundation
import PDFKit
import Testing
@testable import JXAI_IOS

struct PDFTranscriptTests {
    @Test func exportsTitleAndLabeledMessages() throws {
        let messages = [
            ChatMessage(role: .user, content: "How do I free space?"),
            ChatMessage(role: .assistant, content: "Delete an unused model."),
            ChatMessage(role: .assistant, content: "   \n  "),
            ChatMessage(role: .assistant, content: "Then reopen the library.")
        ]

        let data = PDFTranscriptRenderer.makePDF(title: "Offline notes", messages: messages)
        #expect(data.starts(with: Data("%PDF".utf8)))

        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == 1)
        let text = flattened(pdfText(document))
        #expect(text.contains("Offline notes"))
        #expect(occurrences(of: "USER", in: text) == 1)
        #expect(occurrences(of: "ASSISTANT", in: text) == 2)
        #expect(text.contains("How do I free space?"))
        #expect(text.contains("Delete an unused model."))
        #expect(text.contains("Then reopen the library."))
        #expect(text.contains("Page 1 of 1"))
    }

    @Test func flowsLongRepliesAcrossPages() throws {
        let sentence = "Private inference keeps every reply on this device. "
        let longReply = "STARTMARK " + String(repeating: sentence, count: 260) + "ENDMARK"
        let messages = [
            ChatMessage(role: .user, content: "Tell me more"),
            ChatMessage(role: .assistant, content: longReply)
        ]

        let data = PDFTranscriptRenderer.makePDF(title: "Long answer", messages: messages)
        let document = try #require(PDFDocument(data: data))

        #expect(document.pageCount > 1)
        let text = flattened(allText(document))
        #expect(text.contains("STARTMARK"))
        #expect(text.contains("ENDMARK"))
        #expect(text.contains("Private inference keeps every reply on this device."))
        #expect(occurrences(of: "USER", in: text) == 1)
        #expect(occurrences(of: "ASSISTANT", in: text) == 1)
        for pageIndex in 0..<document.pageCount {
            let pageText = flattened(pdfText(document, page: pageIndex))
            #expect(pageText.contains("Page \(pageIndex + 1) of \(document.pageCount)"))
        }
    }

    @Test func exportsTitleOnlyWhenEveryMessageIsEmpty() throws {
        let data = PDFTranscriptRenderer.makePDF(
            title: "Empty chat",
            messages: [ChatMessage(role: .assistant, content: "")]
        )
        let document = try #require(PDFDocument(data: data))

        #expect(document.pageCount == 1)
        let text = flattened(pdfText(document))
        #expect(text.contains("Empty chat"))
        #expect(!text.contains("ASSISTANT"))
        #expect(!text.contains("USER"))
    }

    private func pdfText(_ document: PDFDocument, page: Int = 0) -> String {
        document.page(at: page)?.string ?? ""
    }

    private func allText(_ document: PDFDocument) -> String {
        (0..<document.pageCount).map { pdfText(document, page: $0) }.joined(separator: "\n")
    }

    private func flattened(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }
}
