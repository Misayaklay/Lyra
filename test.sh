#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
clang -O2 -c Sources/Gain.c -o .build/TestGain.o
clang -O2 Tests/GainTests.c .build/TestGain.o -framework CoreAudio -o .build/GainTests
.build/GainTests
swiftc -swift-version 5 -module-cache-path .build/modules Sources/{Lyrics,NetEase,Music}.swift Tests/MusicReaderMemory.swift -o .build/MusicReaderMemory
.build/MusicReaderMemory
swiftc -import-objc-header Sources/Gain.h .build/TestGain.o -swift-version 5 -module-cache-path .build/modules Sources/{Lyrics,Music,Overlay,Shortcut,VolumeKeys,MusicVolume,AppleLyrics,PlatformLyrics,NetEase,BrowserMedia,AccessoryAudio,HeadphoneControls,SystemSound,NowPlaying,LyraMark,AppVolume,LoginItem,Typography,LyricFonts,Appearance}.swift Tests/Checks.swift -o .build/Checks
.build/Checks "$@"
