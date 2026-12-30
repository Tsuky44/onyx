#!/usr/bin/env bash
# =============================================================================
# Onyx — envoi d'une archive Xcode sur TestFlight (CI)
# =============================================================================
# Usage (depuis la CI, sur un runner macOS) :
#   scripts/ci/testflight-upload.sh <chemin/vers/Runner.xcarchive>
#
# Variables d'environnement requises :
#   ASC_KEY_ID      Key ID de la cle API App Store Connect
#   ASC_ISSUER_ID   Issuer ID de l'equipe
#   ASC_KEY_P8      contenu du fichier AuthKey_<id>.p8
#
# L'archive peut etre non signee : xcodebuild la signe a l'export avec les
# certificats de distribution qu'Apple gere dans le cloud, puis l'envoie a App
# Store Connect (destination=upload). Aucun .p12 ni profil a entretenir, mais
# la cle doit avoir le role Admin, le seul autorise a utiliser ces
# certificats. La plateforme (iOS, tvOS) est deduite de l'archive, d'ou un
# seul script pour les deux jobs de release.yml.
#
# Sort avec le code 3 quand le compte Apple n'accepte pas le groupe d'apps de
# l'archive : reessayer n'y changerait rien, l'appelant peut s'en passer.
# =============================================================================

set -euo pipefail

ARCHIVE="${1:?Usage: $0 <chemin/vers/.xcarchive>}"
: "${ASC_KEY_ID:?ASC_KEY_ID manquant}"
: "${ASC_ISSUER_ID:?ASC_ISSUER_ID manquant}"
: "${ASC_KEY_P8:?ASC_KEY_P8 manquant}"

if [[ ! -d "$ARCHIVE" ]]; then
  echo "::error::Archive introuvable : $ARCHIVE" >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

KEY_PATH="$WORK/AuthKey_${ASC_KEY_ID}.p8"
printf '%s\n' "$ASC_KEY_P8" > "$KEY_PATH"

# L'equipe est celle des projets Xcode (DEVELOPMENT_TEAM). Les numeros de
# version et de build viennent de l'archive : les laisser a Xcode les
# desynchroniserait de la Release GitHub.
PLIST="$WORK/ExportOptions.plist"
cat > "$PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>J399YTMT5R</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
EOF

# App Store Connect refuse de clore un envoi tant qu'il traite le precedent
# (« This resource is currently being updated », vu le 2026-11-12 sur le
# build 135, envoye 17 minutes apres le 134) : xcodebuild abandonne au bout de
# trois secondes, et l'etape, qui ne bloque pas la release, laisse le job vert
# sans que le build arrive sur TestFlight. Le traitement d'Apple dure quelques
# minutes : on attend et on renvoie, trois essais en tout.
# Le journal de l'etape demande un compte GitHub ; ses annotations, non. La raison
# d'Apple y va donc aussi : sans elle, l'echec du build 247 ne disait que
# « 3 essais ».
explain() {
  { grep -iE "error:|ITMS-|Validation failed" "$WORK/export.log" || true; } |
    awk '!seen[$0]++' | head -n 6 | cut -c1-600 |
    sed -e 's/%/%25/g' -e 's/^/::error::Apple : /'
}

# L'archive demande-t-elle le dossier que l'app partage avec ses extensions ?
has_group() {
  local rights
  rights="$(codesign -d --entitlements - --xml "$ARCHIVE"/Products/Applications/*.app 2>/dev/null || true)"
  [[ "$rights" == *com.apple.security.application-groups* ]]
}

# La cle API ne peut pas creer un groupe d'apps ni le donner a un identifiant.
# Apple ne le dit pas ainsi : « Authentication failed », puis « No profiles for »
# les seules cibles qui le portent (build 247 ; NoticeContent, sans groupe, passait
# avec la meme cle). Une cle vraiment refusee echouera aussi sans le groupe.
refuses_group() {
  has_group || return 1
  grep -qiE "error:.*(application-groups|app groups?)" "$WORK/export.log" && return 0
  grep -q "exportArchive Authentication failed" "$WORK/export.log" &&
    grep -q "exportArchive No profiles for" "$WORK/export.log"
}

ATTEMPTS="${TESTFLIGHT_ATTEMPTS:-3}"
PAUSE="${TESTFLIGHT_RETRY_PAUSE:-150}"

attempt=1
until xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$PLIST" \
  -exportPath "$WORK/export" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" 2>&1 | tee "$WORK/export.log"; do
  if refuses_group; then
    explain | sed 's/^::error::/::warning::/'
    echo "::warning::Le compte Apple n'accepte pas le groupe d'apps de l'archive." >&2
    exit 3
  fi
  if (( attempt >= ATTEMPTS )); then
    explain
    echo "::error::Envoi TestFlight en echec apres $attempt essais." >&2
    exit 1
  fi
  echo "::warning::Envoi TestFlight en echec (essai $attempt/$ATTEMPTS), nouvel essai dans ${PAUSE} s." >&2
  rm -rf "$WORK/export"
  sleep "$PAUSE"
  attempt=$((attempt + 1))
done
