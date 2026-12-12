#!/bin/bash
# 一条命令发版：撞版本号 → 提交 → 打 tag → 推送 → 打包 → gh release。
# 用法：./release.sh [major|minor|patch|X.Y.Z]，默认 patch。
set -euo pipefail
cd "$(dirname "$0")"

BUMP=${1:-patch}
CUR=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" Info.plist)

case "$BUMP" in
  major) NEW="$(( $(cut -d. -f1 <<<"$CUR") + 1 )).0.0" ;;
  minor) NEW="$(cut -d. -f1 <<<"$CUR").$(( $(cut -d. -f2 <<<"$CUR") + 1 )).0" ;;
  patch) NEW="$(cut -d. -f1,2 <<<"$CUR").$(( $(cut -d. -f3 <<<"$CUR") + 1 ))" ;;
  [0-9]*.[0-9]*.[0-9]*) NEW=$BUMP ;;
  *) echo "用法：./release.sh [major|minor|patch|X.Y.Z]" >&2; exit 1 ;;
esac

TAG="v$NEW"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "tag $TAG 已存在" >&2
  exit 1
fi

echo "==> $CUR → $NEW (build $((BUILD + 1)))"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $NEW" Info.plist
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $((BUILD + 1))" Info.plist

git add -A
if ! git diff --cached --quiet; then
  git commit -q -m "release: $TAG"
fi
git tag -a "$TAG" -m "$TAG"
# 统一走 gh 凭据的 HTTPS：本机 SSH 到 github 会被劫持到 198.18.0.148
git -c 'url.https://github.com/.insteadOf=git@github.com:' \
    -c 'credential.helper=!gh auth git-credential' push --follow-tags
./package.sh

gh release create "$TAG" dist/NotchDesk-"$NEW".zip dist/NotchDesk-"$NEW".dmg \
  --title "NotchDesk $NEW" --generate-notes
echo "==> 发布完成：$(gh release view "$TAG" --json url -q .url)"
