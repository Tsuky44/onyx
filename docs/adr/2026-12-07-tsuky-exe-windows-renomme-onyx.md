# L'exe Windows s'appelle Onyx.exe, app.exe reste comme lanceur

- **Statut :** accepté.
- **Date :** 2026-12-07
- **Portée :** `app/windows/CMakeLists.txt` (`BINARY_NAME`), `app/windows/runner/` (titre de la
  fenêtre, ressources de version), `app/windows/legacy_launcher/` (nouveau),
  `app/windows/updater/` (ADR-0030), `app/installer.iss`.

## Contexte

L'app Windows gardait le nom du gabarit Flutter : la fenêtre s'appelait « app » (aperçu de la
barre des tâches), le Gestionnaire des tâches montrait « app » et `app.exe`.

Renommer l'exe d'un coup aurait cassé la mise à jour de chaque poste installé. La mise à jour est
appliquée par le `onyx-updater.exe` *déjà installé*, donc celui de l'ancienne version. Il refuse
un paquet sans `app.exe` (`kUpdateExtractFailed`) et relance `app.exe` après l'échange des
fichiers. Les raccourcis du menu Démarrer et du bureau posés par l'installeur visent aussi
`app.exe`, et une mise à jour par le programme de mise à jour ne les touche pas. Il en va de même
pour les épinglages dans la barre des tâches.

## Décision

- L'exe de l'app est `Onyx.exe`. Le titre de la fenêtre, `FileDescription`, `InternalName` et
  `OriginalFilename` disent Onyx.
- `CompanyName` (`com.example`) et `ProductName` (`app`) ne bougent pas : path_provider et
  flutter_secure_storage en tirent le dossier `%APPDATA%\com.example\app`, où vivent la session
  et les réglages.
- Chaque build pose aussi un `app.exe` (`app/windows/legacy_launcher/`), un petit programme Win32
  sans fenêtre. Il lance `Onyx.exe` à côté de lui avec les mêmes arguments, puis attend que la
  fenêtre d'Onyx soit visible avant de se fermer. Ainsi l'ancien programme de mise à jour, qui
  attend la fenêtre du processus qu'il a lancé, ferme la sienne sans trou. Il porte l'icône et la
  version de l'app.
- Le programme de mise à jour exige désormais `Onyx.exe` dans le paquet et le relance. Il lit la
  version installée dans `Onyx.exe`, à défaut dans `app.exe`.
- L'installeur vise `Onyx.exe` (raccourcis, icône de désinstallation, lancement final).

## Conséquences

- `app.exe` reste dans chaque paquet tant qu'un poste peut encore tourner sur une version d'avant
  le renommage : un tel poste qui saute plusieurs versions passe toujours par son ancien
  programme de mise à jour. Le retirer couperait ces postes des mises à jour.
- Un poste mis à jour par l'app garde ses raccourcis vers `app.exe` : ils marchent toujours
  (via le lanceur), et Onyx s'affiche quand même sous le nom d'Onyx. Un épinglage vers `app.exe`
  dans la barre des tâches reste un bouton à part de la fenêtre d'Onyx.exe. Le désépingler et
  réépingler la fenêtre, ou repasser une fois par l'installeur, règle ça.
- Les vidages de plantage s'appellent `Onyx.exe.<pid>.dmp`, et le nom du processus est `Onyx`
  (`scripts/perf/measure-windows.ps1`, `app/tool/windows_launch_stress.ps1`).
