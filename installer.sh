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
    executable="$staging/Ilot-$architecture"
    swiftc -sdk "$sdk" -swift-version 5 -O -target "$architecture-apple-macosx$minimum" Sources/*.swift -o "$executable"
    binaries+=("$executable")
done
lipo -create "${binaries[@]}" -output "$bundle/Contents/MacOS/Ilot"

identity="${ILOT_SIGN_IDENTITY:--}"
if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$bundle"
else
    codesign --force --sign "$identity" --timestamp --options runtime --entitlements Resources/Release.entitlements "$bundle"
fi
codesign --verify --strict "$bundle"
mkdir -p "$(dirname "$destination")"
ditto "$bundle" "$destination"
codesign --verify --strict "$destination"
printf '%s\n' "$destination"
