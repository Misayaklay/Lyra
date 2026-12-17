#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=dist/Lyra.app
if [[ "${LYRA_PUBLIC_BUILD:-0}" == 1 ]]; then app=.build/public/Lyra.app; fi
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
cp Lyra.icns LyraDark.icns LICENSE docs/Tone-LICENSE.txt "$app/Contents/Resources/"
./sign-build.sh
echo "$PWD/$app"
