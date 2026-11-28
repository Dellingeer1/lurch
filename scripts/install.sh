#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [ "$#" -ne 0 ]; then
    echo "Uso: [INSTALL_DIR=/ruta] $0" >&2
    exit 1
fi

INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
APP_NAME="Spotlight Light.app"
BUILD_APP="$ROOT_DIR/build/$APP_NAME"
TARGET_APP="$INSTALL_DIR/$APP_NAME"
CERT_IDENTITY="Spotlight Light Local"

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

if codesign --force --sign "$CERT_IDENTITY" "$TARGET_APP" 2>/dev/null; then
    SIGN_DESCRIPTION="certificado estable \"$CERT_IDENTITY\""
else
    codesign --force --sign - "$TARGET_APP"
    SIGN_DESCRIPTION="ad-hoc (-) [fallback]"
    cat <<EOF
AVISO: no se encontró el certificado de firma "$CERT_IDENTITY"; se usó firma ad-hoc.
Con firma ad-hoc macOS pide de nuevo permisos como "Gestión de apps" tras cada compilación.
Para crear el certificado estable una sola vez:
  1. Abre "Acceso a Llaveros" (Keychain Access).
  2. Menú Acceso a Llaveros → Asistente para certificados → Crear un certificado…
  3. Nombre: $CERT_IDENTITY
     Tipo de identidad: Raíz autofirmada
     Tipo de certificado: Firma de código
  4. Vuelve a ejecutar ./scripts/install.sh
EOF
fi

# 4. Abrir la app instalada.
open "$TARGET_APP"

# 5. Informar firma y estado esperado de apertura al iniciar sesión.
RESOLVED_INSTALL_DIR="$(cd "$INSTALL_DIR" && pwd)"
RESOLVED_USER_APPS="$HOME/Applications"
if [ "$RESOLVED_INSTALL_DIR" = "$RESOLVED_USER_APPS" ] || [ "$RESOLVED_INSTALL_DIR" = "/Applications" ]; then
    LOGIN_ITEM_DESCRIPTION="sí (registrado automáticamente al arrancar vía SMAppService.mainApp)"
else
    LOGIN_ITEM_DESCRIPTION="no (solo se registra si corre desde ~/Applications o /Applications; ruta actual: $RESOLVED_INSTALL_DIR)"
fi

echo "Instalado: $TARGET_APP"
echo "Firma usada: $SIGN_DESCRIPTION"
echo "Abrir al iniciar sesión: $LOGIN_ITEM_DESCRIPTION"
