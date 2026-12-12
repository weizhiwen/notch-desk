#!/bin/bash
# 构建并打包 release 资产：zip（解压即用）和 dmg（拖进 Applications）。
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
./build.sh >/dev/null

mkdir -p dist
rm -f dist/wtools-*.zip dist/wtools-*.dmg

ditto -c -k --sequesterRsrc --keepParent .build/wtools.app dist/wtools-"$VERSION".zip

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R .build/wtools.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname wtools -srcfolder "$STAGE" -ov -format UDZO \
    dist/wtools-"$VERSION".dmg

ls -lh dist/
echo "next: gh release upload v$VERSION dist/wtools-$VERSION.zip dist/wtools-$VERSION.dmg"
