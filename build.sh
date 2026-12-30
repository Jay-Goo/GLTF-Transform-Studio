#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="GLTF Transform Studio"
BIN_NAME="GLTFTransformStudio"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

SOURCES=(
  "$ROOT_DIR/Sources/GLTFTransformMac/Models.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/ShellEnvironment.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/EnvironmentManager.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/CompressionRunner.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/EnvironmentBannerView.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/ParametersSidebarView.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/ModelPreviewView.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/ContentView.swift"
  "$ROOT_DIR/Sources/GLTFTransformMac/AppMain.swift"
)

PLUGIN_FLAGS=()
SDK_PATH=""
if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" ]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
else
  SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
  if [ -d "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins" ]; then
    PLUGIN_FLAGS=(-plugin-path "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins")
  fi
fi

rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "==> Compiling arm64 slice (Apple Silicon)..."
swiftc -O -parse-as-library \
  -sdk "$SDK_PATH" \
  ${PLUGIN_FLAGS[@]+"${PLUGIN_FLAGS[@]}"} \
  -target arm64-apple-macosx13.0 \
  "${SOURCES[@]}" \
  -o "$BUILD_DIR/${BIN_NAME}_arm64"

echo "==> Compiling x86_64 slice (Intel)..."
swiftc -O -parse-as-library \
  -sdk "$SDK_PATH" \
  ${PLUGIN_FLAGS[@]+"${PLUGIN_FLAGS[@]}"} \
  -target x86_64-apple-macosx13.0 \
  "${SOURCES[@]}" \
  -o "$BUILD_DIR/${BIN_NAME}_x86_64"

echo "==> Creating Universal Binary with lipo..."
lipo -create \
  "$BUILD_DIR/${BIN_NAME}_arm64" \
  "$BUILD_DIR/${BIN_NAME}_x86_64" \
  -output "$MACOS_DIR/$BIN_NAME"

rm -f "$BUILD_DIR/${BIN_NAME}_arm64" "$BUILD_DIR/${BIN_NAME}_x86_64"

echo "==> Generating AppIcon.icns..."
swift "$ROOT_DIR/Resources/generate_icon.swift" "$BUILD_DIR"
sips -s format icns "$BUILD_DIR/AppIcon.iconset/icon_512x512@2x.png" --out "$RESOURCES_DIR/AppIcon.icns" >/dev/null
rm -rf "$BUILD_DIR/AppIcon.iconset"

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp -R "$ROOT_DIR/Resources/Viewer" "$RESOURCES_DIR/Viewer"
chmod +x "$MACOS_DIR/$BIN_NAME"

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Verifying Universal Binary architectures..."
lipo -info "$MACOS_DIR/$BIN_NAME"
file "$MACOS_DIR/$BIN_NAME"

echo "==> Creating distributable ZIP archive..."
ditto -c -k --keepParent "$APP_BUNDLE" "$BUILD_DIR/GLTF-Transform-Studio-macOS-Universal.zip"

echo "✅ Build complete:"
echo "   App: $APP_BUNDLE"
echo "   Zip: $BUILD_DIR/GLTF-Transform-Studio-macOS-Universal.zip"
