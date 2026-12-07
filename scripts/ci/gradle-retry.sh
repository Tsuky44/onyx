#!/usr/bin/env bash
# =============================================================================
# Onyx : un build Gradle relance quand c'est le reseau qui a lache
# =============================================================================
# Usage (dans le job Android) :
#   scripts/ci/gradle-retry.sh flutter build apk --release ...
#
# Pourquoi. Le 2026-12-04, Maven Central a repondu 429 (« Too Many Requests »)
# a Gradle qui resolvait ses plugins : l'APK a echoue en 25 s, et la
# publication avec lui, sans qu'une ligne de code soit en cause. Flutter ne
# retente qu'une fois, aussitot, quand le serveur demande justement d'attendre.
#
# Seule une panne de telechargement est retentee, apres une pause qui grandit :
# une vraie erreur de compilation echoue tout de suite, comme avant.
# =============================================================================
set -euo pipefail

ATTEMPTS="${GRADLE_ATTEMPTS:-3}"
DELAY="${GRADLE_RETRY_DELAY:-60}"

if [ "$#" -eq 0 ]; then
  echo "::error::gradle-retry.sh : aucune commande a lancer."
  exit 2
fi

LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

# Les messages de Gradle et de Flutter quand une dependance n'a pas pu etre
# telechargee ; une erreur de code n'en contient aucun.
NETWORK_ERROR='Gradle threw an error while downloading artifacts from the network|Received status code (429|5[0-9][0-9])|Could not GET |Read timed out|Connection reset|Could not HEAD '

for attempt in $(seq 1 "$ATTEMPTS"); do
  echo "Build Gradle : tentative $attempt sur $ATTEMPTS."
  if "$@" 2>&1 | tee "$LOG"; then
    exit 0
  fi
  if ! grep -qE "$NETWORK_ERROR" "$LOG"; then
    echo "::error::Le build a echoue pour une autre raison que le reseau : pas de nouvel essai."
    exit 1
  fi
  if [ "$attempt" -lt "$ATTEMPTS" ]; then
    wait_s=$((DELAY * attempt))
    echo "::warning::Build Gradle : telechargement refuse ou coupe (tentative $attempt sur $ATTEMPTS), nouvel essai dans ${wait_s}s."
    sleep "$wait_s"
  fi
done

echo "::error::Build Gradle : $ATTEMPTS tentatives ont bute sur le reseau. Panne de telechargement, pas du code : relancer le job."
exit 1
