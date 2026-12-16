#!/bin/zsh
set -eu
cd "${0:A:h}"
app="${1:-$PWD/NotchIsland.app}"
c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources"
cp Info.plist "$c/"
cp LICENSE "$c/Resources/Ostrov-LICENSE.txt"
cp Bridge.pl "$c/Resources/"
cp Vendor/LICENSE "$c/Resources/MediaRemoteAdapter-LICENSE.txt"
if [[ -f Ostrov.icns ]]; then cp Ostrov.icns "$c/Resources"; fi
./bridge.sh "$c/Resources/Bridge.dylib"
swiftc -swift-version 5 -target arm64-apple-macos15.4 -O -whole-module-optimization -parse-as-library *.swift -o "$c/MacOS/Ostrov"
codesign --force --sign - --identifier io.github.priffy34.NotchIsland "$app"
codesign --verify --deep --strict "$app"
