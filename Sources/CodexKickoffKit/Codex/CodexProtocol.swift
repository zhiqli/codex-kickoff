import Foundation

public struct RateLimitsResponse: Codable, Sendable {
    public let rateLimits: RateLimitSnapshotPayload
    public let rateLimitsByLimitId: [String: RateLimitSnapshotPayload]?
}

public struct RateLimitSnapshotPayload: Codable, Sendable {
    public let limitId: String?
    public let limitName: String?
    public let primary: RateLimitWindowPayload?
    public let secondary: RateLimitWindowPayload?
}

public struct RateLimitWindowPayload: Codable, Sendable {
    public let usedPercent: Int
    public let windowDurationMins: Int?
    public let resetsAt: Int64?
}

public enum RateLimitTranslator {
    /// Converts the account's primary and secondary windows into UI models.
    ///
    /// Example: `RateLimitTranslator.windows(from: response)`
    public static func windows(from response: RateLimitsResponse) -> [QuotaWindow] {
        let snapshot = preferredSnapshot(from: response)
        let limitId = snapshot.limitId ?? "codex"
        let pairs = [("primary", snapshot.primary), ("secondary", snapshot.secondary)]
        return pairs.compactMap { slot, payload in
            payload.map { window(payload: $0, slot: slot, limitId: limitId, limitName: snapshot.limitName) }
        }
    }

    private static func preferredSnapshot(from response: RateLimitsResponse) -> RateLimitSnapshotPayload {
        guard let snapshots = response.rateLimitsByLimitId else { return response.rateLimits }
        return snapshots["codex"] ?? response.rateLimits
    }

    private static func window(
        payload: RateLimitWindowPayload,
        slot: String,
        limitId: String,
        limitName: String?
    ) -> QuotaWindow {
        QuotaWindow(
            id: "\(limitId):\(slot)",
            title: title(for: payload.windowDurationMins, fallback: limitName, slot: slot),
            usedPercent: payload.usedPercent,
            resetsAt: payload.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            windowDurationMinutes: payload.windowDurationMins
        )
    }

    private static func title(for minutes: Int?, fallback: String?, slot: String) -> String {
        guard let minutes else { return fallback ?? slot.capitalized }
        if minutes == 300 { return "5-hour" }
        if minutes >= 10_000 { return "Weekly" }
        if minutes.isMultiple(of: 60) { return "\(minutes / 60)-hour" }
        return fallback ?? slot.capitalized
    }
}
