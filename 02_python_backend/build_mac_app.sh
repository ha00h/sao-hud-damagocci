#!/bin/bash
# .venv 의 파이썬(Python.app)을 복제해 Dock 에 "Damagocci" 이름/아이콘으로 표시되는 번들을 만든다.
set -e
cd "$(dirname "$0")"

APP_NAME="Damagocci"
APP_DIR="build/${APP_NAME}.app"
BASE_PREFIX=$(.venv/bin/python -c 'import sys; print(sys.base_prefix)')
SRC_APP="${BASE_PREFIX}/Resources/Python.app"

if [ ! -d "$SRC_APP" ]; then
    echo "⚠️ Python.app 을 찾을 수 없습니다: $SRC_APP (framework 빌드 파이썬이 아님)"
    exit 1
fi

rm -rf "$APP_DIR"
mkdir -p build
cp -R "$SRC_APP" "$APP_DIR"
mv "$APP_DIR/Contents/MacOS/Python" "$APP_DIR/Contents/MacOS/$APP_NAME"
rm -f "$APP_DIR/Contents/Resources/"*.icns

ICONSET="build/${APP_NAME}.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z $size $size assets/app_icon.png --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
    sips -z $((size * 2)) $((size * 2)) assets/app_icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/${APP_NAME}.icns"
rm -rf "$ICONSET"

PLIST="$APP_DIR/Contents/Info.plist"
plutil -replace CFBundleName -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleDisplayName -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleExecutable -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleIdentifier -string "com.damagocci.backend" "$PLIST"
plutil -replace CFBundleIconFile -string "${APP_NAME}.icns" "$PLIST"
plutil -replace NSCameraUsageDescription -string "자세와 행동을 분석하기 위해 카메라를 사용합니다." "$PLIST"

# Info.plist 를 바꾸면 서명이 깨지므로 ad-hoc 으로 다시 서명
codesign --force --deep --sign - "$APP_DIR" > /dev/null 2>&1

echo "✅ $APP_DIR 생성 완료"
