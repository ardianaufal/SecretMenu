#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="SecretMenu"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
UNIVERSAL=false
CREATE_DMG=false

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=true ;;
    --dmg) CREATE_DMG=true ;;
    *)
      echo "Unknown option: $arg"
      echo "Usage: $0 [--universal] [--dmg]"
      exit 1
      ;;
  esac
done

echo "Building $APP_NAME..."
cd "$ROOT_DIR"

if [ "$UNIVERSAL" = true ]; then
  swift build -c release --arch arm64 --arch x86_64
  BINARY_PATH="$ROOT_DIR/.build/apple/Products/Release/$APP_NAME"
else
  swift build -c release
  BINARY_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

echo "Bundling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Ad-hoc sign so macOS allows running locally without Xcode provisioning.
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "Built $APP_BUNDLE"

if [ "$CREATE_DMG" = true ]; then
  DMG_PATH="$BUILD_DIR/$APP_NAME.dmg"
  STAGING_DIR="$BUILD_DIR/dmg-staging"
  rm -rf "$STAGING_DIR" "$DMG_PATH"
  mkdir -p "$STAGING_DIR"
  cp -R "$APP_BUNDLE" "$STAGING_DIR/"
  ln -s /Applications "$STAGING_DIR/Applications"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
  rm -rf "$STAGING_DIR"
  echo "Created $DMG_PATH"
fi
