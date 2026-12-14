import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Puts the API key on each request to the API's address, and on no other, as the last thing before
/// the request is sent, so that nothing above it holds the key. The generated settings hold it as
/// their interceptor.
struct XipDriveSigner: OpenAPIInterceptor {
    private let base: String

    /// The one place the API key is kept: inside the function that puts it on a request. No field
    /// holds it, so a dump of a client's fields, the private ones too, finds no key.
    private let authorize: @Sendable (inout URLRequest) -> Void

    init(key: String, base: String) {
        self.base = base
        self.authorize = { request in
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
    }

    func intercept<T>(
        urlRequest: URLRequest,
        urlSession: URLSessionProtocol,
        requestBuilder: RequestBuilder<T>,
        completion: @escaping (Result<URLRequest, Error>) -> Void
    ) {
        guard urlRequest.url?.absoluteString.hasPrefix(base + "/") == true else {
            completion(.success(urlRequest))
            return
        }
        var signed = urlRequest
        authorize(&signed)
        signed.setValue(ApiVersion.api, forHTTPHeaderField: "Xip-Version")
        signed.setValue("xipdrive-swift/" + ApiVersion.sdk, forHTTPHeaderField: "User-Agent")
        completion(.success(signed))
    }

    /// A call is never made again for the caller: it doesn't know which call makes something.
    func retry<T>(
        urlRequest: URLRequest,
        urlSession: URLSessionProtocol,
        requestBuilder: RequestBuilder<T>,
        data: Data?,
        response: URLResponse?,
        error: Error,
        completion: @escaping (OpenAPIInterceptorRetry) -> Void
    ) {
        completion(.dontRetry)
    }
}
