#!/usr/bin/env bash
# =============================================================================
# Onyx : le NDK Android, installe avant le build et avec reprises
# =============================================================================
# Usage (dans le job Android, apres l'installation de Flutter) :
#   scripts/ci/install-ndk.sh
#
# Pourquoi. Le NDK que Flutter demande n'est pas toujours sur la machine de
# GitHub : Gradle telecharge alors cette grosse archive au milieu du build, en
# une seule tentative. Le 2026-12-01, elle est arrivee abimee (« Error reading
# Zip content ») : l'APK a echoue, et toute la publication avec lui, alors que
# iOS, tvOS, macOS et Windows etaient construits.
#
# La version n'est pas ecrite ici : elle est lue dans le Flutter installe, pour
# qu'une montee de version n'ait rien a changer dans ce fichier. Introuvable, on
# laisse Gradle faire comme avant plutot que d'en deviner une.
# =============================================================================
set -euo pipefail

ATTEMPTS="${NDK_ATTEMPTS:-4}"
DELAY="${NDK_RETRY_DELAY:-15}"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "$SDK" ] || [ ! -d "$SDK" ]; then
  echo "::warning::SDK Android introuvable : Gradle installera le NDK lui-meme."
  exit 0
fi

FLUTTER="${FLUTTER_ROOT:-}"
if [ -z "$FLUTTER" ] && command -v flutter >/dev/null 2>&1; then
  FLUTTER="$(cd "$(dirname "$(command -v flutter)")/.." && pwd)"
fi
EXTENSION="$FLUTTER/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt"

VERSION=""
if [ -f "$EXTENSION" ]; then
  VERSION="$(sed -nE 's/.*ndkVersion[^"]*"([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p' "$EXTENSION" | head -n 1)"
fi
if [ -z "$VERSION" ]; then
  echo "::warning::Version du NDK illisible dans $EXTENSION : Gradle l'installera lui-meme."
  exit 0
fi

SDKMANAGER="$SDK/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$SDKMANAGER" ]; then
  echo "::warning::sdkmanager introuvable : Gradle installera le NDK lui-meme."
  exit 0
fi

# Le dossier seul ne prouve rien : une installation interrompue en laisse un.
installed() {
  [ -f "$SDK/ndk/$VERSION/source.properties" ]
}

if installed; then
  echo "NDK $VERSION deja present."
  exit 0
fi

LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

for attempt in $(seq 1 "$ATTEMPTS"); do
  echo "NDK $VERSION : tentative $attempt sur $ATTEMPTS."
  # Pas de `yes |` : sous pipefail, son arret (SIGPIPE) passerait pour un echec.
  if "$SDKMANAGER" --install "ndk;$VERSION" < <(yes 2>/dev/null) >"$LOG" 2>&1 && installed; then
    echo "NDK $VERSION installe."
    exit 0
  fi
  tr '\r' '\n' <"$LOG" | grep -v '^\[' | tail -n 5 || true
  # L'archive abimee et le dossier a moitie rempli : gardes, ils feraient
  # echouer la tentative suivante de la meme facon.
  rm -rf "${SDK:?}/ndk/$VERSION" "${SDK:?}/.downloadIntermediates" "${SDK:?}/.temp"
  if [ "$attempt" -lt "$ATTEMPTS" ]; then
    echo "::warning::NDK $VERSION : telechargement echoue (tentative $attempt sur $ATTEMPTS), nouvel essai dans ${DELAY}s."
    sleep "$DELAY"
  fi
done

echo "::error::NDK $VERSION : $ATTEMPTS tentatives de telechargement ont echoue. Panne de telechargement, pas du code : relancer le job."
exit 1
