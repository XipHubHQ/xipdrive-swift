// Each of the SDK's calls sends the request the API's document asks for: its method and path on the
// document's server, the key, the version, every query parameter by the document's names, and every
// body as the document's example of it. The stand-in answers each with the document's own example,
// which the SDK reads, keeping every member.

import Foundation
import Testing

@testable import XipDriveSDK

extension Specs {
    @Test func theSDKHasACallForEveryOperationItOffersAndNoOther() throws {
        let calls = try [
            "Sources/XipDriveSDK/APIs/XipDriveAPICalls.swift",
            "Sources/XipDriveSDK/XipDriveClient.swift",
        ].flatMap { try Document.publicFunctions(in: $0) }
        #expect(calls.sorted() == Document.offered.map(\.id))
    }

    @Test func theSDKsVersionAndAddressAreTheDocuments() {
        #expect(ApiVersion.api == Document.version)
        #expect(ApiVersion.origin == Document.server)
    }

    @Test func eachCallSendsItsRequestAsTheDocumentAsksAndReadsItsExample() async throws {
        for operation in Document.offered {
            StandIn.begin(.of(operation.status, operation.answer, operation.headers))
            let client = try Specs.client()
            let read = try await Specs.call(operation.id, client, operation.request)
            try #require(StandIn.seen.count == 1, "\(operation.id)")
            #expect(operation.misfits(of: StandIn.seen[0]) == [], "\(operation.id)")
            #expect(StandIn.seen[0].header("User-Agent") == "xipdrive-swift/" + ApiVersion.sdk)
            if let read {
                let written = try CodableHelper().encode(read).get()
                let lost = try Document.lost(from: operation.answer, in: written)
                #expect(lost == [], "\(operation.id)")
            }
        }
    }

    private static func body<Model: Decodable>(_ data: Data) throws -> Model {
        try CodableHelper().decode(Model.self, from: data).get()
    }

    /// One call of each operation, with arguments the document takes and, where it takes a body, the
    /// document's example of it. It answers the model read, or nil where the answer is no model.
    private static func call(
        _ operation: String,
        _ client: XipDriveClient,
        _ sent: Data
    ) async throws -> (any Encodable)? {
        let id = Answers.id
        let once = Answers.once
        switch operation {
        case "getSpace":
            return try await client.getSpace(spaceId: id)
        case "listSpaceItems":
            return try await client.listSpaceItems(spaceId: id, limit: 20, startingAfter: "next", endingBefore: "last")
        case "listFolderItems":
            return try await client.listFolderItems(folderId: id, limit: 20, startingAfter: "next", endingBefore: "last")
        case "getItem":
            return try await client.getItem(itemId: id)
        case "getFileContent":
            let address = try await client.getFileContent(fileId: id, acknowledgeUnscannable: ._true)
            #expect(address.absoluteString == Answers.location)
            return nil
        case "listAuditEvents":
            let lines = try await client.listAuditEvents(after: 41, limit: 500)
            #expect(!lines.isEmpty)
            return nil
        case "getAuditPublicKey":
            return try await client.getAuditPublicKey()
        case "listEvents":
            return try await client.listEvents(
                limit: 20,
                startingAfter: "next",
                endingBefore: "last",
                type: .spacePeriodChanged,
                createdAtGte: Answers.at,
                createdAtLt: Answers.at
            )
        case "getEvent":
            return try await client.getEvent(eventId: id)
        case "redeliverEvent":
            let request: RedeliverEvent = try body(sent)
            return try await client.redeliverEvent(eventId: id, idempotencyKey: once, redeliverEvent: request)
        case "getFileKeywords":
            return try await client.getFileKeywords(fileId: id)
        case "listKeywords":
            return try await client.listKeywords(limit: 20, startingAfter: "next", endingBefore: "last")
        case "listDocTypes":
            return try await client.listDocTypes(limit: 20, startingAfter: "next", endingBefore: "last")
        case "setFileKeywords":
            let request: SetKeywords = try body(sent)
            return try await client.setFileKeywords(fileId: id, idempotencyKey: once, setKeywords: request)
        case "setFileType":
            let request: SetType = try body(sent)
            return try await client.setFileType(fileId: id, idempotencyKey: once, setType: request)
        case "createUpload":
            let request: CreateUpload = try body(sent)
            return try await client.createUpload(idempotencyKey: once, createUpload: request)
        case "signUploadParts":
            let request: SignUploadParts = try body(sent)
            return try await client.signUploadParts(uploadId: id, idempotencyKey: once, signUploadParts: request)
        case "completeUpload":
            let request: CompleteUpload = try body(sent)
            return try await client.completeUpload(uploadId: id, idempotencyKey: once, completeUpload: request)
        case "getPublication":
            return try await client.getPublication(publicationId: id)
        case "createFileUpload":
            let request: CreateUpload = try body(sent)
            return try await client.createFileUpload(idempotencyKey: once, createUpload: request)
        case "signFileUploadParts":
            let request: SignUploadParts = try body(sent)
            return try await client.signFileUploadParts(uploadId: id, idempotencyKey: once, signUploadParts: request)
        case "completeFileUpload":
            let request: CompleteFileUpload = try body(sent)
            return try await client.completeFileUpload(uploadId: id, idempotencyKey: once, completeFileUpload: request)
        case "listAutofillSets":
            return try await client.listAutofillSets(limit: 20, startingAfter: "next", endingBefore: "last")
        case "importAutofillSet":
            let request: ImportAutofill = try body(sent)
            return try await client.importAutofillSet(setId: id, idempotencyKey: once, importAutofill: request)
        case "getAutofillImport":
            return try await client.getAutofillImport(setId: id, jobId: id)
        case "importZip":
            let request: ImportZip = try body(sent)
            return try await client.importZip(idempotencyKey: once, importZip: request)
        case "getImport":
            return try await client.getImport(importId: id)
        default:
            Issue.record("No call is written for \(operation).")
            return nil
        }
    }

    // A file's type is set by its id and taken off by null, which is sent. A completed upload's is
    // left out unless it's given, since null there makes the file of no type.
    @Test func aDocumentTypeIsSentAsNullOnlyWhereYouSaySo() throws {
        func written(_ value: some Encodable) throws -> String {
            Document.canonical(try CodableHelper().encode(value).get())
        }
        let part = CompleteFileUploadPartsInner(partNumber: 1, etag: "e")
        #expect(try written(SetType(docTypeId: nil)) == #"{"doc_type_id":null}"#)
        #expect(try written(SetType(docTypeId: "d")) == #"{"doc_type_id":"d"}"#)
        let unset = try written(CompleteFileUpload(name: "n", parts: [part]))
        #expect(!unset.contains("doc_type_id"))
        #expect(try written(CompleteFileUpload(name: "n", parts: [part], docTypeId: .encodeNull))
            .contains(#""doc_type_id":null"#))
        #expect(try written(CompleteFileUpload(name: "n", parts: [part], docTypeId: .encodeValue("d")))
            .contains(#""doc_type_id":"d""#))
    }
}
