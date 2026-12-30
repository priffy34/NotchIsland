#!/bin/zsh
set -euo pipefail
setopt extendedglob
cd "${0:A:h}/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed '/^@main$/d' Main.swift > "$out/App.swift"
swiftc -target arm64-apple-macos15.4 -whole-module-optimization -swift-version 5 -parse-as-library *.swift~Main.swift "$out/App.swift" Tests/ReleasePreview.swift -o "$out/releasepreview"
"$out/releasepreview" "$PWD/docs/images/v2"
