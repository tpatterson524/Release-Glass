import SwiftData

enum Persistence {
    static let schema = Schema([Artist.self, Release.self])

    /// A local-only SwiftData store.
    ///
    /// `cloudKitDatabase: .none` and `groupContainer: .none` are explicit so the app never asks
    /// for an iCloud container or an App Group. Neither is available to a free Personal Team,
    /// and neither is needed here. The store lives in
    /// `~/Library/Application Support/` (or the app's sandbox container) as `ReleaseGlass.store`.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            "ReleaseGlass",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
