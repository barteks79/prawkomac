#!/bin/bash
# Buduje „build/PrawkoMac.app”. Opcja --universal daje wersję na procesory Apple i Intel naraz.
set -euo pipefail
cd "$(dirname "$0")"

archs=("$(uname -m)")
if [[ "${1:-}" == "--universal" ]]; then archs=(arm64 x86_64); fi

binaries=()
for arch in "${archs[@]}"; do
    options=(-c release --triple "$arch-apple-macosx13.0" --product PrawkoMac)
    swift build "${options[@]}"
    binaries+=("$(swift build "${options[@]}" --show-bin-path)/PrawkoMac")
done

app="build/PrawkoMac.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/PrawkoMac"
cp -X Info.plist "$app/Contents/"
cp -X Resources/* LICENSE "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Gotowe: $app"
