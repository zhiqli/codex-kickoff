import Foundation

public struct ActivityEvent: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case check
        case hello
        case reset
        case warning
    }

    public let id: UUID
    public let kind: Kind
    public let title: String
    public let detail: String
    public let occurredAt: Date

    public init(
        id: UUID = UUID(),
        kind: Kind,
        title: String,
        detail: String,
        occurredAt: Date
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.occurredAt = occurredAt
    }
}
