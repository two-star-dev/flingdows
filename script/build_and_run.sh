#!/bin/bash
set -euo pipefail

APP_NAME="Flingdows"
APP_BUNDLE="build/${APP_NAME}.app"

if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
    pkill -x "$APP_NAME"
    sleep 0.3
fi

./build.sh

case "${1:-}" in
    --verify)
        /usr/bin/open -n "$APP_BUNDLE"
        sleep 1
        pgrep -x "$APP_NAME" >/dev/null
        echo "Verified ${APP_NAME} is running"
        ;;
    *)
        /usr/bin/open -n "$APP_BUNDLE"
        ;;
esac
