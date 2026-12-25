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
# =============================================================================
set -euo pipefail

ARCHIVE="${1:?Usage: $0 <chemin/vers/.xcarchive>}"
TEAM="${TEAM_ID:-J399YTMT5R}"
IOS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../app/ios" && pwd)"
APP="$ARCHIVE/Products/Applications/Runner.app"
EXTENSION="$APP/PlugIns/NotificationService.appex"

if [[ ! -d "$EXTENSION" ]]; then
  echo "::error::Extension de notification absente de l'archive : $EXTENSION" >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

sign() {
  local bundle="$1" source="$2" name="$3"
  sed "s/\$(AppIdentifierPrefix)/$TEAM./g" "$source" > "$WORK/$name.plist"
  if /usr/libexec/PlistBuddy -c "Print :aps-environment" "$WORK/$name.plist" >/dev/null 2>&1; then
    # TestFlight et l'App Store passent par le service de production d'Apple.
    /usr/libexec/PlistBuddy -c "Set :aps-environment production" "$WORK/$name.plist"
  fi
  /usr/bin/codesign --force --sign - --generate-entitlement-der \
    --entitlements "$WORK/$name.plist" "$bundle"
}

# Du dedans vers le dehors : codesign refuse une app dont le contenu ne l'est pas.
while IFS= read -r -d '' nested; do
  /usr/bin/codesign --force --sign - "$nested"
done < <(find "$APP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0)
# Celles qui ne demandent aucun droit : la carte de l'appui long et l'activite
# en direct. L'app ne se signe pas tant qu'elles ne le sont pas.
for name in NoticeContent OnyxLive; do
  if [[ ! -d "$APP/PlugIns/$name.appex" ]]; then
    echo "::error::Extension absente de l'archive : $name.appex" >&2
    exit 1
  fi
  /usr/bin/codesign --force --sign - "$APP/PlugIns/$name.appex"
done
sign "$EXTENSION" "$IOS/NotificationService/NotificationService.entitlements" extension
sign "$APP" "$IOS/Runner/Runner.entitlements" app

/usr/bin/codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "aps-environment"
echo "Droits inscrits dans l'archive : notifications d'Apple et trousseau partage."
