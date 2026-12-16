#!/bin/zsh
set -eu
clang -arch arm64 -mmacosx-version-min=15.4 -Os -fobjc-arc -dynamiclib -install_name @rpath/Bridge.dylib -IVendor/src -IVendor/include Bridge.m Vendor/src/adapter/{globals,now_playing,keys,env,commands}.m Vendor/src/{private,utility}/*.m -framework Foundation -framework AppKit -framework UniformTypeIdentifiers -o "$1"
codesign -fs - "$1"
