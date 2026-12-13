#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh --universal
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
archive="FuCi-$version-macOS-universal.zip"
(
cd dist
archs=$(lipo -archs 浮词.app/Contents/MacOS/FuCi)
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || exit 1
ditto -c -k --norsrc --keepParent 浮词.app "$archive"
unzip -tq "$archive"
shasum -a 256 "$archive" > SHA256SUMS.txt
cat SHA256SUMS.txt

)
./make-dmg.sh
