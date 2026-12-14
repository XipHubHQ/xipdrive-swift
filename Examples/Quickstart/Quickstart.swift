// Lists a team folder's folders and files with a key that reaches the folder. It only reads.
//
// Run it from a clone of this repository:
//
//   XIPDRIVE_API_KEY=xd_key_live_… XIPDRIVE_FOLDER_ID=… swift run Quickstart

import Foundation
import XipDriveSDK

@main
struct Quickstart {
    static func main() async {
        do {
            try await run(ProcessInfo.processInfo.environment)
        } catch {
            FileHandle.standardError.write(Data((words(of: error) + "\n").utf8))
            exit(1)
        }
    }

    /// Lists the folder the environment names, with its key. It is apart from `main`, which runs on
    /// the main actor, so that what it hands `list` stays where it was made.
    static func run(_ environment: [String: String]) async throws {
        let client = try XipDriveClient(apiKey: environment["XIPDRIVE_API_KEY"] ?? "")
        try await list(client, folderId: environment["XIPDRIVE_FOLDER_ID"] ?? "") { print($0) }
    }

    /// Says each item of the folder, a page at a time. The API's refusal stops it.
    static func list(_ client: XipDriveClient, folderId: String, say: (String) -> Void) async throws {
        var cursor: String?
        repeat {
            let page = try await client.listFolderItems(folderId: folderId, startingAfter: cursor)
            for item in page.data {
                say(item.type + "\t" + item.id + "\t" + item.name)
            }
            cursor = page.hasMore ? page.nextCursor : nil
        } while cursor != nil
    }

    /// What to say of an error: a refusal by its code.
    static func words(of error: any Error) -> String {
        guard let failed = error as? ErrorResponse else {
            return error.localizedDescription
        }
        if let refusal = failed.refusal {
            return "refused: " + refusal.code
        }
        switch failed {
        case let .error(_, _, _, cause):
            return cause.localizedDescription
        }
    }
}
