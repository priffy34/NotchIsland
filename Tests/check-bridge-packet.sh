#!/bin/zsh
set -eu
cd "${0:A:h}/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
clang -fobjc-arc -framework Foundation -framework ImageIO -framework CoreGraphics BridgePacket.m Tests/BridgePacketCheck.m -o "$out/check"
"$out/check"
