# Les disques et le processeur au tableau de bord

- **Statut :** accepté.
- **Date :** 2026-12-07
- **Portée :** `server/hoststats/` (nouveau), `server/handlers/server_info.go`
  (`GET /api/admin/server` : `cpu_usage`, `disks`), `server/streaming/handler.go`,
  `app/lib/models/server_activity.dart` (`ServerInfo`, `ServerDisk`),
  `app/lib/screens/settings/widgets/admin/server_meter_row.dart`, carte « Serveur » d'Activité.

## Contexte

La carte « Serveur » de l'onglet Activité donnait la mémoire de Go et la taille de la base, mais
pas les deux chiffres qu'on vient chercher quand ça rame ou qu'un téléchargement échoue : la place
qui reste sur les disques et la charge du processeur. Le transcodage mesurait déjà la place libre
de son dossier de travail (`freeBytes`, privé à `streaming`).

## Décision

- Un package `hoststats` lit la machine sans dépendance : `statfs` (Unix) ou
  `GetDiskFreeSpaceEx` (Windows) pour les disques, `/proc/stat` (Linux) ou `GetSystemTimes`
  (Windows) pour le processeur. gopsutil a été écarté : bien plus lourd que le besoin. Le
  transcodage passe par `hoststats.FreeBytes`, qui remplace `streaming.freeBytes`.
- Les disques mesurés sont ceux des bibliothèques et du dossier de données, regroupés par
  périphérique : deux bibliothèques sur un même disque font une seule barre, nommée par ce
  qu'Onyx y range (« Disque · Films, Séries »), le plus plein d'abord. Un dossier illisible est
  omis.
- Le processeur est celui de la machine entière (dans Docker, `/proc/stat` est celui de l'hôte),
  pas seulement d'Onyx. Rien ne tourne en fond : la mesure est le delta depuis la question
  précédente (15 s au rythme du tableau de bord) ; la toute première prend deux relevés à 250 ms.
  Deux questions à moins d'une seconde reprennent la même mesure.
- `cpu_usage` (0 à 1) est omis quand la plateforme ne sait pas le donner (macOS) ; l'app n'affiche
  alors pas la ligne. Un serveur plus ancien n'envoie ni l'un ni l'autre.
- Les barres passent à l'orange à 75 % et au rouge à 90 %.

## Conséquences

- La première ouverture du tableau de bord après un démarrage attend 250 ms de plus.
- macOS n'a pas de ligne Processeur. Le serveur ne se compile toujours pas sous Windows (signaux
  `SIGSTOP` du transcodage) : les fichiers Windows de `hoststats` sont prêts pour le jour où il le
  fera, et passent `go vet` avec `GOOS=windows`.
