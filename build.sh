#!/bin/bash
# Buduje „build/Szybkie Prawko macOS.app”. Opcja --universal daje wersję na procesory Apple i Intel naraz.
set -euo pipefail
cd "$(dirname "$0")"

archs=("$(uname -m)")
if [[ "${1:-}" == "--universal" ]]; then archs=(arm64 x86_64); fi

binaries=()
for arch in "${archs[@]}"; do
    options=(-c release --triple "$arch-apple-macosx13.0" --product SzybkiePrawko)
    swift build "${options[@]}"
    binaries+=("$(swift build "${options[@]}" --show-bin-path)/SzybkiePrawko")
done

app="build/Szybkie Prawko macOS.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/SzybkiePrawko"
cp -X Info.plist "$app/Contents/"
cp -X Resources/* LICENSE "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Gotowe: $app"
