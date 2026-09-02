import Foundation

public struct PersistedHelloState: Codable, Equatable, Sendable {
    public var windows: [QuotaWindow]
    public var notifiedTokens: Set<String>
    public var pendingEvents: [ResetEvent]
    public var helloAttempts: [String: Int]?
    public var lastHelloAt: Date?
    public var lastCheckedAt: Date?

    public init(
        windows: [QuotaWindow] = [],
        notifiedTokens: Set<String> = [],
        pendingEvents: [ResetEvent] = [],
        helloAttempts: [String: Int]? = [:],
        lastHelloAt: Date? = nil,
        lastCheckedAt: Date? = nil
    ) {
        self.windows = windows
        self.notifiedTokens = notifiedTokens
        self.pendingEvents = pendingEvents
        self.helloAttempts = helloAttempts
        self.lastHelloAt = lastHelloAt
        self.lastCheckedAt = lastCheckedAt
    }
}

@MainActor
public final class HelloStateStore {
    private let defaults: UserDefaults
    private let key = "codex-kickoff-state-v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Loads the last known windows and idempotency tokens.
    ///
    /// Example: `let state = store.load()`
    public func load() -> PersistedHelloState {
        guard let data = defaults.data(forKey: key) else { return PersistedHelloState() }
        return (try? JSONDecoder().decode(PersistedHelloState.self, from: data)) ?? PersistedHelloState()
    }

    /// Persists the complete monitor state atomically through UserDefaults.
    ///
    /// Example: `store.save(state)`
    public func save(_ state: PersistedHelloState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: key)
    }
}
