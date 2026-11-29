#!/usr/bin/env bash
set -euo pipefail
VERSION="${MELONLOADER_VERSION:-v0.7.3}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/mods/melon/ChatBridge/libs"
mkdir -p "$DEST"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"
if command -v gh >/dev/null 2>&1; then
  gh release download "$VERSION" --repo LavaGang/MelonLoader --pattern MelonLoader.x64.zip
else
  curl -fL -o MelonLoader.x64.zip "https://github.com/LavaGang/MelonLoader/releases/download/$VERSION/MelonLoader.x64.zip"
fi
unzip -o -q MelonLoader.x64.zip
for f in MelonLoader.dll 0Harmony.dll Il2CppInterop.Common.dll Il2CppInterop.Runtime.dll Il2CppInterop.HarmonySupport.dll; do
  cp "MelonLoader/net6/$f" "$DEST/"
done
echo "fetched MelonLoader $VERSION managed libs into $DEST"
