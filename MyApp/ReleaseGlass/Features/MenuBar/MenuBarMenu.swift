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

/// The menu behind the menu bar icon: when the library last synced, Sync Now, and ways back into
/// the app. It's there whenever the app is running, including when it opened hidden at login.
struct MenuBarMenu: View {
    let environment: AppEnvironment

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(status)

        Button("Sync Now") {
            Task { await environment.backgroundScheduler.runCycle() }
        }
        .disabled(environment.syncEngine.isSyncing)

        Divider()

        Button("Open Release Glass") { showMainWindow() }
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        CheckForUpdatesButton(updater: environment.updater)

        Divider()

        Button("Quit Release Glass") { NSApp.terminate(nil) }
    }

    /// An absolute time, because a menu isn't redrawn as time passes and "5 minutes ago" would go stale.
    private var status: String {
        let engine = environment.syncEngine
        if engine.isSyncing { return "Syncing…" }
        guard let last = engine.lastSyncedAt else { return "Not synced yet" }
        let when = Calendar.current.isDateInToday(last)
            ? last.formatted(date: .omitted, time: .shortened)
            : last.formatted(date: .abbreviated, time: .shortened)
        return "Last synced \(when)"
    }

    /// Brings back the main window: unhides the app, and reuses the open window rather than adding a second.
    private func showMainWindow() {
        NSApp.unhide(nil)
        NSApp.activate()
        let existing = NSApp.windows.first {
            $0.identifier?.rawValue.hasPrefix(ReleaseGlassApp.mainWindowID) == true
                && ($0.isVisible || $0.isMiniaturized)
        }
        if let existing {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: ReleaseGlassApp.mainWindowID)
        }
    }
}
