import Foundation

struct BookmarkedReply: Identifiable, Sendable {
    let id: UUID
    let conversationID: UUID
    let conversationTitle: String
    let content: String
}
