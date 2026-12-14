import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What a spec has the stand-in answer: a status, headers and a body, or no answer at all.
struct StandInAnswer: Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data
    /// Where set, the stand-in answers with this failure in place of a response.
    var failure: URLError.Code?

    static func json(_ status: Int, _ body: String) -> StandInAnswer {
        of(status, Data(body.utf8), ["Content-Type": "application/json"])
    }

    static func of(_ status: Int, _ body: Data, _ headers: [String: String] = [:]) -> StandInAnswer {
        StandInAnswer(status: status, headers: headers, body: body, failure: nil)
    }

    static func failing(_ code: URLError.Code) -> StandInAnswer {
        StandInAnswer(status: 0, headers: [:], body: Data(), failure: code)
    }
}

/// A request as the stand-in saw it.
struct StandInRequest: Sendable {
    var url: URL
    var method: String
    var headers: [String: String]
    var body: Data

    func header(_ name: String) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }
}

/// The network, for the specs: the protocol class a client's session sends through in place of it.
/// It records each request it is given, and answers as the spec has it answer. The specs that use it
/// run one at a time, so that what it records is one spec's.
final class StandIn: URLProtocol, @unchecked Sendable {
    private final class Book: @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [StandInRequest] = []
        private var answering: @Sendable (StandInRequest) -> StandInAnswer = { _ in .json(200, "{}") }

        func reset(_ next: @escaping @Sendable (StandInRequest) -> StandInAnswer) {
            lock.withLock {
                requests = []
                answering = next
            }
        }

        func answer(_ request: StandInRequest) -> StandInAnswer {
            lock.withLock {
                requests.append(request)
                return answering(request)
            }
        }

        var seen: [StandInRequest] {
            lock.withLock { requests }
        }
    }

    private static let book = Book()

    /// Starts a spec: forgets what was seen, and answers each request as `answering` says.
    static func begin(answering: @escaping @Sendable (StandInRequest) -> StandInAnswer) {
        book.reset(answering)
    }

    /// Starts a spec in which every request gets the same answer.
    static func begin(_ answer: StandInAnswer) {
        book.reset { _ in answer }
    }

    /// Each request seen since the spec began, in the order they came.
    static var seen: [StandInRequest] { book.seen }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let answer = Self.book.answer(StandInRequest(
            url: url,
            method: request.httpMethod ?? "GET",
            headers: request.allHTTPHeaderFields ?? [:],
            body: sentBody()
        ))
        if let failure = answer.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        guard let response = HTTPURLResponse(
            url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// Nothing to stop: `startLoading` gives each answer whole.
    override func stopLoading() {}

    /// A session hands a protocol a request's body as a stream.
    private func sentBody() -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 {
                break
            }
            body.append(buffer, count: count)
        }
        return body
    }
}
