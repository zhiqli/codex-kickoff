import Foundation

/// Small, local-only diagnostics. Never record prompts, responses or credentials.
@MainActor
public final class DiagnosticLog {
    public let directory: URL
    private let maxBytes: Int

    public init(directory: URL? = nil, maxBytes: Int = 1_048_576) {
        self.directory = directory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/CodexKickoff", isDirectory: true)
        self.maxBytes = maxBytes
    }

    public func record(_ event: String, detail: String = "") {
        do {
            let files = FileManager.default
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            let current = directory.appendingPathComponent("monitor.log")
            let previous = directory.appendingPathComponent("monitor.previous.log")
            let size = (try? files.attributesOfItem(atPath: current.path)[.size] as? NSNumber)?.intValue ?? 0
            if size >= maxBytes {
                if files.fileExists(atPath: previous.path) { try files.removeItem(at: previous) }
                try files.moveItem(at: current, to: previous)
            }
            if !files.fileExists(atPath: current.path) { files.createFile(atPath: current.path, contents: nil) }
            let handle = try FileHandle(forWritingTo: current)
            defer { try? handle.close() }
            try handle.seekToEnd()
            let safeDetail = detail.replacingOccurrences(of: "\n", with: " ").prefix(512)
            let line = "\(ISO8601DateFormatter().string(from: .now)) \(event) \(safeDetail)\n"
            try handle.write(contentsOf: Data(line.utf8))
        } catch {
            // Logging must never stop quota monitoring.
            NSLog("Codex Kickoff: diagnostic log unavailable")
        }
    }
}
