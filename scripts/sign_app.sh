#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Adapted from agent-farm (https://github.com/djp3/agent-farm).
#
# Re-sign a built Release Glass.app inside-out with a Developer ID and the hardened runtime.
#   scripts/sign_app.sh "build/release/Release Glass.app" <identity SHA-1 or name>
#
# Xcode archives the app with its local ("Sign to Run Locally") signature. That signature
# already carries the app's entitlements: the App Sandbox, network client, and read-only
# user-selected files from the build settings, plus Sparkle's two Mach service names from
# Config/ReleaseGlass.entitlements. This keeps those entitlements and replaces every signature
# with the Developer ID one: notarization requires the hardened runtime and a secure timestamp.
# With the app and Sparkle.framework signed by the same team, the hardened runtime's library
# validation passes.
set -euo pipefail
APP=${1:?usage: sign_app.sh <app> <identity>}
IDENTITY=${2:?usage: sign_app.sh <app> <identity>}
[ "$IDENTITY" != "-" ] || { echo "sign_app.sh: a release needs a Developer ID, not an ad-hoc signature" >&2; exit 1; }

opts=(--force --options runtime --timestamp)
sign() { codesign "${opts[@]}" --sign "$IDENTITY" "$@" 2> >(grep -v "replacing existing signature" >&2); }

FW="$APP/Contents/Frameworks/Sparkle.framework"
[ -d "$FW" ] || { echo "sign_app.sh: $FW is missing" >&2; exit 1; }

# Notarization refuses an app that allows debuggers to attach. A Release build never asks for
# get-task-allow; check anyway, because the entitlements are carried over as they are.
if codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -extract com.apple.security.get-task-allow raw -o - - 2>/dev/null | grep -q true; then
    echo "sign_app.sh: $APP has get-task-allow (a Debug build?); build the Release configuration" >&2
    exit 1
fi

# 1. Sparkle, the way its own instructions re-sign it (sparkle-project.org/documentation/sandboxing,
#    "Code Signing"): the helpers first, then the framework, and never --deep. Only the
#    downloader keeps the entitlements it ships with.
sign "$FW/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$FW/Versions/B/XPCServices/Downloader.xpc"
sign "$FW/Versions/B/Autoupdate"
sign "$FW/Versions/B/Updater.app"
sign "$FW"

# 2. The app itself, keeping the entitlements Xcode signed it with.
sign --preserve-metadata=entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "signed $APP"
