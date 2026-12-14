/// What the specs make up. No value here is a real one.
enum Answers {
    static let key = "key-for-specs"
    static let otherKey = "another-for-specs"
    static let id = "01JCB5K2M3N4P5Q6R7S8T9V0W1"
    static let at = "2026-11-02T14:05:09.100Z"
    static let once = "made-once-1"
    static let location = "https://storage.example.com/content?signature=example"
    static let part = "https://storage.example.com/part?signature=example-part"

    static func refusal(_ code: String) -> String {
        #"{"error":{"code":"\#(code)","details":[],"request_id":"req_spec","doc_url":"https://example.com/errors"}}"#
    }
}
