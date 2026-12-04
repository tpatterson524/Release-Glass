import Foundation

/// Periodically refreshes followed artists in the background and updates scheduled notifications.
@MainActor
@Observable
final class BackgroundScheduler {
    private(set) var isRunning = false

    private let syncEngine: ReleaseSyncEngine
    private let notifications: NotificationScheduler
    private let interval: Duration
    private var loopTask: Task<Void, Never>?

    init(
        syncEngine: ReleaseSyncEngine,
        notifications: NotificationScheduler,
        interval: Duration = .seconds(4 * 3600) // Every 4 hours
    ) {
        self.syncEngine = syncEngine
        self.notifications = notifications
        self.interval = interval
    }

    func start() {
        guard loopTask == nil else { return }
        isRunning = true

        loopTask = Task { [weak self] in
            guard let self else { return }
            _ = await self.notifications.requestAuthorizationIfNeeded()

            // Initial startup sync if we haven't synced in the last hour.
            let shouldSyncNow = self.syncEngine.lastSyncedAt.map {
                Date.now.timeIntervalSince($0) > 3600
            } ?? true

            if shouldSyncNow {
                await self.runCycle()
            } else {
                await self.notifications.reconcileAll()
            }

            while !Task.isCancelled {
                try? await Task.sleep(for: self.interval)
                guard !Task.isCancelled else { break }
                await self.runCycle()
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        isRunning = false
    }

    func runCycle() async {
        _ = await syncEngine.syncAll()
        await notifications.reconcileAll()
    }
}