#!/bin/bash
# Installe la dernière version de Hilo sans passer par le blocage de macOS.
# Usage : curl -fsSL https://wazapcmd.github.io/Hilo/install.sh | bash
# Le fichier est vérifié (empreinte SHA-256 publiée et signature de Hilo) avant l'installation.
set -euo pipefail

repo="WazapCMD/Hilo"
signature='certificate root = H"2dbfc95664d2c43b9326875f4029db87080db70c"'

echo "→ Recherche de la dernière version de Hilo…"
version="$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' | head -1)"
[[ -n "$version" ]] || { echo "Impossible de trouver la dernière version." >&2; exit 1; }
echo "→ Hilo $version"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
base="https://github.com/$repo/releases/download/v$version"
zip="Hilo-$version-macOS-universal.zip"
curl -fsSL --progress-bar -o "$work/$zip" "$base/$zip"
curl -fsSL -o "$work/sums.txt" "$base/Hilo-$version-SHA256.txt"

expected="$(awk -v f="$zip" '$2==f {print $1}' "$work/sums.txt")"
actual="$(shasum -a 256 "$work/$zip" | awk '{print $1}')"
[[ -n "$expected" && "$expected" == "$actual" ]] || { echo "Empreinte incorrecte : installation annulée." >&2; exit 1; }
echo "→ Empreinte vérifiée"

ditto -x -k "$work/$zip" "$work/app"
app="$work/app/Hilo.app"
codesign --verify --deep --strict "$app"
codesign -dr - "$app" 2>&1 | grep -q "$signature" || { echo "Signature inattendue : installation annulée." >&2; exit 1; }
echo "→ Signature de Hilo vérifiée"

destination="${HILO_DEST:-/Applications}"
[[ -w "$destination" ]] || { destination="$HOME/Applications"; mkdir -p "$destination"; }
[[ -n "${HILO_DEST:-}" ]] || { pkill -x Hilo 2>/dev/null && sleep 1 || true; }
rm -rf "$destination/Hilo.app"
ditto "$app" "$destination/Hilo.app"
xattr -dr com.apple.quarantine "$destination/Hilo.app" 2>/dev/null || true

echo "✓ Hilo $version installé dans $destination"
[[ -n "${HILO_DEST:-}" ]] || open "$destination/Hilo.app"
