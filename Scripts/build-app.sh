#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
target="dist/Flox Island.app"
mkdir -p dist
staging="$(mktemp -d "dist/.package.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
bundle="$staging/Flox Island.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$bin_dir/FloxIsland" "$bundle/Contents/MacOS/FloxIsland"
install -m 644 Scripts/Info.plist "$bundle/Contents/Info.plist"
install -m 644 LICENSE NOTICE.md DESIGN.md Vendor/LicenseNotices/vedid-LICENSE "$bundle/Contents/Resources"
install -m 644 .build/checkouts/Yams/LICENSE "$bundle/Contents/Resources/Yams-LICENSE"
install -m 644 Vendor/MediaRemoteAdapter/LICENSE "$bundle/Contents/Resources/MediaRemoteAdapter-LICENSE"
install -m 644 Vendor/MediaRemoteAdapter/mediaremote-adapter.pl "$bundle/Contents/Resources/"
mkdir -p "$bundle/Contents/Frameworks"
ditto Vendor/MediaRemoteAdapter/MediaRemoteAdapter.framework "$bundle/Contents/Frameworks/MediaRemoteAdapter.framework"
if [[ "$(uname -m)" == "arm64" ]]; then
    xcrun clang -arch arm64 -mmacosx-version-min=14.0 -fmodules -I Vendor/m1ddc/headers \
        Vendor/m1ddc/sources/*.m -framework CoreDisplay -o "$bundle/Contents/MacOS/flox-ddc"
    codesign --force --sign - "$bundle/Contents/MacOS/flox-ddc"
    install -m 644 Vendor/m1ddc/LICENSE "$bundle/Contents/Resources/m1ddc-LICENSE"
fi
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
# Replace the bundle so files dropped from a build cannot linger and break its signature.
rm -rf "$target"
mv "$bundle" "$target"
printf '%s\n' "$PWD/$target"
