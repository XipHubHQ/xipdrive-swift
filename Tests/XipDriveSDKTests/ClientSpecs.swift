import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@testable import XipDriveSDK

extension Specs {
    @Test(
        "A client isn't made with no key, or with one a header can't carry",
        arguments: [
            ("", XipDriveError.noAPIKey),
            (" ", XipDriveError.badAPIKey),
            ("a key", XipDriveError.badAPIKey),
            ("key\n", XipDriveError.badAPIKey),
            ("clé", XipDriveError.badAPIKey),
        ] as [(String, XipDriveError)]
    )
    func noKeyNoClient(key: String, failure: XipDriveError) {
        do throws(XipDriveError) {
            _ = try XipDriveClient(apiKey: key)
            Issue.record("A client was made from \(key.debugDescription).")
        } catch {
            #expect(error == failure)
        }
    }

    @Test(
        "A client calls https, or this machine, and no other address",
        arguments: [
            "http://api.xipdrive.com", "http://example.com", "http://127.example.com", "http://127.1", "ftp://x",
            "api.xipdrive.com", "https://",
        ]
    )
    func onlyHTTPSLeavesThisMachine(address: String) throws {
        let url = try #require(URL(string: address))
        do throws(XipDriveError) {
            _ = try XipDriveClient(apiKey: Answers.key, baseURL: url)
            Issue.record("A client was made for \(address).")
        } catch {
            #expect(error == .baseURLNotHTTPS)
        }
    }

    @Test(
        "A client takes https anywhere, and http on this machine, one slash at the end gone",
        arguments: [
            ("https://drive.example.com/", "https://drive.example.com"),
            ("http://localhost:8080", "http://localhost:8080"),
            ("http://127.0.0.1:8080/api/", "http://127.0.0.1:8080/api"),
            ("http://[::1]:8080", "http://[::1]:8080"),
        ]
    )
    func theBaseURLIsTaken(given: String, kept: String) throws {
        let url = try #require(URL(string: given))
        #expect(try XipDriveClient.address(url) == kept)
    }

