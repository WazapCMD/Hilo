#!/bin/bash
# Renders Hilo's main views to PNG files for design review.
set -euo pipefail
cd "$(dirname "$0")/.."
output="${1:-$PWD/dist/snapshots}"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
sdk="${SDKROOT:-$(xcode-select -p)/SDKs/MacOSX.sdk}"
[[ -d "$sdk" ]] || sdk="$(xcrun --sdk macosx --show-sdk-path)"
sources=()
for file in Sources/*.swift; do [[ "$file" == Sources/main.swift ]] || sources+=("$file"); done
swiftc -sdk "$sdk" -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" "${sources[@]}" Tests/Snapshots.swift -o "$staging/snapshots"
"$staging/snapshots" "$output"
