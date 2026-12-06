#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [ "$#" -ne 0 ]; then
    echo "Uso: [INSTALL_DIR=/ruta] [SIGN_IDENTITY=nombre] $0" >&2
    exit 1
fi

INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
SIGN_IDENTITY="${SIGN_IDENTITY:-Dellingeer}"
APP_NAME="Spotlight Light.app"
BUILD_APP="$ROOT_DIR/build/$APP_NAME"
TARGET_APP="$INSTALL_DIR/$APP_NAME"
KEYMAP_LABEL="local.spotlight-light.keymap"
KEYMAP_PLIST="$HOME/Library/LaunchAgents/$KEYMAP_LABEL.plist"
KEYMAP_JSON='{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0xC00000221,"HIDKeyboardModifierMappingDst":0x70000006D}]}'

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

install_keymap_agent() {
    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$KEYMAP_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$KEYMAP_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/hidutil</string>
        <string>property</string>
        <string>--set</string>
        <string>$KEYMAP_JSON</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
EOF
    /usr/bin/hidutil property --set "$KEYMAP_JSON" >/dev/null
}

# 1. Compilar en release y armar el bundle reutilizando build.sh.
"$ROOT_DIR/scripts/build.sh"

# 2. Cerrar cualquier instancia en ejecución (de cualquier ruta).
if pkill -f "Spotlight Light.app/Contents/MacOS/SpotlightLight" 2>/dev/null; then
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if ! pgrep -f "Spotlight Light.app/Contents/MacOS/SpotlightLight" >/dev/null 2>&1; then
            break
        fi
        sleep 0.1
    done
fi

# 3. Reemplazar la app en INSTALL_DIR y firmarla con identidad estable (o fallback ad-hoc).
mkdir -p "$INSTALL_DIR"
rm -rf "$TARGET_APP"
cp -R "$BUILD_APP" "$TARGET_APP"

if codesign --force --sign "$SIGN_IDENTITY" "$TARGET_APP" 2>/dev/null; then
    SIGN_DESCRIPTION="certificado estable \"$SIGN_IDENTITY\""
else
    codesign --force --sign - "$TARGET_APP"
    SIGN_DESCRIPTION="ad-hoc (-) [fallback]"
    cat <<EOF
AVISO: no se encontró el certificado de firma "$SIGN_IDENTITY"; se usó firma ad-hoc.
Con firma ad-hoc macOS pide de nuevo permisos como "Gestión de apps" tras cada compilación.
Para crear el certificado estable una sola vez (sirve para todas tus apps personales):
  1. Abre "Acceso a Llaveros" (Keychain Access).
  2. Menú Acceso a Llaveros → Asistente para certificados → Crear un certificado…
  3. Nombre: $SIGN_IDENTITY
     Tipo de identidad: Raíz autofirmada
     Tipo de certificado: Firma de código
  4. Vuelve a ejecutar ./scripts/install.sh
EOF
fi

# 4. Instalar y aplicar la reasignación fn+F4 → F18 solo en ~/Applications o /Applications (sección 12).
RESOLVED_INSTALL_DIR="$(resolve_dir "$INSTALL_DIR")"
if is_applications_dir "$RESOLVED_INSTALL_DIR"; then
    install_keymap_agent
    LOGIN_ITEM_DESCRIPTION='depende del ajuste "Abrir al iniciar sesión" (activado por defecto; se aplica al abrir la app)'
    KEYMAP_DESCRIPTION="sí (LaunchAgent $KEYMAP_PLIST y aplicado con hidutil)"
else
    LOGIN_ITEM_DESCRIPTION="no (solo se registra si corre desde ~/Applications o /Applications; ruta actual: $RESOLVED_INSTALL_DIR)"
    KEYMAP_DESCRIPTION="no instalada (solo se instala cuando INSTALL_DIR es ~/Applications o /Applications; ruta actual: $RESOLVED_INSTALL_DIR)"
fi

# 5. Abrir la app instalada.
open "$TARGET_APP"

# 6. Informar firma, apertura al iniciar sesión y reasignación de tecla.
echo "Instalado: $TARGET_APP"
echo "Firma usada: $SIGN_DESCRIPTION"
echo "Abrir al iniciar sesión: $LOGIN_ITEM_DESCRIPTION"
echo "Reasignación fn+F4 → F18: $KEYMAP_DESCRIPTION"
echo "Se abrieron los Ajustes de Spotlight Light"
