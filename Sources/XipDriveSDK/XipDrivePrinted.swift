import Foundation

// A part's upload address lets whoever holds it write that part, so `print`, `dump`, a string made of
// the part and a debugger's description show "*" where it is. Encoding the part keeps it, and you read
// it by its own property.

extension UploadPartsInner: CustomReflectable, CustomStringConvertible, CustomDebugStringConvertible {
    public var customMirror: Mirror {
        Mirror(self, children: ["partNumber": partNumber, "url": "*", "expiresAt": expiresAt])
    }

    public var description: String { "UploadPartsInner(partNumber: \(partNumber), url: *, expiresAt: \(expiresAt))" }

    public var debugDescription: String { description }
}

extension UploadPartUrlsPartsInner: CustomReflectable, CustomStringConvertible, CustomDebugStringConvertible {
    public var customMirror: Mirror {
        Mirror(self, children: ["partNumber": partNumber, "url": "*", "expiresAt": expiresAt])
    }

    public var description: String {
        "UploadPartUrlsPartsInner(partNumber: \(partNumber), url: *, expiresAt: \(expiresAt))"
    }

    public var debugDescription: String { description }
}
