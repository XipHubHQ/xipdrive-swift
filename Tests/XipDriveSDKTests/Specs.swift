import Foundation
import Testing

@testable import XipDriveSDK

/// Every spec that gives the stand-in an answer is in this suite, one at a time: what the stand-in
/// sees is one spec's.
@Suite(.serialized)
struct Specs {
    static func client(key: String = Answers.key) throws -> XipDriveClient {
        try XipDriveClient(apiKey: key, baseURL: nil, timeout: 5, standIn: [StandIn.self])
    }

    /// What a call throws where it fails, or nil where it goes through.
    static func failure<Answer>(of call: () async throws -> Answer) async -> ErrorResponse? {
        do {
            _ = try await call()
            return nil
        } catch {
            return error as? ErrorResponse
        }
    }

    static func dumped(_ value: Any) -> String {
        var text = ""
        dump(value, to: &text)
        return text
    }
}
