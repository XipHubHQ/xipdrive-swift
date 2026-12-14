import Foundation

/// What the SDK itself says: where a client can't be made, or where an answer can't be read. It holds
/// a line of words and nothing else: no request, no answer and no cause, since any of them may hold
/// the API key or an address that opens a file. A call that gets no answer fails with the system's
/// `URLError` instead.
public struct XipDriveError: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
    public let description: String

    public var errorDescription: String? { description }

    /// What making a `XipDriveClient` throws when it's given no API key.
    public static let noAPIKey = XipDriveError(description: "xipdrive: no API key")

    /// What making a `XipDriveClient` throws when a header can't carry the API key.
    public static let badAPIKey = XipDriveError(
        description: "xipdrive: the API key holds a space, a line break or a non-ASCII character"
    )

    /// What making a `XipDriveClient` throws when the base URL is not https.
    public static let baseURLNotHTTPS = XipDriveError(description: "xipdrive: the base URL is not https")

    /// What a call fails with where an answer came and can't be read.
    public static let unreadableAnswer = XipDriveError(description: "The answer could not be read.")
}
