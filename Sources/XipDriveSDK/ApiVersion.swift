// Written by scripts/generate.sh from openapi.json's info.version and server and the settings'
// podVersion. Do not edit.

/// The version of XipDrive's API this SDK is made from, its own, and where the API answers.
public enum ApiVersion {
    /// The version of the API, which every request names in its Xip-Version header.
    public static let api = "2026-09-26"

    /// The version of this SDK, which every request names in its user agent.
    public static let sdk = "0.1.1"

    static let origin = "https://api.xipdrive.com"
}
