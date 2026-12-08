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
import UserNotifications

enum NotificationDefaultsKey {
    static let enabled = "notificationsEnabled"
    static let hour = "notificationHour"
    static let minute = "notificationMinute"
    static let artistScope = "notificationArtistScope"
}

enum NotificationArtistScope: String, CaseIterable, Identifiable {
    case all
    case selected

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All Followed Artists"
        case .selected: "Selected Artists"
        }
    }
}

/// Schedules local macOS release-day notifications via `UNUserNotificationCenter`.
@MainActor
final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()
    private let modelContext: ModelContext
    private let defaults: UserDefaults

    init(modelContext: ModelContext, defaults: UserDefaults = .standard) {
        self.modelContext = modelContext
        self.defaults = defaults
    }

    var isGloballyEnabled: Bool {
        if defaults.object(forKey: NotificationDefaultsKey.enabled) == nil {
            return true
        }
        return defaults.bool(forKey: NotificationDefaultsKey.enabled)
    }

    var artistScope: NotificationArtistScope {
        guard let raw = defaults.string(forKey: NotificationDefaultsKey.artistScope),
              let scope = NotificationArtistScope(rawValue: raw) else {
            return .all
        }
        return scope
    }

    var preferredHour: Int {
        if defaults.object(forKey: NotificationDefaultsKey.hour) == nil {
            return 9
        }
        return defaults.integer(forKey: NotificationDefaultsKey.hour)
    }

    var preferredMinute: Int {
        if defaults.object(forKey: NotificationDefaultsKey.minute) == nil {
            return 0
        }
        return defaults.integer(forKey: NotificationDefaultsKey.minute)
    }

    /// Requests alert + sound permission if not yet determined. Returns true if authorized.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        guard isGloballyEnabled else { return false }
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

    /// Removes all pending release notifications from `UNUserNotificationCenter`.
    func removeAllPendingReleaseNotifications() async {
        let pending = await center.pendingNotificationRequests()
        let releaseIDs = pending.map(\.identifier).filter { $0.hasPrefix("release.") }
        if !releaseIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: releaseIDs)
        }
    }

    /// Reconciles pending notifications against all upcoming day-precise releases in SwiftData.
    func reconcileAll() async {
        guard isGloballyEnabled else {
            await removeAllPendingReleaseNotifications()
            return
        }

        let descriptor = FetchDescriptor<Release>(
            predicate: #Predicate { $0.isHidden == false }
        )
        guard let releases = try? modelContext.fetch(descriptor) else { return }

        let now = Date.now
        let calendar = Calendar.current
        let scope = artistScope
        let hour = preferredHour
        let minute = preferredMinute
        var validIdentifiers: Set<String> = []

        for release in releases {
            let identifier = Self.identifier(for: release.id)
            let artistEligible: Bool = switch scope {
            case .all:
                release.artist?.isFollowing == true
            case .selected:
                release.artist?.isFollowing == true && release.artist?.notificationsEnabled == true
            }

            guard
                artistEligible,
                release.datePrecision == .day,
                let releaseDate = release.releaseDate,
                let fireDate = Self.scheduledFireDate(
                    for: releaseDate,
                    hour: hour,
                    minute: minute,
                    calendar: calendar
                ),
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

    /// Fires at the user's chosen local hour and minute on the release date.
    private static func scheduledFireDate(
        for releaseDate: Date,
        hour: Int,
        minute: Int,
        calendar: Calendar
    ) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: releaseDate)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components)
    }
}