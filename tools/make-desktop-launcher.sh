#!/bin/bash
# 在桌面生成「启动豆包任务管家.app」：没运行就启动并摊开看板，已运行就把看板叫到前面
set -euo pipefail
APP="/Applications/豆包任务管家.app"
L="$HOME/Desktop/启动豆包任务管家.app"

[ -d "$APP" ] || { echo "先安装 $APP"; exit 1; }
rm -rf "$L"
mkdir -p "$L/Contents/MacOS" "$L/Contents/Resources"
cp "$APP/Contents/Resources/AppIcon.icns" "$L/Contents/Resources/" 2>/dev/null || true

cat > "$L/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>启动豆包任务管家</string>
    <key>CFBundleDisplayName</key><string>启动豆包任务管家</string>
    <key>CFBundleExecutable</key><string>launch</string>
    <key>CFBundleIdentifier</key><string>com.shengdi.doubaotaskwarden.launcher</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

cat > "$L/Contents/MacOS/launch" <<'RUN'
#!/bin/bash
APP="/Applications/豆包任务管家.app"
if [ ! -d "$APP" ]; then
  osascript -e 'display alert "没找到「豆包任务管家.app」" message "请先把它拖进「应用程序」文件夹。" as warning' >/dev/null 2>&1
  exit 1
fi
if pgrep -f "豆包任务管家.app/Contents/MacOS" >/dev/null 2>&1; then
  /usr/bin/open "doubaotaskwarden://dashboard" >/dev/null 2>&1
else
  /usr/bin/open -a "$APP" --args --dashboard
fi
exit 0
RUN

chmod +x "$L/Contents/MacOS/launch"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$L" >/dev/null 2>&1 || true
echo "✅ 已生成：$L"
