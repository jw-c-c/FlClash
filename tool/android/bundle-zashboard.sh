#!/usr/bin/env bash
set -euo pipefail

version=v3.30.0
checksum=ec794e7c4daf4c839ecbc0a1292fdaf7bc7a6e3e4a4ce284db2b32379145c278
source_commit=bf4f00bb8d905f8a78f627af7cf84457c4db53c4
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
assets=android/app/src/main/assets/zashboard
curl -fsSL --retry 3 -o "$work/zashboard.zip" "https://github.com/Zephyruso/zashboard/releases/download/$version/dist-no-fonts.zip"
echo "$checksum  $work/zashboard.zip" | sha256sum -c -
unzip -q "$work/zashboard.zip" -d "$work"
test -f "$work/dist/index.html"
# WebView serves the built-in resources directly, with each APK update.
sed -i 's@<script id="vite-plugin-pwa:register-sw" src="./registerSW.js"></script>@@' "$work/dist/index.html"
rm -f "$work/dist/registerSW.js" "$work/dist/sw.js"
curl -fsSL --retry 3 -o "$work/dist/LICENSE" "https://raw.githubusercontent.com/Zephyruso/zashboard/$source_commit/LICENSE"
mkdir -p "$(dirname "$assets")"
rm -rf "$assets"
mv "$work/dist" "$assets"
