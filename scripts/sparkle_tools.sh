#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Adapted from agent-farm (https://github.com/djp3/agent-farm).
#
# Print the folder that holds the tools of the Sparkle release the app links. Its bin/ has
# generate_appcast, generate_keys and sign_update.
#
# Nothing is downloaded for them separately. The package Sparkle publishes for Swift Package
# Manager carries the framework the app links and these tools beside it, and Xcode checks that
# download against the checksum in Sparkle's own manifest. They are unpacked under
# build/SourcePackages/artifacts once the packages are resolved there, which this does if the
# folder is missing, using only the versions pinned in Package.resolved.
#
# generate_appcast is handed the private EdDSA key that every installed copy trusts, so the
# tools must be exactly the files that were reviewed, every time they're used. Xcode's check
# happens once, at download. This one runs every time and doesn't rely on Xcode's: each tool is
# checked against its own pinned SHA-256. build/ is ignored by git, so nothing else would
# notice a tool that was changed or damaged in place.
#
# To upgrade Sparkle, change the version in the project (packages in project.xcproj), the pin
# in Package.resolved, and the hashes below together.
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT="Release Glass.xcodeproj"
RESOLVED="$PROJECT/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
PACKAGES=build/SourcePackages
TOOLS="generate_appcast generate_keys sign_update"

# /bin/bash on macOS is 3.2 (no associative arrays), so a case table: <version>:<tool>.
pinned_sha256() {
    case "$1:$2" in
        2.10.1:generate_appcast) echo "cdc53c1da293c5f89648929678df2072f72a9f18d91744a06fcb8cc0e12a3219" ;;
        2.10.1:generate_keys)    echo "c37679f98d9121981cf7b2d18592fdc8b44931bffa604acf10c9e11791b6222e" ;;
        2.10.1:sign_update)      echo "43c249771bafc3aa581228abae00731a012d324691b8292860896635050be76b" ;;
        *) echo "" ;;
    esac
}

# The version actually linked is the one pinned in Package.resolved; the project only gives
# the minimum.
resolved_version() {
    python3 - "$RESOLVED" <<'PY' 2>/dev/null
import json, sys
for pin in json.load(open(sys.argv[1]))["pins"]:
    if pin["identity"] == "sparkle":
        print(pin["state"]["version"]); break
PY
}
# `|| true`: under `set -e` an assignment takes the exit status of the command inside it, so a
# python3 that fails would end the script here without a word.
VER=${SPARKLE_VERSION:-$(resolved_version || true)}
[ -n "$VER" ] || { echo "could not read Sparkle's version from $RESOLVED" >&2; exit 1; }
[ -n "$(pinned_sha256 "$VER" generate_appcast)" ] \
    || { echo "no pinned SHA-256 for the tools of Sparkle $VER in $0; add them alongside the version bump" >&2; exit 1; }

# Where Xcode unpacked Sparkle's package: the folder whose bin/ holds the tools.
where() {
    local tool
    # -print -quit, not `| head -1`: under pipefail a find cut off by head fails the pipeline.
    tool=$(find "$PACKAGES/artifacts" -type f -name generate_appcast -path "*/bin/*" -print -quit 2>/dev/null || true)
    [ -n "$tool" ] && (cd "$(dirname "$tool")/.." && pwd)
    return 0
}
DIR=$(where)
if [ -z "$DIR" ]; then
    echo "Sparkle's tools are not under $PACKAGES/artifacts yet: resolving the Swift packages" >&2
    xcodebuild -resolvePackageDependencies -project "$PROJECT" -scheme "Release Glass" \
        -clonedSourcePackagesDirPath "$PACKAGES" -onlyUsePackageVersionsFromResolvedFile >&2
    DIR=$(where)
fi
[ -n "$DIR" ] || { echo "resolving the packages left no Sparkle tools under $PACKAGES/artifacts. Delete $PACKAGES (it is only a cache) and run this again" >&2; exit 1; }

for tool in $TOOLS; do
    WANT=$(pinned_sha256 "$VER" "$tool")
    [ -f "$DIR/bin/$tool" ] || { echo "$DIR/bin/$tool is missing; delete $PACKAGES (it is only a cache) and run this again" >&2; exit 1; }
    echo "$WANT  $DIR/bin/$tool" | shasum -a 256 -c --status \
        || { echo "$DIR/bin/$tool is not the $tool of Sparkle $VER (its SHA-256 differs from the pinned one); refusing to use it. Delete $PACKAGES (it is only a cache) to fetch it again" >&2; exit 1; }
done
echo "$DIR"
