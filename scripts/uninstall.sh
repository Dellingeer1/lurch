#!/usr/bin/env bash
set -euo pipefail

PURGE=false
for arg in "$@"; do
    case "$arg" in
        --purge)
            PURGE=true
            ;;
        *)
            echo "Uso: [INSTALL_DIR=/ruta] $0 [--purge]" >&2
            exit 1
            ;;
    esac
done

INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
APP_NAME="Spotlight Light.app"
TARGET_APP="$INSTALL_DIR/$APP_NAME"
TARGET_BIN="$TARGET_APP/Contents/MacOS/SpotlightLight"
SUPPORT_DIR="$HOME/Library/Application Support/spotlight-light"

# 1. Cerrar cualquier instancia en ejecución.
if pkill -f "Spotlight Light.app/Contents/MacOS/SpotlightLight" 2>/dev/null; then
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if ! pgrep -f "Spotlight Light.app/Contents/MacOS/SpotlightLight" >/dev/null 2>&1; then
            break
        fi
        sleep 0.1
    done
fi

# 2. Desregistrar login item usando la app instalada antes de borrarla.
if [ -x "$TARGET_BIN" ]; then
    "$TARGET_BIN" --unregister-login-item || true
fi

# 3. Borrar la app instalada.
if [ -d "$TARGET_APP" ]; then
    rm -rf "$TARGET_APP"
    echo "Eliminado: $TARGET_APP"
else
    echo "No estaba instalada: $TARGET_APP"
fi

# 4. Conservar o purgar datos de usuario.
if [ "$PURGE" = true ]; then
    if [ -d "$SUPPORT_DIR" ]; then
        rm -rf "$SUPPORT_DIR"
        echo "Datos eliminados: $SUPPORT_DIR"
    else
        echo "No existían datos en: $SUPPORT_DIR"
    fi
else
    echo "Datos conservados en: $SUPPORT_DIR (usa --purge para borrarlos)"
fi
