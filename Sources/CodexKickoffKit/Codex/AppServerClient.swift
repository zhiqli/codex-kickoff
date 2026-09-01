import Foundation

public enum AppServerError: Error, LocalizedError, Sendable {
    case unavailable
    case invalidResponse
    case rpc(code: Int, message: String)
    case stopped
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Codex executable is unavailable"
        case .invalidResponse: "Codex returned an invalid response"
        case let .rpc(code, message): "Codex RPC \(code): \(message)"
        case .stopped: "Codex App Server stopped"
        case .timedOut: "Codex App Server timed out; reconnecting automatically"
        }
    }
}

public protocol CodexServer: Sendable {
    func start() async throws
    func stop() async
    func readRateLimits() async throws -> RateLimitsResponse
    func onNotification(_ handler: @escaping @Sendable (String) -> Void) async
}

public actor AppServerClient: CodexServer {
    public typealias NotificationHandler = @Sendable (String) -> Void

    private var process: Process?
    private var input: FileHandle?
    private var readerTask: Task<Void, Never>?
    private var nextRequestId = 1
    private let pending = PendingRequests()
    private var notificationHandler: NotificationHandler?
    private var timeouts: [Int: Task<Void, Never>] = [:]
    private var generation = UUID()
    private let requestTimeout: Duration
    private let binaryPath: String?
    private let arguments: [String]

    public init(requestTimeout: Duration = .seconds(30), binaryPath: String? = nil,
                arguments: [String] = ["app-server", "--stdio"]) {
        self.requestTimeout = requestTimeout
        self.binaryPath = binaryPath
        self.arguments = arguments
    }

    /// Starts a stdio App Server and performs the required initialization handshake.
    ///
    /// Example: `try await client.start()`
    public func start() async throws {
        if process?.isRunning == true { return }
        stop()
        guard let binary = binaryPath ?? CodexBinaryLocator.locate() else { throw AppServerError.unavailable }
        let launched = try launch(binary: binary)
        process = launched.process
        input = launched.input
        let currentGeneration = generation
        launched.process.terminationHandler = { [weak self] _ in
            Task { [weak self] in await self?.connectionFailed(AppServerError.stopped, generation: currentGeneration) }
        }
        beginReading(from: launched.output, generation: currentGeneration)
        do {
            let _: EmptyResult = try await request(method: "initialize", params: initializeParams)
            try sendNotification(method: "initialized", params: EmptyParams())
        } catch {
            connectionFailed(error, generation: currentGeneration)
            throw error
        }
    }

    /// Installs a callback for server-side account update notifications.
    ///
    /// Example: `await client.onNotification { method in print(method) }`
    public func onNotification(_ handler: @escaping NotificationHandler) {
        notificationHandler = handler
    }

    /// Fetches the current ChatGPT rate-limit snapshot.
    ///
    /// Example: `let limits = try await client.readRateLimits()`
    public func readRateLimits() async throws -> RateLimitsResponse {
        try await request(method: "account/rateLimits/read", params: EmptyParams())
    }

    /// Stops the local App Server and fails pending requests.
    ///
    /// Example: `await client.stop()`
    public func stop() {
        generation = UUID()
        readerTask?.cancel()
        readerTask = nil
        if let process { BoundedProcess.terminate(process) }
        process = nil
        try? input?.close()
        input = nil
        failPending(with: AppServerError.stopped)
    }

    private var initializeParams: InitializeParams {
        InitializeParams(clientInfo: .init(name: "codex_kickoff", version: "0.4.4"))
    }

    private func launch(binary: String) throws -> LaunchedServer {
        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        return LaunchedServer(process: process, input: inputPipe.fileHandleForWriting, output: outputPipe.fileHandleForReading)
    }

    private func beginReading(from output: FileHandle, generation: UUID) {
        readerTask = Task { [weak self] in
            do {
                for try await line in output.bytes.lines {
                    await self?.receive(Data(line.utf8), generation: generation)
                }
                await self?.connectionFailed(AppServerError.stopped, generation: generation)
            } catch {
                await self?.connectionFailed(error, generation: generation)
            }
            try? output.close()
        }
    }

    private func receive(_ data: Data, generation: UUID) {
        guard generation == self.generation else { return }
        guard let envelope = try? JSONDecoder().decode(IncomingEnvelope.self, from: data) else { return }
        if let id = envelope.id, let continuation = pending.remove(id: id) {
            timeouts.removeValue(forKey: id)?.cancel()
            continuation.resume(returning: data)
            return
        }
        if let method = envelope.method { notificationHandler?(method) }
    }

    private func request<Result: Decodable & Sendable, Params: Encodable>(
        method: String,
        params: Params
    ) async throws -> Result {
        let id = nextRequestId
        nextRequestId += 1
        let payload = try JSONEncoder().encode(RPCRequest(id: id, method: method, params: params))
        let data = try await awaitResponse(id: id, payload: payload)
        return try decodeResponse(data)
    }

    private func awaitResponse(id: Int, payload: Data) async throws -> Data {
        try Task.checkCancellation()
        let currentGeneration = generation
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                registerRequest(id: id, payload: payload, generation: currentGeneration, continuation: continuation)
            }
        } onCancel: {
            Task { await self.cancelRequest(id: id) }
        }
    }

    private func registerRequest(id: Int, payload: Data, generation: UUID,
                                 continuation: CheckedContinuation<Data, Error>) {
        pending.insert(continuation, id: id)
        timeouts[id] = Task { [weak self, requestTimeout] in
            do { try await Task.sleep(for: requestTimeout) } catch { return }
            await self?.connectionFailed(AppServerError.timedOut, generation: generation)
        }
        do {
            try writeLine(payload)
        } catch {
            timeouts.removeValue(forKey: id)?.cancel()
            pending.remove(id: id)?.resume(throwing: error)
        }
    }

    private func cancelRequest(id: Int) {
        timeouts.removeValue(forKey: id)?.cancel()
        pending.remove(id: id)?.resume(throwing: CancellationError())
    }

    private func connectionFailed(_ error: Error, generation: UUID) {
        guard generation == self.generation else { return }
        // Resume with the original cause before invalidating the connection.
        failPending(with: error)
        stop()
    }

    private func sendNotification<Params: Encodable>(method: String, params: Params) throws {
        let payload = try JSONEncoder().encode(RPCNotification(method: method, params: params))
        try writeLine(payload)
    }

    private func writeLine(_ payload: Data) throws {
        guard let input else { throw AppServerError.stopped }
        var line = payload
        line.append(0x0A)
        try input.write(contentsOf: line)
    }

    private func decodeResponse<Result: Decodable>(_ data: Data) throws -> Result {
        let response = try JSONDecoder().decode(RPCResponse<Result>.self, from: data)
        if let error = response.error { throw AppServerError.rpc(code: error.code, message: error.message) }
        guard let result = response.result else { throw AppServerError.invalidResponse }
        return result
    }

    private func failPending(with error: Error) {
        timeouts.values.forEach { $0.cancel() }
        timeouts.removeAll()
        let continuations = pending.removeAll()
        continuations.forEach { $0.resume(throwing: error) }
    }
}

