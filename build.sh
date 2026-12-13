#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="dist/Lyra.app"
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources"
archs=("$(uname -m)")
if [[ "${1:-}" == "--universal" ]]; then archs=(arm64 x86_64); fi
bins=()
for arch in "${archs[@]}"; do
    clang -target "$arch-apple-macosx14.0" -O2 -c Sources/Gain.c -o ".build/Gain-$arch.o"
    swiftc -import-objc-header Sources/Gain.h ".build/Gain-$arch.o" -swift-version 5 -target "$arch-apple-macosx14.0" -module-cache-path .build/modules \
        -O Sources/*.swift -o ".build/Lyra-$arch"
    bins+=(".build/Lyra-$arch")
done
if [[ ${#bins[@]} -eq 1 ]]; then
    cp "${bins[0]}" "$app/Contents/MacOS/Lyra"
else
    lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Lyra"
fi
cp Info.plist "$app/Contents/"
cp Lyra.icns LICENSE "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
echo "$PWD/$app"
