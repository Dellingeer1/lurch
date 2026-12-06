#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

RUN_AFTER_BUILD=false
for arg in "$@"; do
    case "$arg" in
        --run)
            RUN_AFTER_BUILD=true
            ;;
        *)
            echo "Uso: $0 [--run]" >&2
            exit 1
            ;;
    esac
done

swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/SpotlightLight"
APP_DIR="$ROOT_DIR/build/Spotlight Light.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/SpotlightLight"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
if [ -f "$ROOT_DIR/Resources/MenuBarIcon.svg" ]; then
    cp "$ROOT_DIR/Resources/MenuBarIcon.svg" "$APP_DIR/Contents/Resources/MenuBarIcon.svg"
fi

codesign --force --sign - "$APP_DIR"

echo "$APP_DIR"

if [ "$RUN_AFTER_BUILD" = true ]; then
    if pkill -f "Spotlight Light.app/Contents/MacOS/SpotlightLight" 2>/dev/null; then
        # Esperar brevemente a que termine la instancia anterior antes de relanzar.
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            if ! pgrep -f "Spotlight Light.app/Contents/MacOS/SpotlightLight" >/dev/null 2>&1; then
                break
            fi
            sleep 0.1
        done
    fi
    open "$APP_DIR"
fi
