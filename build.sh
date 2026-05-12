#!/bin/bash
set -e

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

# Sign with Apple Development certificate + entitlements
codesign --force --options runtime \
    --entitlements Flingdows.entitlements \
    --sign "Apple Development: ojsg123@gmail.com (WC378Z5696)" \
    "$APP_BUNDLE"

echo ""
echo "Build complete: $APP_BUNDLE"
echo "Run with:  open $APP_BUNDLE"
