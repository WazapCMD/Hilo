#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
output="${1:-$PWD/dist}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
bundle="$staging/Hilo.app"
archive="$output/Hilo-$version-macOS-universal.zip"
ILOT_ARCHS="arm64 x86_64" ./installer.sh "$bundle"

if [[ -n "${ILOT_NOTARY_PROFILE:-}" ]]; then
    if [[ "${ILOT_SIGN_IDENTITY:--}" == "-" ]]; then
        printf 'La notarisation nécessite une identité Developer ID Application.\n' >&2
        exit 1
    fi
    ditto -c -k --norsrc --noextattr --keepParent "$bundle" "$staging/Hilo-notary.zip"
    xcrun notarytool submit "$staging/Hilo-notary.zip" --keychain-profile "$ILOT_NOTARY_PROFILE" --wait
    xcrun stapler staple "$bundle"
    xcrun stapler validate "$bundle"
fi

ditto -c -k --norsrc --noextattr --keepParent "$bundle" "$archive.tmp"
mv "$archive.tmp" "$archive"

source="$staging/Hilo-$version-source"
mkdir "$source"
cp -R Info.plist installer.sh README.md CHANGELOG.md Resources Scripts Sources Tests .gitignore "$source/"
ditto -c -k --norsrc --noextattr --keepParent "$source" "$output/Hilo-$version-source.zip.tmp"
mv "$output/Hilo-$version-source.zip.tmp" "$output/Hilo-$version-source.zip"
printf '%s\n' "$archive" "$output/Hilo-$version-source.zip"
