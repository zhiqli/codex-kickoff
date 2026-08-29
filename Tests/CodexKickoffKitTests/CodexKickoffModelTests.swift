import Foundation
import Testing
@testable import CodexKickoffKit

@MainActor
struct CodexKickoffModelTests {
    @Test
    func quotaClampsUsedPercentage() {
        let now = Date(timeIntervalSince1970: 1_000)
        let high = QuotaWindow(id: "high", title: "High", usedPercent: 130, resetsAt: now, windowDurationMinutes: 300)
        let low = QuotaWindow(id: "low", title: "Low", usedPercent: -8, resetsAt: now, windowDurationMinutes: 300)

        #expect(high.usedPercent == 100)
        #expect(low.usedPercent == 0)
    }

    @Test
    func checkingNowUpdatesTimestampAndHistory() {
        let model = CodexKickoffModel.preview(referenceDate: Date(timeIntervalSince1970: 1_000))
        let checkedAt = Date(timeIntervalSince1970: 2_000)

        model.checkNow(at: checkedAt)

        #expect(model.lastCheckedAt == checkedAt)
        #expect(model.activities.first?.kind == .check)
        #expect(model.activities.first?.occurredAt == checkedAt)
    }

    @Test
    func sendingHelloRecordsSuccess() {
        let model = CodexKickoffModel.preview(referenceDate: Date(timeIntervalSince1970: 1_000))
        let sentAt = Date(timeIntervalSince1970: 2_000)

        model.sendHello(at: sentAt)

        #expect(model.lastHelloAt == sentAt)
        #expect(model.activities.first?.kind == .hello)
    }

    @Test
    func applyingSnapshotSupportsMultipleWindows() {
        let model = CodexKickoffModel.loading()
        let checkedAt = Date(timeIntervalSince1970: 3_000)
        let windows = [
            QuotaWindow(id: "primary", title: "5-hour", usedPercent: 20, resetsAt: checkedAt, windowDurationMinutes: 300),
            QuotaWindow(id: "secondary", title: "Weekly", usedPercent: 40, resetsAt: checkedAt, windowDurationMinutes: 10_080),
        ]

        model.apply(windows: windows, checkedAt: checkedAt)

        #expect(model.quotaWindows == windows)
        #expect(model.lastCheckedAt == checkedAt)
    }
}
