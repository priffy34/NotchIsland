#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed '/^extension Island/,$d' FileActions.swift | sed '/^struct DropTargets:/,/^}/d' >"$out/converter.swift"
swiftc -swift-version 5 -target arm64-apple-macos15.4 -parse-as-library "$out/converter.swift" Tests/FileConversion.swift -o "$out/check"
"$out/check"
