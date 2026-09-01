import Foundation
import XCTest
@testable import CodexKickoffKit

final class CodexKickoffModelTests: XCTestCase {
    @MainActor
    func testQuotaClampsUsedPercentage() {
        let now = Date(timeIntervalSince1970: 1_000)
        let high = QuotaWindow(id: "high", title: "High", usedPercent: 130, resetsAt: now, windowDurationMinutes: 300)
        let low = QuotaWindow(id: "low", title: "Low", usedPercent: -8, resetsAt: now, windowDurationMinutes: 300)

        XCTAssertEqual(high.usedPercent, 100)
        XCTAssertEqual(low.usedPercent, 0)
    }

    @MainActor
    func testCheckingNowUpdatesTimestampAndHistory() {
        let model = CodexKickoffModel.preview(referenceDate: Date(timeIntervalSince1970: 1_000))
        let checkedAt = Date(timeIntervalSince1970: 2_000)

        model.checkNow(at: checkedAt)

        XCTAssertEqual(model.lastCheckedAt, checkedAt)
        XCTAssertEqual(model.activities.first?.kind, .check)
        XCTAssertEqual(model.activities.first?.occurredAt, checkedAt)
    }

    @MainActor
    func testSendingHelloRecordsSuccess() {
        let model = CodexKickoffModel.preview(referenceDate: Date(timeIntervalSince1970: 1_000))
        let sentAt = Date(timeIntervalSince1970: 2_000)

        model.sendHello(at: sentAt)

        XCTAssertEqual(model.lastHelloAt, sentAt)
        XCTAssertEqual(model.activities.first?.kind, .hello)
    }

    @MainActor
    func testApplyingSnapshotSupportsMultipleWindows() {
        let model = CodexKickoffModel.loading()
        let checkedAt = Date(timeIntervalSince1970: 3_000)
        let windows = [
            QuotaWindow(id: "primary", title: "5-hour", usedPercent: 20, resetsAt: checkedAt, windowDurationMinutes: 300),
            QuotaWindow(id: "secondary", title: "Weekly", usedPercent: 40, resetsAt: checkedAt, windowDurationMinutes: 10_080),
        ]

        model.apply(windows: windows, checkedAt: checkedAt)

        XCTAssertEqual(model.quotaWindows, windows)
        XCTAssertEqual(model.lastCheckedAt, checkedAt)
    }
}
