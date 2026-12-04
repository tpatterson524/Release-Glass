import Foundation
import SwiftData
import UserNotifications

/// Schedules local macOS release-day notifications via `UNUserNotificationCenter`.
@MainActor
final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// Requests alert + sound permission if not yet determined. Returns true if authorized.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    /// Reconciles pending notifications against all upcoming day-precise releases in SwiftData.
    func reconcileAll() async {
        let descriptor = FetchDescriptor<Release>(
            predicate: #Predicate { $0.isHidden == false }
        )
        guard let releases = try? modelContext.fetch(descriptor) else { return }

        let now = Date.now
        let calendar = Calendar.current
        var validIdentifiers: Set<String> = []

        for release in releases {
            let identifier = Self.identifier(for: release.id)
            guard
                release.artist?.isFollowing == true,
                release.artist?.notificationsEnabled == true,
                release.datePrecision == .day,
                let releaseDate = release.releaseDate,
                let fireDate = Self.morningFireDate(for: releaseDate, calendar: calendar),
                fireDate > now
            else {
                continue
            }

            validIdentifiers.insert(identifier)
            await schedule(release: release, fireDate: fireDate, identifier: identifier, calendar: calendar)
        }

        // Remove stale or cancelled release notifications.
        let pending = await center.pendingNotificationRequests()
        let staleIDs = pending
            .map(\.identifier)
            .filter { $0.hasPrefix("release.") && !validIdentifiers.contains($0) }

        if !staleIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: staleIDs)
        }
    }

    private func schedule(
        release: Release,
        fireDate: Date,
        identifier: String,
        calendar: Calendar
    ) async {
        let content = UNMutableNotificationContent()
        content.title = release.artist?.name ?? "New Release"
        content.subtitle = "\(release.title) (\(release.type.displayName))"
        content.body = "Out today! Click to view in Release Glass."
        content.sound = .default
        content.userInfo = ["releaseID": release.id.uuidString]

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        try? await center.add(request)
    }

    private static func identifier(for releaseID: UUID) -> String {
        "release.\(releaseID.uuidString)"
    }

    /// Fires at 9:00 AM local time on the release date.
    private static func morningFireDate(for releaseDate: Date, calendar: Calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: releaseDate)
        components.hour = 9
        components.minute = 0
        components.second = 0
        return calendar.date(from: components)
    }
}