    @Test func eachClientKeepsItsKeyToItself() async throws {
        StandIn.begin(.json(404, Answers.refusal("not_found")))
        let first = try Specs.client()
        let second = try Specs.client(key: Answers.otherKey)
        _ = await Specs.failure { try await first.getAuditPublicKey() }
        _ = await Specs.failure { try await second.getAuditPublicKey() }
        _ = await Specs.failure { try await first.getAuditPublicKey() }
        #expect(StandIn.seen.map { $0.header("Authorization") } == [
            "Bearer " + Answers.key,
            "Bearer " + Answers.otherKey,
            "Bearer " + Answers.key,
        ])
    }

    @Test func theKeyGoesToTheClientsAddressAndToNoOther() throws {
        let client = try Specs.client()
        let signer = XipDriveSigner(key: Answers.key, base: ApiVersion.origin)
        let builder = XipDriveAPI.getAuditPublicKeyWithRequestBuilder(apiConfiguration: client.configuration)
        let addresses = [
            "\(ApiVersion.origin)/audit/public-key",
            "\(ApiVersion.origin).example.com/audit/public-key",
            "\(ApiVersion.origin)@example.com/audit/public-key",
            "https://example.com/audit/public-key",
            "http://api.xipdrive.com/audit/public-key",
        ]
        var authorizations: [String?] = []
        for address in addresses {
            signer.intercept(
                urlRequest: URLRequest(url: try #require(URL(string: address))),
                urlSession: client.configuration.session,
                requestBuilder: builder
            ) { result in
                if case let .success(request) = result {
                    authorizations.append(request.value(forHTTPHeaderField: "Authorization"))
                }
            }
        }
        #expect(authorizations == ["Bearer " + Answers.key, nil, nil, nil, nil])
    }

    // Asked through the delegate's protocol, as a session asks: a method the protocol doesn't take
    // leaves the session its default, which follows. A stand-in for the network can't offer a
    // redirect on Linux.
    @Test func noRedirectIsFollowed() async throws {
        let client = try Specs.client()
        let session = client.configuration.session
        let delegate: any URLSessionTaskDelegate = try #require(session.delegate as? NoRedirects)
        let from = try #require(URL(string: ApiVersion.origin + "/audit/public-key"))
        let elsewhere = try #require(URL(string: "https://example.com/elsewhere"))
        let response = try #require(
            HTTPURLResponse(url: from, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: [:])
        )
        let task = session.dataTask(with: from)
        let next = URLRequest(url: elsewhere)
        let followed: URLRequest? = await withCheckedContinuation { answered in
            let answer: @Sendable (URLRequest?) -> Void = { answered.resume(returning: $0) }
            #if canImport(FoundationNetworking)
            delegate.urlSession(
                session, task: task, willPerformHTTPRedirection: response, newRequest: next,
                completionHandler: answer
            )
            #else
            // Here the method is optional: a delegate without it is never asked, and so follows.
            let asked: Void? = delegate.urlSession?(
                session, task: task, willPerformHTTPRedirection: response, newRequest: next,
                completionHandler: answer
            )
            if asked == nil {
                answer(next)
            }
            #endif
        }
        #expect(followed == nil)
    }

    @Test func aCallIsNeverMadeAgainForYou() async throws {
        StandIn.begin(.json(503, Answers.refusal("service_unavailable")))
        let client = try Specs.client()
        let failure = await Specs.failure { try await client.getAuditPublicKey() }
        #expect(failure != nil)
        #expect(StandIn.seen.count == 1)
    }

    @Test func aRefusalIsTheAPIsOwnAnswer() async throws {
        StandIn.begin(.json(401, Answers.refusal("invalid_api_key")))
        let client = try Specs.client()
        let called = await Specs.failure { try await client.getAuditPublicKey() }
        let downloaded = await Specs.failure { try await client.getFileContent(fileId: Answers.id) }
        let listed = await Specs.failure { try await client.listAuditEvents() }
        for failure in [called, downloaded, listed] {
            #expect(failure?.refusal?.code == "invalid_api_key")
            #expect(failure?.refusal?.requestId == "req_spec")
        }
    }

    @Test func aDroppedConnectionCarriesItsCodeAndAddressAndNothingThatLeadsToTheKey() async throws {
        StandIn.begin(.failing(.networkConnectionLost))
        let client = try Specs.client()
        let failure = await Specs.failure { try await client.getAuditPublicKey() }
        let cause: URLError? = if case let .error(_, data, response, cause)? = failure {
            data == nil && response == nil ? cause as? URLError : nil
        } else {
            nil
        }
        let dropped = try #require(cause)
        #expect(failure?.refusal == nil)
        #expect(dropped.code == .networkConnectionLost)
        let carried = Set((dropped as NSError).userInfo.keys)
        #expect(carried.isSubset(of: [NSURLErrorFailingURLErrorKey]))
        #expect(!Specs.dumped(failure as Any).contains(Answers.key))
        #expect(!String(reflecting: dropped as NSError).contains(Answers.key))
        // The stand-in was sent the key, so there was one to leave behind.
        #expect(StandIn.seen.first?.header("Authorization") == "Bearer " + Answers.key)
    }

    @Test func whatTheSystemsErrorCarriesStaysBehind() throws {
        // This one holds, beside its address, something that would give the key away if it came along.
        let address = try #require(URL(string: ApiVersion.origin + "/audit/public-key"))
        let system = URLError(.networkConnectionLost, userInfo: [
            NSURLErrorFailingURLErrorKey: address,
            "_NSURLErrorFailingURLSessionTaskErrorKey": "Bearer " + Answers.key,
        ])
        let failed = try Specs.client().configuration.failing(.error(-1, nil, nil, system))
        switch failed {
        case let .error(_, _, _, cause):
            let kept = try #require(cause as? URLError)
            #expect(kept.code == .networkConnectionLost)
            #expect(kept.failingURL == address)
            #expect(Set((kept as NSError).userInfo.keys) == [NSURLErrorFailingURLErrorKey])
            #expect(!Specs.dumped(cause).contains(Answers.key))
        }
    }

    @Test(
        "An answer that can't be read, an empty one too, fails with its status and nothing of it",
        arguments: [
            (200, ""),
            (200, "not JSON"),
            (200, #"{"url":"\#(Answers.part)"}"#),
            (502, "<p>\(Answers.part)</p>"),
            (403, #"{"error":"\#(Answers.part)"}"#),
        ]
    )
    func anAnswerThatCantBeReadFailsWithNoneOfIt(status: Int, body: String) async throws {
        StandIn.begin(.json(status, body))
        let client = try Specs.client()
        let failure = await Specs.failure { try await client.getAuditPublicKey() }
        var kept = true
        var cause: Error?
        if case let .error(seen, data, response, why)? = failure {
            kept = seen != status || data != nil || response != nil
            cause = why
        }
        #expect(!kept)
        #expect(cause as? XipDriveError == .unreadableAnswer)
        #expect(!Specs.dumped(failure as Any).contains(Answers.part))
    }

    @Test(
        "A download answers only the redirect's address",
        arguments: [(200, Answers.location), (302, ""), (204, "")]
    )
    func aDownloadWithNoRedirectFails(status: Int, location: String) async throws {
        StandIn.begin(.of(status, Data(), location.isEmpty ? [:] : ["Location": location]))
        let client = try Specs.client()
        let failure = await Specs.failure { try await client.getFileContent(fileId: Answers.id) }
        guard case let .error(seen, data, response, cause)? = failure else {
            Issue.record("The download went through.")
            return
        }
        #expect(seen == status)
        #expect(data == nil && response == nil)
        #expect(cause as? XipDriveError == .unreadableAnswer)
        #expect(StandIn.seen.count == 1)
    }

    @Test(
        "The audit trail is JSON objects, one a line, or nothing",
        arguments: ["<p>Sign in</p>", "{}\n[1]\n", "{}\n{"]
    )
    func anotherPagesTextIsNotTheAuditTrail(body: String) async throws {
        StandIn.begin(.of(200, Data(body.utf8), ["Content-Type": "application/x-ndjson"]))
        let client = try Specs.client()
        let failure = await Specs.failure { try await client.listAuditEvents() }
        guard case let .error(status, data, _, cause)? = failure else {
            Issue.record("The text was handed back as the trail.")
            return
        }
        #expect(status == 200)
        #expect(data == nil)
        #expect(cause as? XipDriveError == .unreadableAnswer)
    }

    @Test func aNameHoldingALineSeparatorLeavesItsLineWhole() async throws {
        let trail = "{\"name\":\"a\u{2028}b\u{2029}c\u{85}d\"}\n{\"seq\":2}\n"
        StandIn.begin(.of(200, Data(trail.utf8), ["Content-Type": "application/x-ndjson"]))
        let lines = try await Specs.client().listAuditEvents()
        #expect(lines == trail)
    }

    @Test func aCallCancelledBeforeItsSentSaysSo() async throws {
        StandIn.begin(.json(200, "{}"))
        let client = try Specs.client()
        let call = Task { () -> ErrorResponse? in
            withUnsafeCurrentTask { $0?.cancel() }
            return await Specs.failure { try await client.getAuditPublicKey() }
        }
        let failure = await call.value
        guard case let .error(_, data, response, cause)? = failure else {
            Issue.record("The call went through.")
            return
        }
        #expect(cause is CancellationError)
        #expect(data == nil && response == nil)
        #expect(StandIn.seen.isEmpty)
    }

    @Test func anItemAtTheTopOfItsSpaceIsRead() async throws {
        let item = #"""
            {"id":"i","type":"file","space_id":"s","parent_id":null,"name":"report.txt",
            "created_at":"\#(Answers.at)","size_bytes":1,"media_type":"text/plain","doc_type":null,
            "scan":"clean"}
            """#
        StandIn.begin(.json(200, item))
        let read = try await Specs.client().getItem(itemId: Answers.id)
        #expect(read.parentId == nil)
    }

    @Test func aLastImportOfAFileTheKeyMayNotDownloadIsRead() async throws {
        let sets = #"""
            {"data":[{"id":"a","name":"Rows","key_keyword_id":"k","keyword_ids":["k"],"row_count":1,
            "last_import":{"at":"\#(Answers.at)","item_id":null,"row_count":1},"importing":false}],
            "has_more":false,"next_cursor":null,"previous_cursor":null}
            """#
        StandIn.begin(.json(200, sets))
        let listed = try await Specs.client().listAutofillSets()
        let last = try #require(listed.data.first?.lastImport)
        #expect(last.rowCount == 1)
        #expect(last.itemId == nil)
    }

    @Test func anEmptyAuditTrailIsRead() async throws {
        StandIn.begin(.of(200, Data(), ["Content-Type": "application/x-ndjson"]))
        let lines = try await Specs.client().listAuditEvents()
        #expect(lines == "")
    }
}
