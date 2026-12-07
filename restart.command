#!/bin/bash
# 重新构建并重启 NotchDesk。构建失败就不动正在跑的实例。
# 双击本文件即可运行；带参数运行则透传给 app，例如 ./restart.command --dev
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

pkill -f "NotchDesk.app/Contents/MacOS/NotchDesk" 2>/dev/null || true
sleep 0.6
open .build/NotchDesk.app --args "$@"

echo "restarted: $(pwd)/.build/NotchDesk.app"
