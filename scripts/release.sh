#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [ "$#" -ne 0 ]; then
    echo "Uso: [SIGN_IDENTITY=nombre] [RELEASE_REPO=owner/repo] $0" >&2
    exit 1
fi

INFO_PLIST="$ROOT_DIR/Resources/Info.plist"
SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO_PLIST")"

if [ -z "$SHORT_VERSION" ] || [ "$SHORT_VERSION" != "$BUNDLE_VERSION" ]; then
    echo "Error: CFBundleShortVersionString ($SHORT_VERSION) y CFBundleVersion ($BUNDLE_VERSION) deben existir y ser iguales." >&2
    exit 1
fi

VERSION="$SHORT_VERSION"
TAG="v$VERSION"
NOTES_FILE="$ROOT_DIR/docs/releases/$VERSION.md"
SIGN_IDENTITY="${SIGN_IDENTITY:-Dellingeer}"
RELEASE_REPO="${RELEASE_REPO:-Dellingeer1/lurch}"
APP_DIR="$ROOT_DIR/build/Lurch.app"
RELEASE_DIR="$ROOT_DIR/build/release"
ZIP_PATH="$RELEASE_DIR/Lurch-$VERSION.zip"

if [ -n "$(git status --porcelain)" ]; then
    echo "Error: el árbol de git tiene cambios sin confirmar." >&2
    exit 1
fi

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [ "$CURRENT_BRANCH" != "main" ]; then
    echo "Error: debes estar en la rama main (rama actual: $CURRENT_BRANCH)." >&2
    exit 1
fi

git fetch origin

HEAD_SHA="$(git rev-parse HEAD)"
ORIGIN_MAIN_SHA="$(git rev-parse origin/main)"
if [ "$HEAD_SHA" != "$ORIGIN_MAIN_SHA" ]; then
    echo "Error: HEAD ($HEAD_SHA) no coincide con origin/main ($ORIGIN_MAIN_SHA)." >&2
    exit 1
fi

if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    echo "Error: la etiqueta $TAG ya existe en local." >&2
    exit 1
fi

if git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then
    echo "Error: la etiqueta $TAG ya existe en origin." >&2
    exit 1
fi

if [ ! -f "$NOTES_FILE" ]; then
    echo "Error: falta el archivo de notas de la versión: docs/releases/$VERSION.md" >&2
    exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
    echo "Error: gh no está autenticado. Ejecuta 'gh auth login'." >&2
    exit 1
fi

"$ROOT_DIR/scripts/build.sh"

if ! codesign --force --sign "$SIGN_IDENTITY" "$APP_DIR"; then
    echo "Error: no se pudo firmar con la identidad \"$SIGN_IDENTITY\"." >&2
    exit 1
fi

codesign --verify --strict "$APP_DIR"

mkdir -p "$RELEASE_DIR"
rm -f "$RELEASE_DIR"/Lurch-*.zip
echo "Zips anteriores borrados de build/release"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "SHA-256:"
shasum -a 256 "$ZIP_PATH"

RELEASE_URL="$(gh release create "$TAG" "$ZIP_PATH" \
    --repo "$RELEASE_REPO" \
    --target "$HEAD_SHA" \
    --title "Lurch $VERSION" \
    --notes-file "$NOTES_FILE")"

git fetch --tags

echo "Release publicada: $RELEASE_URL"
