import Foundation
import CodexKickoffKit

@main
struct CodexKickoffProbe {
    static func main() async {
        let client = AppServerClient()
        do {
            try await client.start()
            let response = try await client.readRateLimits()
            print(encode(RateLimitTranslator.windows(from: response)))
            await client.stop()
        } catch {
            print("Probe failed: \(error.localizedDescription)")
        }
    }

    private static func encode(_ windows: [QuotaWindow]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(windows) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}
