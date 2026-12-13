#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh --universal
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
archive="Lyra-$version-macOS-universal.zip"
(
cd dist
archs=$(lipo -archs Lyra.app/Contents/MacOS/Lyra)
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || exit 1
ditto -c -k --norsrc --keepParent Lyra.app "$archive"
unzip -tq "$archive"
shasum -a 256 "$archive" > SHA256SUMS.txt
cat SHA256SUMS.txt

)
./make-dmg.sh
