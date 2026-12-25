#!/bin/sh
# Compile l'app en Release dans build/. Le numéro de build change à chaque fois :
# sinon macOS garde l'ancienne version de l'extension widget en mémoire.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodebuild -quiet -project MenuBarLyrics.xcodeproj -scheme MenuBarLyrics -configuration Release \
    -derivedDataPath build CURRENT_PROJECT_VERSION="$(date +%s)" build
echo "App prête : $PWD/build/Build/Products/Release/MenuBarLyrics.app"
