#!/bin/zsh
set -eu
setopt extendedglob
cd "${0:A:h}/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed '/^@main$/d' Main.swift >"$out/App.swift"
swiftc -target arm64-apple-macos15.4 -swift-version 5 -parse-as-library *.swift~Main.swift "$out/App.swift" Tests/PerformanceCheck.swift -o "$out/check"
"$out/check"
