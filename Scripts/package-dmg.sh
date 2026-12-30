#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
root="$PWD/dist/$version"
dmgbuild -s Scripts/dmg.py -D app="$root/NotchIsland.app" NotchIsland "$root/NotchIsland-arm64.dmg"
hdiutil verify "$root/NotchIsland-arm64.dmg"
(cd "$root"; shasum -a 256 NotchIsland-arm64.dmg NotchIsland-arm64.zip NotchIsland-source.zip > SHA256SUMS; shasum -a 256 -c SHA256SUMS)
