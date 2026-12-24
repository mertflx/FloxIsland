#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
macos_dev="$(xcode-select -p)"
plugins="$macos_dev/usr/lib/swift/host/plugins/testing"
args=(--disable-xctest)
if [[ -f "$plugins/libTestingMacros.dylib" ]]; then
    args+=(-Xswiftc -plugin-path -Xswiftc "$plugins")
fi
swift test "${args[@]}" "$@"
