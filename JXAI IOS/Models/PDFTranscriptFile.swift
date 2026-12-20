import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct PDFTranscriptFile: Transferable {
    let title: String
    let messages: [ChatMessage]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { transcript in
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("conversation-\(UUID().uuidString).pdf")
            let data = PDFTranscriptRenderer.makePDF(
                title: transcript.title,
                messages: transcript.messages
            )
            try data.write(to: fileURL, options: .atomic)
            return SentTransferredFile(fileURL)
        }
    }
}