private final class PendingRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [Int: CheckedContinuation<Data, Error>] = [:]

    func insert(_ continuation: CheckedContinuation<Data, Error>, id: Int) {
        lock.lock()
        defer { lock.unlock() }
        continuations[id] = continuation
    }

    func remove(id: Int) -> CheckedContinuation<Data, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return continuations.removeValue(forKey: id)
    }

    func removeAll() -> [CheckedContinuation<Data, Error>] {
        lock.lock()
        defer { lock.unlock() }
        let pending = Array(continuations.values)
        continuations.removeAll()
        return pending
    }
}

private struct LaunchedServer {
    let process: Process
    let input: FileHandle
    let output: FileHandle
}

private struct InitializeParams: Encodable {
    struct ClientInfo: Encodable {
        let name: String
        let version: String
    }

    let clientInfo: ClientInfo
}

private struct EmptyParams: Codable, Sendable {}
private struct EmptyResult: Decodable, Sendable {}

private struct RPCRequest<Params: Encodable>: Encodable {
    let id: Int
    let method: String
    let params: Params
}

private struct RPCNotification<Params: Encodable>: Encodable {
    let method: String
    let params: Params
}

private struct IncomingEnvelope: Decodable {
    let id: Int?
    let method: String?
}

private struct RPCResponse<Result: Decodable>: Decodable {
    let result: Result?
    let error: RPCErrorPayload?
}

private struct RPCErrorPayload: Decodable {
    let code: Int
    let message: String
}
