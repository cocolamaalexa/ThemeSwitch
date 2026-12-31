#!/bin/zsh
set -e
cd "$(dirname "$0")"
swift build -c release
APP="ThemeSwitch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/ThemeSwitch "$APP/Contents/MacOS/ThemeSwitch"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
echo "Built $APP — run: open $APP"
