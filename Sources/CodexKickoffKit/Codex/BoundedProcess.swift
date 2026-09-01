import Foundation
import Darwin

enum BoundedProcess {
    struct Result: Sendable {
        let status: Int32
        let standardOutput: Data
        let standardError: Data
    }

    /// Kill only the child this app launched if graceful termination is ignored.
    static func terminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    static func run(
        binary: String,
        arguments: [String],
        timeout: Duration,
        environment: [String: String]? = nil,
        maximumOutputBytes: Int = 256 * 1_024
    ) async throws -> Result {
        try Task.checkCancellation()
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let output = ProcessOutputCollector(maximumBytes: maximumOutputBytes)
        let errors = ProcessOutputCollector(maximumBytes: maximumOutputBytes)
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.standardInput = FileHandle.nullDevice
        outputPipe.fileHandleForReading.readabilityHandler = { handle in output.append(handle.availableData) }
        errorPipe.fileHandleForReading.readabilityHandler = { handle in errors.append(handle.availableData) }
        try process.run()
        defer {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            errorPipe.fileHandleForReading.readabilityHandler = nil
            terminate(process)
        }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while process.isRunning {
            try Task.checkCancellation()
            if ContinuousClock.now >= deadline { throw HelloExecutionError.timedOut }
            try await Task.sleep(for: .milliseconds(100))
        }
        output.append(outputPipe.fileHandleForReading.readDataToEndOfFile())
        errors.append(errorPipe.fileHandleForReading.readDataToEndOfFile())
        return Result(
            status: process.terminationStatus,
            standardOutput: output.data,
            standardError: errors.data
        )
    }
}

private final class ProcessOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let maximumBytes: Int
    private var buffer = Data()

    init(maximumBytes: Int) {
        self.maximumBytes = maximumBytes
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let available = max(0, maximumBytes - buffer.count)
        buffer.append(data.prefix(available))
    }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }
}
