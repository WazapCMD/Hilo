#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
sdk="${SDKROOT:-$(xcode-select -p)/SDKs/MacOSX.sdk}"
if [[ ! -d "$sdk" ]]; then
    sdk="$(xcrun --sdk macosx --show-sdk-path)"
fi
architecture="${ILOT_TEST_ARCH:-$(uname -m)}"
minimum="$(plutil -extract LSMinimumSystemVersion raw Info.plist)"
swiftc -sdk "$sdk" -swift-version 5 -target "$architecture-apple-macosx$minimum" \
    Sources/{Activities,Power,Today,Updater,Devices,AppleActivities,Artwork,BrowserVideo,DisplayWake,IslandLayout,MessagesInbox,Spotify,SyncedLyrics,Shelf,Extras,Permissions,Showcase}.swift Tests/Smoke.swift -o "$staging/test"
"$staging/test"
