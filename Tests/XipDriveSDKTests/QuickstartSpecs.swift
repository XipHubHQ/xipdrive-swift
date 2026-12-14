// The quickstart, walked against a stand-in: it lists a folder, page by page, reading only, and a
// refusal stops it with its code.

import Foundation
import Testing

@testable import Quickstart
@testable import XipDriveSDK

extension Specs {
    private static func page(_ name: String, next: String?) -> StandInAnswer {
        let cursor = next.map { "\"" + $0 + "\"" } ?? "null"
        return .json(200, """
            {"data":[{"id":"\(name)-id","type":"file","space_id":"s","parent_id":"p","name":"\(name)",
            "created_at":"2026-11-02T14:05:09.100Z"}],"has_more":\(next != nil),"next_cursor":\(cursor),
            "previous_cursor":null}
            """)
    }

    @Test func theQuickstartListsEveryPageAndOnlyReads() async throws {
        StandIn.begin { request in
            request.url.query?.contains("starting_after=more") == true
                ? Specs.page("second", next: nil)
                : Specs.page("first", next: "more")
        }
        var said: [String] = []
        try await Quickstart.list(Specs.client(), folderId: "f") { said.append($0) }
        #expect(said == ["file\tfirst-id\tfirst", "file\tsecond-id\tsecond"])
        #expect(StandIn.seen.map { "\($0.method) \($0.url.path)" } == ["GET /folders/f/items", "GET /folders/f/items"])
    }

    @Test func aRefusalStopsTheQuickstartWithItsCode() async throws {
        StandIn.begin(.json(404, Answers.refusal("not_found")))
        var said: [String] = []
        let failure = await Specs.failure {
            try await Quickstart.list(Specs.client(), folderId: "f") { said.append($0) }
        }
        #expect(failure.map { Quickstart.words(of: $0) } == "refused: not_found")
        #expect(StandIn.seen.count == 1)
        #expect(said == [])
    }
}
