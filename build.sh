#!/bin/bash
# 构建「豆包任务管家」.app
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="豆包任务管家"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
BIN="$APP/Contents/MacOS/$APP_NAME"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "▸ 编译 Swift 源码"
swiftc -O -swift-version 5 -parse-as-library \
  -target arm64-apple-macos13.0 \
  -framework Cocoa -framework SwiftUI -framework UserNotifications -framework ServiceManagement \
  "$ROOT"/Sources/*.swift \
  -o "$BIN"

echo "▸ 写入 Info.plist"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>豆包任务管家</string>
    <key>CFBundleDisplayName</key>
    <string>豆包任务管家</string>
    <key>CFBundleExecutable</key>
    <string>豆包任务管家</string>
    <key>CFBundleIdentifier</key>
    <string>com.shengdi.doubaotaskwarden</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>本地工具 · 数据只存在这台 Mac 上</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.shengdi.doubaotaskwarden.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>doubaotaskwarden</string>
            </array>
        </dict>
    </array>
    <key>NSAppleEventsUsageDescription</key>
    <string>用于在终端里打开豆包 CLI 登录、继续会话。</string>
</dict>
</plist>
PLIST

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "▸ 签名（ad-hoc）"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "  签名失败，可忽略"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" >/dev/null 2>&1 || true

echo "✅ 构建完成：$APP"