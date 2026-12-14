// The API's document, openapi.json at the repository's root, as far as the specs read it: each
// operation the SDK offers, what its request is made of, and the document's own examples.

import Foundation

struct OfferedOperation: Sendable {
    let id: String
    let method: String
    let path: String
    /// Each query parameter's name, with the values it takes where the document names them.
    let query: [String: [String]]
    /// Whether it takes an Idempotency-Key.
    let idempotent: Bool
    /// The document's example of the request's body, empty where it takes none.
    let request: Data
    let status: Int
    /// The document's example of the answer, empty where the answer has no body.
    let answer: Data
    let headers: [String: String]

    /// What a request sends that the document doesn't ask for, or lacks that it does.
    func misfits(of sent: StandInRequest) -> [String] {
        var found: [String] = []
        if sent.method != method {
            found.append("method \(sent.method)")
        }
        let parts = URLComponents(url: sent.url, resolvingAgainstBaseURL: false)
        let expected = "/" + path.split(separator: "/")
            .map { $0.hasPrefix("{") ? Answers.id : String($0) }
            .joined(separator: "/")
        if !sent.url.absoluteString.hasPrefix(Document.server + "/") || parts?.path != expected {
            found.append("address \(sent.url)")
        }
        let items = parts?.queryItems ?? []
        if items.map(\.name).sorted() != query.keys.sorted() {
            found.append("query \(items.map(\.name).sorted())")
        }
        for item in items {
            if let values = query[item.name], !values.isEmpty, !values.contains(item.value ?? "") {
                found.append("query value of \(item.name)")
            }
        }
        let headers: [(String, String?)] = [
            ("Authorization", "Bearer " + Answers.key),
            ("Xip-Version", Document.version),
            ("Idempotency-Key", idempotent ? Answers.once : nil),
            ("Content-Type", request.isEmpty ? nil : "application/json"),
        ]
        for (name, value) in headers where sent.header(name) != value {
            found.append("header \(name)")
        }
        if Document.canonical(sent.body) != Document.canonical(request) {
            found.append("body \(Document.canonical(sent.body))")
        }
        return found
    }
}

enum Document {
    /// The repository's root, three levels above this file.
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    static var version: String {
        (read()["info"] as? [String: Any])?["version"] as? String ?? ""
    }

    static var server: String {
        (read()["servers"] as? [[String: Any]])?.first?["url"] as? String ?? ""
    }

    /// Each operation the SDK offers: those the API key is taken by, but the pinning service's at
    /// /pins, which its own clients speak.
    static var offered: [OfferedOperation] {
        let document = read()
        let paths = document["paths"] as? [String: [String: Any]] ?? [:]
        var operations: [OfferedOperation] = []
        for (path, item) in paths where path != "/pins" && !path.hasPrefix("/pins/") {
            for (method, value) in item {
                guard let operation = value as? [String: Any], let id = operation["operationId"] as? String else {
                    continue
                }
                let security = (operation["security"] ?? document["security"]) as? [[String: Any]] ?? []
                if security.map({ $0.keys.sorted() }) != [["apiKey"]] {
                    continue
                }
                operations.append(read(operation, id: id, method: method, path: path, in: document))
            }
        }
        return operations.sorted { $0.id < $1.id }
    }

    /// The names of the public functions a source file declares.
    static func publicFunctions(in file: String) throws -> [String] {
        try String(contentsOf: repository.appendingPathComponent(file), encoding: .utf8)
            .split(separator: "\n")
            .compactMap { line -> String? in
                let words = line.trimmingCharacters(in: .whitespaces)
                guard words.hasPrefix("public func ") else {
                    return nil
                }
                return String(words.dropFirst("public func ".count).prefix { $0 != "(" && $0 != "<" })
            }
    }

    /// One spelling of a body, so that two that say the same compare equal.
    static func canonical(_ data: Data) -> String {
        guard !data.isEmpty,
              let value = try? JSONSerialization.jsonObject(with: data),
              let written = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        else {
            return String(decoding: data, as: UTF8.self)
        }
        return String(decoding: written, as: UTF8.self)
    }

    /// The members of an example that what was read and written again no longer has.
    static func lost(from example: Data, in written: Data) throws -> [String] {
        lost(
            from: try JSONSerialization.jsonObject(with: example),
            in: try JSONSerialization.jsonObject(with: written),
            at: "answer"
        )
    }

    private static func lost(from example: Any, in written: Any?, at place: String) -> [String] {
        if let object = example as? [String: Any] {
            let other = written as? [String: Any] ?? [:]
            return object.flatMap { name, value -> [String] in
                if value is NSNull {
                    return []
                }
                guard let kept = other[name] else {
                    return [place + "." + name]
                }
                return lost(from: value, in: kept, at: place + "." + name)
            }
        }
        if let list = example as? [Any] {
            let other = written as? [Any] ?? []
            if other.count != list.count {
                return [place + " has another count"]
            }
            return list.indices.flatMap { lost(from: list[$0], in: other[$0], at: "\(place)[\($0)]") }
        }
        return []
    }

    private static func read() -> [String: Any] {
        guard let data = try? Data(contentsOf: repository.appendingPathComponent("openapi.json")),
              let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            preconditionFailure("openapi.json could not be read.")
        }
        return document
    }

    /// What a member holds, followed where it is a reference.
    private static func followed(_ value: Any?, in document: [String: Any]) -> [String: Any] {
        let object = value as? [String: Any] ?? [:]
        guard let reference = object["$ref"] as? String else {
            return object
        }
        var found: Any? = document
        for part in reference.dropFirst("#/".count).split(separator: "/") {
            found = (found as? [String: Any])?[String(part)]
        }
        return followed(found, in: document)
    }

    private static func written(_ value: Any?) -> Data {
        guard let value, let data = try? JSONSerialization.data(withJSONObject: value) else {
            return Data()
        }
        return data
    }

    private static func read(
        _ operation: [String: Any],
        id: String,
        method: String,
        path: String,
        in document: [String: Any]
    ) -> OfferedOperation {
        var query: [String: [String]] = [:]
        var idempotent = false
        for parameter in (operation["parameters"] as? [Any] ?? []).map({ followed($0, in: document) }) {
            let name = parameter["name"] as? String ?? ""
            if parameter["in"] as? String == "query" {
                query[name] = followed(parameter["schema"], in: document)["enum"] as? [String] ?? []
            }
            if parameter["in"] as? String == "header" && name == "Idempotency-Key" {
                idempotent = true
            }
        }
        let body = followed(followed(operation["requestBody"], in: document)["content"], in: document)
        let request = written((body["application/json"] as? [String: Any])?["example"])
        let responses = operation["responses"] as? [String: Any] ?? [:]
        let status = responses.keys.filter { $0.hasPrefix("2") || $0 == "302" }.sorted().first ?? ""
        let response = followed(responses[status], in: document)
        let content = response["content"] as? [String: Any] ?? [:]
        var answer = Data()
        var headers: [String: String] = [:]
        if let json = content["application/json"] as? [String: Any] {
            answer = written(json["example"])
            headers["Content-Type"] = "application/json"
        }
        if let lines = content["application/x-ndjson"] as? [String: Any] {
            answer = Data((lines["example"] as? String ?? "").utf8)
            headers["Content-Type"] = "application/x-ndjson"
        }
        if status == "302" {
            headers["Location"] = Answers.location
        }
        return OfferedOperation(
            id: id,
            method: method.uppercased(),
            path: path,
            query: query,
            idempotent: idempotent,
            request: request,
            status: Int(status) ?? 0,
            answer: answer,
            headers: headers
        )
    }
}
