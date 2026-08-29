import Foundation

public enum CodexBinaryLocator {
    private static let bundledPath = "/Applications/ChatGPT.app/Contents/Resources/codex"

    /// Finds a working Codex executable without depending on a login shell.
    ///
    /// Example: `let path = CodexBinaryLocator.locate()`
    public static func locate(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let override = environment["CODEX_KICKOFF_CODEX_PATH"], isExecutable(override) {
            return override
        }
        if isExecutable(bundledPath) { return bundledPath }
        return pathCandidates(environment: environment).first(where: isExecutable)
    }

    private static func pathCandidates(environment: [String: String]) -> [String] {
        let path = environment["PATH"] ?? ""
        return path.split(separator: ":").map { "\($0)/codex" }
    }

    private static func isExecutable(_ path: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: path)
    }
}
