#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Adapted from agent-farm (https://github.com/djp3/agent-farm).
#
# Cut a release of Release Glass and publish it where Sparkle looks for it.
#
#   scripts/release.sh                 # build, sign, notarize, publish
#   BUILD_ONLY=1 scripts/release.sh    # build and sign only: no notary, no tag, no release
#
# Reads VERSION, archives the app with Xcode, re-signs it with a Developer ID, notarizes and
# staples it, zips it, writes a Sparkle appcast signed with the release-glass EdDSA key, tags
# v<VERSION>, and creates the GitHub release with the zip and appcast.xml attached.
# The key signs twice: the zip, and the appcast itself, which the app only accepts when signed
# (SURequireSignedFeed in Config/Info.plist). The notes in release-notes/<VERSION>.md go into
# the appcast, where Sparkle's update window shows them, and onto the GitHub release.
# Installed apps poll https://github.com/<repo>/releases/latest/download/appcast.xml, so
# creating the release is what ships the update.
#
# One-time setup (RELEASING.md):
#   - a "Developer ID Application" certificate in the login keychain
#   - notarization credentials: a notarytool keychain profile (NOTARY_PROFILE, default release-glass)
#       xcrun notarytool store-credentials release-glass --apple-id <id> --team-id <team> --password <app-specific>
#     or NOTARY_KEY_ID / NOTARY_ISSUER_ID / NOTARY_KEY_FILE (an App Store Connect API key)
#   - the Sparkle key, in the login keychain under the account release-glass
#     or SPARKLE_PRIVATE_KEY_FILE pointing at an exported key. It must be a file: a release
#     reads the key three times (to check it's the app's, to sign, to verify).
#   - gh logged in with push access to the repo
set -euo pipefail
# A key file named relative to where this was called must still be found after we cd.
case "${SPARKLE_PRIVATE_KEY_FILE:-}" in ""|/*|-) ;; *) SPARKLE_PRIVATE_KEY_FILE="$PWD/$SPARKLE_PRIVATE_KEY_FILE" ;; esac
cd "$(dirname "$0")/.."

VERSION=$(tr -d '[:space:]' < VERSION)
TAG="v$VERSION"
REPO=${GITHUB_REPO:-tpatterson524/Release-Glass}
NOTARY_PROFILE=${NOTARY_PROFILE:-release-glass}
SPARKLE_ACCOUNT=${SPARKLE_ACCOUNT:-release-glass}
BUILD_ONLY=${BUILD_ONLY:-0}
PROJECT="Release Glass.xcodeproj"
SCHEME="Release Glass"
OUT=build/release
ARCHIVE=$OUT/ReleaseGlass.xcarchive
APP="$OUT/Release Glass.app"
ZIP=$OUT/Release-Glass-$VERSION.zip          # no spaces: GitHub renames assets that have them
NOTES=release-notes/$VERSION.md
FEED="https://github.com/$REPO/releases/latest/download/appcast.xml"

step() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
die() { echo "release: $*" >&2; exit 1; }

# What GitHub has for $TAG: "published", "draft", "absent", or "unknown" when it can't be told
# (gh failed for another reason, such as the network). gh release view finds drafts as well.
release_state() {
    local out
    if out=$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq '.isDraft' 2>&1); then
        case "$out" in
            true) echo draft ;;
            false) echo published ;;
            *) echo unknown ;;
        esac
    else
        case "$out" in
            *"release not found"*) echo absent ;;
            *) echo unknown ;;
        esac
    fi
}

# Remove $TAG from origin and locally. Fails if origin still has it afterwards.
untag() {
    git push --delete origin "$TAG" >/dev/null 2>&1 || true
    git tag -d "$TAG" >/dev/null 2>&1 || true
    ! git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1
}

step "preflight $TAG"
# Sign by certificate hash rather than by name: a keychain can hold two certificates with the
# same name (a renewed one beside the old), and codesign rejects an ambiguous name. The awk
# scripts read to the end rather than stopping at the first match: under pipefail, a
# `security` cut off while it still had lines to write would fail the pipeline.
IDENTITY=${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ && !n++ {print $2}')}
[ -n "$IDENTITY" ] || die "no 'Developer ID Application' identity in the keychain (or set CODESIGN_IDENTITY)"
IDENTITY_NAME=$(security find-identity -v -p codesigning | awk -F'"' -v h="$IDENTITY" '$0 ~ h && !n++ {print $2}')
DIRTY=$(git status --porcelain)
if [ -n "$DIRTY" ]; then
    [ "${ALLOW_DIRTY:-0}" = 1 ] || [ "$BUILD_ONLY" = 1 ] || die "working tree is not clean (ALLOW_DIRTY=1 overrides):
$DIRTY"
    echo "WARNING: building from a dirty tree; the release notes will say so" >&2
    NOTES_SUFFIX="

> Built from a dirty working tree (ALLOW_DIRTY=1); the tag may not reproduce this build."
else
    NOTES_SUFFIX=""
fi
if [ "$BUILD_ONLY" != 1 ]; then
    git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists locally; bump VERSION, or delete it if the previous attempt did not publish"
    git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1 && die "tag $TAG already exists on origin; bump VERSION first"
    case "$(release_state)" in
        absent) ;;
        draft) die "a draft release $TAG exists on GitHub (left by a failed run?); delete it (gh release delete $TAG --repo $REPO) and re-run" ;;
        published) die "release $TAG already exists on GitHub; bump VERSION first" ;;
        *) die "could not tell whether release $TAG exists on GitHub (is gh logged in and online?)" ;;
    esac
fi
[ -s "$NOTES" ] || die "no release notes in $NOTES; write what's new in $VERSION first (RELEASING.md)"
TOOLS=$(scripts/sparkle_tools.sh)
if [ "$BUILD_ONLY" != 1 ]; then
    if [ -n "${NOTARY_KEY_FILE:-}" ]; then
        NOTARY_ARGS=(--key "$NOTARY_KEY_FILE" --key-id "${NOTARY_KEY_ID:?NOTARY_KEY_ID}" --issuer "${NOTARY_ISSUER_ID:?NOTARY_ISSUER_ID}")
    else
        xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
            || die "no notarytool keychain profile '$NOTARY_PROFILE'; create it with: xcrun notarytool store-credentials $NOTARY_PROFILE ... (or set NOTARY_PROFILE to an existing one)"
        NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
    fi
fi
if [ -n "${SPARKLE_PRIVATE_KEY_FILE:-}" ]; then
    SPARKLE_KEY_ARGS=(--ed-key-file "$SPARKLE_PRIVATE_KEY_FILE")
else
    SPARKLE_KEY_ARGS=(--account "$SPARKLE_ACCOUNT")
fi
echo "identity: ${IDENTITY_NAME:-$IDENTITY} ($IDENTITY)"
echo "sparkle tools: $TOOLS"
# The key isn't used until the appcast is written, after the build and the notary. Check it
# now: a missing key, or one that isn't the app's, shouldn't cost a whole run to find.
if [ "$BUILD_ONLY" != 1 ]; then
    scripts/check_sparkle_key.sh "$TOOLS" "${SPARKLE_KEY_ARGS[@]}" || die "the Sparkle key is not usable; nothing was built"
fi

step "build"
# SPARKLE_FEED_URL is what makes this copy one that updates itself (Config/Info.plist).
rm -rf "$OUT"
mkdir -p "$OUT"
xcodebuild archive -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
    -derivedDataPath build/DerivedData-release -clonedSourcePackagesDirPath build/SourcePackages \
    -onlyUsePackageVersionsFromResolvedFile \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$VERSION" SPARKLE_FEED_URL="$FEED" \
    > "$OUT/xcodebuild.log" 2>&1 || { tail -40 "$OUT/xcodebuild.log" >&2; die "xcodebuild archive failed (full log: $OUT/xcodebuild.log)"; }
ditto "$ARCHIVE/Products/Applications/Release Glass.app" "$APP"
scripts/sign_app.sh "$APP" "$IDENTITY"

# Check that the built app has what was asked for. A copy without its feed would pass every
# check that follows (its appcast is signed and verifies all the same) and be published, and
# nobody who installed it would ever be offered another update. So check: the feed, both
# settings that make the app refuse an unsigned update, its key, and its version.
BUILT="$APP/Contents/Info.plist"
in_app() { /usr/libexec/PlistBuddy -c "Print :$1" "$BUILT" 2>/dev/null || true; }
in_source() { /usr/libexec/PlistBuddy -c "Print :$1" Config/Info.plist 2>/dev/null || true; }
[ "$(in_app SUFeedURL)" = "$FEED" ] || die "the built app's SUFeedURL is '$(in_app SUFeedURL)', not $FEED: installed, it would never update again"
for key in SURequireSignedFeed SUVerifyUpdateBeforeExtraction SUEnableInstallerLauncherService; do
    [ "$(in_app "$key")" = "true" ] || die "the built app does not set $key"
done
[ "$(in_app SUPublicEDKey)" = "$(in_source SUPublicEDKey)" ] || die "the built app does not carry the app's Sparkle key (SUPublicEDKey)"
for key in CFBundleShortVersionString CFBundleVersion; do
    [ "$(in_app "$key")" = "$VERSION" ] || die "the built app's $key is '$(in_app "$key")', not $VERSION"
done
# The sandboxed app can only reach Sparkle's installer through these Mach service names.
ENTS=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert json -o - - 2>/dev/null || true)
BUNDLE_ID=$(in_app CFBundleIdentifier)
for svc in "$BUNDLE_ID-spks" "$BUNDLE_ID-spki"; do
    case "$ENTS" in *"\"$svc\""*) ;; *) die "the signed app lacks the mach-lookup entitlement for $svc: Sparkle could not install updates" ;; esac
done
case "$ENTS" in *'"com.apple.security.app-sandbox":true'*) ;; *) die "the signed app is not sandboxed: its entitlements were lost while re-signing" ;; esac

if [ "$BUILD_ONLY" = 1 ]; then
    echo
    echo "built and signed (BUILD_ONLY=1: not notarized, nothing published): $APP"
    exit 0
fi
# The tools were checked in preflight and Xcode has had its packages since. They're about to
# be handed the key, so check them again where they are now.
TOOLS=$(scripts/sparkle_tools.sh)

step "notarize"
rm -f "$OUT/notarize.zip"
ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
xcrun notarytool submit "$OUT/notarize.zip" "${NOTARY_ARGS[@]}" --wait
xcrun stapler staple "$APP"
rm -f "$OUT/notarize.zip"
spctl --assess --type execute --verbose=2 "$APP"

step "archive + appcast"
rm -rf "$OUT/appcast" "$ZIP"
mkdir -p "$OUT/appcast"
ditto -c -k --keepParent "$APP" "$ZIP"
cp "$ZIP" "$OUT/appcast/"
# generate_appcast pairs notes with the archive whose name they share and embeds them, so the
# appcast's own signature covers them and nothing else needs hosting.
cp "$NOTES" "$OUT/appcast/$(basename "$ZIP" .zip).md"
"$TOOLS/bin/generate_appcast" "${SPARKLE_KEY_ARGS[@]}" \
    --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
    --link "https://github.com/$REPO/releases" \
    --embed-release-notes \
    -o "$OUT/appcast/appcast.xml" "$OUT/appcast"
# Two signatures, and neither is taken on trust (scripts/check_appcast.py explains both).
scripts/check_appcast.py "$OUT/appcast/appcast.xml" || die "appcast.xml is not signed as the app requires"
if ! VERIFIED=$("$TOOLS/bin/sign_update" --verify "${SPARKLE_KEY_ARGS[@]}" "$OUT/appcast/appcast.xml" 2>&1); then
    VERIFIED=$(printf '%s\n' "$VERIFIED" | sed -e 's/\(key data from:\).*/\1 (not shown)/' -e 's/^/    /')
    die "the signature on appcast.xml does not verify with the key it was just signed with. sign_update said:
