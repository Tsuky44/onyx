# Signature du moteur flutter-tvos en CI (ITMS-91065)

- **Statut :** accepté, implémenté (validation complète au premier run CI avec les secrets Apple Distribution en place).
- **Date :** 2026-12-09
- **Portée :**
  - `scripts/ci/apple-signing-keychain.sh` (nouveau)
  - `.github/workflows/tvos.yml`
  - `.github/workflows/release.yml` (job `build-tvos`)
  - `docs/release-ci.md`
- **Prolonge :** [ADR-0028](0028-cible-apple-tv.md), [ADR-0167](0167-flutter-3-50-et-impeller-sur-le-bureau.md)

## Contexte

Lors de la soumission App Store d'Onyx `1.3.0` (build `207`), la cible iOS est passée mais la cible Apple TV a été rejetée par Apple avec :

> **ITMS-91065: Missing signature** — *Your app includes "Frameworks/Flutter.framework/Flutter", which includes Flutter, an SDK that was identified in the documentation as a commonly used third-party SDK.*

Apple exige que les SDK tiers courants livrés sous forme de `.xcframework` portent déjà une signature d'origine valide **au moment de `xcodebuild archive`**. La signature cloud appliquée plus tard lors de `xcodebuild -exportArchive` (`scripts/ci/testflight-upload.sh`, avec `ASC_KEY_ID` / `ASC_ISSUER_ID` / `ASC_KEY_P8`) re-signe l'app et ses frameworks embarqués, mais ne produit pas la signature d'origine attendue pour `ITMS-91065`.

- Sur **iOS**, le SDK Flutter officiel (`3.50.1`) livre `Flutter.xcframework` déjà signé par Google.
- Sur **tvOS**, `flutter-tvos` (`v3.50.1-tvos.1.12.2`, adopté dans l'ADR-0167) distribue volontairement son moteur **non signé** afin de ne pas figer l'identité d'un mainteneur dans les artefacts publics, et attend un certificat `Apple Distribution` dans le trousseau macOS pour signer `Flutter.xcframework` au moment du build.

Les runners GitHub Actions `macos-latest` ne disposaient d'aucun certificat `Apple Distribution` dans leur trousseau.

## Décision

1. **Un seul script partagé : `scripts/ci/apple-signing-keychain.sh`.**
   - `install` : décode `APPLE_DISTRIBUTION_CERT_P12` (protégé par `APPLE_DISTRIBUTION_CERT_PASSWORD`), crée un trousseau macOS temporaire, autorise `codesign` sans interaction (`set-key-partition-list`), vérifie la présence d'une identité `Apple Distribution` valide, puis exporte `APPLE_SIGNING_KEYCHAIN` et `TVOS_ENGINE_SIGNING_IDENTITY`.
   - `verify-engine` : vérifie avant `xcodebuild archive` que chaque `Flutter.xcframework` trouvé porte une signature valide `Apple Distribution` (ou `Developer ID Application`) ; à défaut, applique `codesign --force --timestamp --options runtime` avec l'identité du trousseau temporaire puis re-vérifie.
   - `cleanup` : supprime le trousseau temporaire dans une étape `if: always()`.
2. **Comportement distinct entre `tvos.yml` et `release.yml`.**
   - `tvos.yml` (dont l'unique but est TestFlight / App Store Connect) échoue immédiatement si `APPLE_DISTRIBUTION_CERT_P12` ou `APPLE_DISTRIBUTION_CERT_PASSWORD` manque.
   - `release.yml` installe le certificat s'il est configuré ; sinon il émet un avertissement et positionne `TVOS_ENGINE_SKIP_SIGNING=1` afin qu'un fork ou un build sans secrets Apple puisse toujours produire l'IPA non signé de sideloading.
3. **Les profils de provisionnement restent gérés par App Store Connect.**
   `scripts/ci/testflight-upload.sh` conserve la signature automatique cloud via `ASC_KEY_*` à l'export : seuls le certificat `.p12` et son mot de passe s'ajoutent aux secrets GitHub.

## Alternatives écartées

- **Créer un certificat à la volée via l'API App Store Connect en CI.** Apple limite un compte à 3 certificats `Apple Distribution` actifs : en créer un à chaque run saturerait le quota dès le troisième build.
- **Re-signer uniquement `Flutter.framework` après l'archive.** Insuffisant pour `ITMS-91065` : Xcode doit lire la signature d'origine sur `Flutter.xcframework` pendant l'archivage.

## Conséquences

- Deux nouveaux secrets GitHub Actions sont nécessaires : `APPLE_DISTRIBUTION_CERT_P12` et `APPLE_DISTRIBUTION_CERT_PASSWORD`.
- Le certificat `Apple Distribution` expire au bout d'un an et devra être renouvelé dans les secrets GitHub à échéance.
- La génération de la clé privée, de la CSR et du `.p12` peut se faire intégralement depuis Windows via OpenSSL (`-legacy` en OpenSSL 3 pour compatibilité avec `security import` sur macOS), sans avoir besoin d'un Mac.
