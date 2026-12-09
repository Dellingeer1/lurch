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
APP_NAME="Lurch.app"
TARGET_APP="$INSTALL_DIR/$APP_NAME"
TARGET_BIN="$TARGET_APP/Contents/MacOS/Lurch"
SUPPORT_DIR="$HOME/Library/Application Support/Lurch"
CACHE_DIR="$HOME/Library/Caches/io.github.dellingeer1.lurch"
HTTP_STORAGE_DIR="$HOME/Library/HTTPStorages/io.github.dellingeer1.lurch"
KEYMAP_PLIST="$HOME/Library/LaunchAgents/io.github.dellingeer1.lurch.keymap.plist"

resolve_dir() {
    local dir="$1"
    if [ -d "$dir" ]; then
        (cd "$dir" && pwd)
    else
        printf '%s\n' "${dir%/}"
    fi
}

is_applications_dir() {
    local resolved_install="$1"
    local resolved_user_apps
    resolved_user_apps="$(resolve_dir "$HOME/Applications")"
    [ "$resolved_install" = "$resolved_user_apps" ] || [ "$resolved_install" = "/Applications" ]
}

is_our_keymap_active() {
    local current
    current="$(/usr/bin/hidutil property --get UserKeyMapping 2>/dev/null || true)"
    printf '%s\n' "$current" | /usr/bin/awk '
        BEGIN { blocks = 0; src_count = 0; dst_count = 0; src_ok = 0; dst_ok = 0 }
        /\{/ { blocks++ }
        /HIDKeyboardModifierMappingSrc/ {
            src_count++
            if (tolower($0) ~ /= *(51539608097|0xc00000221) *;/) src_ok = 1
        }
        /HIDKeyboardModifierMappingDst/ {
            dst_count++
            if (tolower($0) ~ /= *(30064771181|0x70000006d) *;/) dst_ok = 1
        }
        END {
            exit !(blocks == 1 && src_count == 1 && dst_count == 1 && src_ok == 1 && dst_ok == 1)
        }
    '
}

uninstall_keymap_agent() {
    if [ -f "$KEYMAP_PLIST" ]; then
        rm -f "$KEYMAP_PLIST"
        echo "LaunchAgent eliminado: $KEYMAP_PLIST"
    else
        echo "No existía LaunchAgent: $KEYMAP_PLIST"
    fi

    if is_our_keymap_active; then
        /usr/bin/hidutil property --set '{"UserKeyMapping":[]}' >/dev/null
        echo "Reasignación fn+F4 → F18 limpiada (UserKeyMapping = [])"
    else
        echo "UserKeyMapping no coincide con nuestra reasignación; se deja sin cambios"
    fi
}

# 1. Cerrar cualquier instancia en ejecución.
if pkill -f "Lurch.app/Contents/MacOS/Lurch" 2>/dev/null; then
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if ! pgrep -f "Lurch.app/Contents/MacOS/Lurch" >/dev/null 2>&1; then
            break
        fi
        sleep 0.1
    done
fi

# 2. Desregistrar login item usando la app instalada antes de borrarla.
if [ -x "$TARGET_BIN" ]; then
    "$TARGET_BIN" --unregister-login-item || true
fi

# 3. Quitar LaunchAgent y limpiar hidutil solo si corresponde a ~/Applications o /Applications (sección 12).
RESOLVED_INSTALL_DIR="$(resolve_dir "$INSTALL_DIR")"
if is_applications_dir "$RESOLVED_INSTALL_DIR"; then
    uninstall_keymap_agent
else
    echo "Reasignación fn+F4 → F18 omitida (INSTALL_DIR no es ~/Applications ni /Applications: $RESOLVED_INSTALL_DIR)"
fi

# 4. Borrar la app instalada.
if [ -d "$TARGET_APP" ]; then
    rm -rf "$TARGET_APP"
    echo "Eliminado: $TARGET_APP"
else
    echo "No estaba instalada: $TARGET_APP"
fi

# 5. Conservar o purgar datos de usuario.
if [ "$PURGE" = true ]; then
    if [ -d "$SUPPORT_DIR" ]; then
        rm -rf "$SUPPORT_DIR"
        echo "Datos eliminados: $SUPPORT_DIR"
    else
        echo "No existían datos en: $SUPPORT_DIR"
    fi
    if defaults delete io.github.dellingeer1.lurch 2>/dev/null; then
        echo "Ajustes eliminados: io.github.dellingeer1.lurch"
    else
        echo "No existían ajustes para: io.github.dellingeer1.lurch"
    fi
    if [ -d "$CACHE_DIR" ]; then
        rm -rf "$CACHE_DIR"
        echo "Eliminado: $CACHE_DIR"
    else
        echo "No existía: $CACHE_DIR"
    fi
    if [ -d "$HTTP_STORAGE_DIR" ]; then
        rm -rf "$HTTP_STORAGE_DIR"
        echo "Eliminado: $HTTP_STORAGE_DIR"
    else
        echo "No existía: $HTTP_STORAGE_DIR"
    fi
else
    echo "Datos conservados en: $SUPPORT_DIR (usa --purge para borrarlos)"
fi
