#!/bin/bash
# Builds, signs and publishes a Hilo release on GitHub. Usage: ./Scripts/release.sh
# Requires: version bumped in Info.plist, CHANGELOG.md section "## <version>", gh logged in.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
./Scripts/test.sh
./Scripts/package.sh dist >/dev/null
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
ditto -x -k "dist/Hilo-$version-macOS-universal.zip" "$staging"
ln -s /Applications "$staging/Applications"
rm -f "dist/Hilo-$version-macOS.dmg"
hdiutil create -quiet -volname "Hilo $version" -srcfolder "$staging" -format UDZO "dist/Hilo-$version-macOS.dmg"
cp "dist/Hilo-$version-macOS.dmg" dist/Hilo-macOS.dmg
(cd dist && shasum -a 256 "Hilo-$version-macOS.dmg" "Hilo-$version-macOS-universal.zip" "Hilo-$version-source.zip" > "Hilo-$version-SHA256.txt")
awk -v v="## $version" '$0==v{f=1;next}/^## /{f=0}f' CHANGELOG.md > "$staging/notes.md"
printf '\n**Installer** : télécharger `Hilo-macOS.dmg`, l’ouvrir, glisser Hilo dans Applications. Si Hilo est déjà installé, il propose la mise à jour tout seul.\nmacOS 14 ou plus récent, Apple Silicon et Intel.\n' >> "$staging/notes.md"
git tag "v$version"
git push -q origin HEAD "v$version"
gh release create "v$version" --title "Hilo $version" --notes-file "$staging/notes.md" --latest \
    dist/Hilo-macOS.dmg "dist/Hilo-$version-macOS.dmg" "dist/Hilo-$version-macOS-universal.zip" \
    "dist/Hilo-$version-source.zip" "dist/Hilo-$version-SHA256.txt"
