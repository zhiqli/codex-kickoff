import Foundation

public enum MonitorState: String, Sendable {
    case active
    case attention

    public var label: String {
        switch self {
        case .active: "Monitoring"
        case .attention: "Needs attention"
        }
    }
}

public struct QuotaWindow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public var usedPercent: Int
    public var resetsAt: Date?
    public let windowDurationMinutes: Int?

    public init(
        id: String,
        title: String,
        usedPercent: Int,
        resetsAt: Date?,
        windowDurationMinutes: Int?
    ) {
        self.id = id
        self.title = title
        self.usedPercent = min(max(usedPercent, 0), 100)
        self.resetsAt = resetsAt
        self.windowDurationMinutes = windowDurationMinutes
    }

    public var remainingPercent: Int {
        100 - usedPercent
    }

    public var resetToken: String {
        let resetEpoch = resetsAt.map { Int($0.timeIntervalSince1970) } ?? 0
        return "\(id):\(resetEpoch)"
    }
}
