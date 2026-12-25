#!/bin/sh
# Builds the Release app in build/. The build number changes every time, otherwise macOS keeps
# running the old version of the widget extension.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodebuild -quiet -project MenuBarLyrics.xcodeproj -scheme MenuBarLyrics -configuration Release \
    -derivedDataPath build CURRENT_PROJECT_VERSION="$(date +%s)" build
echo "App ready: $PWD/build/Build/Products/Release/MenuBarLyrics.app"
