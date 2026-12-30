<div align="center">

<img src="docs/images/v2/hero.svg" alt="NotchIsland 2.0 — music, files and activities at your MacBook notch" width="100%">

# NotchIsland

**Put your notch to work.**

A native Dynamic Island for MacBook: Yandex Music, a file shelf, clipboard history and useful activities in a single place.

[<img src="docs/images/v2/download.svg" width="270" alt="Download NotchIsland 2.0.0 for Mac, DMG">](https://github.com/priffy34/NotchIsland/releases/download/v2.0.0/NotchIsland-arm64.dmg)

[Русский](README.md) · [User guide](docs/USAGE.en.md) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/priffy34/NotchIsland/releases)

[![Version](https://img.shields.io/badge/version-2.0.0-60daca?style=flat-square)](https://github.com/priffy34/NotchIsland/releases/tag/v2.0.0) [![Platform](https://img.shields.io/badge/macOS-15.4%2B-16283c?style=flat-square)](#compatibility) [![Architecture](https://img.shields.io/badge/Apple%20Silicon-arm64-16283c?style=flat-square)](#compatibility) [![License](https://img.shields.io/badge/license-MIT-60daca?style=flat-square)](LICENSE) [![Build](https://github.com/priffy34/NotchIsland/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/priffy34/NotchIsland/actions/workflows/build.yml)

<br>
<img src="docs/images/v2/player.png" alt="NotchIsland player: artwork, controls, progress and lyrics" width="720">

</div>

## Meet 2.0

Not another floating music widget. A compact workspace right at your camera notch.

| | Feature | What it does |
|:--:|:--|:--|
| 🎵 | **Music** | Manage desktop Yandex Music, seek, skip, open lyrics and the queue. |
| 📂 | **File shelf** | Gather files, reorder, drag to Finder, open AirDrop or convert copies. |
| 📋 | **Clipboard** | Restore text, images and file references, search and pin for the current session. |
| ⚡ | **Activities** | Available AirPods and MacBook battery data, volume, brightness, Codex and macOS activity cards. |
| 🌙 | **Efficiency** | Event-driven updates, sleep-aware background work, bounded caches and Low Power Mode. |
| 🎨 | **Personalization** | Four sizes, adaptive cover colors, themes, motion settings and optional modules. |

### A closer look

| Player and synced lyrics | File shelf |
|:---:|:---:|
| <img src="docs/images/v2/lyrics.png" alt="Expanded lyrics" width="465"> | <img src="docs/images/v2/shelf.png" alt="File shelf and thumbnails" width="465"> |
| Select a timed line to seek when timestamps are available. | Reorder and move references to original files. |
| **File actions** | **Clipboard history** |
| <img src="docs/images/v2/drop.png" alt="Shelf, AirDrop and format actions" width="465"> | <img src="docs/images/v2/clipboard.png" alt="Local clipboard history" width="465"> |
| Choose the destination while dragging. | Restore recent items without leaving the notch. |

<sub>Screenshots render the actual app components with fictional demo data; no personal files, music or clipboard data are used.</sub>

## Install in a minute

1. [**Download the DMG**](https://github.com/priffy34/NotchIsland/releases/download/v2.0.0/NotchIsland-arm64.dmg) from this repository.
2. Open it and drag NotchIsland to Applications, then eject the disk image.
3. Launch NotchIsland and follow the quick tour. Hover over the camera notch. You're done!

<p align="center"><img src="docs/images/v2/install.svg" alt="DMG installer with the app, arrow and Applications folder" width="550"></p>

> [!IMPORTANT]
> The current build is ad hoc signed, **not notarized by Apple**. Gatekeeper may block first launch. Keep security protections enabled: verify the [SHA-256 checksums](https://github.com/priffy34/NotchIsland/releases/download/v2.0.0/SHA256SUMS), consult [Apple's guidance](https://support.apple.com/en-us/102445), or build from source.

Play a track in the desktop Yandex Music app and hover at the notch. The file shelf and music are available by default; enable clipboard history and additional modules as needed. Reopen the tour or settings from the capsule in the menu bar.

## Compatibility

| | Support |
|:--|:--|
| Mac | Apple Silicon MacBook with a physical notch |
| macOS | 15.4 or newer; locally tested on a MacBook Pro M5 |
| Player | Desktop Yandex Music, not the web player |
| Displays | The island stays on the built-in display; Intel and external notchless displays are unsupported |

Some features need system permissions: Accessibility for background media control, system audio access for spectrum visualization and Bluetooth for AirPods. Grant only what you use. Private macOS interfaces and player data availability may affect functionality.

## Privacy and performance

- Clipboard history is **off by default** for new public installations, lives in RAM until quit; the shelf stores paths, not copies of originals.
- Clipboard contents, files and audio are not sent to servers. Lyrics lookup sends track title, artist and duration to LRCLIB; updates check GitHub.
- Unneeded drawing and background watchers suspend when the display sleeps. macOS power settings are unchanged.
- Missing optional permissions do not prevent other modules from working. Diagnostic reports omit clipboard contents, track titles and personal paths.

[Full user guide, keyboard shortcuts and troubleshooting →](docs/USAGE.en.md)

## Development

SwiftUI · AppKit · Core Audio. No external dependency manager.

```sh
git clone https://github.com/priffy34/NotchIsland.git
cd NotchIsland
./Tests/check.sh
./build.sh
open ./NotchIsland.app
```

[Complete test and build instructions](docs/USAGE.en.md#build-from-source) · [Release checklist](docs/RELEASE.md) · [Contributing](CONTRIBUTING.md) · [Report an issue](https://github.com/priffy34/NotchIsland/issues/new/choose)

## License

[MIT](LICENSE). Includes [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter/tree/v0.9.1) under [BSD-3-Clause](Vendor/LICENSE). Independent project; not affiliated with Apple or Yandex.

<div align="center">

**Made for the notch. Built with care.**

Star the repository if you find it useful. ⭐

</div>
