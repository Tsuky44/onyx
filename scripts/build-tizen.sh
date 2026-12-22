#!/usr/bin/env bash
# =============================================================================
# Construit le paquet .wgt autonome Samsung TV (Tizen) pour le Samsung TV Store.
#
# Contrairement au lanceur LG webOS (ADR-0076), le Samsung Apps TV Seller Office
# refuse les Hosted Web Apps pour les comptes standards : ce paquet embarque le
# bundle Flutter Web (STORE_BUILD=true, sans CDN externe), $WEBAPIS et hls.min.js
# en local. L'utilisateur saisit l'adresse de son serveur Onyx dans l'app.
#
# Prérequis :
#   - flutter dans le PATH
#   - zip (ou tizen CLI de Tizen Studio pour signer directement le .wgt)
#
# Variables optionnelles :
#   - ONYX_VERSION            : version X.Y.Z (sinon lue dans app/pubspec.yaml)
#   - TIZEN_PACKAGE_ID        : ID paquet 10 caractères (défaut : comtsukyon)
#   - TIZEN_APP_ID            : ID app complet (défaut : <package>.Onyx)
#   - TIZEN_SECURITY_PROFILE  : profil de signature Tizen Studio (pour tizen package)
# =============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
SOURCE_DIR="$APP_DIR/tizen"
OUT_DIR="$APP_DIR/build/tizen"
STAGE_DIR="$OUT_DIR/stage"
HLS_VERSION="1.4.10"
HLS_URL="https://cdnjs.cloudflare.com/ajax/libs/hls.js/${HLS_VERSION}/hls.min.js"

command -v flutter >/dev/null || {
  echo "flutter introuvable dans le PATH." >&2
  exit 1
}

VERSION="${ONYX_VERSION:-$(sed -n 's/^version:[[:space:]]*\([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p' "$APP_DIR/pubspec.yaml")}"
printf '%s' "$VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || {
  echo "version invalide : '$VERSION' (format attendu : X.Y.Z)" >&2
  exit 1
}

echo "1. Build Flutter Web autonome (STORE_BUILD=true) pour Tizen $VERSION..."
# Pas de --wasm : sans COOP/COEP en file://, skwasm multi-thread est inactif
# et le repli JS CanvasKit local suffit, pour un paquet bien plus léger.
# Flutter exige que --base-href commence et finisse par / : on réécrit ensuite
# <base href="/"> en <base href="./"> dans stage/index.html pour file://.
(cd "$APP_DIR" && flutter build web \
  --release \
  --no-web-resources-cdn \
  --pwa-strategy=none \
  --dart-define=STORE_BUILD=true)

echo "2. Assemblage du paquet Tizen dans $STAGE_DIR..."
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
cp -R "$APP_DIR/build/web/." "$STAGE_DIR/"
find "$STAGE_DIR" -name '*.symbols' -delete
rm -rf "$STAGE_DIR/canvaskit/experimental_webparagraph"

cp "$SOURCE_DIR/config.xml" "$STAGE_DIR/config.xml"
cp "$SOURCE_DIR/icon.png" "$STAGE_DIR/icon.png"

python3 - "$STAGE_DIR/config.xml" "$VERSION" "${TIZEN_PACKAGE_ID:-}" "${TIZEN_APP_ID:-}" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
version, pkg_id, app_id = sys.argv[2], sys.argv[3], sys.argv[4]
xml = path.read_text(encoding="utf-8")

# Ne modifie que l'attribut `version` de la balise <widget>, jamais `<?xml version="1.0"?>`
# ni `required_version="5.5"`.
xml = re.sub(
    r'(<widget\b[^>]*\s)version="[^"]*"',
    lambda m: f'{m.group(1)}version="{version}"',
    xml,
    count=1,
    flags=re.DOTALL,
)
if pkg_id:
    resolved_app_id = app_id or f'{pkg_id}.Onyx'
    xml = re.sub(
        r'(<tizen:application\b[^>]*\s)id="[^"]*"',
        lambda m: f'{m.group(1)}id="{resolved_app_id}"',
        xml,
        count=1,
    )
    xml = re.sub(
        r'(<tizen:application\b[^>]*\s)package="[^"]*"',
        lambda m: f'{m.group(1)}package="{pkg_id}"',
        xml,
        count=1,
    )
path.write_text(xml, encoding="utf-8")
PY

# Injecte $WEBAPIS/webapis/webapis.js uniquement dans le .wgt (évite un 404
# dans server/webui) et embarque hls.min.js localement pour éviter tout CDN.
if [ -f "$SOURCE_DIR/vendor/hls.min.js" ]; then
  cp "$SOURCE_DIR/vendor/hls.min.js" "$STAGE_DIR/hls.min.js"
elif command -v curl >/dev/null; then
  echo "3. Embarquement local de hls.js $HLS_VERSION (zéro CDN)..."
  curl -fsSL "$HLS_URL" -o "$STAGE_DIR/hls.min.js" || {
    echo "Avertissement : téléchargement hls.min.js impossible, repli CDN conservé." >&2
    rm -f "$STAGE_DIR/hls.min.js"
  }
fi

python3 - "$STAGE_DIR/index.html" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
html = path.read_text(encoding="utf-8")
html = html.replace('<base href="/">', '<base href="./">', 1)
webapis = '  <script src="$WEBAPIS/webapis/webapis.js"></script>\n'
target = '  <script src="webos_remote.js"></script>'
if '$WEBAPIS/webapis/webapis.js' not in html and target in html:
    html = html.replace(target, webapis + target, 1)
path.write_text(html, encoding="utf-8")
PY

WGT="$OUT_DIR/Onyx-${VERSION}-tizen.wgt"
rm -f "$WGT"

echo "4. Empaquetage .wgt..."
if command -v tizen >/dev/null && [ -n "${TIZEN_SECURITY_PROFILE:-}" ]; then
  # Dossier neuf : les paquets d'une version précédente restent dans $OUT_DIR et
  # l'un d'eux serait pris pour celui que l'on vient de signer.
  PKG_DIR="$OUT_DIR/pkg"
  rm -rf "$PKG_DIR"
  mkdir -p "$PKG_DIR"
  tizen package -t wgt -s "$TIZEN_SECURITY_PROFILE" -o "$PKG_DIR" -- "$STAGE_DIR"
  BUILT="$(find "$PKG_DIR" -maxdepth 1 -name '*.wgt' | head -n 1)"
  [ -n "$BUILT" ] || {
    echo "tizen package n'a produit aucun .wgt" >&2
    exit 1
  }
  mv -f "$BUILT" "$WGT"
  rm -rf "$PKG_DIR"
  echo "Paquet signé prêt : $WGT"
else
  command -v zip >/dev/null || {
    echo "zip (ou tizen CLI) introuvable pour créer le .wgt." >&2
    exit 1
  }
  (cd "$STAGE_DIR" && zip -qr "$WGT" .)
  echo "Paquet non signé généré : $WGT"
  echo "Pour le signer avec votre certificat Samsung (Tizen Studio) :"
  echo "  tizen package -t wgt -s <votre-profil> -o $OUT_DIR -- $STAGE_DIR"
fi
