import Foundation

public struct ResetEvent: Codable, Equatable, Sendable {
    public let token: String
    public let windowTitle: String

    public init(token: String, windowTitle: String) {
        self.token = token
        self.windowTitle = windowTitle
    }
}

public enum ResetDetector {
    /// Detects elapsed scheduled windows and early server-side manual resets.
    ///
    /// Example: `ResetDetector.detect(previous: old, current: new, now: Date())`
    public static func detect(
        previous: [QuotaWindow],
        current: [QuotaWindow],
        now: Date
    ) -> [ResetEvent] {
        let previousById = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        return current.compactMap { window in
            guard let oldWindow = previousById[window.id] else { return nil }
            return event(previous: oldWindow, current: window, now: now)
        }
    }

    private static func event(previous: QuotaWindow, current: QuotaWindow, now: Date) -> ResetEvent? {
        if scheduledResetOccurred(previous: previous, now: now) {
            return ResetEvent(token: previous.resetToken, windowTitle: current.title)
        }
        guard manualResetOccurred(previous: previous, current: current) else { return nil }
        let token = manualToken(previous: previous, current: current, now: now)
        return ResetEvent(token: token, windowTitle: current.title)
    }

    private static func scheduledResetOccurred(previous: QuotaWindow, now: Date) -> Bool {
        guard let resetsAt = previous.resetsAt else { return false }
        return now >= resetsAt
    }

    private static func manualResetOccurred(previous: QuotaWindow, current: QuotaWindow) -> Bool {
        previous.usedPercent > 0
            && current.usedPercent == 0
    }

    private static func manualToken(previous: QuotaWindow, current: QuotaWindow, now: Date) -> String {
        if current.resetsAt != previous.resetsAt { return current.resetToken }
        return "\(previous.id):manual:\(Int(now.timeIntervalSince1970 / 60))"
    }
}
