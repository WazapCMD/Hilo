#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
destination="${1:-$HOME/Applications/Hilo.app}"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
bundle="$staging/Hilo.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/Info.plist"
cp Resources/Hilo.icns Resources/SkyLightWindow-LICENSE.txt "$bundle/Contents/Resources/"
cp -R Resources/*.lproj "$bundle/Contents/Resources/"

sdk="${SDKROOT:-$(xcode-select -p)/SDKs/MacOSX.sdk}"
if [[ ! -d "$sdk" ]]; then
    sdk="$(xcrun --sdk macosx --show-sdk-path)"
fi
minimum="$(plutil -extract LSMinimumSystemVersion raw Info.plist)"
read -r -a architectures <<< "${ILOT_ARCHS:-$(uname -m)}"
binaries=()
for architecture in "${architectures[@]}"; do
    case "$architecture" in
        arm64|x86_64) ;;
        *) printf 'Architecture non prise en charge : %s\n' "$architecture" >&2; exit 1 ;;
    esac
    executable="$staging/Hilo-$architecture"
    swiftc -sdk "$sdk" -swift-version 5 -O -target "$architecture-apple-macosx$minimum" Sources/*.swift -o "$executable"
    binaries+=("$executable")
done
lipo -create "${binaries[@]}" -output "$bundle/Contents/MacOS/Hilo"

identity="${ILOT_SIGN_IDENTITY:--}"
explicit="${ILOT_SIGN_IDENTITY+set}"
# A private, self-signed identity keeps the same signature across versions,
# so macOS keeps Hilo's permissions after each update. Created once in ~/.hilo-signing.
signing="$HOME/.hilo-signing"
if [[ -z "$explicit" && -f "$signing/keychain-password" ]] && security find-identity -p codesigning 2>/dev/null | grep -q "Hilo Self-Signed"; then
    identity="Hilo Self-Signed"
fi
if [[ "$identity" == "Hilo Self-Signed" ]]; then
    security unlock-keychain -p "$(cat "$signing/keychain-password")" "$HOME/Library/Keychains/hilo-signing.keychain-db"
    codesign --force --sign "$identity" "$bundle"
elif [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$bundle"
else
    codesign --force --sign "$identity" --timestamp --options runtime --entitlements Resources/Release.entitlements "$bundle"
fi
codesign --verify --strict "$bundle"
mkdir -p "$(dirname "$destination")"
# Replace the bundle as a whole: merging would keep files from older versions and break the seal.
rm -rf "$destination.new"
ditto "$bundle" "$destination.new"
if [[ -e "$destination" ]]; then rm -rf "$destination"; fi
mv "$destination.new" "$destination"
codesign --verify --strict "$destination"
printf '%s\n' "$destination"
