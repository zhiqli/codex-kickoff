import Foundation
import Observation

@MainActor
@Observable
public final class CodexKickoffModel {
    public var quotaWindows: [QuotaWindow]
    public var lastCheckedAt: Date?
    public var monitorState: MonitorState
    public var isRefreshing: Bool
    public var isSendingHello: Bool
    public private(set) var lastHelloAt: Date?
    public private(set) var activities: [ActivityEvent]

    public init(
        quotaWindows: [QuotaWindow],
        lastCheckedAt: Date?,
        monitorState: MonitorState,
        isRefreshing: Bool = false,
        isSendingHello: Bool = false,
        lastHelloAt: Date?,
        activities: [ActivityEvent]
    ) {
        self.quotaWindows = quotaWindows
        self.lastCheckedAt = lastCheckedAt
        self.monitorState = monitorState
        self.isRefreshing = isRefreshing
        self.isSendingHello = isSendingHello
        self.lastHelloAt = lastHelloAt
        self.activities = activities
    }

    /// Records a manual quota refresh in the visible activity history.
    ///
    /// Example: `model.checkNow(at: Date())`
    public func checkNow(at date: Date) {
        lastCheckedAt = date
        prepend(.init(
            kind: .check,
            title: "Quota checked",
            detail: quotaSummary,
            occurredAt: date
        ))
    }

    /// Records a manual hello trigger without calling a real Codex process.
    ///
    /// Example: `model.sendHello(at: Date())`
    public func sendHello(at date: Date) {
        lastHelloAt = date
        prepend(.init(
            kind: .hello,
            title: "hello sent",
            detail: "New window started successfully",
            occurredAt: date
        ))
    }

    /// Restores the last successful trigger timestamp from persistent state.
    ///
    /// Example: `model.restoreLastHello(at: savedDate)`
    public func restoreLastHello(at date: Date?) {
        lastHelloAt = date
    }

    /// Replaces visible windows with the latest account snapshot.
    ///
    /// Example: `model.apply(windows: windows, checkedAt: Date())`
    public func apply(windows: [QuotaWindow], checkedAt: Date) {
        quotaWindows = windows
        lastCheckedAt = checkedAt
        monitorState = .active
    }

    /// Adds a reset event to the visible activity list.
    ///
    /// Example: `model.recordReset(["5-hour"], at: Date())`
    public func recordReset(_ titles: [String], at date: Date) {
        prepend(.init(
            kind: .reset,
            title: "Reset detected",
            detail: titles.joined(separator: " + "),
            occurredAt: date
        ))
    }

    /// Moves the UI into an actionable error state.
    ///
    /// Example: `model.recordFailure("Codex unavailable", at: Date())`
    public func recordFailure(_ message: String, at date: Date) {
        monitorState = .attention
        prepend(.init(kind: .warning, title: "Check failed", detail: message, occurredAt: date))
    }

    private var quotaSummary: String {
        quotaWindows
            .map { "\($0.title) \($0.remainingPercent)%" }
            .joined(separator: " · ")
    }

    private func prepend(_ event: ActivityEvent) {
        activities.insert(event, at: 0)
        activities = Array(activities.prefix(5))
    }
}

public extension CodexKickoffModel {
    /// Creates deterministic sample content for previews and UI development.
    ///
    /// Example: `let model = CodexKickoffModel.preview(referenceDate: Date())`
    static func preview(referenceDate: Date) -> CodexKickoffModel {
        let shortWindow = QuotaWindow(
            id: "codex:primary",
            title: "5-hour",
            usedPercent: 27,
            resetsAt: referenceDate.addingTimeInterval(11_940),
            windowDurationMinutes: 300
        )
        let weeklyWindow = QuotaWindow(
            id: "codex:secondary",
            title: "Weekly",
            usedPercent: 62,
            resetsAt: referenceDate.addingTimeInterval(259_200),
            windowDurationMinutes: 10_080
        )
        return CodexKickoffModel(
            quotaWindows: [shortWindow, weeklyWindow],
            lastCheckedAt: referenceDate.addingTimeInterval(-84),
            monitorState: .active,
            lastHelloAt: referenceDate.addingTimeInterval(-18_240),
            activities: previewActivities(referenceDate: referenceDate)
        )
    }

    /// Creates the initial state shown before the first account response.
    ///
    /// Example: `let model = CodexKickoffModel.loading()`
    static func loading() -> CodexKickoffModel {
        CodexKickoffModel(
            quotaWindows: [],
            lastCheckedAt: nil,
            monitorState: .active,
            lastHelloAt: nil,
            activities: []
        )
    }

    private static func previewActivities(referenceDate: Date) -> [ActivityEvent] {
        [
            .init(kind: .check, title: "Quota checked", detail: "73% remaining", occurredAt: referenceDate.addingTimeInterval(-84)),
            .init(kind: .hello, title: "hello sent", detail: "New window started successfully", occurredAt: referenceDate.addingTimeInterval(-18_240)),
            .init(kind: .reset, title: "Reset detected", detail: "Next reset time saved", occurredAt: referenceDate.addingTimeInterval(-18_246)),
        ]
    }
}
