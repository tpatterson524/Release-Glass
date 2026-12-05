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
import ServiceManagement

/// Opening Release Glass at login, through Apple's login-item service. It's off until turned on in
/// Settings ▸ Background, and can also be turned off in System Settings ▸ General ▸ Login Items.
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Registered, including when macOS is still waiting for the user to approve it.
    static var isRegistered: Bool { status == .enabled || status == .requiresApproval }

    /// Registered, but macOS is waiting for the user to allow it in Login Items.
    static var needsApproval: Bool { status == .requiresApproval }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Whether macOS opened the app as a login item. Only meaningful while the launch event is
    /// current, so call it from `applicationDidFinishLaunching`.
    static func isLoginLaunch() -> Bool {
        #if DEBUG
        // To try the login launch without logging out: pass -SimulateLoginLaunch YES.
        if UserDefaults.standard.bool(forKey: "SimulateLoginLaunch") { return true }
        #endif
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == AEEventID(kAEOpenApplication)
            && event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
                == OSType(keyAELaunchedAsLogInItem)
    }
}

/// Starts the app hidden when it opens at login, so it syncs in the background without putting a
/// window in front of you. Its menu bar or Dock icon brings it back.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if LoginItem.isLoginLaunch() {
            NSApp.hide(nil)
        }
    }
}
