#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -module-cache-path .build/modules Sources/LyraMark.swift Tests/Icon.swift -o .build/RenderIcon
.build/RenderIcon
iconutil -c icns .build/Lyra.iconset -o Lyra.icns
cp .build/Lyra.iconset/icon_256x256.png Lyra.png
