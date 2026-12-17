#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=dist/Lyra.app
if [[ "${LYRA_PUBLIC_BUILD:-0}" == 1 ]]; then app=.build/public/Lyra.app; fi
codesign --verify --strict --all-architectures "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
archs=$(lipo -archs "$app/Contents/MacOS/Lyra")
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || exit 1
name="Lyra-$version-macOS-universal.dmg"
stage=$(mktemp -d "${TMPDIR:-/tmp}/lyra-dmg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/root"
ditto --norsrc "$app" "$stage/root/Lyra.app"
ln -s /Applications "$stage/root/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "Lyra $version" \
    -srcfolder "$stage/root" "$stage/$name"
hdiutil verify -quiet "$stage/$name"
mv "$stage/$name" "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256" && cat "$name.sha256")
