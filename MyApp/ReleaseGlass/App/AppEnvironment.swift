//
// Release Glass: a native macOS music discography and upcoming-release tracker.
// Copyright (C) 2026 tpatterson524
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

import Foundation
import SwiftData

@MainActor
@Observable
final class AppEnvironment {
    let container: ModelContainer
    let store: ReleaseStore
    let syncEngine: ReleaseSyncEngine
    let notifications: NotificationScheduler
    let backgroundScheduler: BackgroundScheduler
    let updater: AppUpdater

    init(container: ModelContainer) {
        self.container = container
        let store = ReleaseStore(modelContainer: container)
        let syncEngine = ReleaseSyncEngine(store: store)
        let notifications = NotificationScheduler(modelContext: container.mainContext)
        let backgroundScheduler = BackgroundScheduler(
            syncEngine: syncEngine,
            notifications: notifications
        )

        self.store = store
        self.syncEngine = syncEngine
        self.notifications = notifications
        self.backgroundScheduler = backgroundScheduler
        self.updater = AppUpdater()
    }
}
