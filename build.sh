#!/bin/bash
# 构建 SwiftPM 可执行文件并组装成 .app，ad-hoc 签名。
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=.build/NotchDesk.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/NotchDesk "$APP/Contents/MacOS/NotchDesk"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$APP/Contents/Resources/ui"
cp -R Resources/ui "$APP/Contents/Resources/ui"
codesign --force --sign - "$APP" >/dev/null

echo "built: $(pwd)/$APP"
echo "run:   open $APP"
