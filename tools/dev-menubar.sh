#!/bin/bash
# 开发模式：编成不带 .app 外壳的裸二进制跑起来。
#
# 为什么需要它：macOS 26 会把本机自行编译（临时签名）.app 的菜单栏状态项
# 分配到屏幕外，肉眼看不见；同一份代码不带 .app 外壳运行就正常。
# 所以调菜单栏图标、数字、点击行为时用这个，日常用 ./build.sh 出的看板版。
#
# 用法：
#   ./tools/dev-menubar.sh           真实会话
#   ./tools/dev-menubar.sh --demo    演示数据

set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/dev-menubar"

echo "▸ 编译裸二进制"
mkdir -p "$ROOT/build"
swiftc -O -swift-version 5 -parse-as-library \
  "$ROOT"/Sources/*.swift \
  -o "$OUT" \
  -framework Cocoa -framework SwiftUI -framework UserNotifications -framework ServiceManagement

# 同一个 state.json 只让一个实例写，先把 .app 版停掉
if pgrep -f "豆包任务管家.app/Contents/MacOS" >/dev/null 2>&1; then
  echo "▸ 停掉正在运行的 .app 版"
  pkill -f "豆包任务管家.app/Contents/MacOS" || true
  sleep 1
fi

echo "▸ 启动（菜单栏图标应该出现在右侧图标区）"
echo "  退出：菜单里选退出，或 kill $(basename "$OUT")"
exec "$OUT" "$@"