#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 -module-cache-path .build/modules Sources/{Lyrics,Music,Overlay,Shortcut,AppleLyrics,NetEase,LoginItem,Typography,Appearance}.swift Tests/Checks.swift -o .build/Checks
.build/Checks "$@"
