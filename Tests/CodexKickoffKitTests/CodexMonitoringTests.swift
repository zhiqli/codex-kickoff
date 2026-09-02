import Foundation
import XCTest
@testable import CodexKickoffKit

final class CodexMonitoringTests: XCTestCase {
    func testTranslatorReturnsPrimaryAndSecondaryWindows() {
        let response = RateLimitsResponse(
            rateLimits: snapshot(primaryMinutes: 300, secondaryMinutes: 10_080),
            rateLimitsByLimitId: nil
        )

        let windows = RateLimitTranslator.windows(from: response)

        XCTAssertEqual(windows.map(\.title), ["5-hour", "Weekly"])
        XCTAssertEqual(windows.map(\.remainingPercent), [75, 40])
    }

    func testScheduledResetProducesOneEvent() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 90, reset: 1_900)
        let current = quota(id: "primary", used: 0, reset: 3_800)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        XCTAssertEqual(events, [ResetEvent(token: old.resetToken, windowTitle: "5-hour")])
    }

    func testEarlyManualResetProducesOneEvent() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 50, reset: 4_000)
        let current = quota(id: "primary", used: 0, reset: 5_000)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        XCTAssertEqual(events.first?.token, current.resetToken)
        XCTAssertEqual(events.first?.windowTitle, "5-hour")
    }

    func testManualResetIsDetectedWhenResetTimestampIsUnchanged() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 50, reset: 4_000)
        let current = quota(id: "primary", used: 0, reset: 4_000)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        XCTAssertEqual(events.first?.token.contains(":manual:"), true)
    }

    func testOrdinaryUsageIncreaseDoesNotLookLikeReset() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 20, reset: 4_000)
        let current = quota(id: "primary", used: 30, reset: 4_000)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        XCTAssertTrue(events.isEmpty)
    }

    func testHelloCommandIsEphemeralAndReadOnly() {
        let arguments = HelloExecutor.commandArguments(workingDirectory: "/tmp")

        XCTAssertTrue(arguments.contains("--ephemeral"))
        XCTAssertTrue(arguments.contains("--json"))
        XCTAssertTrue(arguments.contains("read-only"))
        XCTAssertEqual(arguments[arguments.firstIndex(of: "--model")! + 1], "gpt-5.6-sol")
        XCTAssertFalse(arguments.contains("--dangerously-bypass-approvals-and-sandbox"))
    }

    func testHelloReceiptRequiresCompletedTurnWithUsage() throws {
        let output = """
        {"type":"thread.started","thread_id":"thread-1"}
        {"type":"turn.started"}
        {"type":"turn.completed","usage":{"input_tokens":120,"cached_input_tokens":30,"output_tokens":4,"reasoning_output_tokens":2}}
        """

        let receipt = try HelloExecutor.parseReceipt(from: Data(output.utf8))

        XCTAssertEqual(receipt.threadID, "thread-1")
        XCTAssertEqual(receipt.totalTokens, 126)
        XCTAssertEqual(receipt.cachedInputTokens, 30)
    }

    func testHelloReceiptRejectsExitWithoutCompletedUsage() {
        let output = Data(#"{"type":"turn.completed","usage":{"input_tokens":0,"output_tokens":0}}"#.utf8)
        XCTAssertThrowsError(try HelloExecutor.parseReceipt(from: output)) { error in
            guard case HelloExecutionError.noUsage = error else {
                return XCTFail("Expected noUsage, got \(error)")
            }
        }
    }

    func testHelloEnvironmentRemovesInheritedAutomationRestrictions() {
        let environment = HelloExecutor.cleanEnvironment([
            "HOME": "/Users/test", "CODEX_HOME": "/Users/test/.codex",
            "CODEX_SANDBOX_NETWORK_DISABLED": "1", "OPENAI_API_KEY": "secret",
        ])

        XCTAssertEqual(environment["HOME"], "/Users/test")
        XCTAssertEqual(environment["CODEX_HOME"], "/Users/test/.codex")
        XCTAssertNil(environment["CODEX_SANDBOX_NETWORK_DISABLED"])
        XCTAssertNil(environment["OPENAI_API_KEY"])
    }

    @MainActor
    func testStateStoreRoundTripsPendingEvents() {
        let defaults = TestDefaultsFactory.make()
        let store = HelloStateStore(defaults: defaults)
        let state = PersistedHelloState(pendingEvents: [.init(token: "token", windowTitle: "Weekly")])

        store.save(state)

        XCTAssertEqual(store.load(), state)
    }

    private func snapshot(primaryMinutes: Int, secondaryMinutes: Int) -> RateLimitSnapshotPayload {
        RateLimitSnapshotPayload(
            limitId: "codex",
            limitName: nil,
            primary: .init(usedPercent: 25, windowDurationMins: primaryMinutes, resetsAt: 4_000),
            secondary: .init(usedPercent: 60, windowDurationMins: secondaryMinutes, resetsAt: 8_000)
        )
    }

    private func quota(id: String, used: Int, reset: TimeInterval) -> QuotaWindow {
        QuotaWindow(
            id: id,
            title: "5-hour",
            usedPercent: used,
            resetsAt: Date(timeIntervalSince1970: reset),
            windowDurationMinutes: 300
        )
    }
}

private enum TestDefaultsFactory {
    static func make() -> UserDefaults {
        let suiteName = "CodexKickoffTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: suiteName)!
    }
}
