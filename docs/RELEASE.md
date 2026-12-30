# Release checklist / Подготовка релиза

This checklist describes an unpublished release candidate. A successful build, signature verification or GitHub Actions run **does not** mean the app was published or Apple-notarized.

## 1. Freeze the candidate

- [ ] Review changes and confirm the intended release version in `Info.plist` (both `CFBundleShortVersionString` and monotonically increasing `CFBundleVersion`).
- [ ] Update `CHANGELOG.md` and both language READMEs where behavior, compatibility, installation or permissions changed.
- [ ] Review the public bundle identifier `io.github.priffy34.NotchIsland`. Never distribute a personal/local bundle ID, developer credentials or local signing configuration.
- [ ] Check the working tree is clean. Record the exact commit locally. Review source archive candidates for private paths, credentials, personal logs and generated files.
- [ ] Confirm third-party license notices remain in both the app and source distribution.

## 2. Build and verify

- [ ] On Apple Silicon with SDK 15.4+, run `./Tests/check.sh` and `./Scripts/package-release.sh`. The latter requires a clean commit and a new `dist/<version>` directory (it refuses to overwrite an existing candidate). It does not publish.
- [ ] Confirm that `NotchIsland-arm64.zip`, `NotchIsland-source.zip` and `SHA256SUMS` exist under `dist/<version>/`.
- [ ] Verify both ZIPs:

```sh
cd dist/<version> # replace <version> with the actual version
unzip -tq NotchIsland-arm64.zip
unzip -tq NotchIsland-source.zip
shasum -a 256 -c SHA256SUMS
codesign --verify --deep --strict NotchIsland.app
lipo -verify_arch arm64 NotchIsland.app/Contents/MacOS/Ostrov
lipo -verify_arch arm64 NotchIsland.app/Contents/Resources/Bridge.dylib
```

- [ ] Run the checked-in GitHub Actions workflow on the candidate commit. It uses read-only repository permissions, no signing secrets, no release creation and no file publication. Pinning a macOS image family rather than a specific SDK helps avoid unavailable Xcode versions; the workflow explicitly checks the installed SDK against the minimum. The automated test suite runs notched-display assertions only when a physical/appropriate screen is available. CI is not a substitute for the live checks below.

## 3. Manual acceptance test (real supported MacBook)

Record Mac model, macOS version, build commit, test date and pass/fail for each case. Test the lowest supported macOS where possible in addition to the current version. Never claim combinations not actually tested.

- [ ] First launch from Applications, menu bar, default privacy-friendly settings, hover and click at notch, pin/collapse and all panel sizes.
- [ ] Repeated hover/leave, interrupted animations, fullscreen, sleep/wake, external display connected/disconnected, different display scaling; verify no invisible pointer-blocking areas and no runaway CPU or frame activity after settling.
- [ ] Desktop Yandex Music: queue, play/pause, next/previous, repeated quick seek by clicking and dragging the timeline, seek while paused, near both endpoints, track change during drag, track changes during artwork/lyrics load, and app restart. Confirm actual timeline/playback changes in Yandex Music instead of relying only on the island's visuals.
- [ ] Lyrics: missing network/lyrics, scroll, auto-follow, synchronized seek and unsupported timings.
- [ ] Shelf: duplicate files, grouped drag, remove/undo, moved original, drag failures, restart. Confirm source files remain intact.
- [ ] Clipboard: explicit opt-in, pause/restore/search, text/image/file references, denial and re-grant, clearing history by quitting. Use only disposable test data.
- [ ] Optional modules: deny and grant their specific permissions; test AirPods connection and audio spectrum with/without Bluetooth, keyboard controls and fallback system HUD, iPhone activity only if available, Codex status only if configured.
- [ ] Updates: no silent install, invalid digest/signature/version rejection, successful update/rollback only with test candidates, preservation of preferences. Check a fresh public install and a same-identity upgrade separately.
- [ ] Test quitting, launching again, launch at login and uninstall. Verify installed local/personal app and settings are unaffected.

## 4. Choose the distribution path

### A. Ad hoc candidate (current supported script)

The local script signs without a verified publisher identity. It is suitable for development and transparent candidate validation, but downloaded copies may be blocked by macOS Gatekeeper. Mark it **ad hoc, not notarized** in release notes. Do not tell users to disable Gatekeeper, SIP, or quarantine globally. Offer a source build as an alternative. A SHA-256 digest and local code signature do not establish developer identity.

### B. Developer ID and Apple notarization (recommended for public downloads)

This is a separate, not-yet-automated distribution path requiring the maintainer's Apple Developer membership and valid Developer ID Application certificate. The checked-in packaging script currently signs ad hoc; do not assume setting a certificate environment variable makes its output notarized.

Before distributing as notarized:

- [ ] Sign nested code (including `Bridge.dylib`) and the public app with Developer ID, secure timestamp and hardened runtime. Keep entitlements at the minimum necessary; do not simply disable runtime protections to silence failures. Verify that MediaRemote/Perl bridge and capture features actually work after signing.
- [ ] Package a submission archive and submit it using Xcode or `xcrun notarytool` with maintainer-controlled credentials. Never commit credentials or add signing keys to CI's read-only build workflow.
- [ ] Confirm Apple accepted the submission and review the notary log. Staple the ticket to the app with `xcrun stapler staple`, then validate it using `xcrun stapler validate`.
- [ ] Verify the final bundle with `codesign --verify --deep --strict` and assess it with `spctl --assess --type execute --verbose=4`.
- [ ] Re-create the ZIP using the final signed/stapled app and regenerate `SHA256SUMS`. Test extraction, Gatekeeper and first-launch permissions on a separate supported Mac or a clean test account. The digest of the pre-notarization ZIP is no longer valid.

Official references: [Apple: Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), [Apple: Safely open apps on your Mac](https://support.apple.com/en-us/102445), [GitHub-hosted runner architecture and labels](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).

## 5. Publication (explicit maintainer approval)

Prepare release notes, tested hardware/macOS matrix, known limitations, archive assets and digest. Verify release tag points to the exact source commit. GitHub publishing/tag pushing, uploading files and notarization submission are manual, separate actions. Do not publish until the maintainer has approved the candidate, metadata, assets and chosen signing status.

## Finder disk image

After packaging the ZIPs, install `dmgbuild==1.6.5` in a Python virtual environment and run `./Scripts/package-dmg.sh`. Mount the verified image, inspect the layout in Finder and test a copy of the app outside the volume. Publish the DMG alongside both ZIPs and the updated SHA256SUMS. The updater still needs the arm64 ZIP.

## Repository gallery / Витрина проекта

`Scripts/render-previews.sh` renders the actual app views with fictional artwork, track metadata, file names and clipboard entries on a supported MacBook. It does not record the desktop. Review screenshots before committing them. The vector hero, download buttons and installer illustration live in `docs/images/v2/`. The public README is intentionally concise; the longer Russian and English user guides retain detailed settings, permissions and troubleshooting.
