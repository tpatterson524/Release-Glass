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

import SwiftData
import SwiftUI

@main
struct ReleaseGlassApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    private let environment: AppEnvironment

    init() {
        do {
            let container = try Persistence.makeContainer()
            environment = AppEnvironment(container: container)
        } catch {
            fatalError("Could not open the local store: \(error)")
        }
        // Syncing starts with the app, not its window, which isn't shown when it opens at login.
        environment.backgroundScheduler.start()
    }

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            MainContentView()
                .environment(environment)
                .environment(environment.syncEngine)
        }
        .modelContainer(environment.container)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: environment.updater)
            }
            CommandGroup(after: .newItem) {
                Button("Follow Artist…") {
                    NotificationCenter.default.post(name: .openArtistSearch, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .modelContainer(environment.container)
        }

        MenuBarExtra("Release Glass", systemImage: "music.note.list", isInserted: $showMenuBarIcon) {
            MenuBarMenu(environment: environment)
        }
    }
}
