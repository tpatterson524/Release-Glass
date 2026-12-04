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
import SwiftUI

/// Background syncing, provider status, and MusicBrainz contact configuration. Open with ⌘, once the app is running.
struct SettingsView: View {
    private enum Status: Equatable {
        case idle
        case working
        case ok(String)
        case failed(String)
    }

    @AppStorage("musicBrainzContact") private var musicBrainzContact = ""
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @State private var status: Status = .idle
    @State private var opensAtLogin = LoginItem.isRegistered
    @State private var loginItemNeedsApproval = LoginItem.needsApproval
    @State private var loginItemError: String?

    var body: some View {
        Form {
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
        .onAppear(perform: refreshLoginItem)
        // Login Items can be changed in System Settings while this window stays open; check again on return.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginItem()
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