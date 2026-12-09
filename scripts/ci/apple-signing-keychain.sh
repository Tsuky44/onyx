#!/usr/bin/env bash
# =============================================================================
# Onyx — trousseau macOS temporaire pour signer Flutter.xcframework (tvOS CI)
# =============================================================================
# Usage (depuis la CI, sur un runner macOS) :
#   scripts/ci/apple-signing-keychain.sh install
#   scripts/ci/apple-signing-keychain.sh verify-engine <racine...>
#   scripts/ci/apple-signing-keychain.sh cleanup
#
# Variables d'environnement requises pour `install` :
#   APPLE_DISTRIBUTION_CERT_P12       certificat Apple Distribution (.p12) en base64
#   APPLE_DISTRIBUTION_CERT_PASSWORD  mot de passe du fichier .p12
#
# Pourquoi ce script existe :
#   Apple classe Flutter parmi les SDK tiers soumis a ITMS-91065 : le moteur
#   Flutter.xcframework doit deja porter une signature valide AVANT l'archivage
#   (`xcodebuild archive`). Sur iOS, le SDK officiel livre un moteur signe par
#   Google. Sur tvOS, flutter-tvos (>= 3.50) distribue un moteur non signe et
#   le signe sur la machine de build avec le certificat Apple Distribution du
#   trousseau. Ce script installe ce certificat dans un trousseau temporaire,
#   verifie (et complete si besoin) la signature de Flutter.xcframework avant
#   l'archive, puis supprime le trousseau en fin de job.
# =============================================================================

set -euo pipefail

KEYCHAIN_PATH="${APPLE_SIGNING_KEYCHAIN:-${RUNNER_TEMP:-/tmp}/onyx-apple-signing.keychain-db}"
_TEMP_WORK=""
trap 'if [[ -n "${_TEMP_WORK:-}" ]]; then rm -rf "$_TEMP_WORK"; fi' EXIT

find_distribution_sha1() {
  local scope="${1:-}"
  if [[ -n "$scope" ]]; then
    security find-identity -v -p codesigning "$scope" \
      | awk '/"Apple Distribution:/ { print $2; exit }'
  else
    security find-identity -v -p codesigning \
      | awk '/"Apple Distribution:/ { print $2; exit }'
  fi
}

cmd_install() {
  : "${APPLE_DISTRIBUTION_CERT_P12:?APPLE_DISTRIBUTION_CERT_P12 manquant}"
  : "${APPLE_DISTRIBUTION_CERT_PASSWORD:?APPLE_DISTRIBUTION_CERT_PASSWORD manquant}"

  local cert_file keychain_pass
  _TEMP_WORK="$(mktemp -d)"

  cert_file="$_TEMP_WORK/apple-distribution.p12"
  umask 077
  printf '%s' "$APPLE_DISTRIBUTION_CERT_P12" \
    | tr -d '\r\n ' \
    | openssl base64 -d -A > "$cert_file"

  keychain_pass="$(openssl rand -base64 24)"

  # Repart d'un trousseau propre en cas de re-execution sur le meme runner.
  security delete-keychain "$KEYCHAIN_PATH" 2>/dev/null || true
  security create-keychain -p "$keychain_pass" "$KEYCHAIN_PATH"
  security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
  security unlock-keychain -p "$keychain_pass" "$KEYCHAIN_PATH"

  security import "$cert_file" \
    -P "$APPLE_DISTRIBUTION_CERT_PASSWORD" \
    -A -t cert -f pkcs12 \
    -k "$KEYCHAIN_PATH"

  rm -rf "$_TEMP_WORK"
  _TEMP_WORK=""

  # Autorise codesign en mode non interactif (sans fenetre macOS).
  security set-key-partition-list \
    -S apple-tool:,apple:,codesign: \
    -s -k "$keychain_pass" "$KEYCHAIN_PATH" >/dev/null

  # Place le trousseau temporaire en tete tout en gardant les trousseaux existants.
  local existing=()
  local line kc
  while IFS= read -r line; do
    kc="$(printf '%s' "$line" | sed -E 's/^[[:space:]]*"([^"]+)".*/\1/')"
    if [[ -n "$kc" && "$kc" != "$KEYCHAIN_PATH" ]]; then
      existing+=("$kc")
    fi
  done < <(security list-keychains -d user)
  if [[ ${#existing[@]} -gt 0 ]]; then
    security list-keychains -d user -s "$KEYCHAIN_PATH" "${existing[@]}"
  else
    security list-keychains -d user -s "$KEYCHAIN_PATH"
  fi

  local sha1
  sha1="$(find_distribution_sha1 "$KEYCHAIN_PATH")"
  if [[ -z "$sha1" ]]; then
    echo "::error::Aucun certificat 'Apple Distribution' valide trouve apres import du .p12." >&2
    exit 1
  fi

  if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "APPLE_SIGNING_KEYCHAIN=$KEYCHAIN_PATH" >> "$GITHUB_ENV"
    echo "TVOS_ENGINE_SIGNING_IDENTITY=$sha1" >> "$GITHUB_ENV"
  fi

  echo "Certificat Apple Distribution installe dans le trousseau temporaire."
}

cmd_verify_engine() {
  if [[ $# -eq 0 ]]; then
    echo "::error::Usage: $0 verify-engine <dossier...>" >&2
    exit 1
  fi

  local sha1
  sha1="$(find_distribution_sha1 "$KEYCHAIN_PATH")"
  if [[ -z "$sha1" ]]; then
    sha1="$(find_distribution_sha1)"
  fi
  if [[ -z "$sha1" ]]; then
    echo "::error::Aucune identite 'Apple Distribution' disponible pour verifier/signer Flutter.xcframework." >&2
    exit 1
  fi

  local found=0
  local root xcf info
  for root in "$@"; do
    [[ -d "$root" ]] || continue
    while IFS= read -r -d '' xcf; do
      found=$((found + 1))
      info="$(codesign -dv "$xcf" 2>&1 || true)"
      if codesign --verify --strict "$xcf" 2>/dev/null \
        && printf '%s\n' "$info" | grep -Eq 'Authority=(Apple Distribution|Developer ID Application):'; then
        echo "Signature OK : $xcf"
      else
        echo "Signature manquante sur $xcf — signature avec Apple Distribution."
        codesign --force --timestamp --options runtime --sign "$sha1" "$xcf"
        codesign --verify --strict "$xcf"
        echo "Signature appliquee et verifiee : $xcf"
      fi
    done < <(find "$root" -name 'Flutter.xcframework' -type d -print0)
  done

  if [[ "$found" -eq 0 ]]; then
    echo "::error::Aucun Flutter.xcframework trouve sous : $*" >&2
    exit 1
  fi
}

cmd_cleanup() {
  if [[ -f "$KEYCHAIN_PATH" ]]; then
    security delete-keychain "$KEYCHAIN_PATH" 2>/dev/null || rm -f "$KEYCHAIN_PATH"
    echo "Trousseau temporaire supprime."
  fi
}

ACTION="${1:-}"
shift || true

case "$ACTION" in
  install)       cmd_install "$@" ;;
  verify-engine) cmd_verify_engine "$@" ;;
  cleanup)       cmd_cleanup "$@" ;;
  *)
    echo "Usage: $0 {install|verify-engine <dossier...>|cleanup}" >&2
    exit 1
    ;;
esac
