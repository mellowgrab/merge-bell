#!/bin/bash
# Builds the Local configuration of Merge Bell (glab and token, not sandboxed) and installs it into ~/Applications,
# replacing a running copy. The App Store build is made in Xcode with Product → Archive.
set -euo pipefail
cd "$(dirname "$0")"

NAME="Merge Bell"
TARGET="$HOME/Applications/$NAME.app"

xcodebuild -project MergeBell.xcodeproj -scheme MergeBell -configuration Local -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath build -quiet build

pkill -x "$NAME" || true
mkdir -p "$HOME/Applications"
rm -rf "$TARGET"
ditto "build/Build/Products/Local/$NAME.app" "$TARGET"
echo "Installed $TARGET"
