#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' Info.plist)
[[ "$id" == io.github.priffy34.NotchIsland ]] || { echo 'Only the public bundle may be packaged' >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo 'Commit changes before packaging a release.' >&2; exit 1; }
root="$PWD/dist/$version"
[[ ! -e "$root" ]] || { echo "Already exists: $root" >&2; exit 1; }
mkdir -p "$root"
./build.sh "$root/NotchIsland.app"
/usr/bin/codesign --verify --deep --strict "$root/NotchIsland.app"
/usr/bin/ditto -c -k --norsrc --keepParent "$root/NotchIsland.app" "$root/NotchIsland-arm64.zip"
/usr/bin/unzip -tq "$root/NotchIsland-arm64.zip"
git archive --format=zip --prefix=NotchIsland/ HEAD > "$root/NotchIsland-source.zip"
/usr/bin/unzip -tq "$root/NotchIsland-source.zip"
(cd "$root" && /usr/bin/shasum -a 256 NotchIsland-arm64.zip NotchIsland-source.zip > SHA256SUMS && /usr/bin/shasum -a 256 -c SHA256SUMS)