$VERIFIED"
fi
{ cat "$NOTES"; printf '%s\n' "$NOTES_SUFFIX"; } > "$OUT/release-notes.md"

step "publish $TAG"
git push origin HEAD                      # the release must be reproducible from the repo
# The tag is created last and removed again if publishing fails, so a re-run starts clean.
git tag -a "$TAG" -m "Release Glass $VERSION"
if ! { git push origin "$TAG" || { sleep 5; git push origin "$TAG"; }; }; then   # GitHub occasionally rejects a fresh tag once
    git tag -d "$TAG" >/dev/null
    die "pushing tag $TAG failed; nothing was published, re-run to try again"
fi
if ! gh release create "$TAG" --repo "$REPO" --title "Release Glass $VERSION" --generate-notes \
        --notes-file "$OUT/release-notes.md" "$ZIP" "$OUT/appcast/appcast.xml"; then
    # With files to attach, gh creates the release as a draft, uploads them, and only then
    # publishes it. A failure in between leaves a draft, and the preflight refuses to run while
    # any release with this tag exists. So find out what was left before undoing anything:
    # remove a draft (and then the tag), but never take the tag from a published release.
    case "$(release_state)" in
        absent)
            untag || die "creating the GitHub release failed, and the tag $TAG could not be removed: delete it (git push --delete origin $TAG; git tag -d $TAG), then re-run"
            die "creating the GitHub release failed; the tag was removed again, re-run to try again" ;;
        draft)
            gh release delete "$TAG" --repo "$REPO" --yes >/dev/null 2>&1 || true
            [ "$(release_state)" = absent ] \
                || die "creating the GitHub release failed and left a draft release $TAG that could not be deleted. Delete it on GitHub, then the tag (git push --delete origin $TAG; git tag -d $TAG), then re-run"
            untag || die "creating the GitHub release failed; its draft was deleted, but the tag $TAG could not be removed: delete it (git push --delete origin $TAG; git tag -d $TAG), then re-run"
            die "creating the GitHub release failed; its draft and the tag were removed again, re-run to try again" ;;
        published)
            die "gh reported a failure, but release $TAG is published. The tag was kept. Check https://github.com/$REPO/releases/tag/$TAG: if Release-Glass-$VERSION.zip or appcast.xml is missing, attach it with gh release upload $TAG <file> --repo $REPO" ;;
        *)
            die "creating the GitHub release failed, and whether a release $TAG now exists could not be determined. The tag was kept. Check https://github.com/$REPO/releases before re-running" ;;
    esac
fi
echo
echo "released: https://github.com/$REPO/releases/tag/$TAG"
