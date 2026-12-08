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

import AppKit
import SwiftData
import SwiftUI
import UserNotifications

/// Background syncing, notification preferences, provider status, and MusicBrainz contact configuration. Open with ⌘, once the app is running.
struct SettingsView: View {
    private enum Status: Equatable {
        case idle
        case working
        case ok(String)
        case failed(String)
    }

    @Environment(\.modelContext) private var modelContext
    @Query(
        filter: #Predicate<Artist> { $0.isFollowing == true },
        sort: \Artist.sortName
    ) private var followedArtists: [Artist]

    @AppStorage("musicBrainzContact") private var musicBrainzContact = ""
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @AppStorage(NotificationDefaultsKey.enabled) private var notificationsEnabled = true
    @AppStorage(NotificationDefaultsKey.hour) private var notificationHour = 9
    @AppStorage(NotificationDefaultsKey.minute) private var notificationMinute = 0
    @AppStorage(NotificationDefaultsKey.artistScope) private var notificationArtistScopeRaw = NotificationArtistScope.all.rawValue

    @State private var status: Status = .idle
    @State private var opensAtLogin = LoginItem.isRegistered
    @State private var loginItemNeedsApproval = LoginItem.needsApproval
    @State private var loginItemError: String?
    @State private var systemNotificationStatus: UNAuthorizationStatus = .notDetermined

    private var artistScope: NotificationArtistScope {
        NotificationArtistScope(rawValue: notificationArtistScopeRaw) ?? .all
    }

    private var notificationTimeBinding: Binding<Date> {
        Binding(
            get: {
                var components = Calendar.current.dateComponents([.year, .month, .day], from: .now)
                components.hour = notificationHour
                components.minute = notificationMinute
                return Calendar.current.date(from: components) ?? .now
            },
            set: { newDate in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                notificationHour = components.hour ?? 9
                notificationMinute = components.minute ?? 0
                scheduleReconcile()
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Enable release-day notifications", isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { _, _ in
                        scheduleReconcile()
                    }

                if notificationsEnabled && systemNotificationStatus == .denied {
                    HStack {
                        Label("Notifications are blocked in macOS System Settings.", systemImage: "bell.slash.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Open Settings") {
                            openSystemNotificationSettings()
                        }
                    }
                }

                if notificationsEnabled {
                    DatePicker(
                        "Notification time",
                        selection: notificationTimeBinding,
                        displayedComponents: .hourAndMinute
                    )

                    Picker("Notify for", selection: $notificationArtistScopeRaw) {
                        ForEach(NotificationArtistScope.allCases) { scope in
                            Text(scope.label).tag(scope.rawValue)
                        }
                    }
                    .onChange(of: notificationArtistScopeRaw) { _, _ in
                        scheduleReconcile()
                    }

                    if artistScope == .selected {
                        selectedArtistsList
                    }
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Sends a local macOS alert on the morning an upcoming release with an exact release date drops.")
            }

            Section {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                if loginItemNeedsApproval {
                    HStack {
                        Text("Waiting for your approval in Login Items.")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items") { LoginItem.openSystemSettings() }
                    }
                }
                if let loginItemError {
                    Label(loginItemError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
                Toggle("Show in menu bar", isOn: $showMenuBarIcon)
            } header: {
                Text("Background")
            } footer: {
                Text("Release Glass checks for new releases about every 4 hours while it's running, even with its window closed. Quitting stops the checks. Open it at login to keep checking after a restart: it starts hidden, and its menu bar or Dock icon brings it back.")
            }

            Section {
                LabeledContent("Catalog Source") {
                    Label("Apple iTunes Search API", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                LabeledContent("Authentication") {
                    Text("None required")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("iTunes Catalog")
            } footer: {
                Text("Provides discographies, exact release dates, and 1000×1000 cover artwork out of the box with no login or API keys.")
            }

            Section {
                TextField("Contact email or URL", text: $musicBrainzContact)
                HStack {
                    Button("Test connections") { Task { await test() } }
                        .disabled(status == .working)
                    statusView
                }
            } header: {
                Text("MusicBrainz")
            } footer: {
                Text("Supplies canonical artist IDs, release types (Album/EP/Single), and early announced release dates. Sent in the User-Agent header as required by MusicBrainz.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .onAppear {
            refreshLoginItem()
            Task { await refreshNotificationStatus() }
        }
        // Login Items & Notification permissions can be changed in System Settings while this window stays open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginItem()
            Task { await refreshNotificationStatus() }
        }
    }

    @ViewBuilder
    private var selectedArtistsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                let enabledCount = followedArtists.filter(\.notificationsEnabled).count
                Text("\(enabledCount) of \(followedArtists.count) artists enabled")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("All") {
                    setAllArtistsNotifications(true)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(followedArtists.isEmpty)

                Text("·")
                    .foregroundStyle(.secondary)

                Button("None") {
                    setAllArtistsNotifications(false)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(followedArtists.isEmpty)
            }

            if followedArtists.isEmpty {
                Text("Follow an artist first to customize per-artist alerts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(followedArtists) { artist in
                            Toggle(artist.name, isOn: Binding(
                                get: { artist.notificationsEnabled },
                                set: { newValue in
                                    artist.notificationsEnabled = newValue
                                    try? modelContext.save()
                                    scheduleReconcile()
                                }
                            ))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
            }
        }
        .padding(.top, 4)
    }

    private func setAllArtistsNotifications(_ enabled: Bool) {
        for artist in followedArtists {
            artist.notificationsEnabled = enabled
        }
        try? modelContext.save()
        scheduleReconcile()
    }

    private func scheduleReconcile() {
        Task {
            let scheduler = NotificationScheduler(modelContext: modelContext)
            if notificationsEnabled {
                _ = await scheduler.requestAuthorizationIfNeeded()
            }
            await scheduler.reconcileAll()
            await refreshNotificationStatus()
        }
    }

    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        systemNotificationStatus = settings.authorizationStatus
    }

    private func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            try LoginItem.setEnabled(enabled)
        } catch {
            loginItemError = error.localizedDescription
        }
        refreshLoginItem()
    }

    /// Re-reads the login item's state from macOS.
    private func refreshLoginItem() {
        opensAtLogin = LoginItem.isRegistered
        loginItemNeedsApproval = LoginItem.needsApproval
    }

    @ViewBuilder
    private var statusView: some View {
        switch status {
        case .idle:
            EmptyView()
        case .working:
            ProgressView().controlSize(.small)
        case .ok(let message):
            Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }

    /// Tests iTunes Search API first, then MusicBrainz if a contact string is provided.
    private func test() async {
        status = .working
        let itunes = ITunesSearchProvider()

        var report: [String] = []
        do {
            let artists = try await itunes.searchArtists(matching: "Daft Punk")
            report.append("iTunes OK (\(artists.count) results)")
        } catch {
            status = .failed("iTunes: \(error.localizedDescription)")
            return
        }

        let contact = musicBrainzContact.trimmingCharacters(in: .whitespacesAndNewlines)
        if contact.isEmpty {
            report.append("MusicBrainz skipped (add a contact)")
        } else {
            do {
                let match = try await MusicBrainzProvider(contact: contact).resolveArtist(named: "Daft Punk")
                report.append(match == nil ? "MusicBrainz reachable, no match" : "MusicBrainz OK")
            } catch {
                status = .failed("MusicBrainz: \(error.localizedDescription)")
                return
            }
        }
        status = .ok(report.joined(separator: " · "))
    }
}