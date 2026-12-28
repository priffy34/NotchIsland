#!/bin/zsh
set -eu
cd "${0:A:h}"
app="${1:-$PWD/NotchIsland.app}"
c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources"
cp Info.plist "$c/"
for localization in Resources/*.lproj; do cp -R "$localization" "$c/Resources/"; done
cp LICENSE "$c/Resources/Ostrov-LICENSE.txt"
cp Bridge.pl "$c/Resources/"
cp Vendor/LICENSE "$c/Resources/MediaRemoteAdapter-LICENSE.txt"
if [[ -f Ostrov.icns ]]; then cp Ostrov.icns "$c/Resources"; fi
./bridge.sh "$c/Resources/Bridge.dylib"
swiftc -swift-version 5 -target arm64-apple-macos15.4 -O -whole-module-optimization -parse-as-library *.swift -o "$c/MacOS/Ostrov"
identifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$c/Info.plist")
[[ "$identifier" == io.github.priffy34.NotchIsland ]] || exit 1
/usr/bin/codesign --force --sign - --identifier "$identifier" "$app"
/usr/bin/codesign --verify --deep --strict "$app"
