#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
BUILD="${BUILD_DIR:-$PWD/.build}"
APP="$BUILD/Decklet.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
FLAGS=(-swift-version 5 -target "$(uname -m)-apple-macosx14.0" -module-cache-path "${MODULE_CACHE:-$BUILD/cache}")
xcrun swiftc "${FLAGS[@]}" -O -whole-module-optimization -parse-as-library Sources/*.swift -o "$BUILD/Decklet"
xcrun swiftc "${FLAGS[@]}" Tools/Icon.swift -o "$BUILD/Icon"
"$BUILD/Icon" "$APP/Contents/Resources/Decklet.icns"
install -m 755 "$BUILD/Decklet" "$APP/Contents/MacOS/Decklet"
plutil -lint Info.plist
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "$APP"
