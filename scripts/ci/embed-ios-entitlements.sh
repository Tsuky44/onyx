#!/usr/bin/env bash
# =============================================================================
# Onyx — inscrire les droits de l'app iPhone dans une archive non signee
# =============================================================================
# Usage : scripts/ci/embed-ios-entitlements.sh <chemin/vers/Runner.xcarchive>
#
# Pourquoi. L'archive se construit sans signature (`--no-codesign`), et les
# droits (notifications d'Apple, trousseau partage avec l'extension) vivent dans
# la signature. A l'export, xcodebuild reprend ceux de l'archive : sans cette
# etape il n'en trouve aucun, l'envoi reussit, et l'iPhone ne recoit jamais de
# notification. Une signature locale (« - ») suffit a les porter ; l'export la
# remplace par celle du projet.
#
# WITHOUT_APP_GROUP=1 retire le dossier que l'app partage avec ses extensions :
# pour un compte Apple ou il n'est pas encore cree. L'activite en direct
# s'affiche alors sans titre ni affiche.
# =============================================================================
set -euo pipefail

ARCHIVE="${1:?Usage: $0 <chemin/vers/.xcarchive>}"
TEAM="${TEAM_ID:-J399YTMT5R}"
IOS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../app/ios" && pwd)"
APP="$ARCHIVE/Products/Applications/Runner.app"

for name in NotificationService NoticeContent OnyxLive; do
  if [[ ! -d "$APP/PlugIns/$name.appex" ]]; then
    echo "::error::Extension absente de l'archive : $name.appex" >&2
    exit 1
  fi
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

sign() {
  local bundle="$1" source="$2" name="$3"
  sed "s/\$(AppIdentifierPrefix)/$TEAM./g" "$source" > "$WORK/$name.plist"
  if /usr/libexec/PlistBuddy -c "Print :aps-environment" "$WORK/$name.plist" >/dev/null 2>&1; then
    # TestFlight et l'App Store passent par le service de production d'Apple.
    /usr/libexec/PlistBuddy -c "Set :aps-environment production" "$WORK/$name.plist"
  fi
  if [[ -n "${WITHOUT_APP_GROUP:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.application-groups" "$WORK/$name.plist"
  fi
  /usr/bin/codesign --force --sign - --generate-entitlement-der \
    --entitlements "$WORK/$name.plist" "$bundle"
}

# Du dedans vers le dehors : codesign refuse une app dont le contenu ne l'est pas.
while IFS= read -r -d '' nested; do
  /usr/bin/codesign --force --sign - "$nested"
done < <(find "$APP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0)
# La carte de l'appui long ne demande aucun droit, mais l'app ne se signe pas tant
# qu'elle ne l'est pas.
/usr/bin/codesign --force --sign - "$APP/PlugIns/NoticeContent.appex"
# Celles-ci ouvrent ce que le serveur a chiffre : il leur faut le trousseau, et
# le dossier commun.
for name in NotificationService OnyxLive; do
  sign "$APP/PlugIns/$name.appex" "$IOS/$name/$name.entitlements" "$name"
done
sign "$APP" "$IOS/Runner/Runner.entitlements" app

/usr/bin/codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "aps-environment"
echo "Droits inscrits dans l'archive : notifications d'Apple et trousseau partage."
