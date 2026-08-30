import Foundation

@MainActor
public final class CodexKickoffController {
    private let model: CodexKickoffModel
    private let client: AppServerClient
    private let executor: HelloExecutor
    private let store: HelloStateStore
    private var state: PersistedHelloState
    private var periodicTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var started = false

    public init(
        model: CodexKickoffModel,
        client: AppServerClient = AppServerClient(),
        executor: HelloExecutor = HelloExecutor(),
        store: HelloStateStore? = nil
    ) {
        let resolvedStore = store ?? HelloStateStore()
        self.model = model
        self.client = client
        self.executor = executor
        self.store = resolvedStore
        self.state = resolvedStore.load()
    }

    /// Starts account monitoring, notification handling, and scheduled refreshes.
    ///
    /// Example: `await controller.start()`
    public func start() async {
        guard !started else { return }
        started = true
        restoreState()
        await installNotificationHandler()
        do {
            try await client.start()
            await refresh(reason: "startup")
            startPeriodicRefresh()
        } catch {
            model.recordFailure(error.localizedDescription, at: .now)
        }
    }

    /// Refreshes all account windows and processes newly detected resets.
    ///
    /// Example: `await controller.refresh(reason: "manual")`
    public func refresh(reason: String) async {
        guard !model.isRefreshing else { return }
        model.isRefreshing = true
        defer { model.isRefreshing = false }
        do {
            let response = try await client.readRateLimits()
            await apply(response: response, checkedAt: .now, reason: reason)
        } catch {
            model.recordFailure(error.localizedDescription, at: .now)
        }
    }

    /// Sends an immediate hello independently of reset detection.
    ///
    /// Example: `await controller.sendHelloManually()`
    public func sendHelloManually() async {
        await executeHello(events: [], at: .now)
    }

    /// Stops local monitoring and the child App Server process.
    ///
    /// Example: `await controller.stop()`
    public func stop() async {
        periodicTask?.cancel()
        resetTask?.cancel()
        await client.stop()
    }

    private func restoreState() {
        model.apply(windows: state.windows, checkedAt: .now)
        model.restoreLastHello(at: state.lastHelloAt)
    }

    private func installNotificationHandler() async {
        await client.onNotification { [weak self] method in
            guard method == "account/rateLimits/updated" else { return }
            Task { @MainActor [weak self] in await self?.refresh(reason: "server update") }
        }
    }

    private func apply(response: RateLimitsResponse, checkedAt: Date, reason: String) async {
        let windows = RateLimitTranslator.windows(from: response)
        let detected = ResetDetector.detect(previous: state.windows, current: windows, now: checkedAt)
        state.pendingEvents = mergePending(detected)
        state.windows = windows
        model.apply(windows: windows, checkedAt: checkedAt)
        model.checkNow(at: checkedAt)
        store.save(state)
        scheduleNextReset(from: windows)
        if reason != "hello follow-up" { await processPendingEvents(at: checkedAt) }
    }

    private func mergePending(_ detected: [ResetEvent]) -> [ResetEvent] {
        let candidates = state.pendingEvents + detected
        var seen = state.notifiedTokens
        return candidates.filter { event in
            guard seen.insert(event.token).inserted else { return false }
            return true
        }
    }

    private func processPendingEvents(at date: Date) async {
        guard !state.pendingEvents.isEmpty else { return }
        let events = state.pendingEvents
        model.recordReset(events.map(\.windowTitle), at: date)
        await executeHello(events: events, at: date)
    }

    private func executeHello(events: [ResetEvent], at date: Date) async {
        guard !model.isSendingHello else { return }
        model.isSendingHello = true
        defer { model.isSendingHello = false }
        do {
            try await executor.sendHello()
            completeHello(events: events, at: date)
            await refresh(reason: "hello follow-up")
        } catch {
            model.recordFailure(error.localizedDescription, at: date)
        }
    }

    private func completeHello(events: [ResetEvent], at date: Date) {
        state.notifiedTokens.formUnion(events.map(\.token))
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
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3_600))
                guard !Task.isCancelled else { return }
                await self?.refresh(reason: "hourly")
            }
        }
    }

    private func scheduleNextReset(from windows: [QuotaWindow]) {
        resetTask?.cancel()
        guard let nextReset = windows.compactMap(\.resetsAt).min() else { return }
        let delay = max(nextReset.timeIntervalSinceNow + 5, 1)
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.refresh(reason: "scheduled reset")
        }
    }
}
