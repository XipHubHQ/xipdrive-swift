import Foundation
import Testing

@testable import XipDriveSDK

/// A part's upload address lets whoever holds it write the part, so printing shows none.
struct PrintedSpecs {
    private static let upload = #"""
        {"id":"u","size_bytes":10,"part_size_bytes":10,"part_count":1,"expires_at":"2026-11-02T14:05:09.100Z",
         "parts":[{"part_number":1,"url":"\#(Answers.part)","expires_at":"2026-11-02T14:05:09.100Z"}]}
        """#

    private static let urls = #"""
        {"parts":[{"part_number":1,"url":"\#(Answers.part)","expires_at":"2026-11-02T14:05:09.100Z"}]}
        """#

    private static func ways(of value: Any) -> [String] {
        var printed = ""
        print(value, to: &printed)
        var debugPrinted = ""
        debugPrint(value, to: &debugPrinted)
        var dumped = ""
        dump(value, to: &dumped)
        return [printed, debugPrinted, dumped, String(describing: value), String(reflecting: value)]
    }

    @Test func anUploadPrintsNoAddressAndStillHoldsIt() throws {
        let upload = try CodableHelper().decode(Upload.self, from: Data(Self.upload.utf8)).get()
        let part = try #require(upload.parts.first)
        for text in Self.ways(of: upload) + Self.ways(of: part) + Self.ways(of: upload.parts) {
            #expect(!text.contains("example-part"))
            #expect(text.contains("*"))
        }
        #expect(part.url == Answers.part)
    }

    @Test func aPartsNewAddressPrintsAsNoneAndIsStillHeld() throws {
        let urls = try CodableHelper().decode(UploadPartUrls.self, from: Data(Self.urls.utf8)).get()
        let part = try #require(urls.parts.first)
        for text in Self.ways(of: urls) + Self.ways(of: part) + Self.ways(of: urls.parts) {
            #expect(!text.contains("example-part"))
            #expect(text.contains("*"))
        }
        #expect(part.url == Answers.part)
    }

    @Test func aClientPrintsNoKey() throws {
        let client = try XipDriveClient(apiKey: Answers.key)
        for text in Self.ways(of: client) + Self.ways(of: client.configuration) {
            #expect(!text.contains(Answers.key))
        }
    }
}
