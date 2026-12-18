#!/usr/bin/env bash
# =============================================================================
# Signe le .wgt Samsung sur un runner GitHub (Ubuntu), avec le CLI de Tizen Studio.
#
#   usage : sign-tizen.sh <dossier stage> <fichier .wgt>
#
# Lit le certificat Samsung dans l'environnement (secrets du dépôt) :
#   TIZEN_AUTHOR_P12, TIZEN_AUTHOR_PASSWORD,
#   TIZEN_DISTRIBUTOR_P12, TIZEN_DISTRIBUTOR_PASSWORD   (.p12 en base64)
#
# Le .wgt de départ n'est remplacé qu'une fois le paquet signé et vérifié : un
# échec laisse le paquet non signé en place.
#
# Sans secrets : rien n'est fait, sauf avec TIZEN_ALLOW_TEST_CERT=true, qui signe
# avec un certificat jetable. Une TV le refuse, mais cela valide toute la chaîne
# avant d'avoir le vrai certificat.
# =============================================================================
set -euo pipefail

STAGE="$(cd "$1" && pwd)"
WGT="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"

if [ -n "${TIZEN_AUTHOR_P12:-}" ] && [ -n "${TIZEN_DISTRIBUTOR_P12:-}" ]; then
  KIND=samsung
elif [ "${TIZEN_ALLOW_TEST_CERT:-}" = "true" ]; then
  KIND=jetable
else
  echo "::warning::Secrets TIZEN_* absents : le .wgt reste non signé. Voir docs/tizen.md."
  exit 0
fi

# Épinglée, comme Flutter : une montée de version se décide.
TIZEN_VERSION="6.1"
INSTALLER_URL="https://download.tizen.org/sdk/Installer/tizen-studio_${TIZEN_VERSION}/web-cli_Tizen_Studio_${TIZEN_VERSION}_ubuntu-64.bin"
TIZEN="$HOME/tizen-studio/tools/ide/bin/tizen"
DATA="$HOME/tizen-studio-data"
PROFILES="$DATA/profile/profiles.xml"
PROFILE="onyx-ci"

WORK="$(mktemp -d)"
cleanup() {
  # Le profil finit par contenir les mots de passe en clair (voir plus bas).
  rm -f "$PROFILES"
  rm -rf "$WORK"
}
trap cleanup EXIT

if [ ! -x "$TIZEN" ]; then
  echo "Installation du CLI Tizen Studio $TIZEN_VERSION..."
  curl -fsSL --retry 3 -o "$WORK/cli.bin" "$INSTALLER_URL"
  chmod +x "$WORK/cli.bin"
  (cd "$WORK" && ./cli.bin --accept-license "$HOME/tizen-studio")
fi

# L'interface de Tizen Studio règle ce chemin, le CLI seul non.
"$TIZEN" cli-config "profiles.path=$PROFILES"

if [ "$KIND" = "samsung" ]; then
  printf '%s' "$TIZEN_AUTHOR_P12" | base64 -d > "$WORK/author.p12"
  printf '%s' "$TIZEN_DISTRIBUTOR_P12" | base64 -d > "$WORK/distributor.p12"
  AUTHOR_PW="${TIZEN_AUTHOR_PASSWORD:-}"
  DIST_PW="${TIZEN_DISTRIBUTOR_PASSWORD:-}"
  "$TIZEN" security-profiles add -n "$PROFILE" \
    -a "$WORK/author.p12" -p "$AUTHOR_PW" \
    -d "$WORK/distributor.p12" -dp "$DIST_PW"
else
  echo "::warning::Signature avec un certificat jetable : une TV Samsung refusera ce .wgt."
  AUTHOR_PW="onyx-jetable-$RANDOM$RANDOM"
  # Mot de passe public du certificat distributor de test livré avec Tizen Studio.
  DIST_PW="tizenpkcs12passfordsigner"
  rm -f "$DATA/keystore/author/onyx-jetable.p12"
  "$TIZEN" certificate -a onyx-jetable -p "$AUTHOR_PW" -c FR -n "Onyx test" -f onyx-jetable
  "$TIZEN" security-profiles add -n "$PROFILE" \
    -a "$DATA/keystore/author/onyx-jetable.p12" -p "$AUTHOR_PW"
fi

# Le CLI range les mots de passe dans le trousseau du bureau, qu'un runner n'a
# pas : `tizen package` échoue alors en « Invalid password ». On les écrit dans
# le profil (distributor="0" = author, "1" = distributor), effacé en sortie.
AUTHOR_PW="$AUTHOR_PW" DIST_PW="$DIST_PW" python3 - "$PROFILES" "$PROFILE" <<'PY'
import os
import sys
import xml.etree.ElementTree as ET

path, name = sys.argv[1], sys.argv[2]
tree = ET.parse(path)
profile = next(p for p in tree.getroot().iter("profile") if p.get("name") == name)
passwords = {"0": os.environ["AUTHOR_PW"], "1": os.environ["DIST_PW"]}
for item in profile.iter("profileitem"):
    if item.get("distributor") in passwords and item.get("key"):
        item.set("password", passwords[item.get("distributor")])
tree.write(path, encoding="UTF-8", xml_declaration=True)
PY

cp -R "$STAGE" "$WORK/app"
if ! "$TIZEN" package -t wgt -s "$PROFILE" -- "$WORK/app"; then
  tail -40 "$DATA/cli/logs/cli.log" >&2 || true
  echo "::error::tizen package a échoué."
  exit 1
fi

SIGNED="$(find "$WORK/app" -maxdepth 1 -name '*.wgt' | head -n 1)"
if [ -z "$SIGNED" ]; then
  echo "::error::tizen package n'a produit aucun .wgt." >&2
  exit 1
fi

LIST="$(unzip -Z1 "$SIGNED")"
for f in author-signature.xml signature1.xml config.xml index.html; do
  if ! grep -qx "$f" <<<"$LIST"; then
    echo "::error::Le .wgt signé ne contient pas $f." >&2
    exit 1
  fi
done
if grep -qiE '\.(p12|pfx|pwd)$|profiles\.xml$' <<<"$LIST"; then
  echo "::error::Le .wgt contient un fichier de certificat : il n'est pas gardé." >&2
  exit 1
fi

mv -f "$SIGNED" "$WGT"
echo "Paquet signé ($KIND) : $WGT"
