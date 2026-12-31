#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD="${BUILD_DIR:-$PWD/.build}"
mkdir -p "$BUILD"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -module-cache-path "${MODULE_CACHE:-$BUILD/cache}" \
    -parse-as-library $(find Sources -name '*.swift' ! -name 'DeckletApp.swift' | sort) Tests/Check.swift -o "$BUILD/Check"
"$BUILD/Check" "$@"
