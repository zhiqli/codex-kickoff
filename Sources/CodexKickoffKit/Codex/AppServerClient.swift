import Foundation

public enum AppServerError: Error, LocalizedError, Sendable {
    case unavailable
    case invalidResponse
    case rpc(code: Int, message: String)
    case stopped

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Codex executable is unavailable"
        case .invalidResponse: "Codex returned an invalid response"
        case let .rpc(code, message): "Codex RPC \(code): \(message)"
        case .stopped: "Codex App Server stopped"
        }
    }
}

public actor AppServerClient {
    public typealias NotificationHandler = @Sendable (String) -> Void

    private var process: Process?
    private var input: FileHandle?
    private var readerTask: Task<Void, Never>?
    private var nextRequestId = 1
    private let pending = PendingRequests()
    private var notificationHandler: NotificationHandler?

    public init() {}

    /// Starts a stdio App Server and performs the required initialization handshake.
    ///
    /// Example: `try await client.start()`
    public func start() async throws {
        guard process == nil else { return }
        guard let binary = CodexBinaryLocator.locate() else { throw AppServerError.unavailable }
        let launched = try launch(binary: binary)
        process = launched.process
        input = launched.input
        beginReading(from: launched.output)
        let _: EmptyResult = try await request(method: "initialize", params: initializeParams)
        try sendNotification(method: "initialized", params: EmptyParams())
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
        readerTask?.cancel()
        process?.terminate()
        process = nil
        input = nil
        failPending(with: AppServerError.stopped)
    }

    private var initializeParams: InitializeParams {
        InitializeParams(clientInfo: .init(name: "codex_kickoff", version: "0.4.2"))
    }

    private func launch(binary: String) throws -> LaunchedServer {
        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["app-server", "--stdio"]
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        errorPipe.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }
        try process.run()
        return LaunchedServer(process: process, input: inputPipe.fileHandleForWriting, output: outputPipe.fileHandleForReading)
    }

    private func beginReading(from output: FileHandle) {
        readerTask = Task { [weak self] in
            do {
                for try await line in output.bytes.lines {
                    await self?.receive(Data(line.utf8))
                }
            } catch {
                await self?.failPending(with: error)
            }
        }
    }

    private func receive(_ data: Data) {
        guard let envelope = try? JSONDecoder().decode(IncomingEnvelope.self, from: data) else { return }
        if let id = envelope.id, let continuation = pending.remove(id: id) {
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
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            pending.insert(continuation, id: id)
            do {
                try writeLine(payload)
            } catch {
                pending.remove(id: id)?.resume(throwing: error)
            }
        }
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
