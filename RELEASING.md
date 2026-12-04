# Releasing Release Glass

Published copies of Release Glass update themselves with [Sparkle](https://sparkle-project.org).
Each release is a tag `v<VERSION>` and a GitHub release that carries `Release-Glass-<VERSION>.zip`
and `appcast.xml`. Installed apps check
`https://github.com/tpatterson524/Release-Glass/releases/latest/download/appcast.xml` once a day.
GitHub redirects that URL to the newest release that isn't a prerelease, so **creating the release
is what ships the update**. Sparkle compares `CFBundleVersion`, which the release sets from
`VERSION`, so bump `VERSION` every release.

`scripts/release.sh` does the whole job. It's adapted from
[agent-farm](https://github.com/djp3/agent-farm)'s release script.

## How updates are kept safe

- **Two signatures.** The zip and the appcast are both signed with the Sparkle EdDSA key. The
  app only accepts a signed feed (`SURequireSignedFeed`) and checks the zip's signature before
  unpacking it (`SUVerifyUpdateBeforeExtraction`). The public key is `SUPublicEDKey` in
  `Config/Info.plist`.
- **Developer ID and notarization.** Every release is signed with a Developer ID, uses the
  hardened runtime, and is notarized and stapled, so it opens like any other download.
- **Only releases update.** `SUFeedURL` in `Config/Info.plist` is `$(SPARKLE_FEED_URL)`, which is
  empty unless `release.sh` sets it. A copy built in Xcode starts no updater, and
  **Check for Updates…** stays greyed out. Otherwise a local build, which has the same bundle
  id and therefore the same Sparkle preferences as an installed release, could be replaced by
  the published app when it quit.
- **Sandbox.** The app is sandboxed, so Sparkle installs through its Installer XPC service
  (`SUEnableInstallerLauncherService`). The app reaches that service through the two Mach service
  names in `Config/ReleaseGlass.entitlements`. `release.sh` refuses a build that lost them, or
  lost the sandbox, while being re-signed.

## One-time setup

- **A Developer ID Application certificate** in the login keychain. `release.sh` uses the first
  one it finds, by certificate hash, so a renewed certificate with the same name isn't ambiguous.
  Set `CODESIGN_IDENTITY` to choose a different one.
- **Notarization credentials** as a notarytool keychain profile. The default name is
  `release-glass`:

      xcrun notarytool store-credentials release-glass --apple-id <apple id> --team-id <team id> --password <app-specific password>

  An existing profile for the same team works too: `NOTARY_PROFILE=<name> scripts/release.sh`.
  For an App Store Connect API key instead, set `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` and
  `NOTARY_KEY_FILE`.
- **The Sparkle signing key.** The private key is in the releaser's login keychain under the
  account `release-glass`, and its public half is `SUPublicEDKey` in `Config/Info.plist`:

      "$(scripts/sparkle_tools.sh)"/bin/generate_keys --account release-glass -p   # prints the public key that's in Info.plist

  **Back it up.** Installed apps trust this key and no other, and they can never learn a new one.
  If the key is lost, no installed copy can be updated again; people would have to download a
  new build by hand. If it leaks, someone who could also publish a release here could ship an
  update. Export it to a password manager or another safe place:

      "$(scripts/sparkle_tools.sh)"/bin/generate_keys --account release-glass -x sparkle_ed25519   # then store it and delete the file

  To release from another Mac, import it there with `generate_keys --account release-glass -f
  sparkle_ed25519`, or point `SPARKLE_PRIVATE_KEY_FILE` at the exported file. It must be a real
  file, not `-` or a pipe, because a release reads it three times.
- **`gh`** logged in with push access to the repository.

`scripts/sparkle_tools.sh` prints the folder with Sparkle's `generate_appcast`, `generate_keys` and
`sign_update`. Nothing is downloaded separately for them: they come with the Sparkle Swift
package that Xcode fetches into `build/SourcePackages`, and the script checks each tool against
its pinned SHA-256 every time it's used.

## Each release

    echo 1.0.1 > VERSION
    $EDITOR release-notes/1.0.1.md          # what's new, written for people who use the app
    git add VERSION release-notes && git commit -m "Release 1.0.1" && git push
    scripts/release.sh

To check that everything builds and signs without notarizing or publishing anything, run
`BUILD_ONLY=1 scripts/release.sh`.

The script stops before building if any of these is true: the working tree isn't clean
(`ALLOW_DIRTY=1` overrides, and the notes then say so), the tag or release already exists, the
release notes are missing, a Sparkle tool doesn't match its pinned hash, or the Sparkle key
isn't the one in `Config/Info.plist`.

It then:

1. Archives the app with `xcodebuild` (Release, using only the package versions in `Package.resolved`).
2. Re-signs it inside-out with the Developer ID, the hardened runtime and a secure timestamp
   (`scripts/sign_app.sh`). Sparkle's helpers are signed the way Sparkle's documentation
   describes, and the app keeps its entitlements.
3. Checks the built app: the feed URL, both signed-update settings, the Sparkle key, the version,
   the sandbox, and Sparkle's Mach service entitlements.
4. Notarizes with `notarytool --wait`, staples, and checks with `spctl`.
5. Zips with `ditto` and writes `appcast.xml` with `generate_appcast`, embedding the release notes
   so the feed's own signature covers them.
6. Refuses an appcast missing either signature (`scripts/check_appcast.py`), and verifies the
   feed signature with `sign_update --verify`.
7. Pushes, tags `v<VERSION>`, and creates the GitHub release with the zip and appcast. If
   publishing fails, the tag is removed again so a re-run starts clean.

To withdraw a bad release, delete it on GitHub. `latest` then falls back to the previous one.

The notes in `release-notes/<VERSION>.md` appear in two places. Sparkle shows them in its update
window, rendered as Markdown, and they're the body of the GitHub release. People who let Sparkle
install updates automatically never see the window, so the GitHub release is the record.

## Upgrading Sparkle

Change these three things together, then build and run `BUILD_ONLY=1 scripts/release.sh`:

1. The minimum version in `Release Glass.xcodeproj/project.xcproj` (`packages`). Update the pin in
   `Release Glass.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` with
   **File ▸ Packages ▸ Update to Latest Package Versions** in Xcode.
2. The pinned SHA-256 of each tool in `scripts/sparkle_tools.sh`, taken from that release's
   `Sparkle-for-Swift-Package-Manager.zip` (`bin/`).
3. `MyApp/LICENSE-Sparkle`, copied from the new package's `LICENSE`.
