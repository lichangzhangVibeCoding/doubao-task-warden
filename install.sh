#!/bin/bash
# 安装到「应用程序」并启动
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="豆包任务管家"
TARGET="/Applications/$APP_NAME.app"

"$ROOT/build.sh"

echo "▸ 安装到 /Applications"
osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true
pkill -f "$APP_NAME" >/dev/null 2>&1 || true
sleep 1
rm -rf "$TARGET"
cp -R "$ROOT/build/$APP_NAME.app" "$TARGET"
xattr -dr com.apple.quarantine "$TARGET" >/dev/null 2>&1 || true
open "$TARGET"
echo "✅ 已安装：$TARGET"
