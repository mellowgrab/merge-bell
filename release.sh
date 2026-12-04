#!/bin/bash
# Builds the Direct configuration of Merge Bell (universal, ad-hoc signed, not sandboxed, token, glab and Review with
# Claude) and zips it into dist/ for a GitHub release, then checks the unzipped copy. Uploads nothing.
set -euo pipefail
cd "$(dirname "$0")"

NAME="Merge Bell"
DERIVED=build/direct

xcodebuild -project MergeBell.xcodeproj -scheme MergeBell -configuration Direct -destination "generic/platform=macOS" \
    -derivedDataPath "$DERIVED" -quiet clean build

APP="$DERIVED/Build/Products/Direct/$NAME.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
ZIP="dist/Merge-Bell-$VERSION.zip"

mkdir -p dist
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

CHECK=$(mktemp -d)
trap 'rm -rf "$CHECK"' EXIT
ditto -x -k "$ZIP" "$CHECK"
BINARY="$CHECK/$NAME.app/Contents/MacOS/$NAME"

codesign --verify --deep --strict "$CHECK/$NAME.app"
ARCHS=$(lipo -archs "$BINARY")
if [[ "$ARCHS" != *arm64* || "$ARCHS" != *x86_64* ]]; then
    echo "Not universal: $ARCHS" >&2
    exit 1
fi
# No grep -q: with pipefail, an early exit makes nm fail with SIGPIPE and hides the match.
if nm -a "$BINARY" | grep /Users/ >/dev/null || strings -a "$BINARY" | grep /Users/ >/dev/null; then
    echo "The app contains a /Users/ path" >&2
    exit 1
fi

echo "Built $ZIP ($ARCHS)"
shasum -a 256 "$ZIP"
