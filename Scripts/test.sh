#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
sdk="${SDKROOT:-$(xcode-select -p)/SDKs/MacOSX.sdk}"
if [[ ! -d "$sdk" ]]; then
    sdk="$(xcrun --sdk macosx --show-sdk-path)"
fi
swiftc -sdk "$sdk" -swift-version 5 Sources/{Activities,AppleActivities,Artwork,DisplayWake,MessagesInbox,Spotify,SyncedLyrics}.swift Tests/Smoke.swift -o "$staging/test"
"$staging/test"
