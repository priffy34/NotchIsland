<div align="center">

# NotchIsland

**Yandex Music, a file shelf and clipboard history at your MacBook's camera notch.**

[Русский](../README.md) · [Download for Mac · DMG](https://github.com/priffy34/NotchIsland/releases/latest/download/NotchIsland-arm64.dmg) · [Releases](https://github.com/priffy34/NotchIsland/releases) · [Report a bug](https://github.com/priffy34/NotchIsland/issues)

<img src="../Previews/player35.png" width="500" alt="Music player, album artwork, timeline and current lyric">

Apple Silicon · MacBook with a notch · macOS 15.4+ · SwiftUI and AppKit · [MIT](../LICENSE)

</div>

## Install

Open the [DMG](https://github.com/priffy34/NotchIsland/releases/latest/download/NotchIsland-arm64.dmg), drag NotchIsland to Applications and eject the disk. Launch from Applications. The capsule in the menu bar reopens the quick tour. This build is not notarized by Apple and Gatekeeper may block it.

## New in 2.0.0

Drag a file to the notch to choose Shelf, AirDrop or Format. Conversion saves a copy. Rearrange files on the shelf and click an activity to switch cards.

## Compatibility

- Apple Silicon MacBook with a built-in notched display and macOS 15.4 or later. Intel Macs, desktops and displays without a notch are not supported.
- The built-in display must be active. External monitors do not get a separate island.
- Music features target the **desktop** Yandex Music application. Other players are not guaranteed to work.
- MediaRemote (used with the built-in system Perl) and DisplayServices are private macOS interfaces. A macOS update may break specific features even if the app still launches.
- The project is independent and is not affiliated with Apple or Yandex.

## Installation

1. Download `NotchIsland-arm64.dmg` from the official [releases](https://github.com/priffy34/NotchIsland/releases) page.
2. Download the corresponding `SHA256SUMS`. In Terminal, run `shasum -a 256 NotchIsland-arm64.dmg` in your download directory and compare the result with its entry in that file. Do not run an archive whose digest does not match.
3. Open the DMG, move **NotchIsland.app** to Applications, then launch it. Look for its icon in the menu bar and hover over the camera notch.
4. Start playing a track in the desktop Yandex Music app. Music and the shelf are available by default. Turn on optional modules only as needed.

The current DMG packaging uses **ad hoc signing**, not Apple Developer ID notarization. A download may therefore be blocked by Gatekeeper. See [Apple's guidance](https://support.apple.com/en-us/102445) for understanding security warnings, or build locally from the reviewed source as described below. Keep macOS security protections enabled. A matching checksum detects corrupted downloads but does not confer Apple notarization or establish publisher identity.

## What you can do

- Hover over the camera notch or click to open the island. Music can appear around the notch when the compact player is visible; the idle island may disappear until you hover. Pin the panel, switch sections or open settings using its controls.
- Play/pause, skip, seek by dragging or clicking the timeline, or open the player from its cover art. Lyrics can expand into a scrolling view, and synchronized lines can be used to seek if timing is available.
- Time labels stay on either side of the timeline. Click the timeline for keyboard focus. Left/right arrows seek by a configurable step, Shift triples it, Home/End jump to the beginning/end. The heart stays next to the equalizer when tracks change. Right-click the cover or open the playback queue from the menu bar to see up to three upcoming tracks and verified repeat/shuffle state when Yandex exposes them.
- Drop files onto the notch or use the shelf's add button. Drag individual files (or the entire group) into Finder. The shelf stores file paths; it is not a copy or backup of your original files.
- Enable clipboard history to restore text, images and file references. Search, navigate with up/down, press Enter to paste, use Cmd+Shift+P to pin for the current session, or Escape to close. No persistent clipboard history. Choose only the modules you actually need: AirPods, audio spectrum, system key controls, Live Activities and Codex status are optional.
- Diagnostics show module availability and permissions, reconnect the player, and export a report without personal content. Settings offer appearance and motion options, panel sizes and module controls. Launch at login is available through the menu bar icon.

<p align="center"><img src="images/compact.png" width="400" alt="Compact island around the camera notch"></p>

## Performance

NotchIsland uses event-driven updates and bounded caches. While the display sleeps it suspends visual updates, source watchers and its own media bridge without stopping Yandex Music playback; the connection is restored on wake. macOS sleep and power settings are not changed. Low Power Mode limits frame cadence while normal mode preserves ProMotion.

## Privacy and permissions

Grant access only to features you use. Declining optional access should not stop the other modules.

| Feature | Access and data |
|---|---|
| Clipboard history | Reads the clipboard. Keeps up to 40 entries or roughly 32 MiB in RAM until quit, including decoded image memory estimates. Pause history before copying secrets; not every app marks sensitive content. |
| Background music controls, Live Activities, custom key controls | Accessibility permission. |
| Audio spectrum | System audio capture; audio is not recorded to disk or sent. Bluetooth audio analysis may be disabled by default to avoid interfering with routing. |
| AirPods | Bluetooth access; battery information depends on macOS and the device. |
| Lyrics | Sends track title, artist and duration (when known) to [LRCLIB](https://lrclib.net/docs). Lyrics are not available for every song. |
| File shelf | Stores local paths to original items, not their contents. Moving an original may require re-adding its reference. |
| Codex | Optional approximate local activity status; reads recent events from local session logs without displaying or sending conversations. |
| Updates | Checks the latest GitHub release. Installing an update requires approval; the app checks the available digest, version, bundle identifier and local code signature. |

Live Activities rely on macOS exposing the system cards. For iPhone activities, first configure [iPhone Mirroring](https://support.apple.com/en-us/120684), enable the relevant notifications and Live Activity settings on your Mac, grant Accessibility, then enable the module. If the activity isn't visible to macOS, NotchIsland cannot extract content displayed only on the phone.

## Troubleshooting

| Problem | Try |
|---|---|
| No island appears | Ensure the built-in, notched display is active, then hover over the actual notch. Check that the menu bar icon is present and the module is enabled. |
| Track controls do not respond or seek | Play a track in the desktop Yandex Music application and check that its queue is populated. Check Accessibility for background controls; another player may own macOS's media commands. |
| No or delayed lyrics | Check your network connection. LRCLIB may have no lyrics or no synchronized timings for that track. |
| A module requests permission repeatedly | In System Settings → Privacy & Security, locate Accessibility, Bluetooth, or the applicable audio recording category. Verify the entry corresponds to the currently installed app. Relaunch the app after granting access. An update signed with a different identity can require permission again. |
| Clipboard history is empty | Enable the clipboard module and verify macOS's pasteboard permission if prompted. History is memory-only and is cleared by quitting. |
| Gatekeeper refuses launch | Verify the official source and the expected checksum. Do not change global Gatekeeper, SIP or firewall settings. Review and build locally from source if you do not trust or cannot launch the prebuilt archive. |
| Something broke after a macOS update | Report the exact macOS version and feature affected; private system interfaces can change without notice. |

To uninstall, quit from the menu bar and move the application to Trash. Shelf files are unaffected. If launch at login is enabled, switch it off first; review optional permissions for the removed app separately.

## Build from source

You need Apple Silicon, Xcode or Command Line Tools with Swift and a macOS 15.4+ SDK. Install the system tools with `xcode-select --install` if needed.

```sh
git clone https://github.com/priffy34/NotchIsland.git
cd NotchIsland
./Tests/check.sh
./Tests/check-activities.sh
./Tests/check-clipboard.sh
./Tests/check-diagnostics.sh
./Tests/check-performance.sh
./Tests/check-bridge-packet.sh
./Tests/localization.sh
./Tests/check-file-conversion.sh
./Tests/check-player-layout.sh
./build.sh
open ./NotchIsland.app
```

No external dependency manager is required. The [build workflow](../.github/workflows/build.yml) uses Apple Silicon GitHub-hosted runners and checks the regression suite, local package, signatures and digests. Hosted runners cannot reproduce a physical notch, real Yandex Music playback, hardware controls, AirPods or iPhone activities. These need manual testing on an actual MacBook. Notch-specific test assertions run only when an appropriate screen is present.

For a local, unpublished release candidate, use `./Scripts/package-release.sh` from a clean commit. See the [release checklist](RELEASE.md) for signing, packaging and manual acceptance testing.

## Reporting problems

Include the exact app version, macOS version, Mac model, reproduction steps and expected versus actual behavior in [Issues](https://github.com/priffy34/NotchIsland/issues). Remove private filenames, clipboard contents, account information and credentials from screenshots or logs.

## License

NotchIsland is available under the [MIT license](../LICENSE). The vendored [MediaRemote Adapter 0.9.1](https://github.com/ungive/mediaremote-adapter/tree/v0.9.1) is included under [BSD-3-Clause](../Vendor/LICENSE). Both licenses ship inside the app.
