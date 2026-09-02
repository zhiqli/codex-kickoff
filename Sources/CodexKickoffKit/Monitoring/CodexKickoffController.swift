import Foundation

@MainActor
public final class CodexKickoffController {
    private let model: CodexKickoffModel
    private let client: any CodexServer
    private let executor: any HelloSending
    private let store: HelloStateStore
    private let log: DiagnosticLog
    private let retryDelays: [Duration]
    private let checkInterval: Duration
    private let verificationDelay: Duration
    private let maximumHelloAttempts = 6
    private var state: PersistedHelloState
    private var periodicTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var queuedRefresh: String?
    private var needsReconnect = false
    private var failures = 0
    private var started = false

    public init(
        model: CodexKickoffModel,
        client: any CodexServer = AppServerClient(),
        executor: any HelloSending = HelloExecutor(),
        store: HelloStateStore? = nil,
        log: DiagnosticLog? = nil,
        retryDelays: [Duration] = [.seconds(10), .seconds(30), .seconds(60), .seconds(300)],
        checkInterval: Duration = .seconds(3_600),
        verificationDelay: Duration = .seconds(5)
    ) {
        let resolvedStore = store ?? HelloStateStore()
        self.model = model
        self.client = client
        self.executor = executor
        self.store = resolvedStore
        self.log = log ?? DiagnosticLog()
        self.retryDelays = retryDelays.isEmpty ? [.seconds(10)] : retryDelays
        self.checkInterval = checkInterval
        self.verificationDelay = verificationDelay
        var restoredState = resolvedStore.load()
        restoredState.helloAttempts = restoredState.helloAttempts ?? [:]
        self.state = restoredState
    }

    /// Starts account monitoring, notification handling, and scheduled refreshes.
    ///
    /// Example: `await controller.start()`
    public func start() async {
        guard !started else { return }
        started = true
        log.record("monitor_started", detail: "version=0.4.5")
        restoreState()
        await installNotificationHandler()
        // Keep the watchdog alive even if the very first connection fails.
        startPeriodicRefresh()
        await refresh(reason: "startup")
    }

    /// Refreshes all account windows and processes newly detected resets.
    ///
    /// Example: `await controller.refresh(reason: "manual")`
    public func refresh(reason: String) async {
        guard started else { return }
        guard !model.isRefreshing && !model.isSendingHello else {
            // Server notifications during a refresh are redundant; wake/retry requests are not.
            if reason != "server update" { queuedRefresh = reason }
            return
        }
        queuedRefresh = nil
        retryTask?.cancel()
        retryTask = nil
        model.isRefreshing = true
        defer {
            model.isRefreshing = false
            if let queued = queuedRefresh, started {
                queuedRefresh = nil
                Task { [weak self] in await self?.refresh(reason: queued) }
            }
        }
        log.record("check_started", detail: "reason=\(reason)")
        do {
            if needsReconnect {
                needsReconnect = false
                await client.stop()
                log.record("server_reconnecting")
            }
            try await client.start()
            let response = try await client.readRateLimits()
            guard started else { return }
            apply(response: response, checkedAt: .now)
            if !state.pendingEvents.isEmpty {
                let events = state.pendingEvents
                model.recordReset(events.map(\.windowTitle), at: .now)
                if windowsAreActive(for: events, in: state.windows) {
                    completeHello(events: events, at: .now)
                    log.record("hello_already_verified", detail: "events=\(events.count)")
                } else {
                    guard await executeHello(events: events, baseline: state.windows) else { return }
                }
            }
            failures = 0
            if !state.pendingEvents.isEmpty { scheduleRetry() }
        } catch {
            guard started else { return }
            needsReconnect = true
            recordFailure(error, operation: "check")
            await client.stop()
            scheduleRetry()
        }
    }

    public func systemWillSleep() {
        log.record("system_sleep")
    }

    /// Requests are coalesced if a bounded operation is still completing.
    public func recover(reason: String = "wake") async {
        guard started else { return }
        log.record("recovery_requested", detail: "reason=\(reason)")
        needsReconnect = true
        await refresh(reason: reason)
    }

