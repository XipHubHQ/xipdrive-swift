import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Calls XipDrive's API. Each request to the API carries the key as Authorization, and Xip-Version
/// with the version of the document. A call that makes something takes the Idempotency-Key you make;
/// the client makes up none. No redirect is followed, and no call is made again for you.
///
/// A call that fails throws an `ErrorResponse`. Where the API refused it, `refusal` is what the API
/// said, whose code is the one to branch on.
public final class XipDriveClient: Sendable {
    /// The seconds a call may take, unless you say.
    public static let timeoutSeconds: TimeInterval = 90

    let configuration: XipDriveConfiguration

    /// Makes a client from your API key.
    ///
    /// - Parameters:
    ///   - apiKey: your API key
    ///   - baseURL: where the API answers, https://api.xipdrive.com unless you name another. Your key
    ///     is sent to that address alone, over https, or over http on localhost.
    ///   - timeout: the seconds a call may take
    /// - Throws: `XipDriveError` where no key is given, a header can't carry it, or the base URL is
    ///   not https.
    public convenience init(
        apiKey: String,
        baseURL: URL? = nil,
        timeout: TimeInterval = XipDriveClient.timeoutSeconds
    ) throws(XipDriveError) {
        try self.init(apiKey: apiKey, baseURL: baseURL, timeout: timeout, standIn: [])
    }

    /// - Parameter standIn: the protocol classes the client's session sends through in place of the
    ///   network, which the specs give.
    init(
        apiKey: String,
        baseURL: URL?,
        timeout: TimeInterval,
        standIn: [AnyClass]
    ) throws(XipDriveError) {
        if apiKey.isEmpty {
            throw XipDriveError.noAPIKey
        }
        // A key is printable ASCII with no space, whole.
        if !apiKey.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) {
            throw XipDriveError.badAPIKey
        }
        let base = try XipDriveClient.address(baseURL)
        configuration = XipDriveConfiguration(base: base, key: apiKey, timeout: timeout, standIn: standIn)
    }

    /// Where a client calls, one slash at its end gone: https, or http on this machine, by its name
    /// or a loopback address written out, so that no name is looked up.
    static func address(_ baseURL: URL?) throws(XipDriveError) -> String {
        guard let baseURL else {
            return ApiVersion.origin
        }
        var given = baseURL.absoluteString
        if given.hasSuffix("/") {
            given.removeLast()
        }
        guard let parts = URLComponents(string: given), let host = parts.host, !host.isEmpty else {
            throw XipDriveError.baseURLNotHTTPS
        }
        let scheme = parts.scheme?.lowercased()
        if scheme == "https" || (scheme == "http" && isLoopback(host)) {
            return given
        }
        throw XipDriveError.baseURLNotHTTPS
    }

    private static func isLoopback(_ host: String) -> Bool {
        if host == "localhost" || host == "::1" || host == "[::1]" {
            return true
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.first == "127" && parts.allSatisfy { UInt8($0) != nil }
    }

    /// Every call goes through here, so that nothing a failure holds is more than its caller may see.
    func call<Answer>(
        _ operation: () async throws(ErrorResponse) -> Answer
    ) async throws(ErrorResponse) -> Answer {
        do throws(ErrorResponse) {
            return try await operation()
        } catch {
            throw configuration.failing(error)
        }
    }

    /// Get a file's content: answers its signed address, which works for 15 minutes with no key.
    public func getFileContent(
        fileId: String,
        acknowledgeUnscannable: XipDriveAPI.AcknowledgeUnscannable_getFileContent? = nil
    ) async throws(ErrorResponse) -> URL {
        let status: Int
        do throws(ErrorResponse) {
            status = try await XipDriveAPI.getFileContentWithRequestBuilder(
                fileId: fileId,
                acknowledgeUnscannable: acknowledgeUnscannable,
                apiConfiguration: configuration
            ).execute().statusCode
        } catch {
            // The redirect is the answer. The session follows none, so it arrives as it is.
            if case let .error(302, _, response, _) = error,
               let location = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"),
               let address = URL(string: location) {
                return address
            }
            throw configuration.failing(error)
        }
        // A success that isn't the redirect is no address.
        throw ErrorResponse.error(status, nil, nil, XipDriveError.unreadableAnswer)
    }

    /// List the audit trail: answers its JSON lines as they came, each a JSON object.
    public func listAuditEvents(after: Int64? = nil, limit: Int? = nil) async throws(ErrorResponse) -> String {
        let (status, data) = try await call { () async throws(ErrorResponse) -> (Int, Data?) in
            let response = try await XipDriveAPI.listAuditEventsWithRequestBuilder(
                after: after,
                limit: limit,
                apiConfiguration: configuration
            ).execute()
            return (response.statusCode, response.bodyData)
        }
        // Another page's, answered as a success, is not handed back as the trail.
        let bytes = data ?? Data()
        guard let lines = String(data: bytes, encoding: .utf8), XipDriveClient.areObjects(bytes) else {
            throw ErrorResponse.error(status, nil, nil, XipDriveError.unreadableAnswer)
        }
        return lines
    }

    /// Whether each line is a JSON object, or blank. A line ends at the byte 0x0A alone: a name may
    /// hold U+2028 or another of the characters Unicode also breaks a line at, as JSON allows.
    private static func areObjects(_ lines: Data) -> Bool {
        lines.split(separator: 0x0A).allSatisfy { line in
            line.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }
                || (try? JSONSerialization.jsonObject(with: Data(line))) is [String: Any]
        }
    }
}

extension ErrorResponse {
    /// What the API said where it refused the call: its code, which is the one to branch on, and its
    /// details; nil where the error is no refusal of the API's, as where no answer came.
    public var refusal: ApiErrorObject? {
        guard case let .error(_, data?, _, cause) = self,
              let builder = cause as? DecodableRequestBuilderError,
              case .unsuccessfulHTTPStatusCode = builder,
              case let .success(body) = CodableHelper().decode(ApiError.self, from: data)
        else {
            return nil
        }
        return body.error
    }
}
