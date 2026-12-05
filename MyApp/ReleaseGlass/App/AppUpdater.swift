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
import Sparkle
import SwiftUI

/// Sparkle, for the copies that update themselves.
///
/// Only a published release does. `scripts/release.sh` builds with `SPARKLE_FEED_URL` set, which
/// fills `SUFeedURL` in Config/Info.plist. A build from Xcode leaves the feed empty, so it starts
/// no updater and **Check for Updates…** stays disabled. That copy has the same bundle id as an
/// installed release, and therefore the same Sparkle preferences. With automatic installs on,
/// it would otherwise be replaced by the published app when it quit.
///
/// Sparkle then checks GitHub once a day (`SUScheduledCheckInterval`) and shows each new release
/// with its notes. It only accepts an appcast and a zip that are both signed with the key in
/// `SUPublicEDKey`.
@MainActor
@Observable
final class AppUpdater {
    /// True while Sparkle is ready to start a check; false during a check or when updates are off.
    private(set) var canCheckForUpdates = false

    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init(bundle: Bundle = .main) {
        let feed = (bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !feed.isEmpty else {
            controller = nil
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let canCheck = updater.canCheckForUpdates
            guard let self else { return }
            Task { @MainActor in self.canCheckForUpdates = canCheck }
        }
    }

    /// Whether this copy updates itself at all (a published release) or not (a local build).
    var updatesItself: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

/// **Release Glass ▸ Check for Updates…**, disabled in local builds and while a check is running.
struct CheckForUpdatesButton: View {
    let updater: AppUpdater

    var body: some View {
        Button("Check for Updates…") {
            updater.checkForUpdates()
        }
        .disabled(!updater.canCheckForUpdates)
    }
}