    /// Sends an immediate hello independently of reset detection.
    ///
    /// Example: `await controller.sendHelloManually()`
    public func sendHelloManually() async {
        guard started, !model.isRefreshing, !model.isSendingHello else { return }
        if await executeHello(events: state.pendingEvents, baseline: state.windows) {
            await refresh(reason: "manual hello follow-up")
        }
    }

    /// Stops local monitoring and the child App Server process.
    ///
    /// Example: `await controller.stop()`
    public func stop() async {
        started = false
        queuedRefresh = nil
        periodicTask?.cancel()
        resetTask?.cancel()
        retryTask?.cancel()
        await client.stop()
        log.record("monitor_stopped")
    }

    private func restoreState() {
        model.apply(windows: state.windows, checkedAt: .now)
        model.lastCheckedAt = state.lastCheckedAt
        model.restoreLastHello(at: state.lastHelloAt)
    }

    private func installNotificationHandler() async {
        await client.onNotification { [weak self] method in
            guard method == "account/rateLimits/updated" else { return }
            Task { @MainActor [weak self] in await self?.refresh(reason: "server update") }
        }
    }

    private func apply(response: RateLimitsResponse, checkedAt: Date) {
        let windows = RateLimitTranslator.windows(from: response)
        let detected = ResetDetector.detect(previous: state.windows, current: windows, now: checkedAt)
        state.pendingEvents = mergePending(detected)
        state.windows = windows
        state.lastCheckedAt = checkedAt
        model.apply(windows: windows, checkedAt: checkedAt)
        model.checkNow(at: checkedAt)
        store.save(state)
        scheduleNextReset(from: windows)
        log.record("check_succeeded", detail: "windows=\(windows.count) pending=\(state.pendingEvents.count)")
        if !detected.isEmpty { log.record("reset_detected", detail: "count=\(detected.count)") }
    }

    private func mergePending(_ detected: [ResetEvent]) -> [ResetEvent] {
        let candidates = state.pendingEvents + detected
        var seen = state.notifiedTokens
        return candidates.filter { event in
            guard seen.insert(event.token).inserted else { return false }
            return true
        }
    }

    private func executeHello(events: [ResetEvent], baseline: [QuotaWindow]) async -> Bool {
        guard !model.isSendingHello else { return false }
        let attempt = nextAttempt(for: events)
        guard events.isEmpty || attempt <= maximumHelloAttempts else {
            recordFailure(KickoffVerificationError.attemptsExhausted, operation: "hello")
            scheduleRetry()
            return false
        }
        model.isSendingHello = true
        defer { model.isSendingHello = false }
        if !events.isEmpty {
            for event in events { state.helloAttempts?[event.token] = attempt }
            store.save(state)
        }
        log.record("hello_started", detail: "events=\(events.count) attempt=\(attempt)")
        do {
            let receipt = try await executor.sendHello()
            log.record("hello_completed", detail: "tokens=\(receipt.totalTokens)")
            try await verifyKickoff(events: events, baseline: baseline)
            completeHello(events: events, at: .now)
            log.record("hello_succeeded", detail: "attempt=\(attempt)")
            return true
        } catch {
            recordFailure(error, operation: "hello")
            scheduleRetry()
            return false
        }
    }

    private func verifyKickoff(events: [ResetEvent], baseline: [QuotaWindow]) async throws {
        _ = try await client.readRateLimits()
        try await Task.sleep(for: verificationDelay)
        let response = try await client.readRateLimits()
        let windows = RateLimitTranslator.windows(from: response)
        guard started else { throw CancellationError() }
        apply(response: response, checkedAt: .now)
        guard kickoffIsVisible(events: events, baseline: baseline, windows: windows) else {
            throw KickoffVerificationError.notAnchored
        }
        log.record("hello_verified", detail: "windows=\(windows.count)")
    }

    private func kickoffIsVisible(
        events: [ResetEvent],
        baseline: [QuotaWindow],
        windows: [QuotaWindow]
    ) -> Bool {
        let titles = Set(events.map(\.windowTitle))
        let targets = titles.isEmpty
            ? windows.filter { $0.windowDurationMinutes == 300 }
            : windows.filter { titles.contains($0.title) }
        guard !targets.isEmpty else { return false }
        return targets.allSatisfy { window in
            let previous = baseline.first { $0.id == window.id }
            return window.usedPercent > 0 || window.usedPercent > (previous?.usedPercent ?? 0)
        }
    }

