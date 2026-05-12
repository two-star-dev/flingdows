#!/bin/bash
set -e
set -u
set -o pipefail

APP_NAME="Flingdows"
BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "Building $APP_NAME..."

rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Compile all Swift sources
swiftc -O \
    -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME" \
    Sources/*.swift \
    -framework Cocoa \
    -framework ApplicationServices

# Copy Info.plist
cp Info.plist "$APP_BUNDLE/Contents/"

# Sign ad hoc by default so the project builds on any local machine.
# Set SIGN_IDENTITY to an Apple Development identity for a hardened signed build.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_BUNDLE"
else
    codesign --force --options runtime \
        --entitlements Flingdows.entitlements \
        --sign "$SIGN_IDENTITY" \
        "$APP_BUNDLE"
fi

echo ""
echo "Build complete: $APP_BUNDLE"
echo "Run with:  open $APP_BUNDLE"
