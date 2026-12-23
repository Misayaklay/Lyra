<p align="center"><a href="README.md">简体中文</a> · <b>English</b></p>

<h1 align="center">Lyra · Floating lyrics for macOS</h1>
<p align="center">One synced line on your desktop. Playback and per-app volume in the menu bar.</p>

![Lyra · 周杰伦《晴天》· 故事的小黄花](docs/Lyra.svg)

<p align="center">
  <strong><a href="https://github.com/Misayaklay/Lyra/releases/download/v1.21.10/Lyra-1.21.10-macOS-universal.dmg">Download for Mac · DMG</a></strong>　·　<a href="https://github.com/Misayaklay/Lyra/releases/download/v1.21.10/Lyra-1.21.10-macOS-universal.zip">ZIP</a>　·　<a href="https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10">Release notes</a>　·　<a href="docs/GUIDE.md">Guide (中文)</a>
</p>
<p align="center">macOS 14+　·　Apple Silicon &amp; Intel　·　v1.21.10　·　MIT</p>

## Follow the song without leaving your desktop

Drag the current line anywhere on your screen. Long lines scroll at your chosen font size, and the last line stays visible through instrumental breaks. Lock the position to prevent dragging. **⌘ + right-click** still opens settings.

| Playback | Per-app volume | Typography |
| :---: | :---: | :---: |
| <img src="NowPlaying.png" width="290" alt="Playback and progress for Jay Chou’s Sunny Day"> | <img src="MediaList.png" width="290" alt="Music and browser volume controls"> | <img src="Appearance.png" width="290" alt="Font, color and effects preview"> |
| Seek and keep the lyrics in sync | Turn down your browser while music plays | Import fonts and adjust gradients, opacity and fades |

## Play your first song

1. Quit any older copy. Open the DMG, drag Lyra into Applications and launch it. Look for a handwritten **L** in the menu bar. The current interface is in Chinese.
2. Play a song in Apple Music and allow Lyra to control Music. If no lyrics appear, open the lyrics panel in Music first. Right-click the L to check the source.
3. Press **Control + Option + L** to toggle lyrics. Click the L for playback controls and the device name for audio outputs and supported headphone settings. Right-click the L to customize shortcuts, center the lyrics or enable launch at login.

> Releases use a consistent self-signed certificate and are not notarized by Apple. macOS may block the app. Check the SHA-256 files on the [release page](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10) or build locally with Xcode Command Line Tools and `./build.sh`. The app is generated at `dist/Lyra.app`.

## New in 1.21.10 · Lower memory use during long playback sessions

Lyra now releases temporary buffers after each batch of playback updates. Lyric timing and keyboard shortcuts stay the same.

## Bind an app between sounds

Short sounds can end before you open a menu. Right-click **L → 快捷键** (Shortcuts) and look under **其他音频应用** for an idle audio app. Expand **其他运行中的应用** to bind an open app before it plays anything. Pick a free number, for example 4. Hold **Control + 4**, then press a volume key. No numbers are assigned by default.

- Numbered media shortcuts require Accessibility access. You can also record regular shortcuts.
- Lyra controls Music directly. Other apps need macOS 14.2+, system audio recording permission and an identifiable audio process. Browser tabs share a volume level.
- Playback and skipping depend on the target app. A shortcut cannot add transport controls to a sound effect.

## Players and lyrics

Apple Music works without additional tools. For other players and system media cards, install [media-control](https://github.com/ungive/media-control) with `brew install media-control` and restart Lyra.

| Player | Synced lyrics |
| --- | --- |
| Apple Music | Lyrics already loaded by Music, then an imported LRC file |
| NetEase Cloud Music, QQ Music, Kugou | Imported LRC, then the respective service |
| Spotify, Qishui | Experimental reading of the current line from an open lyrics panel using Accessibility. Client support varies. |

[LRCLIB](https://lrclib.net/) is an optional fallback. Online matching sends track metadata such as title and artist to the selected service. Turn off lookups under **歌词来源**. Per-app audio processing stays on your Mac. Lyra does not store or upload audio.

## Package downloads · v1.21.10

[![DMG downloads](https://img.shields.io/github/downloads/Misayaklay/Lyra/v1.21.10/Lyra-1.21.10-macOS-universal.dmg?displayAssetName=false&label=DMG&color=475881)](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10) [![ZIP downloads](https://img.shields.io/github/downloads/Misayaklay/Lyra/v1.21.10/Lyra-1.21.10-macOS-universal.zip?displayAssetName=false&label=ZIP&color=475881)](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10)

These counters cover the two installers for this release. Repeated and automated downloads can count. Release verification reads file digests only. [View counts by version](scripts/downloads.py).

[Report an issue](https://github.com/Misayaklay/Lyra/issues) · [Changelog (中文)](CHANGELOG.md) · [Contributing (中文)](CONTRIBUTING.md) · [MIT license](LICENSE)

The lyric example is from Jay Chou’s *Sunny Day* (晴天). Lyra is an independent project. Thanks to LRCLIB, media-control and [Tone](docs/Tone-LICENSE.txt). Music, lyrics and third-party services remain subject to their own terms.