    private func windowsAreActive(for events: [ResetEvent], in windows: [QuotaWindow]) -> Bool {
        let titles = Set(events.map(\.windowTitle))
        let targets = windows.filter { titles.contains($0.title) }
        return !targets.isEmpty && targets.allSatisfy { $0.usedPercent > 0 }
    }

    private func nextAttempt(for events: [ResetEvent]) -> Int {
        let attempts = state.helloAttempts ?? [:]
        return (events.compactMap { attempts[$0.token] }.max() ?? 0) + 1
    }

    private func recordFailure(_ error: Error, operation: String) {
        model.recordFailure(error.localizedDescription, at: .now)
        // Do not put arbitrary server error text (which can contain private data) in logs.
        let cause: String
        switch error {
        case AppServerError.timedOut, HelloExecutionError.timedOut: cause = "timeout"
        case AppServerError.stopped: cause = "disconnected"
        case AppServerError.unavailable: cause = "binary_unavailable"
        case let AppServerError.rpc(code, _): cause = "rpc_\(code)"
        case let HelloExecutionError.failed(status): cause = "exit_\(status)"
        case HelloExecutionError.invalidResponse: cause = "invalid_response"
        case HelloExecutionError.incomplete: cause = "incomplete"
        case HelloExecutionError.noUsage: cause = "no_usage"
        case KickoffVerificationError.notAnchored: cause = "not_anchored"
        case KickoffVerificationError.attemptsExhausted: cause = "attempts_exhausted"
        default: cause = "\(type(of: error))"
        }
        log.record("\(operation)_failed", detail: "cause=\(cause)")
    }

    private func scheduleRetry() {
        guard started else { return }
        retryTask?.cancel()
        let delay = retryDelays[min(failures, retryDelays.count - 1)]
        failures += 1
        log.record("retry_scheduled", detail: "delay=\(delay)")
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, self.started else { return }
            self.retryTask = nil
            await self.refresh(reason: "retry")
        }
    }

    private func completeHello(events: [ResetEvent], at date: Date) {
        state.notifiedTokens.formUnion(events.map(\.token))
        for event in events { state.helloAttempts?.removeValue(forKey: event.token) }
        state.pendingEvents.removeAll { event in events.contains(where: { $0.token == event.token }) }
        state.lastHelloAt = date
        pruneNotifiedTokens()
        store.save(state)
        model.sendHello(at: date)
    }

    private func pruneNotifiedTokens() {
        guard state.notifiedTokens.count > 40 else { return }
        state.notifiedTokens = Set(state.notifiedTokens.sorted().suffix(40))
    }

    private func startPeriodicRefresh() {
        periodicTask?.cancel()
        periodicTask = Task { [weak self, checkInterval] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: checkInterval) } catch { return }
                guard !Task.isCancelled else { return }
                await self?.refresh(reason: "hourly")
            }
        }
    }

    private func scheduleNextReset(from windows: [QuotaWindow]) {
        resetTask?.cancel()
        let deadlines = windows.compactMap(\.resetsAt)
        guard !deadlines.isEmpty else { return }
        let now = Date.now
        // Old server timestamps must not cause a one-second polling loop.
        let nextReset = deadlines.filter { $0 > now }.min()
        let futureDelay = nextReset.map { max($0.timeIntervalSince(now) + 5, 1) } ?? 300
        let delay = deadlines.contains(where: { $0 <= now }) ? min(futureDelay, 300) : futureDelay
        resetTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled else { return }
            guard let self, self.started else { return }
            // The refresh will reschedule; do not cancel the task currently doing I/O.
            self.resetTask = nil
            await self.refresh(reason: "scheduled reset")
        }
    }
}

private enum KickoffVerificationError: Error, LocalizedError {
    case notAnchored
    case attemptsExhausted

    var errorDescription: String? {
        switch self {
        case .notAnchored:
            "Codex completed, but usage is still below the visible quota threshold; retrying automatically"
        case .attemptsExhausted:
            "The quota window is still inactive after six attempts; waiting for visible account usage"
        }
    }
}
