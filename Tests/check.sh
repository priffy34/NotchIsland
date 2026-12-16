#!/bin/zsh
set -eu
cd "${0:A:h}/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed '/^@main$/d' Main.swift >"$out/App.swift"
swiftc -swift-version 5 -parse-as-library Music.swift Motion.swift Palette.swift Equalizer.swift Island.swift Storage.swift Collections.swift Views.swift "$out/App.swift" Tests/Check.swift -o "$out/check"
"$out/check"
