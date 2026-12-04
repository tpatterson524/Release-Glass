//
// Release Glass: a native macOS music discography and upcoming-release tracker.
// Copyright (C) 2026 Theo Patterson
//
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 3 of the License.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see <https://www.gnu.org/licenses/>.
//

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
