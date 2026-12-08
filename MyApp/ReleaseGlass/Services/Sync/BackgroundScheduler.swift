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

/// Keeps followed artists up to date and the release-day notifications in step with them.
///
/// It runs for as long as the app does, whether or not its window is open: once at launch, then
/// about every 4 hours. The repeating sync is an `NSBackgroundActivityScheduler` activity, so macOS
/// picks an efficient moment (not on a low battery, for example) and the timer keeps working while
/// the app is in the background. To keep syncing after a restart, the app can open at login
/// (Settings ▸ Background).
@MainActor
@Observable
final class BackgroundScheduler {
    private(set) var isRunning = false

    private let syncEngine: ReleaseSyncEngine
    private let notifications: NotificationScheduler
    private let interval: TimeInterval
    @ObservationIgnored private var activity: NSBackgroundActivityScheduler?
    @ObservationIgnored private var launchTask: Task<Void, Never>?

    /// The launch sync is skipped if a full sync finished more recently than this,
    /// for example when the app is relaunched after an update.
    static let launchSyncThreshold: TimeInterval = 3600

    init(
        syncEngine: ReleaseSyncEngine,
        notifications: NotificationScheduler,
        interval: TimeInterval = 4 * 3600 // Every 4 hours
    ) {
        self.syncEngine = syncEngine
        self.notifications = notifications
        self.interval = interval
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        launchTask = Task { [weak self] in
            guard let self else { return }
            if self.notifications.isGloballyEnabled {
                _ = await self.notifications.requestAuthorizationIfNeeded()
            }

            let syncedRecently = self.syncEngine.lastFullSyncAt.map {
                Date.now.timeIntervalSince($0) < Self.launchSyncThreshold
            } ?? false

            if syncedRecently {
                await self.notifications.reconcileAll()
            } else {
                await self.runCycle()
            }
        }

        let activity = NSBackgroundActivityScheduler(identifier: Self.activityIdentifier)
        activity.repeats = true
        activity.interval = interval
        activity.tolerance = interval / 4
        activity.qualityOfService = .utility
        // macOS calls this on a background queue; the sync itself runs on the main actor.
        activity.schedule { @Sendable [self] completion in
            let done = Completion(completion)
            Task { @MainActor in
                await self.runCycle()
                done.finish()
            }
        }
        self.activity = activity
    }

    func stop() {
        launchTask?.cancel()
        launchTask = nil
        activity?.invalidate()
        activity = nil
        isRunning = false
    }

    func runCycle() async {
        _ = await syncEngine.syncAll()
        await notifications.reconcileAll()
    }

    /// Re-schedules or clears pending release notifications immediately after Settings change.
    func reconcileNotifications() async {
        if notifications.isGloballyEnabled {
            _ = await notifications.requestAuthorizationIfNeeded()
        }
        await notifications.reconcileAll()
    }

    private static var activityIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "ReleaseGlass").sync"
    }
}

/// Carries `NSBackgroundActivityScheduler`'s completion handler to the main actor. macOS accepts
/// the call from any thread, and it's called exactly once.
private struct Completion: @unchecked Sendable {
    private let handler: NSBackgroundActivityScheduler.CompletionHandler
    init(_ handler: @escaping NSBackgroundActivityScheduler.CompletionHandler) { self.handler = handler }
    func finish() { handler(.finished) }
}