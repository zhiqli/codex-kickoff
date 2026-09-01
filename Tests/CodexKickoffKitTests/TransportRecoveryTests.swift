import Foundation
import XCTest
@testable import CodexKickoffKit

final class TransportRecoveryTests: XCTestCase {
    func testAccountRequestTimesOutAfterSuccessfulHandshake() async throws {
        let script = #"IFS= read -r request; printf '%s\n' '{"id":1,"result":{}}'; while IFS= read -r request; do :; done"#
        let client = AppServerClient(requestTimeout: .milliseconds(200), binaryPath: "/bin/sh", arguments: ["-c", script])
        try await client.start()
        do {
            _ = try await client.readRateLimits()
            XCTFail("Expected a timeout")
        } catch AppServerError.timedOut {
        } catch { XCTFail("Unexpected error: \(error)") }
        await client.stop()
    }

    func testUnresponsiveServerTimesOutAndCanBeStartedAgain() async {
        let client = AppServerClient(requestTimeout: .milliseconds(80), binaryPath: "/bin/sleep", arguments: ["30"])
        for _ in 0..<2 {
            do {
                try await client.start()
                XCTFail("Expected a timeout")
            } catch AppServerError.timedOut {
                // Each attempt must fail promptly, not retain a dead connection.
            } catch { XCTFail("Unexpected error: \(error)") }
        }
        await client.stop()
    }

    func testNormalEOFReleasesPendingRequest() async {
        let client = AppServerClient(requestTimeout: .seconds(2), binaryPath: "/usr/bin/true", arguments: [])
        do {
            try await client.start()
            XCTFail("Expected the disconnected server to fail")
        } catch AppServerError.stopped {
        } catch { XCTFail("Unexpected error: \(error)") }
        await client.stop()
    }

    func testCancellingRequestReleasesContinuation() async throws {
        let client = AppServerClient(requestTimeout: .seconds(30), binaryPath: "/bin/sleep", arguments: ["30"])
        let request = Task { try await client.start() }
        try await Task.sleep(for: .milliseconds(50))
        request.cancel()
        do {
            try await request.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        } catch { XCTFail("Unexpected error: \(error)") }
        await client.stop()
    }

    func testHelloProcessTimeout() async {
        do {
            _ = try await BoundedProcess.run(binary: "/bin/sleep", arguments: ["30"], timeout: .milliseconds(80))
            XCTFail("Expected timeout")
        } catch HelloExecutionError.timedOut {
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testHelloProcessCancellationAndExitStatus() async throws {
        let request = Task {
            try await BoundedProcess.run(binary: "/bin/sleep", arguments: ["30"], timeout: .seconds(30))
        }
        try await Task.sleep(for: .milliseconds(30))
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        }
        let result = try await BoundedProcess.run(binary: "/usr/bin/false", arguments: [], timeout: .seconds(1))
        XCTAssertNotEqual(result.status, 0)
    }
}
