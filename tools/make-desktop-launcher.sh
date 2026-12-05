#!/bin/bash
# 在桌面生成「启动豆包任务管家-开发版.app」
#
# 它启动的是开发形态：裸二进制 build/dev-menubar，菜单栏图标能正常显示。
# 源码比产物新时会先自动重编，编完在后台起进程，再用通知告诉你结果。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
L="$HOME/Desktop/启动豆包任务管家-开发版.app"
ICON="$ROOT/Resources/AppIcon.icns"

rm -rf "$L"
mkdir -p "$L/Contents/MacOS" "$L/Contents/Resources"
[ -f "$ICON" ] && cp "$ICON" "$L/Contents/Resources/AppIcon.icns"

cat > "$L/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>启动豆包任务管家-开发版</string>
    <key>CFBundleDisplayName</key><string>启动豆包任务管家-开发版</string>
    <key>CFBundleExecutable</key><string>launch</string>
    <key>CFBundleIdentifier</key><string>com.shengdi.doubaotaskwarden.dev.launcher</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

cat > "$L/Contents/MacOS/launch" <<RUN
#!/bin/bash
ROOT="$ROOT"
BIN="\$ROOT/build/dev-menubar"
LOG=/tmp/doubao-task-warden-dev.log

notify() {
  /usr/bin/osascript -e "display notification \"\$2\" with title \"豆包任务管家 开发版\"" >/dev/null 2>&1
}

if /usr/bin/pgrep -f "build/dev-menubar" >/dev/null 2>&1; then
  notify x "已经在跑了，菜单栏右侧的叠层图标就是它"
  exit 0
fi

# 源码改过就重编
NEED=0
[ -x "\$BIN" ] || NEED=1
if [ -x "\$BIN" ] && [ -n "\$(/usr/bin/find "\$ROOT/Sources" -name '*.swift' -newer "\$BIN" -print -quit)" ]; then
  NEED=1
fi

if [ "\$NEED" = 1 ]; then
  notify x "源码有改动，正在编译，几秒钟"
  cd "\$ROOT" || exit 1
  mkdir -p "\$ROOT/build"
  if ! /usr/bin/swiftc -O -swift-version 5 -parse-as-library Sources/*.swift -o "\$BIN" \\
      -framework Cocoa -framework SwiftUI -framework UserNotifications -framework ServiceManagement > "\$LOG" 2>&1; then
    /usr/bin/osascript -e 'display alert "开发版编译失败" message "打开终端跑一次 ./tools/dev-menubar.sh 看具体报错。" as warning' >/dev/null 2>&1
    exit 1
  fi
fi

# 两个实例会抢同一份 state.json，先把 .app 版停掉
/usr/bin/pkill -f "豆包任务管家.app/Contents/MacOS" >/dev/null 2>&1 || true

/usr/bin/nohup "\$BIN" > "\$LOG" 2>&1 &
disown 2>/dev/null || true
sleep 1.5

if /usr/bin/pgrep -f "build/dev-menubar" >/dev/null 2>&1; then
  notify x "起来了，菜单栏右侧出现叠层图标，点它开面板"
else
  /usr/bin/osascript -e 'display alert "开发版没起来" message "看 /tmp/doubao-task-warden-dev.log 里的报错。" as warning' >/dev/null 2>&1
fi
exit 0
RUN

chmod +x "$L/Contents/MacOS/launch"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$L" >/dev/null 2>&1 || true
echo "✅ 已生成：$L"