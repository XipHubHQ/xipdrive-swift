import Foundation
import Testing

/// No credential reaches a spec: scripts/test.sh strips every variable shaped like one, or named for
/// XipDrive, before the specs start.
struct EnvironmentSpecs {
    @Test func noCredentialReachesASpec() {
        let shaped = [
            "TOKEN", "SECRET", "PASSWORD", "CREDENTIAL", "AUTH", "APIKEY", "API_KEY", "COOKIE", "PRIVATE",
        ]
        let left = ProcessInfo.processInfo.environment.keys.filter { key in
            let name = key.uppercased()
            return shaped.contains { name.contains($0) }
                || name.hasSuffix("_KEY") || name.hasSuffix("_KEYS") || name.hasPrefix("XIPDRIVE_")
        }
        #expect(left.isEmpty, "Run the specs with scripts/test.sh, which strips \(left.sorted()).")
    }
}
