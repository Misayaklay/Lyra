#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="dist/浮词.app"
codesign --verify --strict --all-architectures "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
archs=$(lipo -archs "$app/Contents/MacOS/FuCi")
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || exit 1
name="FuCi-$version-macOS-universal.dmg"
stage=$(mktemp -d "${TMPDIR:-/tmp}/fuci-dmg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/root"
ditto --norsrc "$app" "$stage/root/浮词.app"
ln -s /Applications "$stage/root/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "浮词 $version" \
    -srcfolder "$stage/root" "$stage/$name"
hdiutil verify -quiet "$stage/$name"
mv "$stage/$name" "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256" && cat "$name.sha256")
