import Foundation
import Testing
@testable import CodexKickoffKit

struct CodexMonitoringTests {
    @Test
    func translatorReturnsPrimaryAndSecondaryWindows() {
        let response = RateLimitsResponse(
            rateLimits: snapshot(primaryMinutes: 300, secondaryMinutes: 10_080),
            rateLimitsByLimitId: nil
        )

        let windows = RateLimitTranslator.windows(from: response)

        #expect(windows.map(\.title) == ["5-hour", "Weekly"])
        #expect(windows.map(\.remainingPercent) == [75, 40])
    }

    @Test
    func scheduledResetProducesOneEvent() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 90, reset: 1_900)
        let current = quota(id: "primary", used: 0, reset: 3_800)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        #expect(events == [ResetEvent(token: old.resetToken, windowTitle: "5-hour")])
    }

    @Test
    func earlyManualResetProducesOneEvent() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 50, reset: 4_000)
        let current = quota(id: "primary", used: 0, reset: 5_000)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        #expect(events.first?.token == current.resetToken)
        #expect(events.first?.windowTitle == "5-hour")
    }

    @Test
    func manualResetIsDetectedWhenResetTimestampIsUnchanged() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 50, reset: 4_000)
        let current = quota(id: "primary", used: 0, reset: 4_000)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        #expect(events.first?.token.contains(":manual:") == true)
    }

    @Test
    func ordinaryUsageIncreaseDoesNotLookLikeReset() {
        let now = Date(timeIntervalSince1970: 2_000)
        let old = quota(id: "primary", used: 20, reset: 4_000)
        let current = quota(id: "primary", used: 30, reset: 4_000)

        let events = ResetDetector.detect(previous: [old], current: [current], now: now)

        #expect(events.isEmpty)
    }

    @Test
    func helloCommandIsEphemeralAndReadOnly() {
        let arguments = HelloExecutor.commandArguments(workingDirectory: "/tmp")

        #expect(arguments.contains("--ephemeral"))
        #expect(arguments.contains("read-only"))
        #expect(!arguments.contains("--dangerously-bypass-approvals-and-sandbox"))
    }

    @MainActor
    @Test
    func stateStoreRoundTripsPendingEvents() {
        let defaults = TestDefaultsFactory.make()
        let store = HelloStateStore(defaults: defaults)
        let state = PersistedHelloState(pendingEvents: [.init(token: "token", windowTitle: "Weekly")])

        store.save(state)

        #expect(store.load() == state)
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
