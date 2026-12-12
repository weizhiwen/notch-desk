#!/bin/bash
# 重新构建并重启 wtools。构建失败就不动正在跑的实例。
# 双击本文件即可运行；带参数运行则透传给 app，例如 ./restart.command --dev
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

pkill -f "wtools.app/Contents/MacOS/wtools" 2>/dev/null || true
sleep 0.6
open .build/wtools.app --args "$@"

echo "restarted: $(pwd)/.build/wtools.app"
