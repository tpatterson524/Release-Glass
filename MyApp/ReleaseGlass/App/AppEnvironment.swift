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
    }
}
