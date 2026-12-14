import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers a redirect with none, so that the response is the answer and the request goes nowhere
/// else.
final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// The generated settings, made for one client: its address, a session of the SDK's own, and the
/// builder of each request. Each call of `XipDriveAPI` takes it as its `apiConfiguration`.
final class XipDriveConfiguration: XipDriveSDKAPIConfiguration, @unchecked Sendable {
    /// The session every request of this client goes through: ephemeral, with no cache, no cookies
    /// and no stored credentials, and following no redirect. It is the SDK's own, and the app's
    /// shared session is never used.
    let session: URLSession

    /// - Parameter standIn: the protocol classes a session sends through in place of the network,
    ///   which the specs give.
    init(base: String, key: String, timeout: TimeInterval, standIn: [AnyClass] = []) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        // The first is the longest wait between two pieces of data, the second the whole call.
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        if !standIn.isEmpty {
            configuration.protocolClasses = standIn
        }
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        super.init(
            basePath: base,
            requestBuilderFactory: XipDriveRequestBuilderFactory(),
            // A queue of its own: the main queue answers only where something runs it.
            apiResponseQueue: DispatchQueue(label: "com.xipdrive.sdk.answers"),
            interceptor: XipDriveSigner(key: key, base: base)
        )
        // CodableHelper makes each of its coders when it's first read, with no lock, and a client's
        // calls can run at once: both are read here, before any call.
        _ = codableHelper.jsonEncoder
        _ = codableHelper.jsonDecoder
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    /// What a call fails with. Every call of `XipDriveClient` passes its failure through here.
    ///
    /// The answer stays with a refusal of the API's alone. Any other answer, whatever its status,
    /// goes with its status and "The answer could not be read.", and none of its bytes, its headers
    /// or its cause, which may hold an address or a key. The system's own error holds more than its
    /// caller needs, which may lead back to the request and so to the key, so it goes on as a
    /// `URLError` of its code and the address it failed at, and nothing else. A call cancelled before
    /// it was sent got no answer, and its `CancellationError`, which holds nothing, goes on as it is.
    func failing(_ failure: ErrorResponse) -> ErrorResponse {
        if failure.refusal != nil {
            return failure
        }
        switch failure {
        case let .error(status, _, _, cause):
            if cause is CancellationError {
                return .error(status, nil, nil, cause)
            }
            let system = cause as NSError
            if system.domain == NSURLErrorDomain {
                let address = system.userInfo[NSURLErrorFailingURLErrorKey] as? URL
                let kept: [String: Any] = address.map { [NSURLErrorFailingURLErrorKey: $0] } ?? [:]
                // Linux makes no code of a number it has no name for, where Apple takes any.
                let code: URLError.Code? = URLError.Code(rawValue: system.code)
                return .error(status, nil, nil, URLError(code ?? .unknown, userInfo: kept))
            }
            return .error(status, nil, nil, XipDriveError.unreadableAnswer)
        }
    }
}

struct XipDriveRequestBuilderFactory: RequestBuilderFactory {
    func getNonDecodableBuilder<T>() -> RequestBuilder<T>.Type {
        XipDrivePlainRequestBuilder<T>.self
    }

    func getBuilder<T: Decodable>() -> RequestBuilder<T>.Type {
        XipDriveRequestBuilder<T>.self
    }
}

/// The session of the settings a builder was made with. These builders are made only by a
/// XipDriveConfiguration's factory, so a builder with other settings is a fault in the SDK itself.
private func session(of configuration: XipDriveSDKAPIConfiguration) -> URLSessionProtocol {
    guard let own = configuration as? XipDriveConfiguration else {
        preconditionFailure()
    }
    return own.session
}

/// A request whose answer is read as a model.
final class XipDriveRequestBuilder<T: Decodable>: URLSessionDecodableRequestBuilder<T>, @unchecked Sendable {
    override func createURLSession() -> URLSessionProtocol {
        session(of: apiConfiguration)
    }
}

/// A request whose answer is no model.
final class XipDrivePlainRequestBuilder<T>: URLSessionRequestBuilder<T>, @unchecked Sendable {
    override func createURLSession() -> URLSessionProtocol {
        session(of: apiConfiguration)
    }
}
