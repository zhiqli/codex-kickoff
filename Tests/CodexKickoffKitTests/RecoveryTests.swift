import Foundation
import XCTest
@testable import CodexKickoffKit

final class RecoveryTests: XCTestCase {
    @MainActor
    func testScheduledResetDoesNotCancelItsOwnRequest() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        let deadline = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970) + 1)
        await fixture.server.setResponse(response(reset: deadline, used: 25))
        await fixture.server.setReadDelay(.milliseconds(20))
        await fixture.controller.start()
        await fixture.server.setResponse(response(reset: .now.addingTimeInterval(18_000), used: 0))
        try await eventually(timeout: .seconds(8)) { fixture.store.load().lastHelloAt != nil }
        try await eventually { !fixture.model.isRefreshing }
        XCTAssertEqual(fixture.model.monitorState, .active)
        let calls = await fixture.hello.calls
        XCTAssertEqual(calls, 1)
        await fixture.controller.stop()
    }

    @MainActor
    func testStartupFailureAutomaticallyRetries() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        await fixture.server.failStarts(1)
        await fixture.controller.start()
        XCTAssertEqual(fixture.model.monitorState, .attention)
        try await eventually { fixture.model.lastCheckedAt != nil }
        XCTAssertEqual(fixture.model.monitorState, .active)
        await fixture.controller.stop()
    }

    @MainActor
    func testWakeCatchesElapsedResetOnceAndReadsFollowUp() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        let deadline = Date.now.addingTimeInterval(0.2)
        await fixture.server.setResponse(response(reset: deadline, used: 25))
        await fixture.controller.start()
        try await Task.sleep(for: .milliseconds(250))
        await fixture.server.setResponse(response(reset: .now.addingTimeInterval(18_000), used: 0))
        await fixture.controller.recover()
        await fixture.controller.recover()
        let calls = await fixture.hello.calls
        let reads = await fixture.server.reads
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(reads, 5) // startup, wake, two verification reads, repeated wake
        XCTAssertTrue(fixture.store.load().pendingEvents.isEmpty)
        XCTAssertNotNil(fixture.store.load().lastHelloAt)
        await fixture.controller.stop()
    }

    @MainActor
    func testFailedHelloRemainsPendingUntilRetrySucceeds() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.store.save(PersistedHelloState(pendingEvents: [.init(token: "overdue", windowTitle: "5-hour")]))
        // Recreate the controller after seeding its persisted state.
        fixture.recreateController()
        await fixture.hello.fail(1)
        await fixture.controller.start()
        XCTAssertEqual(fixture.store.load().pendingEvents.count, 1)
        XCTAssertNil(fixture.store.load().lastHelloAt)
        try await eventually { fixture.store.load().lastHelloAt != nil }
        XCTAssertTrue(fixture.store.load().pendingEvents.isEmpty)
        let calls = await fixture.hello.calls
        XCTAssertEqual(calls, 2)
        await fixture.controller.stop()
    }

    @MainActor
    func testWakeDuringRefreshIsNotDropped() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        await fixture.server.setReadDelay(.milliseconds(100))
        let startup = Task { await fixture.controller.start() }
        try await eventually { fixture.model.isRefreshing }
        await fixture.controller.recover()
        await startup.value
        try await eventually { await fixture.server.reads >= 2 }
        await fixture.controller.stop()
    }

    @MainActor
    func testPeriodicWatchdogSurvivesInitialFailure() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.recreateController(retry: .seconds(30), interval: .milliseconds(30))
        await fixture.server.failStarts(1)
        await fixture.controller.start()
        try await eventually { fixture.model.lastCheckedAt != nil }
        await fixture.controller.stop()
    }

    @MainActor
    func testOverduePersistedResetCaughtOnRestart() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        let old = QuotaWindow(id: "codex:primary", title: "5-hour", usedPercent: 80,
                              resetsAt: .now.addingTimeInterval(-7_200), windowDurationMinutes: 300)
        fixture.store.save(PersistedHelloState(windows: [old]))
        fixture.recreateController()
        await fixture.controller.start()
        let calls = await fixture.hello.calls
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(fixture.store.load().notifiedTokens.contains(old.resetToken))
        await fixture.controller.stop()
    }

    @MainActor
    func testFailedFollowUpDoesNotResendSuccessfulHello() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.store.save(PersistedHelloState(pendingEvents: [.init(token: "overdue", windowTitle: "5-hour")]))
        fixture.recreateController()
        await fixture.server.failReadNumber(2)
        await fixture.controller.start()
        try await eventually { await fixture.server.reads >= 3 }
        let calls = await fixture.hello.calls
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(fixture.store.load().pendingEvents.isEmpty)
        await fixture.controller.stop()
    }

    @MainActor
    func testCompletedHelloRetriesUntilUsageIsVisible() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        fixture.store.save(PersistedHelloState(pendingEvents: [.init(token: "overdue", windowTitle: "5-hour")]))
        fixture.recreateController()
        await fixture.hello.suppressUsage(1)

        await fixture.controller.start()

        try await eventually { fixture.store.load().lastHelloAt != nil }
        let calls = await fixture.hello.calls
        XCTAssertEqual(calls, 2)
        XCTAssertTrue(fixture.store.load().pendingEvents.isEmpty)
        await fixture.controller.stop()
    }

    @MainActor
    func testStopCancelsScheduledRetry() async throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        await fixture.server.failStarts(10)
        await fixture.controller.start()
        await fixture.controller.stop()
        try await Task.sleep(for: .milliseconds(150))
        let starts = await fixture.server.starts
        XCTAssertEqual(starts, 1)
    }

    @MainActor
    func testLegacyStateLoadsAndLogRotates() throws {
        let fixture = Fixture()
        defer { fixture.cleanup() }
        let legacy = Data(#"{"windows":[],"pendingEvents":[],"notifiedTokens":[]}"#.utf8)
        let state = try JSONDecoder().decode(PersistedHelloState.self, from: legacy)
        XCTAssertNil(state.lastCheckedAt)
        let log = DiagnosticLog(directory: fixture.directory, maxBytes: 1)
        log.record("system_sleep")
        log.record("recovery_requested", detail: "reason=wake")
        let current = try String(contentsOf: fixture.directory.appendingPathComponent("monitor.log"))
        let previous = try String(contentsOf: fixture.directory.appendingPathComponent("monitor.previous.log"))
        XCTAssertTrue(current.contains("reason=wake"))
        XCTAssertTrue(previous.contains("system_sleep"))
    }

    @MainActor
    private func eventually(timeout: Duration = .seconds(3), _ predicate: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !(await predicate()) {
            if ContinuousClock.now >= deadline { XCTFail("Recovery did not complete within \(timeout)"); return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

@MainActor
private final class Fixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CodexKickoffTests-\(UUID())")
    let suiteName = "CodexKickoffTests-\(UUID())"
    let model = CodexKickoffModel.loading()
    let server: MockServer
    let hello: MockHello
    let defaults: UserDefaults
    let store: HelloStateStore
    var controller: CodexKickoffController!

    init() {
        server = MockServer()
        hello = MockHello(server: server)
        defaults = UserDefaults(suiteName: suiteName)!
        store = HelloStateStore(defaults: defaults)
        recreateController()
    }

    func recreateController(retry: Duration = .milliseconds(50), interval: Duration = .seconds(3_600)) {
        controller = CodexKickoffController(model: model, client: server, executor: hello, store: store,
                                           log: DiagnosticLog(directory: directory), retryDelays: [retry],
                                           checkInterval: interval, verificationDelay: .zero)
    }

    func cleanup() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
}

private actor MockServer: CodexServer {
    var starts = 0
    var reads = 0
    var stops = 0
    private var startFailures = 0
    private var badRead: Int?
    private var readDelay: Duration = .zero
    private var value = response(reset: .now.addingTimeInterval(18_000), used: 0)
    func failStarts(_ count: Int) { startFailures = count }
    func failReadNumber(_ number: Int) { badRead = number }
    func setResponse(_ response: RateLimitsResponse) { value = response }
    func setUsedPercent(_ usedPercent: Int) {
        let snapshot = value.rateLimits
        guard let primary = snapshot.primary else { return }
        value = RateLimitsResponse(
            rateLimits: RateLimitSnapshotPayload(
                limitId: snapshot.limitId,
                limitName: snapshot.limitName,
                primary: RateLimitWindowPayload(
                    usedPercent: usedPercent,
                    windowDurationMins: primary.windowDurationMins,
                    resetsAt: primary.resetsAt
                ),
                secondary: snapshot.secondary
            ),
            rateLimitsByLimitId: value.rateLimitsByLimitId
        )
    }
    func setReadDelay(_ delay: Duration) { readDelay = delay }
    func start() async throws {
        starts += 1
        if startFailures > 0 { startFailures -= 1; throw AppServerError.unavailable }
    }
    func stop() async { stops += 1 }
    func onNotification(_ handler: @escaping @Sendable (String) -> Void) async {}
    func readRateLimits() async throws -> RateLimitsResponse {
        reads += 1
        if reads == badRead { throw AppServerError.timedOut }
        if readDelay > .zero { try await Task.sleep(for: readDelay) }
        return value
    }
}

private actor MockHello: HelloSending {
    private let server: MockServer
    var calls = 0
    private var failures = 0
    private var hiddenUsage = 0
    init(server: MockServer) { self.server = server }
    func fail(_ count: Int) { failures = count }
    func suppressUsage(_ count: Int) { hiddenUsage = count }
    func sendHello() async throws -> HelloExecutionReceipt {
        try Task.checkCancellation()
        calls += 1
        if failures > 0 { failures -= 1; throw HelloExecutionError.timedOut }
        if hiddenUsage > 0 {
            hiddenUsage -= 1
        } else {
            await server.setUsedPercent(1)
        }
        return HelloExecutionReceipt(inputTokens: 100, outputTokens: 2)
    }
}

private func response(reset: Date, used: Int) -> RateLimitsResponse {
    RateLimitsResponse(rateLimits: .init(limitId: "codex", limitName: nil,
                                        primary: .init(usedPercent: used, windowDurationMins: 300,
                                                       resetsAt: Int64(reset.timeIntervalSince1970)), secondary: nil),
                       rateLimitsByLimitId: nil)
}
