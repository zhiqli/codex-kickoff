import Foundation

public enum HelloExecutionError: Error, LocalizedError, Sendable {
    case failed(status: Int32)

    public var errorDescription: String? {
        switch self {
        case let .failed(status): "codex exec failed with status \(status)"
        }
    }
}

public actor HelloExecutor {
    public init() {}

    /// Starts a small ephemeral Codex turn that replies with exactly `hello`.
    ///
    /// Example: `try await executor.sendHello()`
    public func sendHello() async throws {
        guard let binary = CodexBinaryLocator.locate() else { throw AppServerError.unavailable }
        let arguments = Self.commandArguments(workingDirectory: FileManager.default.temporaryDirectory.path)
        let status = try await Self.run(binary: binary, arguments: arguments)
        guard status == 0 else { throw HelloExecutionError.failed(status: status) }
    }

    /// Builds the least-privilege non-interactive command used by the app.
    ///
    /// Example: `HelloExecutor.commandArguments(workingDirectory: "/tmp")`
    public static func commandArguments(workingDirectory: String) -> [String] {
        [
            "exec", "--ephemeral", "--skip-git-repo-check",
            "--ignore-user-config", "--ignore-rules",
            "--sandbox", "read-only", "-C", workingDirectory,
            "Reply with exactly \"hello\". Do not use tools.",
        ]
    }

    private static func run(binary: String, arguments: [String]) async throws -> Int32 {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binary)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }.value
    }
}
