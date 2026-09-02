import Foundation

public enum HelloExecutionError: Error, LocalizedError, Sendable {
    case failed(status: Int32)
    case timedOut
    case invalidResponse
    case incomplete
    case noUsage

    public var errorDescription: String? {
        switch self {
        case let .failed(status): "codex exec failed with status \(status)"
        case .timedOut: "Codex request timed out; automatic retry is scheduled"
        case .invalidResponse: "Codex returned an unreadable result; automatic retry is scheduled"
        case .incomplete: "Codex did not confirm that the request completed; automatic retry is scheduled"
        case .noUsage: "Codex completed without recorded token usage; automatic retry is scheduled"
        }
    }
}

public struct HelloExecutionReceipt: Equatable, Sendable {
    public let threadID: String?
    public let inputTokens: Int
    public let cachedInputTokens: Int
    public let outputTokens: Int
    public let reasoningOutputTokens: Int

    public init(
        threadID: String? = nil,
        inputTokens: Int,
        cachedInputTokens: Int = 0,
        outputTokens: Int,
        reasoningOutputTokens: Int = 0
    ) {
        self.threadID = threadID
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens
        self.reasoningOutputTokens = reasoningOutputTokens
    }

    public var totalTokens: Int { inputTokens + outputTokens + reasoningOutputTokens }
}

public protocol HelloSending: Sendable {
    func sendHello() async throws -> HelloExecutionReceipt
}

public actor HelloExecutor: HelloSending {
    private let timeout: Duration

    public init(timeout: Duration = .seconds(120)) { self.timeout = timeout }

    /// Starts a small ephemeral Codex turn that replies with exactly `hello`.
    ///
    /// Example: `try await executor.sendHello()`
    public func sendHello() async throws -> HelloExecutionReceipt {
        guard let binary = CodexBinaryLocator.locate() else { throw AppServerError.unavailable }
        let arguments = Self.commandArguments(workingDirectory: FileManager.default.temporaryDirectory.path)
        let result = try await BoundedProcess.run(
            binary: binary,
            arguments: arguments,
            timeout: timeout,
            environment: Self.cleanEnvironment(ProcessInfo.processInfo.environment)
        )
        guard result.status == 0 else { throw HelloExecutionError.failed(status: result.status) }
        return try Self.parseReceipt(from: result.standardOutput)
    }

    /// Builds the least-privilege non-interactive command used by the app.
    ///
    /// Example: `HelloExecutor.commandArguments(workingDirectory: "/tmp")`
    public static func commandArguments(workingDirectory: String) -> [String] {
        [
            "exec", "--json", "--ephemeral", "--skip-git-repo-check",
            "--ignore-user-config", "--ignore-rules",
            "--model", "gpt-5.6-sol",
            "--sandbox", "read-only", "-C", workingDirectory,
            "Reply with exactly \"hello\". Do not use tools.",
        ]
    }

    static func cleanEnvironment(_ source: [String: String]) -> [String: String] {
        var environment = source
        [
            "CODEX_API_KEY", "OPENAI_API_KEY", "CODEX_SANDBOX_NETWORK_DISABLED",
            "CODEX_PERMISSION_PROFILE", "CODEX_THREAD_ID", "CODEX_SESSION_ID",
            "CODEX_INTERNAL_ORIGINATOR_OVERRIDE", "CODEX_CI", "CODEX_APP_TOOLS_PIPE_PATH",
            "CODEX_MCP_NODE_PATH", "CODEX_SHELL",
        ].forEach { environment.removeValue(forKey: $0) }
        return environment
    }

    static func parseReceipt(from data: Data) throws -> HelloExecutionReceipt {
        guard let text = String(data: data, encoding: .utf8) else { throw HelloExecutionError.invalidResponse }
        var threadID: String?
        var receipt: HelloExecutionReceipt?
        for line in text.split(whereSeparator: \.isNewline) {
            guard let lineData = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let type = object["type"] as? String else { continue }
            if type == "thread.started" { threadID = object["thread_id"] as? String }
            if type == "turn.failed" || type == "error" { throw HelloExecutionError.incomplete }
            guard type == "turn.completed", let usage = object["usage"] as? [String: Any] else { continue }
            receipt = HelloExecutionReceipt(
                threadID: threadID,
                inputTokens: integer(usage["input_tokens"]),
                cachedInputTokens: integer(usage["cached_input_tokens"]),
                outputTokens: integer(usage["output_tokens"]),
                reasoningOutputTokens: integer(usage["reasoning_output_tokens"])
            )
        }
        guard let receipt else { throw HelloExecutionError.incomplete }
        guard receipt.totalTokens > 0 else { throw HelloExecutionError.noUsage }
        return receipt
    }

    private static func integer(_ value: Any?) -> Int {
        (value as? NSNumber)?.intValue ?? 0
    }

}
