import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct MarkdownTranscriptFile: Transferable {
    let contents: String

    private static var markdownContentType: UTType {
        UTType(filenameExtension: "md", conformingTo: .text) ?? .plainText
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: markdownContentType) { transcript in
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("conversation-\(UUID().uuidString).md")
            try transcript.contents.write(to: fileURL, atomically: true, encoding: .utf8)
            return SentTransferredFile(fileURL)
        }
    }
}
